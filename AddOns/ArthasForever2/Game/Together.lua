-- Together: the adventure mode with his partner (RULES.md QUEST-13l..o; 11-25: "when we are in a group the focus should be
-- on getting out of the city and into our adventure together"; "personal stuff needs to kind of disappear and we only see
-- the adventure rows and adventure todos. leave town sounds perfect ... and once that is done then both of our addons take
-- us to a meeting spot ... and the companion just shows only what we are going to do together"; "and then of course we
-- need a clear way to end the adventure"; "and the mini map and map should reflect adventure mode as well").
-- While he and his partner (QUEST-13) have an adventure and he has not ended it, the list he sees is theirs: in a town only
-- what leaving needs (Ready to leave town's own, UI-40, a bank drop-off when the bags are nearly full, hand-ins, shares),
-- then the meeting spot both go to, then the adventure; out there only the quests for both. His own errands wait in one
-- line, "Your own: N for later". Each copy tells the other how far it is from leaving (the link's R message).
local _, NS = ...
local G = NS.Game
local TG = {}
NS.Together = TG

TG.BAGS_LOW = 6             -- free bag slots under which the bank drop-off is part of leaving (ours)
TG.MEET_NEAR = 20           -- yd: at the meeting spot (ours)
TG.SEND_EVERY = 2           -- seconds between two R messages (ours)
NS.Store.KINDS.together = 'character'      -- QUEST-13o: {ended = true, at, name}: he ended the adventure

local function store() return NS.store end

-- His partner, the plan the two share and its adventure, when together mode applies; nil when it does not.
function TG.state()
    local s = store()
    local P = NS.Partner
    if not (s and P and P.current) then return nil end
    local p = P.current()
    local pp = s:get('partnerPlan', G.charKey())
    if not (p and type(pp) == 'table' and pp.mode and pp.mode ~= 'far') then return nil end
    if P.inParty and not P.inParty(p.name) then return nil end
    local adv = type(pp.adventure) == 'table' and pp.adventure.map and pp.adventure or nil
    if not adv then return nil end
    return {partner = p, plan = pp, adventure = adv, name = tostring(p.name)}
end
function TG.ended()
    local t = store() and store():get('together', G.charKey())
    return type(t) == 'table' and t.ended == true
end
function TG.active() return TG.state() ~= nil and not TG.ended() end

-- QUEST-13o: ended by him (the menu); resumed the same way. The adventure itself stays weighed.
function TG.endIt()
    local st = TG.state()
    store():set('together', G.charKey(), {ended = true, at = G.now(), name = st and st.adventure.name or nil})
    TG.sent = nil
    G.say('Adventure ended: your own list is back. Menu › Resume adventure picks it up again.')
    if NS.Sched and NS.Sched.dirty then NS.Sched.dirty() end
end
function TG.resume()
    store():forget('together', G.charKey())
    TG.sent = nil
    G.say('Adventure on again: only what you do together.')
    if NS.Sched and NS.Sched.dirty then NS.Sched.dirty() end
end

local function ids(r)
    local out = {}
    for _, s in ipairs(r.steps or {}) do if s.id then out[#out + 1] = tostring(s.id) end end
    if r.id then out[#out + 1] = tostring(r.id) end
    return out
end
local function hasId(r, prefix)
    for _, id in ipairs(ids(r)) do if id:find(prefix, 1, true) then return true end end
    return false
end
local function partnerRow(r, name)
    if r.kind == 'quest-share' or r.kind == 'partner' then return true end
    if hasId(r, 'partner-') then return true end
    return name ~= nil and tostring(r.title or ''):find('with ' .. name, 1, true) ~= nil
end
local function freeBags()
    local A = NS.Act
    return A and A.freeCount and A.freeCount() or nil
end

-- QUEST-13l: what leaving town needs (UI-40's own, a drop-off when the bags are nearly full, hand-ins, shares).
function TG.leaving(r, name)
    if r.kind == 'bank-put' then
        local free = freeBags()
        return free ~= nil and free < TG.BAGS_LOW
    end
    -- in a town: hand-ins and what passes between them (shares, her quest to pick up, the note); their quest work waits
    -- for out there
    if r.kind == 'quest-turnin' or r.kind == 'quest-share' or r.kind == 'partner' or hasId(r, 'partner-share')
        or hasId(r, 'partner-pick') then return true end
    -- 11-25: "repair, vendor stuff, go to bank if we need to drop stuff off, get ammo, food, water": the fight kit only
    if r.urgent or r.kind == 'repair' or r.kind == 'vendor-sell' then return true end
    for _, s in ipairs(r.steps or {}) do
        local rule = tostring(s.rule or '')
        if (s.tier == 'fight' or rule:find('^FIGHT%-')) and not rule:find('^CAMP%-') then return true end
    end
    return false
end
-- QUEST-13l: what they do together out there: the quests for both (not one only he carries), the partner's rows, a red
-- warning.
function TG.shared(r, name)
    if r.urgent then return true end
    if partnerRow(r, name) then return true end
    if tostring(r.kind or ''):find('^quest') and r.kind ~= 'quest-abandon' then return not r.ahead end
    return false
end

-- QUEST-13m: where they meet: where the trip leaves his town (its flight master) when the adventure is on another map,
-- else the adventure's first place.
function TG.meetSpot(st, here)
    local adv = st.adventure
    local F = NS.Find
    if here.map ~= adv.map and F and F.nearest then
        local ok, c = pcall(F.nearest, 'flight')
        if ok and c and c.place and c.place.map then return {place = c.place, name = tostring(c.name or 'the flight master')} end
    end
    return {place = {map = adv.map, x = adv.x, y = adv.y}, name = tostring(adv.giver ~= '' and adv.giver or adv.name)}
end
-- His partner's place and yards from here (the party's own position; nil in an instance or out of reach).
function TG.partnerAt()
    local F = NS.Find
    if not (F and F.partnerUnit and F.partnerPlace) then return nil end
    local unit = F.partnerUnit()
    local place = unit and F.partnerPlace(unit)
    if not place then return nil end
    return place, NS.Pos and NS.Pos.distance(NS.Pos.read(), place)
end

---------------------------------------------------------------------------------------------------
-- QUEST-13q (11-25: "so if one needs a catch up the other one's rows will display what the other one needs and why we are
-- doing it... like put it in its own Catch Up: and the rows below it are like indented or something and as the person
-- catching up completes them they go away from the rows until we are caught up then we both have the same rows"): the
-- one behind tells its catch-up rows (the link's C message); the one ahead sees them under "Catch up: Lenna · 1.4
-- levels", indented, gone as she does them; caught up, together mode (QUEST-13l) gives both the same rows.
TG.CATCH_ROWS = 6           -- her rows told at most (ours)
TG.CATCH_EVERY = 5          -- seconds between two C messages (ours)
TG.CATCH_AGAIN = 60         -- seconds after which the same rows are told again (ours)
TG.CATCH_ITEM = 190         -- letters a row told at most (the link's 200 a part, Game/Partner.lua P.CHUNK)

local function enc(s)
    return (tostring(s or ''):gsub('[%%,\t~|]', function(c) return string.format('%%%02X', c:byte()) end))
end
local function dec(s) return (tostring(s or ''):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)) end
TG.enc, TG.dec = enc, dec

-- The partner mode now: 'behind', 'ahead', 'together', 'far' (QUEST-13b), his partner and the plan; nil out of a party.
function TG.mode()
    local s = store()
    local P = NS.Partner
    if not (s and P and P.current) then return nil end
    local p = P.current()
    local pp = s:get('partnerPlan', G.charKey())
    if not (p and type(pp) == 'table' and pp.mode) then return nil end
    if P.inParty and not P.inParty(p.name) then return nil end
    return pp.mode, p, pp
end

-- Behind: the rows told, his quest work in its order (not greyed).
function TG.catchRows(e)
    local out = {}
    for _, r in ipairs(e and e.rows or {}) do
        if not r.grey and tostring(r.kind or ''):find('^quest') and r.kind ~= 'quest-abandon' then
            local p = r.place
            out[#out + 1] = {title = tostring(r.title or ''):sub(1, 60), why = tostring(r.why or ''):sub(1, 60),
                place = (p and p.map and p.x and p.y) and {map = p.map, x = p.x, y = p.y} or nil,
                name = tostring(r.placeName or ''):sub(1, 28)}
            if #out >= TG.CATCH_ROWS then break end
        end
    end
    return out
end
function TG.catchItem(c)
    local why = c.why or ''
    while true do
        local p = c.place
        local item = table.concat({enc(c.title), enc(why), tostring(p and p.map or ''),
            p and string.format('%.4f', p.x) or '', p and string.format('%.4f', p.y) or '', enc(c.name)}, '~')
        if #item <= TG.CATCH_ITEM or why == '' then return item:sub(1, TG.CATCH_ITEM) end
        why = why:sub(1, math.max(0, #why - 10))
    end
end
function TG.parseCatch(whole)
    local out = {}
    for item in (tostring(whole or '') .. ','):gmatch('([^,]*),') do
        if item ~= '' then
            local f = {}
            for x in (item .. '~'):gmatch('([^~]*)~') do f[#f + 1] = x end
            local map, x, y = tonumber(f[3]), tonumber(f[4]), tonumber(f[5])
            out[#out + 1] = {title = dec(f[1]), why = dec(f[2]), name = dec(f[6]),
                place = (map and x and y) and {map = map, x = x, y = y} or nil}
        end
    end
    return out
end
function TG.sendCatch(e)
    local P = NS.Partner
    if not (P and P.sendList and P.push) then return end
    local items = {}
    for _, c in ipairs(TG.catchRows(e)) do items[#items + 1] = TG.catchItem(c) end
    local sig = table.concat(items, ',')
    local now = G.clock()
    if sig == TG.catchSent and now - (TG.catchAt or 0) < TG.CATCH_AGAIN then return end
    if TG.catchAt and now - TG.catchAt < TG.CATCH_EVERY then return end
    TG.catchSent, TG.catchAt = sig, now
    pcall(P.sendList, 'C', math.floor(G.now()) % 100000, items)
end
-- Ahead: her rows arrived (Game/Partner.lua's C message): the list again, its rows unchanged but hers.
function TG.caught(rows)
    local key = {}
    for _, r in ipairs(rows or {}) do key[#key + 1] = tostring(r.title) .. '@' .. tostring(r.place and r.place.x) end
    key = table.concat(key, '|')
    if key == TG.caughtKey then return end
    TG.caughtKey = key
    if NS.Sched and NS.Sched.errands then pcall(NS.Sched.errands) end
end

-- Ahead: the section, "Catch up: Lenna · 1.4 levels" and her rows indented under it.
function TG.catchUp(e, p, pp)
    local name = tostring(p.name)
    local first = name:match('^(%S+)') or name
    local gap = math.abs(tonumber(pp.gap) or 0)
    local c = type(p.catch) == 'table' and p.catch or nil
    local list = c and c.rows or {}
    local rows = {{id = 'catch-head', kind = 'section', section = true, steps = {},
        title = string.format('Catch up: %s · %.1f levels', first, gap),
        grey = string.format('%s is %.1f levels behind you: %s\'s catch-up first, then the two of you go on together', first, gap, first)}}
    if #list == 0 then
        rows[2] = {id = 'catch:none', kind = 'partner-catch', catch = true, indent = true, steps = {},
            title = c and ('Nothing on ' .. first .. '\'s list now') or ('Waiting for ' .. first .. '\'s list'),
            grey = c and (first .. ' has no quest rows to do now') or (first .. '\'s addon has not told its rows yet')}
    end
    for i, r in ipairs(list) do
        rows[#rows + 1] = {id = 'catch:' .. i, kind = 'partner-catch', catch = true, indent = true, steps = {},
            title = r.title, why = first .. '\'s catch-up' .. ((r.why or '') ~= '' and (': ' .. r.why) or ''),
            place = r.place, placeName = (r.name or '') ~= '' and r.name or nil, stop = 'catch:' .. i,
            grey = first .. ' does this one; a click points you there to help'}
    end
    local at = 1
    for i, r in ipairs(e.rows or {}) do
        if e.inTown then
            if r.n then at = i + 1 end
        elseif r.urgent then
            at = i + 1
        end
    end
    e.rows = e.rows or {}
    for k, r in ipairs(rows) do table.insert(e.rows, at + k - 1, r) end
    e.catchUp = {name = name, gap = gap, rows = #list, told = c ~= nil}
end

-- The list made theirs (Game/Sched.lua calls it on each build). Keeps errands.together = {phase, left, next, meet, ...}.
function TG.filter(e)
    if not e then return end
    e.together, e.catchUp = nil, nil
    local mode, p, pp = TG.mode()
    if mode == 'behind' then pcall(TG.sendCatch, e)                                 -- QUEST-13q
    elseif mode == 'ahead' then TG.catchUp(e, p, pp) end
    if not TG.active() then return end
    local st = TG.state()
    local name = st.name
    local here = NS.Pos and NS.Pos.read() or {}
    local keep, later, left = {}, 0, {}
    local advRow
    for _, r in ipairs(e.rows or {}) do
        if hasId(r, 'partner-adventure') then
            advRow = r
        elseif e.inTown and TG.leaving(r, name) or (not e.inTown and TG.shared(r, name)) then
            keep[#keep + 1] = r
            if e.inTown and not r.grey and not tostring(r.kind):find('^quest') and r.kind ~= 'partner' then left[#left + 1] = r end
        elseif r.kind ~= 'next-city' then
            later = later + 1
        end
    end
    local info = {name = name, adventure = st.adventure, left = #left, next = left[1] and tostring(left[1].title) or nil,
        later = later}
    -- QUEST-13m: ready in town: to the meeting spot; both there: the adventure leads
    if e.inTown then
        if #left > 0 then
            info.phase = 'ready'
        else
            local spot = TG.meetSpot(st, here)
            local meetAt = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(spot.place) or spot.place
            local mine = NS.Pos.distance(here, meetAt)
            local p = st.partner
            local theirs = type(p.ready) == 'table' and p.ready.atMeet
            local _, apart = TG.partnerAt()
            info.atMeet = mine ~= nil and mine <= TG.MEET_NEAR
            info.met = info.atMeet and (theirs or (apart ~= nil and apart <= TG.MEET_NEAR)) or false
            info.meet = spot
            if info.met then
                info.phase = 'go'
            else
                info.phase = 'meet'
                table.insert(keep, 1, {id = 'together-meet', kind = 'quest-go', stop = 'together-meet', place = spot.place,
                    placeName = spot.name, title = 'Meet ' .. name .. ' at ' .. spot.name,
                    why = 'Ready to leave: you both meet here, then go to ' .. tostring(st.adventure.name) .. ' together',
                    steps = {{id = 'together-meet', kind = 'quest-go', tier = 'must', rule = 'QUEST-13m'}}})
            end
        end
    else
        info.phase = 'out'
    end
    if advRow and (info.phase == 'go' or info.phase == 'out') then
        if info.phase == 'go' then advRow.title = 'Go to ' .. tostring(st.adventure.name) .. ' together with ' .. name end
        advRow.ahead = nil
        table.insert(keep, 1, advRow)
    end
    -- QUEST-13l: his own errands wait in one line
    if later > 0 then
        keep[#keep + 1] = {id = 'together-later', kind = 'later', title = 'Your own: ' .. later .. ' for later',
            grey = 'After the adventure (Menu › End adventure)', steps = {}}
    end
    -- the town's numbers again, one to the next
    local n, byStop = 0, {}
    for _, r in ipairs(keep) do
        if r.n then
            local k = tostring(r.stop or r.id)
            if not byStop[k] then n = n + 1; byStop[k] = n end
            r.n = byStop[k]
        end
    end
    e.rows = keep
    e.together = info
    TG.tell(info)
end

-- QUEST-13m: his partner told how far he is (the link's R message): ready, things left, the next, at the meeting spot.
function TG.tell(info)
    local P = NS.Partner
    if not (P and P.push) then return end
    local msg = table.concat({'R', info.phase == 'ready' and '0' or '1', tostring(info.left or 0),
        tostring(info.next or ''):sub(1, 60):gsub('\t', ' '), info.atMeet and '1' or '0'}, '\t')
    local now = G.clock()
    if msg == TG.sent and now - (TG.sentAt or 0) < 30 then return end
    if TG.sentAt and now - TG.sentAt < TG.SEND_EVERY then return end
    TG.sent, TG.sentAt = msg, now
    pcall(P.push, msg)
end

-- The partner line's words (UI/Companion.lua C.partnerText): where his partner stands on leaving.
function TG.partnerWords()
    local st = TG.state()
    if not st or TG.ended() then return nil end
    local name = st.name
    local first = name:match('^(%S+)') or name
    local r = type(st.partner.ready) == 'table' and st.partner.ready or nil
    local _, apart = TG.partnerAt()
    local where
    if r and r.atMeet then where = 'at the meeting spot'
    elseif r and not r.ready then
        where = tostring(r.left or 0) .. ' left' .. ((r.next and r.next ~= '') and (' (' .. r.next .. ')') or '')
    elseif r then where = 'ready' end
    if apart and not (r and r.atMeet) then where = (where and (where .. ' · ') or '') .. math.floor(apart + 0.5) .. ' yd' end
    return 'Adventure with ' .. name .. ' · ' .. tostring(st.adventure.name) .. (where and (' · ' .. first .. ': ' .. where) or '')
end

function TG.debug()
    local st = TG.state()
    local e = NS.errands
    local mode, p = TG.mode()
    local catch = {mode = mode, shown = e and e.catchUp and e.catchUp.rows or nil,
        told = p and type(p.catch) == 'table' and #(p.catch.rows or {}) or nil,
        toldAt = p and type(p.catch) == 'table' and p.catch.at or nil, sentAt = TG.catchAt}
    return {catch = catch, active = TG.active(), ended = TG.ended(), partner = st and st.name, adventure = st and st.adventure.name,
        phase = e and e.together and e.together.phase, left = e and e.together and e.together.left,
        later = e and e.together and e.together.later,
        theirs = st and type(st.partner.ready) == 'table' and NS.U.copy(st.partner.ready) or nil}
end
