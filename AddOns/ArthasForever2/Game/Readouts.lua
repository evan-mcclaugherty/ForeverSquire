-- Readouts: what the game loaded, the plan in chat, and the stutter finder.
--   * DATA-15: what the game loaded (version, time, the parts) is written to the saved file at each
--     load, so the desktop app can tell whether an install reached the game.
--   * DATA-16: /af gear, /af room and /af bank say in chat what the plan does and why, the same
--     sentences as the tooltip (UI-05), so her copy can be checked from his PC; the last of each is
--     kept in the saved file too (db.readouts).
--   * DATA-17: /af slow. Every frame over 100 ms is noted with how much of it was ours and our costliest
--     part; the notes go to the store's `slow` log at a reload or a logout (never mid-play: a log write
--     moves the store's version and would rebuild the plan), and /af slow prints them.
local ADDON, NS = ...
local G, U = NS.Game, NS.U
local O = {}
NS.Readouts = O

local function store() return NS.store end
local function short(c) return NS.Planner.short(c) end

---------------------------------------------------------------------------------------------------
-- DATA-15: what the game loaded.
O.PARTS = {'Store', 'Rules', 'Planner', 'Errands', 'Why', 'Snapshot', 'Exec', 'Lib', 'Readers', 'Pos', 'Visit',
    'Sched', 'Act', 'House', 'Import', 'Readouts'}

local function meta(field)
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not get then return nil end
    local ok, v = pcall(get, ADDON, field)
    return ok and type(v) == 'string' and v ~= '' and v or nil
end

function O.writeLoaded(db)
    local missing = {}
    for _, p in ipairs(O.PARTS) do if NS[p] == nil then missing[#missing + 1] = p end end
    local _, build, _, iface = G.call('GetBuildInfo')
    local feed = ArthasForever2Data
    local rec = {version = NS.VERSION, at = G.now(), build = meta('X-Build'), client = build, interface = iface,
        rules = NS.Rules and #NS.Rules.list or 0, missing = #missing > 0 and missing or nil,
        guide = NS.GuideData ~= nil, feed = type(feed) == 'table' and feed.generated or nil,
        import = NS.ImportData and NS.ImportData.generated or nil}
    db.loaded = rec
    db.loads = (db.loads or 0) + 1
    return rec
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s) O.writeLoaded(s.db) end)

-- At login: who loaded it.
G.on('PLAYER_LOGIN', function()
    local db = store() and store().db
    if not (db and db.loaded) then return end
    db.loaded.char = G.charKey()
end)

---------------------------------------------------------------------------------------------------
-- DATA-16: the plan in chat.

local function itemName(key, link)
    local info = store() and store():get('iteminfo', tostring(U.itemId(key) or ''))
    if info and info.name then return info.name end
    local n = type(link) == 'string' and link:match('%[(.-)%]')
    return n or U.itemName(key)
end

-- The character a readout is for: one whose name starts with what was typed, else the one played.
function O.charFor(rest)
    local me = G.charKey()
    rest = tostring(rest or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if rest == '' then return me end
    for _, c in ipairs(store():view():keys('identity')) do
        local name = short(c):lower()
        if name == rest or name:find(rest, 1, true) == 1 or (name:match('%s(%S+)$') or '') == rest then return c end
    end
    return nil
end

-- The plan for the facts as they are now, and whether the character is in it.
local function planFor(char)
    local plan = NS.Sched.current()
    for _, c in ipairs(plan.chars or {}) do if c == char then return plan, true end end
    return plan, false
end

local function say(cmd, char, lines)
    for i, l in ipairs(lines) do if i == 1 then G.say(l) else print('  ' .. l) end end
    local db = store() and store().db
    if db then
        db.readouts = db.readouts or {}
        db.readouts[cmd] = {at = G.now(), char = char, lines = lines}
    end
    return lines
end

local function stackLine(plan, h)
    local count = (h.count or 1) > 1 and (' x' .. h.count) or ''
    return itemName(h.item, h.link) .. count .. ': ' .. tostring(NS.Why.stack(plan, h.id) or 'not in the plan')
end

local function isGear(key)
    local info = store():get('iteminfo', tostring(U.itemId(key) or ''))
    return info and (info.class == 2 or info.class == 4) and info.equip ~= nil and info.equip ~= 'INVTYPE_BAG'
        and info.equip ~= 'INVTYPE_NON_EQUIP_IGNORE' and info.equip ~= 'INVTYPE_NON_EQUIP'
end

local SLOT = {[1] = 'Head', [2] = 'Neck', [3] = 'Shoulders', [4] = 'Shirt', [5] = 'Chest', [6] = 'Waist', [7] = 'Legs',
    [8] = 'Feet', [9] = 'Wrists', [10] = 'Hands', [11] = 'Ring', [12] = 'Ring', [13] = 'Trinket', [14] = 'Trinket',
    [15] = 'Back', [16] = 'Main hand', [17] = 'Off hand', [18] = 'Ranged', [19] = 'Tabard'}
local PLACE = {bags = 'bags', bank = 'bank', mail = 'mailbox', transit = 'on its way'}

local function notPlanned(cmd, char)
    if not char then return say(cmd, nil, {'/af ' .. cmd .. ' [name]: no character of that name'}) end
    return say(cmd, char, {short(char) .. ' is resting: nothing is planned for it (Settings)'})
end

-- A stack leaves the bags by these fates (UI-03: the readouts say it in plain words, never "fate").
local LEAVES = {vendor = true, sell = true, mail = true, bank = true, disenchant = true, destroy = true, open = true}
local STATUS = {acquire = 'To get', waiting = 'Waits for gold', move = 'To move', short = 'Short, no way to get it',
    missing = 'Missing'}

-- What a character's wants and reminders say about one tier or rule family, in a few lines.
local function wantLines(plan, char, test)
    local out = {}
    for _, w in ipairs(plan.wants or {}) do
        if w.char == char and test(w) and w.status ~= 'met' then
            local src = w.sources and w.sources[#w.sources]
            out[#out + 1] = string.format('%s %s: %s (%s%s)', STATUS[w.status] or tostring(w.status), itemName(w.items[1]), tostring(w.why),
                w.rule, src and (', from ' .. tostring(src.kind) .. (src.cost and src.cost > 0 and (' ' .. U.money(src.cost)) or '')) or '')
        end
    end
    for _, r in ipairs(plan.reminders or {}) do
        if r.char == char and test(r) then out[#out + 1] = string.format('%s: %s (%s)', r.text, tostring(r.why), r.rule) end
    end
    return out
end

-- /af gear [name]: every worn piece and every held one, with what the plan does with it and why.
function O.gear(rest)
    local char = O.charFor(rest)
    local plan, planned
    if char then plan, planned = planFor(char) end
    if not planned then return notPlanned('gear', char) end
    local id = store():get('identity', char) or {}
    local gs = store():get('gearSpec', char)
    local gw = store():get('gearWeights', 'account')
    local set = store():get('settings', char) or {}
    -- GEAR-10: OneForAll's weights, the spec they are on (the pick here, else OneForAll's read of it)
    local lines = {string.format('Gear for %s (level %s %s, spec %s, OneForAll %s):', short(char), tostring(id.level or '?'),
        tostring(id.class or '?'), tostring(set.spec and (set.spec .. ', picked') or (gs and (gs.name .. ', from OneForAll'))
            or 'none: its leveling weights'), gw and gw.loaded and 'on' or 'off')}
    local worn, held = {}, {}
    for _, h in ipairs(plan.holdings[char] or {}) do
        if h.place == 'worn' then worn[#worn + 1] = h
        elseif isGear(h.item) then held[#held + 1] = h end
    end
    table.sort(worn, function(a, b) return a.slot < b.slot end)
    local function score(item)
        local s = store():get('score', char .. '|' .. item)
        return s and s.value and string.format(' [score %.1f]', s.value) or ''
    end
    if #worn == 0 then lines[#lines + 1] = 'Worn: nothing read yet' end
    for _, h in ipairs(worn) do
        lines[#lines + 1] = (SLOT[h.slot] or ('slot ' .. h.slot)) .. ': ' .. stackLine(plan, h) .. score(h.item)
    end
    table.sort(held, function(a, b)
        if a.place ~= b.place then return a.place < b.place end
        return a.id < b.id
    end)
    for _, h in ipairs(held) do
        lines[#lines + 1] = '(' .. (PLACE[h.place] or h.place) .. ') ' .. stackLine(plan, h) .. score(h.item)
    end
    if #held == 0 then lines[#lines + 1] = 'No other gear held' end
    for _, l in ipairs(wantLines(plan, char, function(x)
        return x.tier == 'gear' or tostring(x.rule):match('^GEAR') ~= nil or x.kind == 'equip'
    end)) do lines[#lines + 1] = l end
    return say('gear', char, lines)
end

-- /af room [name]: the bags' room, what the next loot click would destroy, and what each stack in the
-- bags is for.
function O.room(rest)
    local char = O.charFor(rest)
    local plan, planned
    if char then plan, planned = planFor(char) end
    if not planned then return notPlanned('room', char) end
    local bags = store():get('bags', char)
    if not bags then return say('room', char, {short(char) .. ': the bags are not read yet'}) end
    local total, free, parts = 0, 0, {}
    for _, b in ipairs(U.keys(bags)) do
        local c = bags[b]
        if type(b) == 'number' and type(c) == 'table' then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            local general = NS.Bag and NS.Bag.general(c)
            if general and b >= 0 then total, free = total + (c.size or 0), free + (c.size or 0) - used end
            parts[#parts + 1] = string.format('%d: %d/%d%s', b, (c.size or 0) - used, c.size or 0,
                c.reagent and ' reagent' or ((c.family or 0) ~= 0 and (' family ' .. c.family) or ''))
        end
    end
    local lines = {string.format('Room for %s: %d free of %d in the bags (free/slots: %s)', short(char), free, total,
        table.concat(parts, ', '))}
    local ok, cand = pcall(NS.Room.candidate, plan, NS.planView, char)
    if not ok then lines[#lines + 1] = 'The pick failed: ' .. tostring(cand)
    elseif cand then
        lines[#lines + 1] = string.format('The next loot click would destroy: %s x%d (%s)', itemName(cand.item), cand.count or 1, tostring(cand.why))
    else lines[#lines + 1] = 'The next loot click would destroy: nothing (every stack is kept)' end
    local leaving, kept = {}, {}
    for _, h in ipairs(plan.holdings[char] or {}) do
        if h.place == 'bags' then
            local s = plan.stacks[h.id]
            local stays = true
            for _, p in ipairs(s and s.parts or {}) do
                if LEAVES[p.fate] or p.move == 'bank' or p.move == 'equip' then stays = false end
            end
            if stays then kept[#kept + 1] = stackLine(plan, h) else leaving[#leaving + 1] = stackLine(plan, h) end
        end
    end
    lines[#lines + 1] = string.format('Leaving the bags (%d):', #leaving)
    for _, l in ipairs(leaving) do lines[#lines + 1] = '  ' .. l end
    lines[#lines + 1] = string.format('Staying in the bags (%d):', #kept)
    for _, l in ipairs(kept) do lines[#lines + 1] = '  ' .. l end
    for _, l in ipairs(wantLines(plan, char, function(x) return tostring(x.rule):match('^BAG%-') ~= nil and x.kind ~= nil end)) do
        lines[#lines + 1] = l
    end
    return say('room', char, lines)
end

-- /af bank [name]: the bank as last read, what the plan does with each stack and why, what goes in,
-- and whether the bank needs to grow.
function O.bank(rest)
    local char = O.charFor(rest)
    local plan, planned
    if char then plan, planned = planFor(char) end
    if not planned then return notPlanned('bank', char) end
    local bank, rec = store():get('bank', char)
    if not bank then
        return say('bank', char, {short(char) .. ': the bank was never read: open it once (nothing is guessed until then)'})
    end
    local total, free = 0, 0
    for b, c in pairs(bank) do
        if type(b) == 'number' and type(c) == 'table' and NS.Bag and NS.Bag.general(c) then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            total, free = total + (c.size or 0), free + (c.size or 0) - used
        end
    end
    local age = rec and rec.at and math.max(0, G.now() - rec.at) or nil
    local when = age and (age < 3600 and (math.floor(age / 60) .. ' min ago') or age < 172800 and (math.floor(age / 3600) .. ' h ago')
        or (math.floor(age / 86400) .. ' days ago')) or 'some time ago'
    local lines = {string.format('Bank of %s, read %s%s: %d free of %d', short(char), when,
        rec and rec.src == 'import' and ' (by the old addon)' or '', free, total)}
    -- BANK-18c: each of the bank's containers (Forever's tabs): its slots, what is free and the bag in it
    local parts = {}
    for b, c in U.spairs(bank) do
        if type(b) == 'number' and type(c) == 'table' then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            parts[#parts + 1] = string.format('%d: %d slots, %d free%s', b, c.size or 0, (c.size or 0) - used,
                c.bag and (', ' .. itemName(c.bag)) or '')
        end
    end
    local sl = type(bank.slots) == 'table' and bank.slots or {}
    for _, id in ipairs(sl.emptyTabs or {}) do parts[#parts + 1] = string.format('%d: empty bag slot', id) end
    lines[#lines + 1] = (sl.tabs and 'Tabs: ' or 'Containers: ') .. table.concat(parts, '; ')
    local inBank, goingIn = {}, {}
    for _, h in ipairs(plan.holdings[char] or {}) do
        if h.place == 'bank' then inBank[#inBank + 1] = stackLine(plan, h)
        elseif h.place == 'bags' then
            local s = plan.stacks[h.id]
            for _, p in ipairs(s and s.parts or {}) do
                if p.move == 'bank' or p.fate == 'bank' then goingIn[#goingIn + 1] = stackLine(plan, h); break end
            end
        end
    end
    lines[#lines + 1] = string.format('In the bank (%d):', #inBank)
    for _, l in ipairs(inBank) do lines[#lines + 1] = '  ' .. l end
    lines[#lines + 1] = string.format('Going in this visit (%d):', #goingIn)
    for _, l in ipairs(goingIn) do lines[#lines + 1] = '  ' .. l end
    for _, l in ipairs(wantLines(plan, char, function(x) return tostring(x.rule):match('^BANK%-') ~= nil and x.text ~= nil end)) do
        lines[#lines + 1] = l
    end
    return say('bank', char, lines)
end

---------------------------------------------------------------------------------------------------
-- DATA-17: the stutter finder.
O.HITCH_MS = 100       -- a frame this long is a stutter (ours, adjustable)
O.KEEP = 30            -- the frames kept this session
O.timing = {}          -- label -> {n, total, max} (ms)
O.hitches = {}         -- {at, frame, ours, top, topMs, combat}
O.saved = 0            -- how many of the hitches went to the log already
local frameOurs, frameTop, frameTopMs = 0, nil, 0
local prevOurs, prevTop, prevTopMs = 0, nil, 0
local depth = 0

local function clockMs() return (debugprofilestop and debugprofilestop()) or 0 end

-- OTHER-14 (11-27, StutterAlert: "Lua data made: 7-9 MB" on our stutter frames, 862 MB a minute in all): each part's
-- memory made (KB, what the garbage collector later has to clean up), beside its time.
local gcCount = rawget(_G, 'collectgarbage')
local function kb() return gcCount and gcCount('count') or 0 end
local function tally(label, ms, made)
    local t = O.timing[label]
    if not t then t = {n = 0, total = 0, max = 0, kb = 0, kbMax = 0}; O.timing[label] = t end
    t.n, t.total = t.n + 1, t.total + ms
    if ms > t.max then t.max = ms end
    if made and made > 0 then
        t.kb = (t.kb or 0) + made
        if made > (t.kbMax or 0) then t.kbMax = made end
    end
end

local function pack(...) return {n = select('#', ...), ...} end
-- Time a call under a label; a call inside another timed call counts in its outer one's frame time. With the finder
-- off (11-28: "drop as much as we can"), the call is made untimed.
O.started = false
function O.measure(label, fn, ...)
    if not O.started then return fn(...) end
    local t0, m0 = clockMs(), kb()
    depth = depth + 1
    local res = pack(pcall(fn, ...))
    depth = depth - 1
    local ms = clockMs() - t0
    tally(label, ms, kb() - m0)                    -- a collection inside it reads less (never below 0)
    if depth == 0 then
        frameOurs = frameOurs + ms
        if ms > frameTopMs then frameTop, frameTopMs = label, ms end
    end
    if not res[1] then error(res[2], 0) end
    return unpack(res, 2, res.n)
end

-- Every call of tbl[name] timed as label from now on.
function O.wrap(tbl, name, label)
    local raw = type(tbl) == 'table' and tbl[name]
    if type(raw) ~= 'function' then return false end
    tbl[name] = function(...) return O.measure(label, raw, ...) end
    return true
end

-- Our heavy parts: the plan slices, the errands, the action runner's ticker, the readers, and every
-- game event through the one event frame (by its name).
function O.instrument()
    if O.instrumented then return end
    O.instrumented = true
    O.wrap(NS.Sched, 'step', 'plan')
    O.wrap(NS.Sched, 'errands', 'errands')
    O.wrap(NS.Sched, 'buildNow', 'plan (all at once)')
    O.wrap(NS.Exec, 'update', 'actions')
    for _, r in ipairs({'identity', 'bags', 'equipped', 'bank', 'mailbox', 'quests', 'skills', 'spells', 'pet', 'merchant', 'trainer'}) do
        O.wrap(NS.Readers, r, 'read ' .. r)
    end
    local f = G.frame
    local onEvent = f and f.GetScript and f:GetScript('OnEvent')
    if onEvent then
        f:SetScript('OnEvent', function(self, event, ...) return O.measure('event ' .. tostring(event), onEvent, self, event, ...) end)
    end
end

-- The frame watch: the frame after a long one says how long it was; ours is what the timed parts spent
-- since the last watch and in the span before it (a timer may run before this watch in its frame).
local lastKb, freedKb = nil, 0
O.madeKb, O.madeSince = 0, nil                     -- OTHER-14: all Lua memory made since login (every addon's), KB
function O.onFrame(elapsed)
    local ms = (elapsed or 0) * 1000
    -- OTHER-14 (11-27): memory made over the last frame; a drop is the collector at work (what it freed)
    local now = kb()
    local made, freed = 0, 0
    if lastKb then
        if now >= lastKb then made = now - lastKb else freed = lastKb - now end
    end
    lastKb = now
    O.madeKb = O.madeKb + made
    O.madeSince = O.madeSince or G.now()
    if ms >= O.HITCH_MS then
        local top, topMs = frameTop, frameTopMs
        if prevTopMs > topMs then top, topMs = prevTop, prevTopMs end
        O.hitches[#O.hitches + 1] = {at = G.now(), frame = math.floor(ms + 0.5), ours = math.floor(frameOurs + prevOurs + 0.5),
            top = top, topMs = math.floor(topMs + 0.5), combat = G.inCombat() or nil,
            madeKb = made > 0 and math.floor(made + 0.5) or nil, freedKb = freed > 0 and math.floor(freed + 0.5) or nil}
        while #O.hitches > O.KEEP do
            table.remove(O.hitches, 1)
            O.saved = math.max(0, O.saved - 1)
        end
    end
    prevOurs, prevTop, prevTopMs = frameOurs, frameTop, frameTopMs
    frameOurs, frameTop, frameTopMs = 0, nil, 0
end
-- 11-28 ("drop as much as we can for the new one and the current one"): the finder is off; /af slow on starts it for
-- the session (the frame watch, and every heavy part timed). StutterAlert reports in the meantime.
function O.start()
    if O.started then return end
    O.started = true
    O.madeSince = O.madeSince or G.now()
    O.watch = O.watch or CreateFrame('Frame')
    O.watch:SetScript('OnUpdate', function(_, elapsed) O.onFrame(elapsed) end)
    O.instrument()
    if O.instrumentLate then pcall(O.instrumentLate) end
end

-- The slowest parts this session, worst first: {label, n, total, max}.
function O.parts(n)
    local rows = {}
    for label, t in pairs(O.timing) do
        rows[#rows + 1] = {label = label, n = t.n, total = t.total, max = t.max, kb = t.kb, kbMax = t.kbMax}
    end
    table.sort(rows, function(a, b)
        if a.max ~= b.max then return a.max > b.max end
        return a.label < b.label
    end)
    local out = {}
    for i = 1, math.min(n or 10, #rows) do out[i] = rows[i] end
    return out
end

-- At a reload or a logout the session's long frames go to the store's `slow` log (kept to its cap),
-- with the slowest parts, so they can be read from the saved file whole.
function O.flush()
    local s = store()
    if not s then return 0 end
    local n = 0
    for i = O.saved + 1, #O.hitches do
        local h = U.copy(O.hitches[i])
        h.kind, h.char = 'frame', G.charKey()
        s:append('slow', h)
        n = n + 1
    end
    O.saved = #O.hitches
    local parts = {}
    for _, r in ipairs(O.parts(14)) do
        parts[#parts + 1] = {label = r.label, n = r.n, total = math.floor(r.total + 0.5), max = math.floor(r.max + 0.5),
            kb = r.kb and math.floor(r.kb + 0.5) or nil, kbMax = r.kbMax and math.floor(r.kbMax + 0.5) or nil}
    end
    -- OTHER-14: memory made a minute by every addon since login, and by the biggest of ours
    local mins = O.madeSince and math.max(1, (G.now() - O.madeSince) / 60) or nil
    if #parts > 0 then
        s:append('slow', {kind = 'parts', char = G.charKey(), parts = parts, hitches = #O.hitches,
            madeMinMb = mins and math.floor(O.madeKb / 1024 / mins + 0.5) or nil})
    end
    return n
end
G.on('PLAYER_LOGOUT', function() O.flush() end)

local function clock(t) return (date and t) and date('%H:%M:%S', t) or tostring(t) end

function O.slowLines(n)
    local out = {'Slowest of ours this session (worst run, total, runs):'}
    local rows = O.parts(n or 12)
    if #rows == 0 then out[#out + 1] = '  nothing timed yet' end
    for _, r in ipairs(rows) do
        out[#out + 1] = string.format('  %5.0f ms %7.0f ms %6d  %s', r.max, r.total, r.n, r.label)
    end
    if #O.hitches > 0 then
        out[#out + 1] = string.format('Frames over %d ms this session (frame, ours, our costliest part):', O.HITCH_MS)
        for _, h in ipairs(O.hitches) do
            out[#out + 1] = string.format('  %s frame %d ms, ours %d ms%s%s', clock(h.at), h.frame, h.ours,
                h.top and string.format(', %s %d ms', h.top, h.topMs) or '', h.combat and ', in combat' or '')
        end
    else
        out[#out + 1] = string.format('No frame over %d ms this session.', O.HITCH_MS)
    end
    local saved, newest = 0, nil
    for _, e in ipairs(store() and store():log('slow') or {}) do
        if e.kind == 'frame' then saved = saved + 1; newest = e end
    end
    if saved > 0 then
        out[#out + 1] = string.format('Saved from earlier sessions: %d frames, the newest %s (frame %d ms, ours %d ms%s)', saved,
            clock(newest.at), newest.frame or 0, newest.ours or 0, newest.top and (', ' .. newest.top) or '')
    end
    local mem = collectgarbage and collectgarbage('count')
    if mem then out[#out + 1] = string.format('Lua memory (every addon): %.0f MB', mem / 1024) end
    return out
end

function O.slow(rest)
    if tostring(rest or ''):lower():match('^%s*on') then
        O.start()
        G.say('the stutter finder is on for this session: play a while, then /af slow')
        return
    end
    if not O.started then
        G.say('the stutter finder is off (11-28); /af slow on starts it for this session')
    end
    if tostring(rest or ''):lower():match('^%s*reset') then
        O.timing, O.hitches, O.saved = {}, {}, 0
        G.say('timings cleared: play a minute, then /af slow')
        return
    end
    return say('slow', G.charKey(), O.slowLines(tonumber(rest)))
end

---------------------------------------------------------------------------------------------------
-- The words.
NS.commands = NS.commands or {}
NS.commands.gear = function(rest) O.gear(rest) end
NS.commands.room = function(rest) O.room(rest) end
NS.commands.bank = function(rest) O.bank(rest) end
NS.commands.slow = function(rest) O.slow(rest) end
NS.commands.version = function()
    local l = store() and store().db.loaded or {}
    G.say(string.format('version %s loaded %s (%d rules%s)', tostring(l.version or NS.VERSION),
        l.at and clock(l.at) or '?', l.rules or 0, l.missing and (', missing ' .. table.concat(l.missing, ', ')) or ''))
end

-- UI-46a (11-18: a 466 ms frame on Ashgrove, disenchanting and opening mail in Ironforge, "no events fired - the
-- work came from an OnUpdate or a timer", and 3 ms of every frame, none of it in this log): the timers and the
-- per-frame parts are timed too, once every file has loaded.
O.LATE = {
    {'Value', 'scan', 'gear scan'}, {'Value', 'stepScan', 'gear scan'}, {'Value', 'work', 'gear weigh'},
    {'Scan', 'step', 'full scan'},
    {'House', 'tick', 'house tick'}, {'House', 'onBags', 'house bags'},
    {'Field', 'read', 'field'}, {'Field', 'readFed', 'field'}, {'Field', 'afkTick', 'field'}, {'Field', 'readSleep', 'field'},
    {'Farming', 'trimStock', 'farm stock'}, {'Farming', 'countMade', 'farm stock'},
    {'BagSort', 'maybe', 'bag sort'},
    {'Window', 'tick', 'window'},
    {'Companion', 'tick', 'companion'}, {'Companion', 'refresh', 'companion'},
    {'Companion', 'preClick', 'big button'}, {'Companion', 'postClick', 'big button'}, {'Companion', 'click', 'row click'},
    {'Arrow', 'draw', 'arrow'},
    {'Route', 'work', 'route'}, {'Route', 'guide', 'route guide'}, {'Route', 'auto', 'route'},   -- ROUTE (11-18)
    {'Tip', 'itemLines', 'tooltip'},
    -- 11-27 ("its jittery now"): the journey's parts (JOURNEY-01..09) and the wayfinding drawn each frame
    {'LevelPlan', 'stepOnce', 'level plan'}, {'LevelPlan', 'tick', 'level plan'}, {'LevelPlan', 'offTick', 'level plan'},
    {'PitStop', 'tick', 'pit stop'}, {'PartyDungeon', 'pick', 'party dungeon'},
    {'Compass', 'update', 'compass'}, {'QuestDots', 'draw', 'quest dots'}, {'QuestDots', 'look', 'quest dots'},
    {'Beacon', 'update', 'beacon'}, {'MapRoute', 'draw', 'map route'},
    -- 11-27 ("its mostly right when i loot"): the quest router's weighing and the hearth's, run outside the plan
    {'QuestRoute', 'compute', 'quest route'}, {'Hearth', 'weigh', 'hearth'},
}
function O.instrumentLate()
    if O.lateDone then return end
    O.lateDone = true
    for _, w in ipairs(O.LATE) do O.wrap(NS[w[1]], w[2], w[3]) end
end
