-- Scan: the full scan of the auction house (AH-32..37, AH-39), kept in the saved file for the desktop
-- app (docs/history/FACTS.md "scans": ArthasForever2DB.scans, the shape the desktop already imports from the old
-- addon's ArthasForeverScans; dropped once the feed lists them as imported). Every gear roll is its own
-- good (AH-17) and buyouts are marked (AH-18). The scan's own bookkeeping (when the house was asked,
-- partners heard, how long the last one took) lives in ArthasForever2DB.scanState: it never moves
-- the plan, so it is not a fact.
local ADDON, NS = ...
local G, U = NS.Game, NS.U
local S = {}
NS.Scan = S

S.INTERVAL = 60 * 60        -- AH-32: hourly while the house stays open (ours); settings.account.scanMinutes
S.FLOOR = 15 * 60           -- AH-32, Q-AH-05: the house answers one full scan in 15 minutes, whoever asked
S.QUIET = 90                -- AH-33: or 90 s with no press (ours)
S.OPEN_DELAY = 2            -- the house builds its checks a second after it opens (Game/House.lua)
S.SETTLE = 1                -- a beat after the house's last work, its rows are read (once the plan holds that work)
S.WAIT_LIMIT = 10 * 60      -- AH-39, Q-AH-06: a scan nobody answers stops after 10 min
S.RUN_LIMIT = 20 * 60       -- AH-39: a running one after 20 min, kept as far as it got
S.BUDGET_MS = 10            -- Q-AH-08: the list is read a slice a frame
S.MAX_ROWS = 500000         -- Q-AH-07, Q-SV-10: past this it is the loop gone wrong, not a market
S.KEEP_PER_MARKET = 2       -- Q-SV-10: a clean scan is 4.5 MB in the saved file; the old addon kept four (ours)
S.KEEP_CHECKS = 20          -- DATA-02a: a visit's item searches, a few KB each, kept apart from the full scans
S.KEEP_DAYS = 7             -- Q-APP-10: the server refuses a scan a week old, so one never sent goes
S.DEFAULT_SECS = 300        -- Q-AH-06: about five minutes until a scan's time is known
S.PREFIX = 'ArthasFvr'      -- the old addon's own words (its Scan.lua), so her copy and his hear each other
S.CHANNEL = 'ArthasForeverScans'
S.HEARD_KEEP = 86400        -- Q-SV-04: what was heard is kept a day across reloads
-- Q-APP-02a (11-22: "waited until 2 of 2 ... then it had me do 2 of 2 again": the desktop read his full scan 8 s after
-- the reload and wrote its prices 32 s later, uploading it and fetching the shared prices first; at 30 s reload 2 came
-- too soon and read the old prices): reload 2 is offered 45 s after reload 1 (a minute was "way too late", 11-06)
S.MERGE_SECONDS, S.FETCH_GRACE, S.FETCH_WAIT = 45, 60, 300   -- Q-APP-02, Q-APP-03
S.STAY = 'Stay to finish it, or go: it scans on a later visit'   -- AH-37
S.BUSY_TEXT = 'Scanning the house...'                            -- AH-28
-- AH-18: the latest price 1.5x to 10x the 7-day price, with thin supply (under half the usual daily
-- quantity, or 5 listings or fewer with no history), marked 6 h; records kept 48 h (ours, adjustable).
S.RESET = {jump = 1.5, maxJump = 10, thinShare = 0.5, thinListings = 5, hours = NS.HouseRules.RESET_HOURS, keepHours = 48}
S.ROLL_MIN_ROLLS, S.ROLL_MIN_ITEMS = 3, 5   -- AH-17: rolls of one item, then items, before a name's premium counts (ours)

-- The facts this area keeps.
-- houseReset (AH-18) and rollName (AH-17) are declared in Rules/House.lua, which reads them.

S.state = nil               -- the scan running: {market, at, started, phase = 'waiting'|'reading', n, i, rows, ...}
S.scannedThisSession = {}   -- market -> time of a scan made since this load (AH-36: reload 1 of 2 is due)
S.dataAt = {}               -- market -> a partner's hand-over to its desktop, heard this session
S.sent = {}                 -- our own messages, so their echo is dropped (Q-OTHER-05)
S.activeAt = 0              -- the house's last work: a press, a search, a check (AH-33)

local function now() return G.now() end
local function clock() return G.clock() end
local function say(text) G.say(text) end

---------------------------------------------------------------------------------------------------
-- The saved file: the scans waiting for the desktop, and the scan's bookkeeping.

function S.db() return NS.store and NS.store.db or nil end

function S.saved()
    local db = S.db()
    if not db then return {v = 1, scans = {}} end
    if type(db.scans) ~= 'table' or db.scans.v ~= 1 then db.scans = {v = 1, scans = {}} end
    if type(db.scans.scans) ~= 'table' then db.scans.scans = {} end
    return db.scans
end

function S.book()
    local db = S.db() or {}
    local b = db.scanState
    if type(b) ~= 'table' then b = {}; db.scanState = b end
    for _, k in ipairs({'asked', 'last', 'remote', 'remoteStart', 'dataAnnounced', 'stats'}) do
        if type(b[k]) ~= 'table' then b[k] = {} end
    end
    return b
end

-- The install's token: who made a scan, never a character's name (the desktop does not send it on).
function S.contributor()
    local b = S.book()
    if type(b.contributor) ~= 'string' or b.contributor == '' then
        local hex, out = '0123456789abcdef', {}
        for i = 1, 16 do local n = math.random(1, 16); out[i] = hex:sub(n, n) end
        b.contributor = table.concat(out)
    end
    return b.contributor
end

-- The desktop's feed (Data/Feed.lua), as Boot reads it.
function S.feed()
    local f = ArthasForever2Data
    return type(f) == 'table' and f or nil
end

function S.feedNewest(market)
    local f = S.feed()
    local m = f and type(f.feed) == 'table' and f.feed[market]
    return type(m) == 'table' and tonumber(m.newest) or nil
end

-- At the load: scans the desktop has imported go (docs/history/FACTS.md "scans"), and so do run-away ones (Q-AH-07),
-- ones too old for the server, and more than a few a market (Q-SV-10).
function S.prune(imported)
    local s = S.saved()
    local keep, by, dropped, runaway = {}, {}, 0, 0
    local t = now()
    local function at(x) return type(x) == 'table' and tonumber(x.at) or 0 end
    table.sort(s.scans, function(a, b) return at(a) > at(b) end)
    for _, scan in ipairs(s.scans) do
        local n = type(scan) == 'table' and math.max(tonumber(scan.n) or 0, type(scan.rows) == 'table' and #scan.rows or 0) or 0
        local m = type(scan) == 'table' and scan.market or nil
        -- DATA-02a: check scans counted apart, so a visit's searches never push out a full scan
        local slot = type(m) == 'string' and (scan.checks and (m .. '|checks') or m) or nil
        local cap = type(scan) == 'table' and scan.checks and S.KEEP_CHECKS or S.KEEP_PER_MARKET
        if type(scan) ~= 'table' or n > S.MAX_ROWS then
            dropped, runaway = dropped + 1, runaway + 1
        elseif type(m) ~= 'string' or (imported and imported[tostring(scan.id)]) or (by[slot] or 0) >= cap
                or t - (tonumber(scan.at) or 0) > S.KEEP_DAYS * 86400 then
            dropped = dropped + 1
        else
            keep[#keep + 1] = scan
            by[slot] = (by[slot] or 0) + 1
        end
    end
    s.scans = keep
    if runaway > 0 then
        collectgarbage('collect')
        say(string.format('Dropped %d run-away scan%s from the saved file.', runaway, runaway == 1 and '' or 's'))
    end
    return dropped
end

function S.imported()
    local f = S.feed()
    local out = {}
    for _, id in ipairs(f and type(f.importedScans) == 'table' and f.importedScans or {}) do out[tostring(id)] = true end
    return out
end

---------------------------------------------------------------------------------------------------
-- The house and the market.

-- His faction's house, open (AH-63: a neutral house is never scanned).
function S.houseOpen()
    local H = NS.House
    if not (H and H.open) or H.neutral then return false end
    if H.market and H.home and H.market ~= H.home then return false end
    return true
end

function S.market() return (NS.House and NS.House.home) or G.market() end

function S.interval()
    local acct = NS.store and NS.store:get('settings', 'account')
    local m = acct and tonumber(acct.scanMinutes)
    return math.max(S.FLOOR, m and math.floor(m * 60) or S.INTERVAL)
end

-- The newest full scan of the market anyone made: ours, a partner's heard (AH-35), or the newest the
-- server had when the desktop wrote the feed.
function S.lastScanAt(market) return S.book().last[market or S.market()] end
function S.groupLastAt(market)
    market = market or S.market()
    local b = S.book()
    local best = math.max(b.last[market] or 0, b.remote[market] or 0, S.feedNewest(market) or 0)
    return best > 0 and best or nil
end
function S.lastBy(market)
    market = market or S.market()
    local b = S.book()
    local mine, remote, server = b.last[market] or 0, b.remote[market] or 0, S.feedNewest(market) or 0
    if remote >= mine and remote >= server and remote > 0 then return 'your partner' end
    if server > mine and server > 0 then return 'another player, through the server' end
    return 'you'
end

-- AH-32: due when the newest scan of the house is the interval old (an hour).
function S.due(market)
    local last = S.groupLastAt(market)
    return not last or now() - last >= S.interval()
end

-- Whether a scan may start now, and why not. how: 'auto' (the house tick) or 'press' (his click).
function S.canScan(how)
    if not S.houseOpen() then return false, 'The auction house is not open.' end
    if not (C_AuctionHouse and type(C_AuctionHouse.ReplicateItems) == 'function') then return false, 'This client has no full scan.' end
    if S.state then return false, 'A scan is running.' end
    local market, t, b = S.market(), now(), S.book()
    -- AH-35: a partner's scan started here holds ours (the house answers one in 15 minutes, Q-AH-05)
    local begun = b.remoteStart[market]
    if begun and t - begun < S.FLOOR and (b.remote[market] or 0) < begun then
        return false, 'Your partner is scanning this house now: its prices come with its sync.'
    end
    local asked = b.asked[market]
    if asked and t - asked < S.FLOOR then                                   -- Q-AH-05: kept across reloads
        return false, string.format('The house answers one full scan in 15 minutes: the next can start in %d min.',
            math.max(1, math.ceil((S.FLOOR - (t - asked)) / 60)))
    end
    local others = math.max(b.remote[market] or 0, S.feedNewest(market) or 0)
    if others > 0 and t - others < S.FLOOR then
        return false, string.format('This house was scanned %d min ago by another player; wait %d min.',
            math.floor((t - others) / 60), math.max(1, math.ceil((S.FLOOR - (t - others)) / 60)))
    end
    if b.pressOnly and how ~= 'press' then return false, 'The game wants your click to scan: press Scan.' end   -- Q-SEC-02
    return true
end

-- What the house still asks of him this visit (AH-33): a post or a buy the big button would make.
-- Asked of the house itself (NS.House.idle) once it says so; until then read from its own steps.
function S.rowWaits(H, r)
    if r.kind == 'house-sell' then
        for _, s in ipairs(r.steps or {}) do
            if H.openStep(s) then
                local p, _, kind = H.preparePost(s, true)
                if p or kind == 'check' then return true end
            end
        end
        return false
    end
    local b = H.buyPlan(r)
    local step = b and b.step
    return step == 'search' or step == 'quote' or step == 'pricing' or step == 'buy' or step == 'bid'
end

function S.waitingRows()
    local H, e = NS.House, NS.errands
    for _, r in ipairs(e and e.rows or {}) do
        if not r.grey and (r.kind == 'house-sell' or r.kind == 'house-buy') then
            local ok, waits = pcall(S.rowWaits, H, r)
            if not ok or waits then return true end                         -- unsure: it waits (the 90 s still runs)
        end
    end
    return false
end

-- The house at work right now: checks left, a search, a price or a post in flight, his own hand on it.
function S.houseWorking()
    local H = NS.House
    if not H then return false end
    if (H.checksLeft and H.checksLeft() or 0) > 0 then return true end
    if H.query or H.confirming then return true end
    if H.busy and H.busy() then return true end
    if clock() < (H.manualUntil or 0) then return true end                -- AH-40: his own use of the window
    return false
end

-- AH-33: the scan waits until the house work is done, or 90 s with no press. While it runs the client
-- answers no search or post for five minutes (Q-AH-11), so nothing of the visit may be left half done.
function S.houseIdle()
    local H = NS.House
    if not H then return false end
    if type(H.idle) == 'function' then
        local ok, idle = pcall(H.idle)
        if ok then return idle and true or false end
    end
    if S.houseWorking() then return false end
    local quiet = clock() - (S.activeAt or 0)
    if quiet >= S.QUIET then return true end
    -- The rows follow the house's last answer only once the plan has been built with it.
    if quiet < S.SETTLE then return false end
    if (NS.planRev or -1) < (S.workRev or 0) then return false end
    return not S.waitingRows()
end

-- The same, at most once a second (the bar asks twice a second; the rows' prices read the bags).
function S.houseIdleSoon()
    local t = clock()
    if S.idleAt and t - S.idleAt < 1 then return S.idleWas end
    S.idleAt, S.idleWas = t, S.houseIdle()
    return S.idleWas
end

---------------------------------------------------------------------------------------------------
-- Telling the party (AH-35): "START", "SCAN" and "DATA" with the market and a time, in the old
-- addon's words, to the guild, the party or raid, and a quiet channel every copy joins (Q-OTHER-05).
-- Only "market, time" travels; never rows, never a name.

local function send(msg, channel, target)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, S.PREFIX, msg, channel, target) end
end

function S.tell(kind, market, at)
    local msg = kind .. '\t' .. tostring(market) .. '\t' .. tostring(math.floor(at or now()))
    S.sent[msg] = clock()
    if G.call('IsInGuild') then send(msg, 'GUILD') end
    if G.call('IsInRaid') then send(msg, 'RAID') elseif G.call('IsInGroup') then send(msg, 'PARTY') end
    local id = G.call('GetChannelName', S.CHANNEL)
    if type(id) == 'number' and id > 0 then send(msg, 'CHANNEL', tostring(id)) end
    return msg
end

local function plain(name)
    if type(name) ~= 'string' then return nil end
    if Ambiguate then
        local ok, n = pcall(Ambiguate, name, 'none')
        if ok and type(n) == 'string' then return n end
    end
    return (name:gsub('%-.*$', ''))
end

function S.hear(prefix, text, channel, sender)
    if prefix ~= S.PREFIX or type(text) ~= 'string' then return end
    if S.sent[text] then return end                                         -- our own, echoed (Q-OTHER-05)
    local who = plain(sender)
    if who and (who == G.name() or sender == G.name()) then return end
    local kind, market, at = text:match('^(%u+)\t([^\t]+)\t(%d+)$')
    if not kind then return end
    at = tonumber(at)
    if math.abs(now() - at) >= S.HEARD_KEEP then return end
    local b = S.book()
    if kind == 'SCAN' then
        -- AH-35: a partner's finished scan, kept in the saved file across reloads (Q-SV-04)
        if at > (b.remote[market] or 0) then b.remote[market] = at end
    elseif kind == 'START' then
        -- AH-35: told at its start, so this copy does not start one too
        if at > (b.remoteStart[market] or 0) then b.remoteStart[market] = at end
    elseif kind == 'DATA' then
        -- AH-36: its scan is on the server within a minute: the reload that loads it is due
        if at > (S.dataAt[market] or 0) then S.dataAt[market] = at end
        if at > (b.dataAnnounced[market] or 0) then b.dataAnnounced[market] = at end
    end
end

-- After a reload with scans waiting for the desktop: the scan again (a copy that logged in since
-- missed it), then "DATA" (its prices are coming), once each.
function S.announceData()
    local pending = {}
    for _, scan in ipairs(S.saved().scans) do
        if not scan.announced and not scan.checks then                     -- DATA-02a: searches tell nobody
            scan.announced = true
            pending[scan.market] = math.max(pending[scan.market] or 0, scan.partial and 0 or (tonumber(scan.at) or 0))
        end
    end
    for _, market in ipairs(U.keys(pending)) do
        if pending[market] > 0 then S.tell('SCAN', market, pending[market]) end
        S.tell('DATA', market, now())
    end
end

---------------------------------------------------------------------------------------------------
-- The scan.

-- What the desktop keeps of an item: its level, item level, quality, class, subclass and binding.
function S.meta(x)
    local name, _, q, ilvl, lvl, _, _, _, _, _, _, cls, sub, bind = G.call('C_Item.GetItemInfo', x)
    if not name then return nil end
    return {lvl = lvl, ilvl = ilvl, q = q, cls = cls, sub = sub, bind = bind}
end

-- AH-17: a roll's name ("of the Monkey"): the rolled item's name less the plain one's, learned once.
function S.knownRoll(roll)
    roll = tostring(roll)
    local store = NS.store
    local v = store and store:get('rollName', roll)
    if v then return v end
    local r = store and store.refs['import.rollNames']
    return r and r.data and r.data[roll] or nil
end

function S.rollName(key, link, rowName)
    local id, roll = tostring(key):match('^(%d+):(%-?%d+)$')
    if not roll or roll == '0' then return nil end
    local full = G.call('C_Item.GetItemInfo', link or key) or rowName
    local base = G.call('C_Item.GetItemNameByID', tonumber(id)) or G.call('C_Item.GetItemInfo', tonumber(id))
    if type(full) ~= 'string' or type(base) ~= 'string' then return nil end
    if #full <= #base + 1 or full:sub(1, #base) ~= base then return nil end
    local n = full:sub(#base + 1):gsub('^%s+', '')
    if n == '' then return nil end
    return roll, n
end

local function noteRoll(st, key, link, rowName)
    local roll = tostring(key):match(':(%-?%d+)$')
    if not roll or st.names[roll] or S.knownRoll(roll) then return true end
    local r, n = S.rollName(key, link, rowName)
    if r then st.names[r] = n; return true end
    return false
end

local frame = CreateFrame('Frame')
frame:Hide()
S.frame = frame

-- AH-32: ask the house for its whole list. ReplicateItems is not protected on Forever (the old addon
-- asked from a timer for weeks); should the game ever block it (Q-SEC-02, ADDON_ACTION_BLOCKED during
-- the call), the scan waits for his click on the scan bar from then on.
function S.start(how)
    how = how or 'auto'
    local ok, why = S.canScan(how)
    if not ok then
        if how == 'press' then say(why) end
        return false, why
    end
    local market = S.market()
    local b = S.book()
    local stats = b.stats[market]
    S.state = {market = market, at = math.floor(now()), started = clock(), phase = 'waiting', n = 0, i = 0, events = 0, how = how,
        rows = {}, items = {}, missing = {}, summary = {}, names = {}, rollsMissing = {},
        expectRows = stats and tonumber(stats.n), expectSecs = stats and stats.ms and stats.ms / 1000 or nil}
    S.blocked = nil
    S.calling = true
    local called = pcall(C_AuctionHouse.ReplicateItems)
    S.calling = false
    if not called or S.blocked then
        S.state = nil
        if S.blocked then S.onBlocked() else say('The scan call failed; the house is left for its selling and buying.') end
        return false, 'blocked'
    end
    S.prevAsked = b.asked[market]
    b.asked[market] = S.state.at                                             -- Q-AH-05: account-wide, saved
    S.tell('START', market, S.state.at)                                      -- AH-35: at once
    local secs = S.state.expectSecs or S.DEFAULT_SECS
    say(string.format('Scanning the house: about %d min. %s.', math.max(1, math.floor(secs / 60 + 0.5)), S.STAY))
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, S.STAY) end   -- AH-37
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return true
end

-- Q-SEC-02: the game refused the request. From now on a click on the bar asks (kept in the saved file).
function S.onBlocked()
    local b = S.book()
    b.pressOnly = true
    say('The game wants your click to scan the house: press Scan on the bar under the list.')
end

-- Q-AH-09: one row of the house's list, keyed by its link so each roll is its own good (AH-17).
-- Row: key,count,buyout,minBid,bidAmount,timeLeft,self (the desktop's v2 rows).
function S.readRow(st, i, name, count, minBid, buyout, bidAmount, owner, itemID)
    local f = st.fn
    local okL, left = pcall(f.left, i)
    local link
    if f.link then local okK, l = pcall(f.link, i); if okK then link = l end end
    local key = (type(link) == 'string' and U.itemKey(link)) or tostring(itemID)
    local mine = 0
    if type(owner) == 'string' and owner ~= '' then
        local o = plain(owner)
        if o == st.me or o == st.first or owner == st.me then mine = 1 end
    end
    count = count or 1
    st.rows[#st.rows + 1] = table.concat({key, count, buyout or 0, minBid or 0, bidAmount or 0, okL and left or 0, mine}, ',')
    local s = st.summary[key]
    if not s then
        s = {m = 0, q = 0, n = 0, owners = {}}
        st.summary[key] = s
        local meta = S.meta(type(link) == 'string' and link or key)
        if meta then st.items[key] = meta
        else
            st.missing[key] = {id = itemID, link = link}
            G.call('C_Item.RequestLoadItemDataByID', itemID)                -- asked as the row goes by, never waited for
        end
        if key:find(':', 1, true) and not noteRoll(st, key, link, name) then st.rollsMissing[key] = {link = link, name = name} end
    end
    s.q, s.n = s.q + count, s.n + 1
    if buyout and buyout > 0 then
        local unit = buyout / count
        if s.m == 0 or unit < s.m then s.m = unit end
    end
    if type(owner) == 'string' and owner ~= '' then s.owners[owner] = true end
end

-- Q-AH-08: a slice a frame, within the budget.
function S.step()
    local st = S.state
    if not st or st.phase ~= 'reading' then return end
    local prof = debugprofilestop
    local stop = (prof and prof() or 0) + S.BUDGET_MS
    local info = st.fn.info
    while st.i < st.n do
        local i = st.i
        local ok, name, _, count, _, _, _, _, minBid, _, buyout, bidAmount, _, _, owner, _, _, itemID = pcall(info, i)
        if ok and itemID then
            S.readRow(st, i, name, count, minBid, buyout, bidAmount, owner, itemID)
            if #st.rows >= S.MAX_ROWS then return S.abandon() end
        end
        st.i = i + 1
        if prof and prof() > stop then return end
    end
    S.finish(false)
end
frame:SetScript('OnUpdate', function() S.step() end)

-- Q-AH-07: the first list event starts the reading; a later one may only raise the count, never
-- start it over (one scan once grew to 37 million rows that way).
function S.onList()
    local st = S.state
    if not st then return end
    local n = G.call('C_AuctionHouse.GetNumReplicateItems') or 0
    st.events = st.events + 1
    if st.phase == 'reading' then
        if n > st.n then st.n = n end
        return
    end
    if n <= 0 then return end                                               -- nothing yet: still waiting
    local AH = C_AuctionHouse
    st.fn = {info = AH.GetReplicateItemInfo, left = AH.GetReplicateItemTimeLeft, link = AH.GetReplicateItemLink}
    if type(st.fn.info) ~= 'function' or type(st.fn.left) ~= 'function' then
        st.fn.left = st.fn.left or function() return 0 end
        if type(st.fn.info) ~= 'function' then S.state = nil; say('This client cannot read the scan.'); return end
    end
    st.me, st.first = G.name(), (G.call('UnitName', 'player'))
    st.waited = clock() - st.started
    st.readFrom = S.waitShare(st)
    st.n, st.i, st.phase = n, 0, 'reading'
    frame:Show()
end

-- A list past the cap is not a market: nothing of it is kept.
function S.abandon()
    local st = S.state
    if not st then return end
    frame:Hide()
    S.state = nil
    say(string.format('Scan abandoned: the list passed %d rows and never ended. Nothing was kept.', S.MAX_ROWS))
end

-- Done (or partial: the house closed, or it ran too long): saved for the desktop, the bar's numbers
-- kept for the next one, the party told, the rolls' names and the resets learned.
function S.finish(partial)
    local st = S.state
    if not st then return end
    frame:Hide()
    -- One more look for what the client had not loaded when its row went by: never a wait.
    for key, m in pairs(st.missing) do
        if not st.items[key] then st.items[key] = S.meta(type(m.link) == 'string' and m.link or key) end
    end
    for key, r in pairs(st.rollsMissing) do noteRoll(st, key, r.link, r.name) end
    -- Sellers per item travel with the scan (this client names no owners, Q-AH-10: then none).
    local sellers = {}
    for key, s in pairs(st.summary) do
        local n = 0
        for _ in pairs(s.owners) do n = n + 1 end
        if n > 0 then sellers[key] = n end
    end
    local ms = math.floor((clock() - st.started) * 1000)
    local scan = {v = 2, id = st.market .. ':' .. st.at, market = st.market, at = st.at, by = S.contributor(), n = #st.rows,
        rows = st.rows, sellers = sellers, items = st.items, partial = partial or nil, ms = ms, build = NS.VERSION}
    local saved = S.saved()
    if NS.House and NS.House.clearChecksOf then pcall(NS.House.clearChecksOf, scan) end   -- DATA-02a
    table.insert(saved.scans, scan)
    local b = S.book()
    if not partial then
        b.stats[st.market] = {n = scan.n, ms = ms, waited = st.waited and math.floor(st.waited * 1000) or nil, at = scan.at}
        b.last[st.market] = scan.at
        S.tell('SCAN', st.market, scan.at)                                   -- AH-35: done; holds the house 15 min
    end
    S.scannedThisSession[st.market] = scan.at                                -- AH-36: reload 1 of 2 is due
    S.state = nil
    S.prune()
    pcall(S.learnRolls, st.names)
    pcall(S.detectResets, st.market, st.summary, scan.at)
    local text = string.format('Scan done: %s listings in %s%s.', S.thousands(scan.n), S.clockText(ms / 1000), partial and ' (partial)' or '')
    say(text)
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return scan
end

-- Q-AH-12: closing the house ends a scan: kept as far as it was read, dropped if still waiting.
function S.onClose()
    local st = S.state
    if not st then return end
    if st.phase == 'reading' then S.finish(true)
    else
        frame:Hide()
        S.state = nil
        say('The scan stopped with the house closed; it scans on a later visit.')
    end
end

-- AH-39: a scan nobody answers stops after 10 minutes (the house goes back to its selling and buying),
-- a running one after 20, kept as far as it got.
function S.watch()
    local st = S.state
    if not st then return end
    local age = clock() - st.started
    if st.phase ~= 'reading' and age > S.WAIT_LIMIT then
        frame:Hide()
        S.state = nil
        local asked = S.book().asked[st.market] or now()
        say(string.format('The house sent no list in %d minutes, so the scan stopped; buying and selling go on. The next scan can start in %d min.',
            math.floor(S.WAIT_LIMIT / 60), math.max(1, math.ceil((S.FLOOR - (now() - asked)) / 60))))
    elseif st.phase == 'reading' and age > S.RUN_LIMIT then
        S.finish(true)
    end
end

-- The tick: start a scan when one is due and the house is free for it.
function S.tick()
    pcall(S.watch)
    if not S.houseOpen() then return end
    if S.state then return end
    -- The facts as the house's work left them: the plan must hold them before its rows are read.
    if S.houseWorking() then S.activeAt, S.wasWorking = clock(), true
    elseif S.wasWorking then S.wasWorking, S.workRev = false, NS.store and NS.store:rev() or 0 end
    if clock() - (S.openedAt or 0) < S.OPEN_DELAY then return end
    if not S.due() then return end
    if not S.canScan('auto') then return end
    if not S.houseIdle() then return end
    S.start('auto')
end

---------------------------------------------------------------------------------------------------
-- The house waits while a scan runs (AH-34, Q-AH-11: the client answers no search or post for the five
-- minutes it takes), and every button says so (AH-28). Game/House.lua asks NS.Scan.blocking() itself
-- once it sets NS.House.scanAware; until then the three calls are wrapped here.

function S.blocking() return S.state ~= nil end

function S.guardHouse()
    local H = NS.House
    if not H or H.scanAware or S.guarded then return end
    S.guarded = true
    local ready, status, press = H.ready, H.status, H.press
    if type(ready) == 'function' then
        H.ready = function(...) if S.blocking() then return false end; return ready(...) end
    end
    if type(status) == 'function' then
        H.status = function(...)
            local st = status(...)
            if S.blocking() and H.open then
                st = type(st) == 'table' and st or {}
                st.open, st.checking, st.text, st.scanning = true, math.max(st.checking or 0, 1), S.BUSY_TEXT, true
            end
            return st
        end
    end
    if type(press) == 'function' then
        H.press = function(row, ...)
            if S.blocking() and H.open then return 'busy', S.STAY end           -- AH-37: the companion's line
            return press(row, ...)
        end
    end
end
S.guardHouse()

---------------------------------------------------------------------------------------------------
-- Progress (AH-37): until the house's list comes, the time against how long the last scan took; then
-- the listings read against the house's count (or the last scan's), filling what the wait left.

function S.thousands(n)
    local s = tostring(math.floor(n or 0))
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    return (out:gsub('^,', ''))
end
function S.clockText(secs)
    secs = math.max(0, math.floor(secs or 0))
    return string.format('%d:%02d', math.floor(secs / 60), secs % 60)
end
function S.waitShare(st)
    local expect = st.expectSecs or S.DEFAULT_SECS
    return math.min(0.9, (clock() - st.started) / math.max(1, expect))
end

function S.progress()
    local st = S.state
    if not st then return nil end
    local secs = clock() - st.started
    local expect = st.expectSecs or S.DEFAULT_SECS
    if st.phase ~= 'reading' then
        local text = secs <= expect and string.format('Scan: the house is sending its list, %s of about %s', S.clockText(secs), S.clockText(expect))
            or string.format('Scan: the house is sending its list, %s (longer than usual)', S.clockText(secs))
        return {frac = S.waitShare(st), phase = 'waiting', text = text}
    end
    local known = st.n or 0
    local rows = math.max(known, st.expectRows or 0)
    local read = rows > 0 and math.min(1, (st.i or 0) / rows) or 0
    local from = st.readFrom or 0
    local of = rows > known and ('about ' .. S.thousands(math.floor(rows / 1000 + 0.5) * 1000)) or S.thousands(known)
    return {frac = math.min(0.99, from + (1 - from) * read), phase = 'reading',
        text = string.format('Scan: reading %s of %s listings, %s', S.thousands(st.i or 0), of, S.clockText(secs))}
end

---------------------------------------------------------------------------------------------------
-- AH-36: a scan reaches the prices in two reloads. The first writes the saved file, the desktop
-- reads it within 15 s and writes the feed a moment later, the second reload reads the feed
-- (Q-APP-02). Returns pending and why:
--   true, 'handover'  a scan made since this load waits to be written out: reload 1 of 2
--   false, 'merging'  it went out at the last reload under 45 s ago: the desktop is at it
--   true, 'own'       the desktop has had it 45 s or more: reload 2 of 2 reads its prices
--   true, 'remote'    a partner's scan was handed to its desktop: a reload loads it
function S.loadedScanAt(market)
    return math.max(S.book().last[market] or 0, S.feedNewest(market) or 0)
end

function S.pendingData(market)
    market = market or S.market()
    local f = S.feed()
    local loaded = tonumber(f and f.generated) or 0
    if S.scannedThisSession[market] then return true, 'handover' end
    local since = now() - (S.loadedAt or 0)
    -- Q-APP-03: a scan still in the saved file after the load is one the desktop has not imported.
    local own = false
    for _, scan in ipairs(S.saved().scans) do if scan.market == market and not scan.checks then own = true end end
    if since < S.MERGE_SECONDS then return false, own and 'merging' or nil end
    if own then return true, 'own' end
    local b = S.book()
    local told = math.max(S.dataAt[market] or 0, b.dataAnnounced[market] or 0)
    if told > loaded then return true, 'remote' end
    -- A partner's scan heard and handed over that the feed loaded now does not hold: asked again a
    -- while after a reload made before the desktop had fetched it.
    local heard = b.remote[market] or 0
    if told > 0 and heard > S.loadedScanAt(market) + 60 then
        local wait = (S.loadedAt or 0) > told and S.FETCH_WAIT or S.FETCH_GRACE
        if now() - math.max(told, S.loadedAt or 0) >= wait then return true, 'remote' end
        return false, 'fetching'
    end
    return false
end

S.RELOAD_TEXT = {handover = 'Reload 1 of 2: send the scan', own = 'Reload 2 of 2: load its prices',
    remote = "Reload: load your partner's prices"}
S.RELOAD_TIP = {
    handover = 'A scan reaches your prices in two reloads. This one writes it for the desktop app; the second, about 45 seconds later, reads the prices it made.',
    own = 'The desktop app has had your scan for 45 seconds: this reload reads the prices it made.',
    remote = "Your partner's scan is on the server: this reload reads its prices.",
}

-- The few words the bar has room for: the full sentence goes in its tooltip.
function S.shortWhy(why)
    why = tostring(why or '')
    if why:find('scanning this house now', 1, true) then return 'Partner scanning now' end
    local ago = why:match('scanned (%d+) min ago')
    if ago then return 'Scanned ' .. ago .. ' min ago by another player' end
    local mins = why:match('can start in (%d+) min')
    if mins then return 'Next scan in ' .. mins .. ' min' end
    if why:find('your click', 1, true) then return 'Press Scan' end
    if #why > 40 then return why:sub(1, 38) .. '..' end
    return why
end

-- What the scan bar shows (UI/ScanBar.lua): nil when nothing, else {kind, text, tip, frac, reload}.
--   kind: 'scanning' (the bar), 'press' (a Scan button), 'waiting', 'info', 'reload' (a reload button).
function S.view()
    if S.state then
        local p = S.progress()
        return {kind = 'scanning', frac = p.frac, text = p.text,
            tip = 'The full scan of the house. ' .. S.STAY .. '. Nothing is searched, posted or bought while it runs.'}
    end
    if S.houseOpen() then
        local market = S.market()
        if S.due(market) then
            local ok, why = S.canScan('auto')
            if ok then
                if not S.houseIdleSoon() then
                    return {kind = 'waiting', text = 'Scan after the selling and buying here',
                        tip = 'The full scan of the house starts when the selling and buying here are done, or after 90 s with no press: '
                            .. 'it stops every search and post for about five minutes.'}
                end
                return {kind = 'waiting', text = 'Starting the scan...', tip = 'The full scan of the house starts now.'}
            end
            if S.book().pressOnly and S.canScan('press') then
                if S.houseIdleSoon() then
                    return {kind = 'press', text = 'Scan the house', tip = 'The game wants your click to start the full scan (about five minutes).'}
                end
                return {kind = 'waiting', text = 'Scan after the selling and buying here', tip = 'Then press Scan.'}
            end
            return {kind = 'info', text = S.shortWhy(why), tip = why}
        end
    end
    -- AH-36: the reload that brings a scan's prices, whenever one is due.
    local pending, why = S.pendingData()
    if pending then return {kind = 'reload', text = S.RELOAD_TEXT[why] or 'Reload', tip = S.RELOAD_TIP[why], reload = why} end
    if S.houseOpen() then
        local market = S.market()
        local last = S.groupLastAt(market)
        if last then
            local mins = math.floor((now() - last) / 60)
            local nextIn = math.max(1, math.ceil((S.interval() - (now() - last)) / 60))
            return {kind = 'info', text = string.format('Scanned %d min ago; next in %d min', mins, nextIn),
                tip = string.format('The last full scan of this house was %d min ago, by %s. The next is due in %d min while the house is open.',
                    mins, S.lastBy(market), nextIn)}
        end
    end
    if why == 'merging' then
        return {kind = 'info', text = 'The desktop app is reading your scan...',
            tip = 'Half a minute after the reload, a second one reads the prices it made.'}
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- AH-17: each roll is its own good. A roll nobody lists is priced from the item's other rolls, times
-- its name's premium: for each item with 3 rolls priced, each roll's price over their median; per
-- name, the median of that across 5 items or more. Built from the prices when they load and after a
-- scan learns new names; read by the rules through ctx:rollPrice(item).

local function median(list)
    if #list == 0 then return nil end
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end
S.median = median

local function usualOf(p)
    if type(p) ~= 'table' then return nil end
    if (tonumber(p.low7) or 0) > 0 then return tonumber(p.low7) end
    if (tonumber(p.ref) or 0) > 0 then return tonumber(p.ref) end
    return nil
end

function S.buildRolls(store)
    store = store or NS.store
    if not store then return end
    local r = store.refs.prices
    local prices = r and r.data or {}
    local byId = {}
    for k, p in pairs(prices) do
        local price = usualOf(p)
        if price then
            k = tostring(k)
            local id, roll = k:match('^(%d+):(%-?%d+)$')
            if id and roll ~= '0' then
                local t = byId[id] or {rolls = {}}
                byId[id] = t
                t.rolls[k] = price
            elseif k:match('^%d+$') then
                local t = byId[k] or {rolls = {}}
                byId[k] = t
                t.bare = price
            end
        end
    end
    -- only items with rolls are kept
    for id, t in pairs(byId) do if not next(t.rolls) then byId[id] = nil end end
    local per = {}
    for _, t in pairs(byId) do
        local list = {}
        for _, price in pairs(t.rolls) do list[#list + 1] = price end
        if #list >= S.ROLL_MIN_ROLLS then
            local med = median(list)
            if med and med > 0 then
                for k, price in pairs(t.rolls) do
                    local n = S.knownRoll(k:match(':(%-?%d+)$'))
                    if n then per[n] = per[n] or {}; table.insert(per[n], price / med) end
                end
            end
        end
    end
    local premium = {}
    for n, list in pairs(per) do
        if #list >= S.ROLL_MIN_ITEMS then premium[n] = {x = median(list), n = #list} end
    end
    local stamp = r and r.stamp
    store:addRef('rolls.byId', byId, stamp)
    store:addRef('rolls.premium', premium, stamp)
end

-- New names from a scan, written once at its end (one plan rebuild, not one a row).
function S.learnRolls(names)
    local store = NS.store
    if not store or not names or not next(names) then return end
    for _, roll in ipairs(U.keys(names)) do store:set('rollName', tostring(roll), names[roll]) end
    S.buildRolls(store)
end

-- Ctx:rollName and Ctx:rollPrice (AH-17) are in Rules/House.lua: rules read them, and replays need them.

---------------------------------------------------------------------------------------------------
-- AH-18: resets. Someone takes most of an item's supply and relists it higher: the latest price 1.5x
-- to 10x the 7-day price, with thin supply. Marked 6 h (stock lists into it, nothing of it is bought:
-- the house's and the money's rules read ctx:houseReset(item)); found in the feed when the prices load
-- and in our own scan, which sees the live cheapest first.

-- The feed's daily history 'daysAgo:price:qty[:low];...' -> the median daily quantity.
function S.usualQty(h)
    if type(h) ~= 'string' then return nil end
    local qs = {}
    for part in h:gmatch('[^;]+') do
        local q = tonumber((part:match('^[^:]*:[^:]*:([^:]*)')))
        if q and q > 0 then qs[#qs + 1] = q end
    end
    if #qs == 0 then return nil end
    table.sort(qs)
    return qs[math.ceil(#qs / 2)]
end

-- Pure: a reset in this record, or nil. p: {last, ref7, qty, listings, h, at}.
function S.detectOne(p, t)
    if type(p) ~= 'table' then return nil end
    local last, ref7 = tonumber(p.last), tonumber(p.ref7)
    if not last or not ref7 or ref7 <= 0 then return nil end
    local R = S.RESET
    if last < ref7 * R.jump or last > ref7 * R.maxJump then return nil end
    local qty = tonumber(p.qty) or tonumber(p.listings) or 0
    local usual = S.usualQty(p.h)
    local thin
    if usual and usual > 0 then thin = qty < usual * R.thinShare
    else thin = (tonumber(p.listings) or qty) <= R.thinListings end
    if not thin then return nil end
    return {at = tonumber(p.at) or t, usual = ref7, wall = math.floor(last + 0.5), qty = qty, usualQty = usual}
end

local function mark(store, market, key, r, src, t)
    local fk = market .. '|' .. key
    local was = store:get('houseReset', fk)
    if was and t - (was.at or 0) <= S.RESET.hours * 3600 then return false end   -- still marked: the first sighting stands
    r.src = src
    store:set('houseReset', fk, r)
    return true
end

-- The feed's records (at the load) and, after a scan, its own cheapest and supply against the feed's
-- 7-day price. Records older than 48 h are forgotten.
function S.detectResets(market, summary, at)
    local store = NS.store
    if not store then return 0 end
    market = market or S.market()
    local t = now()
    local r = store.refs.prices
    local prices = r and r.data or {}
    local found = 0
    if summary then
        for key, s in pairs(summary) do
            local p = prices[key]
            if p and s.m and s.m > 0 then
                local x = S.detectOne({last = s.m, ref7 = p.ref7, qty = s.q, listings = s.n, h = p.h, at = at or t}, t)
                if x and mark(store, market, key, x, 'scan', t) then found = found + 1 end
            end
        end
    else
        for key, p in pairs(prices) do
            local x = S.detectOne(p, t)
            if x and t - x.at <= S.RESET.hours * 3600 and mark(store, market, tostring(key), x, 'feed', t) then found = found + 1 end
        end
    end
    local list = store.db.facts.houseReset
    for fk, rec in pairs(list or {}) do
        local v = rec.v
        if not v or t - (v.at or 0) > S.RESET.keepHours * 3600 then store:forget('houseReset', fk) end
    end
    return found
end

-- Ctx:houseReset (AH-18) is in Rules/House.lua.

---------------------------------------------------------------------------------------------------
-- DATA-14: discoveries shared between players. The desktop's feed carries what the other players
-- recorded (its `shared` section: their vendors, trainers, mailboxes, banks and houses, in the old
-- addon's record shape, which the desktop also sends ours in). They fill in as facts marked 'shared':
-- one's own visit always wins (a weaker source never replaces a live one, Core/Store.lua), and their
-- mailboxes, banks and houses stand only where none of ours is within 30 yd (ours). A shared record
-- the others no longer have goes. This faction's only (DATA-09); never a neutral house (AH-63).

S.PLACE_NEAR = 30
S.SHARED_PLACES = {'mailbox', 'bank', 'house'}
local CATEGORIES = {available = true, unavailable = true, used = true}

local function sideOk(rec, faction)
    local seen = rec.seenBy
    if type(seen) ~= 'table' or not next(seen) or not faction then return true end
    return seen[faction] ~= nil or seen.Neutral ~= nil
end

local function placeOf(rec)
    if type(rec) ~= 'table' then return nil end
    local p = {}
    for _, f in ipairs({'map', 'x', 'y', 'continent', 'wx', 'wy', 'zone', 'sub'}) do p[f] = rec[f] end
    if not (p.map and p.x and p.y) then return nil end
    return p
end

-- The old record shapes, as this addon's facts (Game/Readers.lua writes the same from a live visit).
function S.sharedVendor(rec)
    local items = {}
    for id, it in pairs(type(rec.items) == 'table' and rec.items or {}) do
        local key = tostring(id)
        if key:match('^%d+$') and type(it) == 'table' and not it.guide then
            local lot = math.max(1, tonumber(it.batch) or 1)
            local price = tonumber(it.price) or 0
            items[key] = {price = math.floor(price / lot + 0.5), lotPrice = price, lot = lot,
                limited = (it.limited or (tonumber(it.avail) or -1) >= 0) and true or nil,
                favor = (price == 0 and it.costs) and true or nil}
        end
    end
    if not next(items) then return nil end
    return {name = rec.name, place = placeOf(rec), repair = rec.repair and true or nil, items = items}
end

function S.sharedTrainer(rec)
    local services = {}
    for i, sv in ipairs(type(rec.services) == 'table' and rec.services or {}) do
        if type(sv) == 'table' and sv.name and not sv.guide then
            local cat
            for _, c in ipairs({sv.rank or false, sv.status or false, sv.category or false}) do
                if CATEGORIES[c] then cat = c; break end
            end
            services[#services + 1] = {name = sv.name, category = cat, cost = tonumber(sv.cost) or 0,
                level = tonumber(sv.level) or 0, index = i, skill = tonumber(sv.skillReq) or nil}
        end
    end
    if #services == 0 then return nil end
    return {name = rec.name, place = placeOf(rec), tradeskill = rec.tradeskill and true or nil, services = services}
end

-- CRATE-22 (11-18, his partner's Three Corners page empty: "is her data all prepopulated? for example she has nothing in
-- Three Corners"; "yes, but also whatever else she is missing that i have"): what a shared vendor asks in Merchant's
-- Favor, from the old record's extended costs ({value, currency}), as the favorCost fact reads it at the vendor:
-- {[item key] = {favor, recipe}}; nil when it asks none.
function S.sharedFavor(rec)
    local currency = NS.Crate and NS.Crate.CURRENCY or "Merchant's Favor"
    local out
    for id, it in pairs(type(rec.items) == 'table' and rec.items or {}) do
        local key = tostring(id)
        if key:match('^%d+$') and type(it) == 'table' and type(it.costs) == 'table' then
            for _, c in ipairs(it.costs) do
                if type(c) == 'table' and c.currency == currency and tonumber(c.value) then
                    out = out or {}
                    out[key] = {favor = tonumber(c.value), recipe = (tonumber(it.cls) == 9) or nil}       -- Q-ITEM-24
                    break
                end
            end
        end
    end
    return out
end

-- DATA-14a (11-18, the same): the world facts other players' addons learned, the same for everyone. fill: theirs
-- stands only where none of ours does (ours always wins); bands: every window's colours, ours and theirs, are one
-- record (the lowest of each "from", the highest of each "to"); union: one set. Keys come back as the feed writes
-- them (digits as numbers): each kind's own key shapes are put back.
local function strKeys(t)
    local out = {}
    for k, v in pairs(type(t) == 'table' and t or {}) do out[tostring(k)] = v end
    return out
end
S.SHARED_FACTS = {
    paceShared = {how = 'fill', key = tostring,                                -- QUEST-17i: what the game paid, the PC's id
        value = function(v) if type(v) ~= 'table' then return nil end; return U.copy(v) end},
    notHere = {how = 'fill', key = tonumber,                                   -- QUEST-22: an NPC marked not there
        value = function(v) if type(v) ~= 'table' or not tonumber(v.at) then return nil end; return {at = tonumber(v.at), by = v.by} end},
    deSeen = {how = 'fill', key = tostring,                                    -- PROF-49: what a disenchant gave
        value = function(v) if type(v) ~= 'table' then return nil end; local o = U.copy(v); o.mats = strKeys(v.mats); return o end},
    rollName = {how = 'fill', key = tostring,                                  -- AH-17: a roll's name
        value = function(v) return type(v) == 'string' and v or nil end},
    bands = {how = 'bands', key = tostring,                                    -- Q-CRAFT-04: the windows' colours
        value = function(v)
            if type(v) ~= 'table' then return nil end
            local o = {}
            for spell, b in pairs(v) do if tonumber(spell) and type(b) == 'table' then o[tonumber(spell)] = U.copy(b) end end
            return o
        end},
    campItems = {how = 'union', key = tostring,                                -- CAMP-02: the Camping headers' items
        value = function(v) if type(v) ~= 'table' then return nil end; local o = {}; for id in pairs(v) do o[tostring(id)] = true end; return o end},
}
local LOW = {yellowMin = true, greenMin = true, greyMin = true}
local HIGH = {orangeMax = true, yellowMax = true, greenMax = true}
function S.mergeBands(ours, theirs)
    local out = U.copy(ours or {})
    for spell, b in pairs(theirs or {}) do
        local m = U.copy(out[spell] or {})
        for f, x in pairs(b) do
            if LOW[f] then m[f] = math.min(m[f] or x, x) elseif HIGH[f] then m[f] = math.max(m[f] or x, x) end
        end
        out[spell] = m
    end
    return out
end
-- CAMP-02: the shared Camping items, unioned into every rebuild of the account's own (Game/Professions.lua).
S.sharedCamp = {}

local function union(store, kind, key, npc)
    local list = store:get(kind, key)
    for _, v in ipairs(list or {}) do if v == npc then return end end
    list = U.copy(list or {})
    list[#list + 1] = npc
    table.sort(list)
    store:set(kind, key, list)
end

-- Facts of a kind that came shared and are no longer in the feed: forgotten (never one of ours).
local function dropGone(store, kind, have)
    local gone = {}
    for key, r in pairs(store.db.facts[kind] or {}) do
        if r.src == 'shared' and not have[key] then gone[#gone + 1] = key end
    end
    for _, key in ipairs(gone) do store:forget(kind, key) end
end

function S.applyShared(store, shared)
    store = store or NS.store
    if not store then return 0 end
    if shared == nil then
        local f = S.feed()
        shared = f and f.shared
    end
    if type(shared) ~= 'table' then return 0 end
    local faction = G.call('UnitFactionGroup', 'player')
    local placed = NS.Know and NS.Know.PLACED or {}
    local n = 0
    local have, favorHave = {}, {}
    for npc, rec in pairs(type(shared.vendors) == 'table' and shared.vendors or {}) do
        npc = tonumber(npc)
        local ok = npc and type(rec) == 'table' and sideOk(rec, faction) and not placed[rec.name or '']   -- DATA-07
        local fc = ok and S.sharedFavor(rec)                                   -- CRATE-22: the Favor prices
        if fc then
            favorHave[npc] = true
            if store:set('favorCost', npc, fc, 'shared', tonumber(rec.at)) then n = n + 1 end
        end
        local v = ok and S.sharedVendor(rec) or nil
        if v then
            have[npc] = true
            if store:set('vendor', npc, v, 'shared', tonumber(rec.at)) then n = n + 1 end
            local _, r = store:get('vendor', npc)
            if r and r.src == 'shared' then                                -- the indexes, for what stands shared
                if v.place and v.place.zone then union(store, 'vendorsIn', v.place.zone, npc) end
                for _, key in ipairs(U.keys(v.items)) do
                    if not v.items[key].favor then union(store, 'sells', key, npc) end
                end
            end
        end
    end
    dropGone(store, 'vendor', have)
    dropGone(store, 'favorCost', favorHave)
    have = {}
    for npc, rec in pairs(type(shared.trainers) == 'table' and shared.trainers or {}) do
        npc = tonumber(npc)
        local t = npc and type(rec) == 'table' and sideOk(rec, faction) and S.sharedTrainer(rec) or nil
        if t then
            have[npc] = true
            if store:set('trainer', npc, t, 'shared', tonumber(rec.at)) then n = n + 1 end
        end
    end
    dropGone(store, 'trainer', have)
    -- Places: ours stay; theirs fill in where none of ours stands within 30 yd.
    local places = type(shared.places) == 'table' and shared.places or {}
    for _, kind in ipairs(S.SHARED_PLACES) do
        local cur = store:get('place', kind) or {}
        local keep = {}
        for _, p in ipairs(cur) do if not p.shared then keep[#keep + 1] = U.copy(p) end end
        local own = #keep
        for _, p in ipairs(type(places[kind]) == 'table' and places[kind] or {}) do
            -- DATA-14b (11-23, the whole-process review): this faction's places only, as for vendors and trainers (a record
            -- without its side, from before, counts as before)
            if type(p) == 'table' and p.wx and p.wy and sideOk(p, faction) and not (kind == 'house' and NS.Lib.neutralPlace(p)) then
                local near = false
                for i = 1, #keep do
                    local d = NS.Pos.distance(keep[i], p)
                    if d and d < S.PLACE_NEAR and (i <= own or keep[i].shared) then
                        near = true
                        -- DATA-08b: at a trade camp their newer sighting counts too (their own `at` only, never
                        -- what they took from ours)
                        local K, at = NS.Know, tonumber(p.at) or 0
                        if K.campPlace(keep[i]) and at > K.lastSeen(keep[i]) then keep[i].othersAt = at end
                        break
                    end
                end
                if not near then
                    local q = placeOf(p) or {}
                    q.wx, q.wy, q.continent = p.wx, p.wy, p.continent
                    q.at, q.shared = tonumber(p.at) or 0, true
                    keep[#keep + 1] = q
                end
            end
        end
        if not U.deepEqual(keep, cur) and (#keep > 0 or store:get('place', kind) ~= nil) then
            if store:set('place', kind, keep, 'live') then n = n + 1 end
        end
    end
    n = n + S.applySharedFlights(store, shared, faction)
    n = n + S.applySharedFacts(store, shared)
    return n
end

-- DATA-14a: the flight masters others met (by NPC), where none of ours stands within 30 yd; the node a shared one
-- names fills ours that lacks it ("Learn the flight path here", OTHER-08).
function S.applySharedFlights(store, shared, faction)
    local flights = type(shared.flights) == 'table' and shared.flights or {}
    local cur = store:get('place', 'flight') or {}
    local keep, own = {}, 0
    for _, p in ipairs(cur) do if not p.shared then keep[#keep + 1] = U.copy(p) end end
    own = #keep
    for _, k in ipairs(U.keys(flights)) do
        local npc, rec = tonumber(k), flights[k]
        if npc and type(rec) == 'table' and rec.wx and rec.wy and sideOk(rec, faction) then
            local near = false
            for i = 1, #keep do
                local d = NS.Pos.distance(keep[i], rec)
                if keep[i].npc == npc or (d and d < S.PLACE_NEAR) then
                    near = true
                    if i <= own and not keep[i].node and type(rec.node) == 'string' then keep[i].node = rec.node end
                    break
                end
            end
            if not near then
                local q = placeOf(rec) or {}
                q.wx, q.wy, q.continent = rec.wx, rec.wy, rec.continent
                q.npc, q.name, q.node = npc, rec.name, type(rec.node) == 'string' and rec.node or nil
                q.at, q.shared = tonumber(rec.at) or 0, true
                keep[#keep + 1] = q
            end
        end
    end
    if not U.deepEqual(keep, cur) and (#keep > 0 or store:get('place', 'flight') ~= nil) then
        if store:set('place', 'flight', keep, 'live') then return 1 end
    end
    return 0
end

-- DATA-14a: the shared world facts ({[kind] = {[key] = value}}), each kind as S.SHARED_FACTS says.
function S.applySharedFacts(store, shared)
    local facts = type(shared.facts) == 'table' and shared.facts or {}
    local n = 0
    for _, kind in ipairs(U.keys(S.SHARED_FACTS)) do
        local how = S.SHARED_FACTS[kind]
        local have = {}
        if how.how == 'union' then
            local set = {}
            for _, v in pairs(type(facts[kind]) == 'table' and facts[kind] or {}) do
                for id in pairs(how.value(v) or {}) do set[id] = true end
            end
            if kind == 'campItems' then S.sharedCamp = set end
            local key = 'account'
            local mine, r = store:get(kind, key)
            local merged = U.copy(mine or {})
            for id in pairs(set) do merged[id] = true end
            if next(set) and not U.deepEqual(merged, mine) then
                if store:set(kind, key, merged, r and r.src or 'shared') then n = n + 1 end
            end
        else
            for key, v in pairs(type(facts[kind]) == 'table' and facts[kind] or {}) do
                key = how.key(key)
                local val = how.value(v)
                if val ~= nil then
                    have[key] = true
                    local mine, r = store:get(kind, key)
                    if how.how == 'bands' and r and r.src ~= 'shared' then
                        local merged = S.mergeBands(mine, val)
                        if not U.deepEqual(merged, mine) and store:set(kind, key, merged, r.src) then n = n + 1 end
                    elseif store:set(kind, key, val, 'shared') then
                        n = n + 1
                    end
                end
            end
            dropGone(store, kind, have)
        end
    end
    return n
end

---------------------------------------------------------------------------------------------------
-- Events and the load.

-- The house's work, seen as it happens (AH-33's 90 s): any search, price, post or buy, his or ours.
S.HOOKED = {'SendSearchQuery', 'SendBrowseQuery', 'StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase', 'PlaceBid',
    'PostItem', 'PostCommodity', 'ConfirmPostItem', 'ConfirmPostCommodity'}
function S.hook()
    if S.hooked or type(hooksecurefunc) ~= 'function' or type(C_AuctionHouse) ~= 'table' then return end
    S.hooked = true
    for _, name in ipairs(S.HOOKED) do
        if type(C_AuctionHouse[name]) == 'function' then
            pcall(hooksecurefunc, C_AuctionHouse, name, function() S.activeAt = clock() end)
        end
    end
end

local function on(event, fn) pcall(G.on, event, fn) end                 -- Q-EVT-01

on('AUCTION_HOUSE_SHOW', function()
    S.openedAt = clock()
    S.activeAt, S.wasWorking = clock(), true
end)
on('AUCTION_HOUSE_CLOSED', function() S.onClose() end)
on('REPLICATE_ITEM_LIST_UPDATE', function() S.onList() end)
on('CHAT_MSG_ADDON', function(_, prefix, text, channel, sender) S.hear(prefix, text, channel, sender) end)
on('ADDON_ACTION_BLOCKED', function(_, addon, fn)
    if tostring(addon) ~= ADDON then return end
    local f = tostring(fn)
    -- Q-SEC-02: the client may name the refused call "UNKNOWN()"; one during our request is ours
    if S.calling then S.blocked = true; return end
    local st = S.state
    if st and st.phase == 'waiting' and clock() - st.started <= 1 and (f:find('ReplicateItems', 1, true) or f:find('UNKNOWN', 1, true)) then
        S.state = nil
        local b = S.book()
        b.asked[st.market] = S.prevAsked
        S.onBlocked()
    end
end)

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(store)
    -- docs/history/FACTS.md "scans": what the desktop has imported goes, and the saved file shrinks at the next write.
    pcall(S.prune, S.imported())
    local b = S.book()
    local t = now()
    for _, field in ipairs({'remote', 'remoteStart', 'dataAnnounced'}) do        -- Q-SV-04: a day at most
        for market, at in pairs(b[field]) do
            if type(at) ~= 'number' or t - at >= S.HEARD_KEEP then b[field][market] = nil end
        end
    end
    -- After the prices load (Boot's NS.loadRefs, wrapped by the import already): the rolls, the resets
    -- and the other players' discoveries.
    local load = NS.loadRefs
    if load and not S.wrapped then
        S.wrapped = true
        NS.loadRefs = function(s)
            load(s)
            local ok, err = pcall(S.buildRolls, s)
            if not ok then G.say('the rolls could not be read: ' .. tostring(err)) end
            ok, err = pcall(S.detectResets, nil, nil, nil)
            if not ok then G.say('the resets could not be read: ' .. tostring(err)) end
            ok, err = pcall(S.applyShared, s)                                -- DATA-14
            if not ok then G.say('the shared discoveries could not be read: ' .. tostring(err)) end
        end
    end
end)

on('PLAYER_LOGIN', function()
    S.loadedAt = now()
    S.hook()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, S.PREFIX) end
    if C_Timer and C_Timer.After then
        -- The quiet channel, joined a little after login and kept out of the chat window (Q-OTHER-05).
        C_Timer.After(8, function()
            local id = G.call('GetChannelName', S.CHANNEL)
            if not (type(id) == 'number' and id > 0) then
                G.call('JoinChannelByName', S.CHANNEL)
                C_Timer.After(2, function()
                    if ChatFrame_RemoveChannel and DEFAULT_CHAT_FRAME then pcall(ChatFrame_RemoveChannel, DEFAULT_CHAT_FRAME, S.CHANNEL) end
                end)
            end
        end)
        C_Timer.After(12, function() pcall(S.announceData) end)
    end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() pcall(S.tick) end) end
end)

-- For the debug report (Game/Debug.lua may add it): the scan's state as the coordinator needs it.
function S.debugState()
    local st, b, market = S.state, S.book(), S.market()
    local out = {market = market, open = S.houseOpen(), due = S.due(market), last = S.groupLastAt(market), by = S.lastBy(market),
        asked = b.asked[market], remote = b.remote[market], remoteStart = b.remoteStart[market], pressOnly = b.pressOnly,
        waiting = #S.saved().scans, guarded = S.guarded, activeAt = S.activeAt, workRev = S.workRev, clock = clock()}
    local ok, why = S.canScan('auto')
    out.can, out.why = ok, why
    if st then out.scan = {phase = st.phase, at = st.at, started = st.started, n = st.n, i = st.i, events = st.events, how = st.how} end
    local pending, reason = S.pendingData(market)
    out.reload = pending and reason or nil
    return out
end

-- /af scan: where the scans stand, and why one waits.
NS.commands = NS.commands or {}
NS.commands.scan = function()
    local market = S.market()
    local last = S.groupLastAt(market)
    if S.state then
        local p = S.progress()
        say(p and p.text or 'Scanning the house.')
        return
    end
    say(last and string.format('Last full scan of %s: %d min ago, by %s.', market, math.floor((now() - last) / 60), S.lastBy(market))
        or ('No full scan of ' .. market .. ' known yet.'))
    if S.houseOpen() then
        if S.due(market) then
            local ok, why = S.canScan('auto')
            if ok and not S.houseIdle() then print('  It starts when the selling and buying here are done, or after 90 s with no press.')
            elseif ok then print('  It starts now.')
            else print('  ' .. tostring(why)) end
        else
            print(string.format('  The next is due in %d min while the house is open.', math.max(1, math.ceil((S.interval() - (now() - (last or now()))) / 60))))
        end
    end
    local n = #S.saved().scans
    if n > 0 then print(string.format('  %d scan%s waiting for the desktop app.', n, n == 1 and '' or 's')) end
    local pending, why = S.pendingData(market)
    if pending then print('  ' .. (S.RELOAD_TEXT[why] or 'A reload is due') .. ' (type /reload).') end
end
