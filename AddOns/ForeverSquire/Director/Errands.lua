-- ForeverSquire: Errands (squire/spec/errands.md; ArthasForever2's Core/Errands.lua, the town visit of Game/Sched.lua and
-- Game/Position.lua, and UI/Companion.lua's Ready to leave, Go now and town lines: RULES.md CITY-01..19, UI-40).
-- In a town (Travel's one meaning of it, CITY-05, CITY-06) the needs this town can meet become stops: grouped by place,
-- the bank, the house, the mailbox, each vendor and trainer once (CITY-12), numbered on the walk from where he stands,
-- nearest first (CITY-08), bent only by the order of operations (CITY-09, 11) and the stop at his feet (CITY-10). The
-- visit's journey is set once and kept for the visit, over a /reload too (CITY-08a..i). What this town cannot do is one
-- "Next city" line (CITY-17). Out of town a place just left waits for the next visit (CITY-15), and a far trainer or
-- vendor names its place instead of taking the button (CITY-19).
-- Errands never decides a need's urgency or its cost: only the module that raises a need does. It chooses which of the
-- town's needs are stops on this visit, groups them, orders them and numbers them. It works inside the Director's build
-- (the `order` ask), which runs only when the needs, Travel or a module change: nothing of it runs on a timer, and each
-- build is a few small loops over the rows shown, with Travel's yards and the adapter's cached world positions.
local _, FS = ...
local E = FS.module('Errands', {
    job = "Turns a town's needs into numbered stops on the shortest walk.",
    saved = {version = 1, limit = 40000},
    settings = {
        -- 11-29 (the coordinator's reading, his answer pending): Now needs (Find's "Go to X", a red repair) stay above
        -- the town's walk; off, they join the walk, nearest first, as every other stop
        {key = 'nowFirst', default = true, words = "In a town, Now needs stay above the walk (off: they join it, nearest first)"},
        -- CITY-07's words say 250 yd; ArthasForever2 used E.REACH = 300 for every town, and TRAIN-03 (11-26, later)
        -- names "the town's reach (E.REACH, 300 yd)": 300 kept, his to confirm
        {key = 'reach', default = 300, min = 100, max = 600, step = 10,
         words = "Yards from you or from where you came in that hold a town's stops (CITY-07)"},
        {key = 'capitalReach', default = 300, min = 100, max = 800, step = 10,
         words = "Yards off a capital's own map that still hold its stops (CITY-07)"},
        {key = 'leaveYards', default = 150, min = 50, max = 500, step = 10,
         words = 'Yards past the town that end the visit (CITY-07)'},
        {key = 'atFeet', default = 40, min = 10, max = 100, step = 5,
         words = 'Yards that are at your feet: that stop comes first (CITY-10)'},
        {key = 'farMinutes', default = 10, min = 3, max = 60, step = 1,
         words = 'Minutes away that take a trainer or vendor off the button, its place named (CITY-19)'},
        {key = 'leftHours', default = 2, min = 1, max = 8, step = 1,
         words = 'Hours a place just left waits for the next visit, out of town (CITY-15)'},
        {key = 'keepMinutes', default = 30, min = 5, max = 120, step = 5,
         words = 'Minutes a town visit is kept over a reload or a switch of character (CITY-08f)'},
        {key = 'settle', default = 2, min = 0, max = 10, step = 1,
         words = "Seconds after arriving before the visit's journey is set (CITY-08a)"},
    },
})
FS.errands = E
E.CHECKPOINT = 3                    -- seconds after a counter's window closes in which new errands join (CITY-08a, AF2's)
E.NEXT_VISIT = 'Next visit: you were already there'          -- CITY-08c
E.JUST_LEFT = 'Next visit: you were just there'               -- CITY-15
E.AFTER_GO = 'After Go now'                                   -- UI-40
E.FAR = 'A long trip: a click points the way'                 -- CITY-19
E.PATH = 1.25                       -- the walk against the straight line (Travel's ROUTE-06c), for the cheap far check
-- CITY-22 (11-29, Tidwell in Ironforge: the house 6 times, the mailbox 5, the bank 3, vendors 4 in 11 minutes; "2. yes"):
-- the visit's leaving work (posts at the house, junk, letters, put-aways) waits for one last round, once the crafts and
-- fetches are done.
E.LAST = {['house-sell'] = true, ['vendor-sell'] = true, ['mail-send'] = true, ['bank-put'] = true}
E.LAST_ROUND = 'Last round: after the crafts and fetches (CITY-22)'
E.LAST_SETTLE = 3                   -- seconds with nothing but leaving work before the last round begins (ours)

-------------------------------------------------------------------------------------------------- what a row is
-- A row's kind of work, as ArthasForever2's steps had them, by the module that raised it; a need may say its own
-- (`errand = {kind = ...}`). Kinds: bank-take, bank-put, bank (the open bank), mail-collect, mail-send, vendor-sell,
-- vendor-buy, repair, house-buy, house-sell, house, train, craft, turnin, quest, field, other.
E.KINDS = {Bank = 'bank-put', Buying = 'house-buy', Flips = 'house-buy', Selling = 'house-sell', Relisting = 'house-sell',
    Auction = 'house', ['House checks'] = 'house', Training = 'train', Professions = 'craft', Crafting = 'craft',
    Enchanting = 'craft', Potions = 'craft', Camping = 'craft', Supplies = 'vendor-buy', ["Merchant's Favor"] = 'turnin',
    Library = 'turnin', Gathering = 'field', Farming = 'field', ['Mob drops'] = 'field', Leveling = 'quest',
    Quests = 'quest', ['Class kit'] = 'quest', Dungeons = 'quest', Party = 'quest'}
E.KEY_KINDS = {Mail = {mail = 'mail-collect', send = 'mail-send'},
    Vendor = {sell = 'vendor-sell', repair = 'repair', shop = 'vendor-buy'},
    Cooking = {rank = 'train'}, ['First Aid'] = {rank = 'train'}, Fishing = {rank = 'train'}, Library = {study = 'other'}}
local FETCH = {['bank-take'] = true, ['vendor-buy'] = true, ['house-buy'] = true, ['mail-collect'] = true}
local BUYS = {['vendor-buy'] = true, ['house-buy'] = true, train = true}
local SALES = {['vendor-sell'] = true, ['house-sell'] = true}
local FAR_KINDS = {train = true, ['vendor-buy'] = true, repair = true}               -- CITY-19: a trainer or vendor
-- The rows of one stop, in AF2's order (E.rows' ROW_ORDER): sales make the gold and the room, then the fetches, then
-- what they are for.
E.ROW_ORDER = {['vendor-sell'] = 1, ['house-sell'] = 2, ['mail-collect'] = 3, ['bank-take'] = 4, ['mail-send'] = 5,
    ['vendor-buy'] = 6, ['house-buy'] = 7, ['bank-put'] = 8, repair = 9, train = 10, craft = 11, turnin = 12}

local function errandOf(r) return type(r.errand) == 'table' and r.errand or nil end

function E.kindOf(r)
    local e = errandOf(r)
    if e and e.kind then return e.kind end
    local owner, key, words = r.owner or '', tostring(r.key or ''), tostring(r.words or '')
    local byKey = E.KEY_KINDS[owner]
    if byKey and byKey[key] then return byKey[key] end
    if owner == 'Professions' and key:find('^open:') then return 'other' end
    if owner == 'Job board' then                                   -- JOURNEY-07: a helper's take, letter or craft
        if words:find('^Take ') then return 'bank-take' end
        if words:find('^Mail ') then return 'mail-send' end
        return 'craft'
    end
    if owner == 'Bank' and r.urgency == 'now' then return 'bank' end
    return E.KINDS[owner] or 'other'
end

local function placeOf(r)
    local p = type(r) == 'table' and r.place
    if type(p) == 'table' and p.map and p.x and p.y then return p end
    return nil
end
E.placeOf = placeOf

-- The bankers and auctioneers by NPC id (World's places), so the bank and the house are one stop each (CITY-12).
local npcSets
function E.npcKind(npc)
    if not npcSets then
        local sets, any = {}, false
        for _, kind in ipairs({'bank', 'house'}) do
            local set = {}
            for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do set[tonumber(id) or id] = true; any = true end
            sets[kind] = set
        end
        if not any then return nil end                              -- no World yet: asked again next time
        npcSets = sets
    end
    for kind, set in pairs(npcSets) do if set[npc] then return kind end end
    return nil
end
E:listen('World.places', function() npcSets = nil end)          -- 11-29: a banker or auctioneer met counts at once

-- The place a row is done at (CITY-12): 'bank', 'house', 'mailbox', 'npc:<id>', a spot, or 'here' (where he stands,
-- CITY-13). A need may name its own (`errand = {at = ...}`).
function E.groupOf(r, kind)
    local e = errandOf(r)
    if e and e.at then return tostring(e.at) end
    local p = placeOf(r)
    if not p then return 'here' end
    kind = kind or E.kindOf(r)
    local npc = tonumber(p.npc)
    local nk = npc and E.npcKind(npc)
    if kind == 'bank' or kind == 'bank-take' or kind == 'bank-put' or nk == 'bank' then return 'bank' end
    if kind == 'house' or kind == 'house-buy' or kind == 'house-sell' or nk == 'house' then return 'house' end
    if npc then return 'npc:' .. npc end
    if kind == 'mail-send' or kind == 'mail-collect' or tostring(p.name or ''):lower():find('mailbox', 1, true) then
        return 'mailbox'
    end
    return string.format('spot:%s:%.1f:%.1f', tostring(p.map), p.x, p.y)
end

------------------------------------------------------------------------------------------------------- distances
local function world(p)
    if not p then return nil end
    if p.wx then return {p.continent, p.wx, p.wy} end
    local c, wx, wy = FS.game.toWorld(p.map, p.x, p.y)
    if wx then return {c, wx, wy} end
    return nil
end
local function apart(a, b)
    if not (a and b) or a[1] ~= b[1] then return nil end
    local dx, dy = a[2] - b[2], a[3] - b[3]
    return math.sqrt(dx * dx + dy * dy)
end
local function now() return FS.game.now() end
local function clock() return FS.game.time() end
local function say(text) FS.game.say(text) end
local function plural(n, one, many) return n .. ' ' .. (n == 1 and one or many) end

-------------------------------------------------------------------------------------------------------- the visit
-- CITY-08f, 08g: one town visit holds everything that lasts "this visit" (its journey, the places done, Go now), kept
-- in the character's saved data and picked up again in the same town within keepMinutes; it ends when the town
-- changes or he walks leaveYards past where he stepped out of it (CITY-07). Saved: {key, name, capital, anchor, entry,
-- at, savedAt, order, version, done, goNow, said, out}.
local session = {began = nil, insertUntil = nil, bound = false, sayGo = false}
local cur = {groups = {}, left = 0, nextCity = 0, stops = {}, lines = {}, town = nil}
local openKey, merchantNpc, trainerNpc                          -- the counter window open now (CITY-08i)
local linesSig

local function store() return E:charSaved() end
function E.visit() local s = store(); return s and s.visit or nil end

-- The places that make a town (CITY-05), his side's: the guide's mailboxes, the banks and the houses, in world yards.
local spotList
function E.spots()
    if spotList then return spotList end
    local out = {}
    local side = FS.game.side()
    local function ok(s) return not s or s == 'AH' or tostring(s):find(side or '', 1, true) ~= nil end
    local function add(p)
        local w = world(p)
        if w then w.key = string.format('%s:%.1f:%.1f', tostring(p.map), p.x, p.y); out[#out + 1] = w end
    end
    for _, p in ipairs(FS.ask('World', 'places', 'mailbox') or {}) do if ok(p.side) and p.map then add(p) end end
    for _, kind in ipairs({'bank', 'house'}) do
        for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do
            local n = FS.ask('World', 'npc', id)
            if n and n.map and n.x and ok(n.side) then add(n) end
        end
    end
    if #out > 0 then spotList = out end
    return out
end
local function nearestSpot(pos)
    local best, bestD
    for _, s in ipairs(E.spots()) do
        local d = apart(pos, s)
        if d and (not bestD or d < bestD) then best, bestD = s, d end
    end
    return best, bestD
end

local function endVisit(quiet)
    local s = store()
    local v = s and s.visit
    if not v then return end
    s.visit = nil
    session.began, session.insertUntil, session.sayGo, session.idleSince = nil, nil, false, nil
    -- CITY-18: leaving says what is left for the next town, or that the town is done
    if not quiet and v.said then
        local n = v.left or 0                                       -- what the town's last list had left to do
        if n > 0 then say('Left ' .. tostring(v.name) .. ' with ' .. plural(n, 'errand', 'errands') .. ' for the next town.')
        else say(tostring(v.name) .. ' done.') end
    end
    cur = {groups = cur.groups, left = 0, nextCity = 0, stops = {}, lines = {}, town = nil}
    E:announce('changed')                                         -- UI-40: Go now ends with the visit (CITY-08g)
end

local function startVisit(key, here, pos, capital, anchor)
    local s = store()
    s.names = s.names or {}
    -- CITY-05, CITY-08g: a capital by its name; a town known by a mailbox, bank or house is named for the subzone he
    -- first stood in there, kept in the saved file so a /reload elsewhere in it names it the same
    local name = capital and here.zone ~= '' and here.zone or s.names[key]
    if not name then
        name = (here.sub and here.sub ~= '') and here.sub or (here.zone and here.zone ~= '' and here.zone) or 'Town'
        local n = 0
        for _ in pairs(s.names) do n = n + 1 end
        if n > 300 then s.names = {} end
        s.names[key] = name
    end
    s.visit = {key = key, name = name, capital = capital, anchor = anchor or pos, entry = pos, at = clock(),
               savedAt = clock(), done = {}, version = 1}
    session.began, session.insertUntil, session.idleSince = now(), nil, nil
    E:announce('changed')
end

-- On Travel's changes (a zone, a loading screen, 25 yd walked): the same visit, another one, or none.
function E.track()
    local s = store()
    if not s then return end
    local here = FS.ask('Travel', 'here')
    if not here then return end
    if FS.game.onTaxi and FS.game.onTaxi() then return end                     -- UI-45: towns flown over are never entered
    if here.instance then if s.visit then endVisit(false) end return end       -- FIELD-03: never a town inside
    if not here.wx then return end
    local pos = {here.continent, here.wx, here.wy}
    local v = s.visit
    -- CITY-08f/g: a visit saved before this session stands only within keepMinutes, in the same town; one found over
    -- (another town, or too old) is forgotten without a word
    local restoring = not session.bound
    if restoring then
        session.bound = true
        if v and clock() - (v.savedAt or 0) > E:setting('keepMinutes') * 60 then s.visit, v = nil, nil end
        if v then session.began = -math.huge end                                  -- its journey stands
    end
    local capital = here.map and FS.game.CAPITALS[here.map] and here.map or nil
    if FS.ask('Travel', 'inTown') == true then
        local key, anchor
        if capital then
            key = 'cap:' .. capital
        elseif v and not v.capital and (apart(pos, v.anchor) or 1e9)
                <= E:setting('reach') + (FS.setting('Travel', 'townYards') or 150) + E:setting('leaveYards') then
            key = v.key                                                            -- the same town, walked about
        else
            local sp = nearestSpot(pos)
            key, anchor = sp and ('at:' .. sp.key) or string.format('at:%s:%.0f:%.0f', tostring(here.map), here.x or 0, here.y or 0), sp
        end
        if v and v.key == key then
            v.out = nil
            return
        end
        if v then endVisit(restoring) end
        startVisit(key, here, pos, capital, anchor and {anchor[1], anchor[2], anchor[3]} or nil)
        return
    end
    if not v then return end
    -- CITY-07: the visit ends leaveYards past where he stepped out of the town
    if capital and v.capital == capital then v.out = nil; return end
    if not v.out then v.out = pos; return end
    local d = apart(pos, v.out)
    if not d or d > E:setting('leaveYards') then endVisit(restoring) end
end

---------------------------------------------------------------------------------------------- the order of work
-- CITY-09, 10, 11 (and SELL-18's fetch first), from what each stop holds: {hard, match(other stop)}. A hard wait is
-- never skipped; a soft one is skipped by a stop at his feet (CITY-10).
local function hasAny(st, set) for k in pairs(set) do if st.kinds[k] then return true end end return false end
local function onlyPuts(st)
    for k in pairs(st.kinds) do if k ~= 'bank-put' then return false end end
    return st.kinds['bank-put'] == true
end
local function overlap(a, b)
    if not (a and b) then return true end                          -- unknown items: any fetch may be for it
    for k in pairs(a) do if b[k] then return true end end
    return false
end
function E.waits(stops, o)
    for _, st in ipairs(stops) do
        local w = {}
        local k = st.kinds
        if st.from.bank and st.key ~= 'bank' then                                  -- SELL-18: out of the bank first
            w[#w + 1] = {hard = true, why = 'bank', match = function(x) return x.key == 'bank' end}
        end
        if st.from.mail and st.key ~= 'mailbox' then
            w[#w + 1] = {hard = true, why = 'mail', match = function(x) return x.kinds['mail-collect'] == true end}
        end
        -- CITY-09: a craft waits for its fetches; CITY-09a: a station with a craft ready now waits only while he is away
        -- (soft), so standing there its ready crafts are made first
        if k.craft then
            w[#w + 1] = {hard = st.notReady, why = 'fetches', match = function(x)
                return x ~= st and hasAny(x, FETCH) and overlap(st.parts, x.items)
            end}
        end
        -- CITY-09, CITY-10: mail out waits for the fetches and the making, never skipped
        if k['mail-send'] then
            w[#w + 1] = {hard = true, why = 'fetches and crafts', match = function(x)
                return x ~= st and (hasAny(x, FETCH) or x.kinds.craft == true)
            end}
        end
        -- CITY-22: a stop of nothing but the last round's work is walked after every stop of other work
        if st.lastOnly then
            w[#w + 1] = {hard = true, why = 'the last round', match = function(x) return x ~= st and not x.lastOnly end}
        end
        -- CITY-09: the bank waits for room-making while the bags are full
        if k['bank-take'] and o.full then
            w[#w + 1] = {hard = false, why = 'room', match = function(x) return hasAny(x, SALES) end}
        end
        -- CITY-09: a put-only bank stop waits for the house, the mail in and the crafts; with the room short it goes first
        -- (BAG-31a)
        if onlyPuts(st) and not o.full then
            w[#w + 1] = {hard = false, why = 'house, mail, crafts', match = function(x)
                return x.key == 'house' or x.kinds['mail-collect'] == true or x.kinds.craft == true
            end}
        end
        -- CITY-11: the house buys come before collecting the mail (never skipped, CITY-10); with the purse short the mail
        -- leads, and the buys and training wait for its gold and for the sales (CITY-09)
        if k['mail-collect'] and not o.short then
            w[#w + 1] = {hard = true, why = 'house buys', match = function(x) return x.kinds['house-buy'] == true end}
        end
        if o.short and hasAny(st, BUYS) then
            w[#w + 1] = {hard = false, why = 'gold', match = function(x)
                return x ~= st and (hasAny(x, SALES) or x.kinds['mail-collect'] == true)
            end}
        end
        st.waits = w
    end
end

local function waitsMet(st, stops, routed, soft)
    for _, w in ipairs(st.waits or {}) do
        if w.hard or soft then
            for _, x in ipairs(stops) do
                if x ~= st and not routed[x] and w.match(x) then return false end
            end
        end
    end
    return true
end

-- CITY-08, 10, 02: nearest first from `start`, a stop waiting for another until that one is walked; a stop at the
-- walk's feet skips its soft waits; a stop of nothing but getting ahead after every catch-up stop. `routed` holds the
-- stops already walked (the visit's set journey).
local PASSES = {'all', 'hard', 'none'}
local function greedy(stops, start, routed, out, feet)
    local pos = start
    while true do
        local anyCatchUp = false
        for _, st in ipairs(stops) do if not routed[st] and not st.ahead then anyCatchUp = true end end
        local best, bestD
        for _, pass in ipairs(PASSES) do
            for _, st in ipairs(stops) do
                if not routed[st] and not (anyCatchUp and st.ahead) then
                    local d = st.key == 'here' and 0 or apart(pos, st.at) or 1e9
                    local ok = pass == 'none' or waitsMet(st, stops, routed, pass == 'all' and d > feet)
                    if ok and (not bestD or d < bestD or (d == bestD and st.key < best.key)) then best, bestD = st, d end
                end
            end
            if best then break end
        end
        if not best then break end
        routed[best] = true
        out[#out + 1] = best
        if best.at then pos = best.at end
    end
    return out
end

-- The walk: set once for the visit (CITY-08a), new stops after the set ones until a checkpoint lets them join at the
-- shortest detour; a stop never ahead of one it must wait for (CITY-08b); what is done where he stands first (CITY-10).
local function walk(stops, pos, v, feet)
    local byKey, hereSt = {}, nil
    local others = {}
    for _, st in ipairs(stops) do
        byKey[st.key] = st
        if st.key == 'here' then hereSt = st else others[#others + 1] = st end
    end
    local seq, inSeq, added = {}, {}, {}
    if v.order then
        for _, k in ipairs(v.order) do
            local st = byKey[k]
            if st and k ~= 'here' and not inSeq[k] then seq[#seq + 1] = st; inSeq[k] = true end    -- a stop done leaves
        end
        local news = {}
        for _, st in ipairs(others) do if not inSeq[st.key] then news[#news + 1] = st end end
        if #news > 0 and session.insertUntil and now() <= session.insertUntil then
            -- a counter's window just closed: what is new joins at the shortest detour, after what it waits for
            for _, st in ipairs(news) do
                local from = 1
                for i, x in ipairs(seq) do
                    for _, w in ipairs(st.waits) do if w.hard and w.match(x) then from = i + 1 end end
                end
                local bestI, bestD
                for i = from, #seq + 1 do
                    local prev = i == 1 and pos or seq[i - 1].at
                    local nxt = seq[i] and seq[i].at
                    local d = (apart(prev, st.at) or 0) + (nxt and ((apart(st.at, nxt) or 0) - (apart(prev, nxt) or 0)) or 0)
                    if not bestD or d < bestD then bestI, bestD = i, d end
                end
                table.insert(seq, bestI or (#seq + 1), st)
                inSeq[st.key] = true
                added[#added + 1] = st
            end
        elseif #news > 0 then
            -- new on the visit: numbered after the set stops until he finishes a stop
            local routed = {}
            for _, st in ipairs(seq) do routed[st] = true end
            local rest = greedy(others, seq[#seq] and seq[#seq].at or pos, routed, {}, feet)
            for _, st in ipairs(rest) do seq[#seq + 1] = st end
        end
        -- CITY-08b: a stop that must wait for another never goes ahead of it: that one moves just ahead
        local guard, i = 0, 1
        while i <= #seq and guard < 200 do
            guard = guard + 1
            local st, moved = seq[i], false
            for _, w in ipairs(st.waits) do
                if w.hard and not moved then
                    for j = i + 1, #seq do
                        if w.match(seq[j]) then table.insert(seq, i, table.remove(seq, j)); moved = true; break end
                    end
                end
            end
            if not moved then i = i + 1 end
        end
        if hereSt then                                              -- CITY-10: right here first, after its hard waits
            local at = 1
            for j, x in ipairs(seq) do
                for _, w in ipairs(hereSt.waits) do if w.hard and w.match(x) then at = j + 1 end end
            end
            table.insert(seq, at, hereSt)
        end
    else
        seq = greedy(stops, pos, {}, {}, feet)
    end
    return seq, added
end

-------------------------------------------------------------------------------------------------- what waits
-- CITY-08c (in a town) and CITY-15 (out of town): work new at a place whose window he closed. `d` = {had = {row id},
-- owners = {module}}: what the place still had at the close (and what its open window showed) stays.
local function isNew(d, r, kind)
    if not d then return false end
    local h = (d.had or {})[r.id]
    -- CITY-22: a place done in the last round takes no new leaving work: a row there is new unless it says what it
    -- said at the close (one row, "Post 2 things", came back "Post 3 things", "Post 1 thing" each time, 11-29)
    if d.last and kind and E.LAST[kind] then return not (h == true or (h ~= nil and h == tostring(r.words))) end
    if h then return false end
    if (d.owners or {})[r.owner or ''] then return false end
    return true
end
-- CITY-08c's exceptions: putting things in the bank before he leaves, collecting mail a plan needs now, training,
-- what a craft of this visit needs (CITY-08e), and the junk's sale while the bags are full (BAG-28a).
function E.exempt(r, kind, full)
    if kind == 'bank-put' or kind == 'bank' or kind == 'mail-collect' or kind == 'train' then return true end
    local e = errandOf(r)
    if e and e.craft then return true end
    if kind == 'vendor-sell' and full then return true end
    return false
end
-- UI-40, UI-40a: what a fight needs: urgent rows, the leaving kit (repair, junk, food and drink, ammo), a need that
-- says it brings fighting supplies (`errand.fight`).
function E.essential(r, kind)
    if r.urgency == 'now' or r.kit then return true end
    local e = errandOf(r)
    if e and e.fight then return true end
    return kind == 'repair' or kind == 'vendor-sell'
end

-- CITY-19: a trainer or vendor more than farMinutes away comes off the button (greyed); the row names the zone, its why
-- says who, where (zone, coordinates) and the minutes; a click still points the way (the Director's pick leads).
-- Urgent rows (TRAIN-16's teleports, "a trip of its own") and what he asked for are left as they are.
function E.far(list, kinds)
    local limit = E:setting('farMinutes')
    local run = FS.setting('Travel', 'runYards') or 7
    for _, r in ipairs(list) do
        local p = placeOf(r)
        if p and p.npc and FAR_KINDS[kinds[r]] and not r.wait and not r.asked and r.urgency ~= 'now' then
            local yd = FS.ask('Travel', 'yards', p)
            local walkMin = yd and yd * E.PATH / run / 60
            local m = walkMin
            if not walkMin or walkMin > limit then m = FS.ask('Travel', 'minutes', p) end   -- a walk under it never is: no flight sums
            if m == nil or m > limit then
                local zone = FS.game.mapName and FS.game.mapName(p.map) or nil
                zone = zone or p.zone or ('map ' .. tostring(p.map))
                r.words = tostring(r.words) .. ' · ' .. zone
                local line = string.format('%s, %s (%.0f, %.0f), %s from here', tostring(p.name or 'there'), zone, p.x, p.y,
                    m and ('about ' .. math.ceil(m) .. ' min') or 'a long way')
                r.why = r.why and (tostring(r.why) .. '\n' .. line) or line
                r.wait, r.far = E.FAR, true
            end
        end
    end
end

-- CITY-15: out of town, what a place just left had born since he left it waits for the next visit (leftHours at most);
-- what was there and left undone still sends him back.
local function justLeft(list, groupOf, s)
    local left = s.left
    if not left then return end
    local limit = E:setting('leftHours') * 3600
    for key, d in pairs(left) do if clock() - (d.at or 0) > limit then left[key] = nil end end
    for _, r in ipairs(list) do
        local g = groupOf[r]
        local d = g ~= 'here' and left[g]
        if d and not r.wait and r.urgency ~= 'now' and r.kind ~= 'step' and not r.asked and g ~= openKey and isNew(d, r, nil) then
            r.wait, r.nextVisit = E.JUST_LEFT, true
        end
    end
end

------------------------------------------------------------------------------------------------- the town's list
local function bagsFull()
    local bags = FS.ask('Characters', 'bags')
    if type(bags) ~= 'table' or next(bags) == nil then return false end            -- never read: nothing is guessed
    return (FS.ask('Characters', 'free') or 1) <= 0 and not FS.ask('Tailoring', 'putOnHere')   -- BAG-28d
end

-- The rows of one stop in AF2's order: its own reason before the junk riding along while it is still a walk away
-- (CITY-08d), the put-aways first while the bags are full (BANK-14); doable rows before its greyed ones.
local function rowsOf(st, kinds, feet, full, index)
    local far = st.yd ~= nil and st.yd > feet
    local others = false
    for _, r in ipairs(st.rows) do if kinds[r] ~= 'vendor-sell' then others = true end end
    local function rank(r)
        local k = kinds[r]
        if r.wait then return 1000 end
        if k == 'vendor-sell' and others and far then return 99 end
        if k == 'bank-put' and full then return 3.5 end
        return E.ROW_ORDER[k] or 20
    end
    local rows = {}
    for i, r in ipairs(st.rows) do rows[i] = r end
    table.sort(rows, function(a, b)
        local ra, rb = rank(a), rank(b)
        if ra ~= rb then return ra < rb end
        return index[a] < index[b]
    end)
    return rows
end

local function readyState(out, kinds)
    local st = {catchUp = {}, ahead = 0, field = 0, later = 0, waiting = 0}
    for _, r in ipairs(out) do
        if r.kind == 'step' or kinds[r] == 'field' then
            if not r.wait then st.field = st.field + 1 end                 -- CITY-03: done outside, never holds it back
        elseif r.wait == E.AFTER_GO then st.later = st.later + 1
        elseif r.wait then st.waiting = st.waiting + 1
        elseif r.ahead or r.urgency == 'someday' then st.ahead = st.ahead + 1
        else st.catchUp[#st.catchUp + 1] = r end
    end
    st.ready = #st.catchUp == 0
    return st
end

-- The lines under the town's rows: "Ready to leave" (CITY-02, CITY-03) and "Next city" (CITY-17).
local function townLines(v, st, nextCity, plans, nextRows)
    local lines = {}
    local names = FS.director and FS.director.namesOf                               -- UI-66: say what, not how many
    if plans or v.goNow then
        local text, color
        local first = names and names(st.catchUp, 2) or nil
        if first == '' then first = nil end
        if v.goNow then                                                            -- UI-40
            text = st.ready and 'Ready: go' or ('Getting ready: ' .. (first or (#st.catchUp .. ' things')) .. ' before you go')
        elseif not st.ready then
            text = first and ('Ready to leave? First: ' .. first) or ('Ready to leave? ' .. #st.catchUp .. ' first')
        elseif st.ahead > 0 then
            text = 'Caught up: ready to leave'                                     -- CITY-02
        elseif st.field > 0 then
            text = 'Done here: leave whenever you like'                            -- CITY-03
        else
            text = 'Ready to leave: caught up'
        end
        color = st.ready and {0.55, 0.9, 0.55} or {1, 0.82, 0.2}
        local tip = {}
        if st.ready then
            tip[1] = st.field > 0 and 'Done here: leave whenever you like. Nothing to press: just go.' or 'Ready to leave: caught up.'
        else
            tip[1] = 'Not yet: ' .. #st.catchUp .. ' before you leave.'
            for i, r in ipairs(st.catchUp) do
                if i > 6 then tip[#tip + 1] = '  and ' .. (#st.catchUp - 6) .. ' more'; break end
                tip[#tip + 1] = '  ' .. tostring(r.words)
            end
        end
        if st.ahead > 0 then tip[#tip + 1] = 'Getting ahead: ' .. st.ahead .. ' more, if you like.' end
        if nextCity > 0 then tip[#tip + 1] = 'Not here: ' .. nextCity .. ' for another town.' end
        if st.later > 0 then tip[#tip + 1] = 'After Go now: ' .. st.later .. ' (Full list brings them back).' end
        if st.field > 0 then tip[#tip + 1] = 'Out in the world: ' .. st.field .. ', whenever you like.' end
        tip[#tip + 1] = 'Nothing is pressed to leave: you walk out when you like (CITY-03).'
        lines[#lines + 1] = {key = 'ready', text = text, tip = tip, color = color}
    end
    if nextCity > 0 then                                                           -- CITY-17
        local what = names and nextRows and names(nextRows, 3) or ''
        lines[#lines + 1] = {key = 'nextCity', text = 'Next city: ' .. (what ~= '' and what or (plural(nextCity, 'thing', 'things') .. ' waiting')),
                             tip = {'What this town cannot do: done in the next town that has it (CITY-17).'},
                             color = {0.6, 0.6, 0.6}}
    end
    return lines
end

local function publish(lines)
    local parts = {}
    for _, l in ipairs(lines) do parts[#parts + 1] = l.text end
    local sig = table.concat(parts, '\n')
    cur.lines = lines
    if sig ~= linesSig then
        linesSig = sig
        E:announce('lines', lines)
    end
end

-- CITY-22 (11-29, "2. yes": the city visit planned once: the fetches, the crafts, then the house, the mailbox and the
-- bank once at the end): the leaving work (posts at the house, junk, letters, put-aways) is the visit's last round.
-- While the town still has work of another kind for him (a fetch, a buy, a lesson), a stop of nothing but leaving work
-- is walked after every stop of that work (numbered last); while a craft is left to make here (the mode's crafts, listed
-- after the walk), the leaving work greys in place, "Last round". Never held: what rides along with a stop made anyway
-- (the house's buys, the vendor's buys, the bank's takes; a letter never rides: it waits for the crafts, CITY-09), what
-- stands at the window open now (CITY-08i), what makes room in full bags (BAG-28a, BAG-31a), a sale whose gold a buy
-- waits for. Once nothing else is left for E.LAST_SETTLE seconds the last round begins and stays for the visit; a place
-- done in it takes no new leaving work (the next visit).
-- CITY-22a (11-29, Tidwell pulled off the anvil for "Take 2 Copper Ore out of the bank for Corwin Idlewood", a letter and
-- a junk sale): what goes out in a letter (the job board's take out of the bank for it, and the letter) is leaving work.
function E.isLeaving(r, k)
    return E.LAST[k] == true or (k == 'bank-take' and r.owner == 'Job board')
end
-- CITY-22a: a craft is the town's work while it can be pressed here, and between its batches too (its row says it was
-- made and the list catches up, a press still making, its parts in the bank for the bank row, the window being read)
E.CRAFT_BETWEEN = {'^Made: ', '^Wait: still making', '^In your bank: ', '^Reading', '^Its reagents are not in your bags'}
E.BETWEEN_FOR = 20                  -- seconds a craft row may stay "between batches" and still hold the last round (ours)
local between = {}                  -- [row id] = when its between-batches wait was first seen
local function craftGoing(r)
    if not r.wait then between[r.id or ''] = nil; return r.act ~= nil or placeOf(r) ~= nil end
    local w = tostring(r.wait)
    for _, p in ipairs(E.CRAFT_BETWEEN) do
        if w:find(p) then
            local k = r.id or ''
            if not between[k] then
                between[k] = now()
                -- looked at once more when its time runs out (no timer otherwise)
                E:after(E.BETWEEN_FOR + 0.1, function() E:announce('changed') end, 'between')
            end
            return now() - between[k] <= E.BETWEEN_FOR
        end
    end
    return false
end
function E.lastRound(cands, after, kinds, groupOf, v, full)
    if v.lastRound or v.goNow then session.idleSince = nil; return end
    local busy, busyAt, gold, leaving = false, {}, false, false
    -- the mode's crafts: one he can press here (a craft, a lesson, a pattern to buy), never a "log into" line
    local crafting, craftsAny = false, false
    for _, r in ipairs(after or {}) do
        if r.kind == 'step' and kinds[r] == 'craft' then
            if r.act or placeOf(r) or r.wait then craftsAny = true end
            if craftGoing(r) then crafting = true end
        end
    end
    for _, r in ipairs(cands) do
        local k = kinds[r]
        if r.wait then
            local w = tostring(r.wait)
            if w:find('Waits for gold', 1, true) or w:find('MONEY-24', 1, true) then gold = true end
            if k == 'craft' and craftGoing(r) then busy = true; busyAt[groupOf[r]] = true end        -- CITY-22a
        elseif E.isLeaving(r, k) then
            leaving = true
        elseif k ~= 'field' and r.kind ~= 'step' and not (r.ahead or r.urgency == 'someday') then
            busy = true
            busyAt[groupOf[r]] = true
        end
    end
    local grey = crafting
    if not busy and not crafting then
        session.idleSince = session.idleSince or now()
        if v.order ~= nil and now() - session.idleSince >= E.LAST_SETTLE then
            if leaving then v.lastRound, v.savedAt = clock(), clock() end
            session.idleSince = nil
            return
        end
        if not session.lastTimer then                       -- one look again once the settle is up (no timer otherwise)
            session.lastTimer = true
            E:after(E.LAST_SETTLE + 0.1, function() session.lastTimer = nil; E:announce('changed') end, 'last round')
        end
        if not craftsAny then return end                    -- nothing that could start: no hold
        grey = true                                          -- a craft may come live a moment after its fetch
    else
        session.idleSince = nil
    end
    for _, r in ipairs(cands) do
        local k = kinds[r]
        local g = groupOf[r]
        if E.isLeaving(r, k) and not r.wait and r.urgency ~= 'now' and g ~= 'here' and g ~= openKey
                and (k == 'mail-send' or r.owner == 'Job board' or not busyAt[g])
                and not (full and (k == 'vendor-sell' or k == 'bank-put'))
                and not (gold and SALES[k]) then
            r.lastRound = true
            if grey then r.wait = E.LAST_ROUND end
        end
    end
end

local function town(list, ctx, v, pos, kinds, groupOf)
    local nowFirst = E:setting('nowFirst') ~= false
    local reachYd, capYd, feet = E:setting('reach'), E:setting('capitalReach'), E:setting('atFeet')
    local full = bagsFull()
    local index = {}
    for i, r in ipairs(list) do index[r] = i end
    local function yardsTo(p) return FS.ask('Travel', 'yards', p) end
    -- CITY-07: a town's stops are within reach of him or of where he came in; a capital's on its map or within its reach
    local function inReach(p)
        if v.capital and p.map == v.capital then return true end
        local d = yardsTo(p)
        if d and d <= (v.capital and capYd or reachYd) then return true end
        if not v.capital and v.entry then
            local e = apart(v.entry, world(p))
            if e and e <= reachYd then return true end
        end
        return false
    end
    local above, cands, after = {}, {}, {}
    local nextCity, nextRows = 0, {}
    for _, r in ipairs(list) do
        local p = placeOf(r)
        if r.urgency == 'now' and r.kind ~= 'step' and nowFirst then above[#above + 1] = r       -- Now: above the walk
        elseif r.kind == 'step' or kinds[r] == 'field' then after[#after + 1] = r                -- CITY-16: the field after
        elseif p and r.urgency ~= 'now' and r.kind ~= 'way' and not r.asked and not inReach(p) then
            nextCity = nextCity + 1                                                               -- CITY-17: no row
            nextRows[#nextRows + 1] = r
        else
            cands[#cands + 1] = r
        end
    end
    -- UI-40: Go now keeps only what a fight needs doable; CITY-08c: new work at a place done this visit waits
    local done = v.done or {}
    for _, r in ipairs(cands) do
        if not r.wait and r.urgency ~= 'now' then
            local g = groupOf[r]
            if v.goNow and not E.essential(r, kinds[r]) then
                r.wait = E.AFTER_GO
            elseif g ~= 'here' and g ~= openKey and isNew(done[g], r, kinds[r]) and not E.exempt(r, kinds[r], full) then
                r.wait, r.nextVisit = E.NEXT_VISIT, true                                         -- CITY-08c, 08i
            end
        end
    end
    E.lastRound(cands, after, kinds, groupOf, v, full)
    -- CITY-12: one stop a place
    local stops, byKey, greyRows = {}, {}, {}
    for _, r in ipairs(cands) do
        local g = groupOf[r]
        local st = byKey[g]
        if not st then
            st = {key = g, rows = {}, live = 0, kinds = {}, from = {}, ahead = true, notReady = false}
            byKey[g] = st
            stops[#stops + 1] = st
        end
        st.rows[#st.rows + 1] = r
        if not r.wait then st.live = st.live + 1 end
    end
    local liveStops = {}
    for _, st in ipairs(stops) do
        if st.live > 0 then
            if st.key ~= 'here' then                           -- its place: the nearest of its rows' (the bank's bankers)
                local best, bestD
                for _, r in ipairs(st.rows) do
                    local p = placeOf(r)
                    local d = p and (yardsTo(p) or 1e9)
                    if p and (not bestD or d < bestD) then best, bestD = p, d end
                end
                st.place, st.yd, st.at = best, bestD, world(best)
            end
            local parts, items = {}, {}
            local lastN = 0
            for _, r in ipairs(st.rows) do
                if not r.wait then
                    local k = kinds[r]
                    st.kinds[k] = true
                    if r.lastRound then lastN = lastN + 1 end                                     -- CITY-22
                    if not (r.ahead or r.urgency == 'someday') then st.ahead = false end          -- CITY-02
                    local e = errandOf(r) or {}
                    if e.from then st.from[e.from] = true end
                    if k == 'craft' then
                        if e.ready == false then st.notReady = true end
                        if type(e.parts) == 'table' and parts then for _, it in ipairs(e.parts) do parts[tostring(it)] = true end
                        else parts = nil end
                    end
                    if FETCH[k] then
                        if type(e.items) == 'table' and items then for _, it in ipairs(e.items) do items[tostring(it)] = true end
                        else items = nil end
                    end
                end
            end
            st.parts = st.kinds.craft and parts or nil
            st.items = items
            st.lastOnly = lastN > 0 and lastN == st.live
            liveStops[#liveStops + 1] = st
        else
            for _, r in ipairs(st.rows) do greyRows[#greyRows + 1] = r end                     -- CITY-09b: never numbered
        end
    end
    -- the purse: short only on costs the needs said (`errand.cost`), never guessed
    local cost = 0
    for _, st in ipairs(liveStops) do
        for _, r in ipairs(st.rows) do
            local e = errandOf(r)
            if not r.wait and BUYS[kinds[r]] and e and tonumber(e.cost) then cost = cost + tonumber(e.cost) end
        end
    end
    local me = FS.ask('Characters', 'me') or {}
    local short = cost > 0 and tonumber(me.money) ~= nil and cost > tonumber(me.money)
    E.waits(liveStops, {full = full, short = short})
    local seq, added = walk(liveStops, pos, v, feet)
    -- the list: Now above, the walk numbered, what waits, then the mode's steps and the field
    local out, n, numbers = {}, 0, {}
    local walkBy = {}
    for _, st in ipairs(seq) do walkBy[st.key] = st end
    local function number(g)
        if not numbers[g] then n = n + 1; numbers[g] = n end
        return numbers[g]
    end
    local emitted = {}
    local function emit(st)
        if emitted[st] then return end
        emitted[st] = true
        local num = st.key ~= 'here' and number(st.key) or nil
        for _, r in ipairs(rowsOf(st, kinds, feet, full, index)) do
            if num and not r.wait then r.stop = num end
            out[#out + 1] = r
        end
    end
    for _, r in ipairs(above) do
        local g = groupOf[r]
        if placeOf(r) and not r.wait and g ~= 'here' then r.stop = number(g) end
        out[#out + 1] = r
        if not r.wait and g ~= 'here' and walkBy[g] then emit(walkBy[g]) end                -- CITY-12: its place's errands too
    end
    for _, st in ipairs(seq) do emit(st) end
    local townStops = n                                         -- the town's numbered stops (CITY-18's count)
    for _, r in ipairs(greyRows) do out[#out + 1] = r end
    for _, r in ipairs(after) do
        if placeOf(r) and not r.wait then r.stop = number(groupOf[r]) end   -- ROUTE-14, UI-57: the count goes on
        out[#out + 1] = r
    end
    -- what the visit remembers: its journey set once settled (CITY-08a), what joined at a checkpoint
    local keys = {}
    for _, st in ipairs(seq) do if st.key ~= 'here' then keys[#keys + 1] = st.key end end
    if not v.order and session.began and now() - session.began >= E:setting('settle') then
        v.order, v.version, v.savedAt = keys, 1, clock()
    elseif v.order and #added > 0 then
        v.order, v.version, v.savedAt = keys, (v.version or 1) + 1, clock()
        local names = {}
        for _, st in ipairs(added) do
            local r = rowsOf(st, kinds, feet, full, index)[1]
            names[#names + 1] = tostring(r and r.words or st.key)
        end
        say('Journey: + ' .. table.concat(names, ', '))
    end
    local here = 0
    for _, st in ipairs(seq) do if st.key == 'here' then here = st.live end end
    -- CITY-18: entering says once how many stops, once the journey is set
    if v.order and not v.said then
        v.said = true
        if townStops > 0 then say(tostring(v.name) .. ': ' .. plural(townStops, 'stop', 'stops') .. ', the nearest first.')
        elseif here > 0 then say(tostring(v.name) .. ': ' .. plural(here, 'thing', 'things') .. ' to do where you stand.')
        else say(tostring(v.name) .. ': nothing to do here.') end
    end
    local st = readyState(out, kinds)
    if session.sayGo then                                                           -- UI-40: said once it is built
        session.sayGo = false
        say(#st.catchUp > 0 and ('Getting ready: ' .. #st.catchUp .. ' to do, the nearest first. The rest waits.')
            or 'Ready to leave: you have what you need. Go!')
    end
    local left = 0
    for _, r in ipairs(out) do
        if (not r.wait or r.lastRound) and r.kind ~= 'step' and kinds[r] ~= 'field' then left = left + 1 end
    end
    v.left = left                                                                   -- CITY-18's count when he leaves
    local list2 = {}
    for _, s in ipairs(seq) do
        if s.key ~= 'here' then list2[#list2 + 1] = {key = s.key, n = numbers[s.key], rows = s.live} end
    end
    local groups = {}
    for _, r in ipairs(list) do
        local g = groupOf[r]
        groups[g] = groups[g] or {}
        table.insert(groups[g], r)
    end
    cur = {groups = groups, left = left, nextCity = nextCity, stops = list2, lines = cur.lines, town = v.name,
           waits = {}, frozen = v.order ~= nil}
    for _, s in ipairs(liveStops) do
        local w = {}
        for _, x in ipairs(s.waits or {}) do w[#w + 1] = (x.hard and 'hard: ' or 'soft: ') .. x.why end
        cur.waits[s.key] = w
    end
    cur.nextRows = nextRows
    publish(townLines(v, st, nextCity, ctx.shows and ctx.shows.soon == 'town', nextRows))
    return out
end

-- UI-45, CITY-08a (11-29, the Travel worker's note: "stops not re-ordered during a flight"): on a flight the list keeps
-- the order and the stop numbers of its last build on the ground; what is new comes after them. Nothing of the visit
-- changes up there (no town entered or left, no far check, no lines said).
local lastOrder
local function remember(out)
    local o = {}
    for i, r in ipairs(out) do if r.id then o[r.id] = {i = i, stop = r.stop} end end
    lastOrder = o
    return out
end
local function heldOrder(list)
    local known, new = {}, {}
    for _, r in ipairs(list) do
        local o = r.id and lastOrder[r.id]
        if o then r.stop = o.stop; known[#known + 1] = {r = r, i = o.i} else new[#new + 1] = r end
    end
    table.sort(known, function(a, b) return a.i < b.i end)
    local out = {}
    for _, e in ipairs(known) do out[#out + 1] = e.r end
    for _, r in ipairs(new) do out[#out + 1] = r end
    return out
end

-- The Director's ask: its built list (each row's kind: now, step, soon, way, someday), in a town reordered as the
-- visit's walk with each stop's number (`row.stop`); out of town as it came, but for CITY-15 and CITY-19.
function E.order(list, ctx)
    ctx = ctx or {}
    local flying = FS.ask('Travel', 'flying') == true or (FS.game.onTaxi and FS.game.onTaxi())   -- UI-45
    if flying and lastOrder then return heldOrder(list) end
    local s = store()
    local here = FS.ask('Travel', 'here')
    local pos = here and here.wx and not here.instance and {here.continent, here.wx, here.wy} or nil
    local kinds, groupOf = {}, {}
    for _, r in ipairs(list) do
        kinds[r] = E.kindOf(r)
        groupOf[r] = E.groupOf(r, kinds[r])
    end
    if pos then E.far(list, kinds) end                                               -- CITY-19
    local v = s and s.visit
    if ctx.town and pos and v and not flying then return remember(town(list, ctx, v, pos, kinds, groupOf)) end
    if s and pos then justLeft(list, groupOf, s) end                                 -- CITY-15
    local groups = {}
    for _, r in ipairs(list) do
        local g = groupOf[r]
        groups[g] = groups[g] or {}
        table.insert(groups[g], r)
    end
    cur = {groups = groups, left = 0, nextCity = 0, stops = {}, lines = cur.lines, town = nil}
    publish({})
    return remember(list)
end

----------------------------------------------------------------------------------------------- counters' windows
-- A counter's window closing ends that stop's part of the visit: what it still had (and its open window showed) is
-- kept, what comes new there waits (CITY-08c in a town, CITY-15 out of it), and new errands may join the journey for
-- a few seconds (CITY-08a's checkpoint). A step put off already stays put off (CITY-08h).
-- What a place has now: its rows' ids and their modules (a step put off is not had, CITY-08h).
local function hasNow(key, had, owners)
    for _, r in ipairs(cur.groups[key] or {}) do
        if not r.nextVisit then had[r.id] = tostring(r.words); owners[r.owner or ''] = true end
    end
end
local function opened(key)
    openKey = key
    -- what the place had as he opened it: a module may drop its trip row while the window is open (Vendor's repair)
    session.openHad = {key = key, had = {}, owners = {}}
    hasNow(key, session.openHad.had, session.openHad.owners)
    local s = store()
    if s and s.left then s.left[key] = nil end                       -- back at it: what it has is work again
    E:announce('changed')
end
local function closed(key)
    if not key then return end
    local s = store()
    if not s then return end
    local had, owners = {}, {}
    hasNow(key, had, owners)
    local o = session.openHad
    if o and o.key == key then
        for k, w in pairs(o.had) do if had[k] == nil then had[k] = w end end      -- CITY-22: the words it had
        for k in pairs(o.owners) do owners[k] = true end
    end
    session.openHad = nil
    for _, r in ipairs(cur.groups.here or {}) do                    -- what the open window showed where he stood
        if r.urgency == 'now' and not r.nextVisit then had[r.id] = tostring(r.words); owners[r.owner or ''] = true end
    end
    local v = s.visit
    if v and cur.town then
        v.done = v.done or {}
        local old = v.done[key]
        if old then
            for k, w in pairs(old.had or {}) do if had[k] == nil then had[k] = w end end
            for k in pairs(old.owners or {}) do owners[k] = true end
        end
        v.done[key] = {at = clock(), had = had, owners = owners, last = v.lastRound ~= nil or (old and old.last) or nil}
        v.savedAt = clock()
        session.insertUntil = now() + E.CHECKPOINT
    end
    s.left = s.left or {}
    s.left[key] = {at = clock(), had = had, owners = owners}
    if openKey == key then openKey = nil end
    E:announce('changed')
end

E:listen('BANKFRAME_OPENED', function() opened('bank') end)
E:listen('BANKFRAME_CLOSED', function() closed('bank') end)
E:listen('AUCTION_HOUSE_SHOW', function() opened('house') end)
E:listen('AUCTION_HOUSE_CLOSED', function() closed('house') end)
E:listen('MAIL_SHOW', function() opened('mailbox') end)
E:listen('MAIL_CLOSED', function() closed('mailbox') end)
E:listen('MERCHANT_SHOW', function()
    merchantNpc = FS.game.npc()
    if merchantNpc then opened('npc:' .. merchantNpc) end
end)
E:listen('MERCHANT_CLOSED', function() if merchantNpc then closed('npc:' .. merchantNpc) end; merchantNpc = nil end)
E:listen('TRAINER_SHOW', function()
    trainerNpc = FS.game.npc()
    if trainerNpc then opened('npc:' .. trainerNpc) end
end)
E:listen('TRAINER_CLOSED', function() if trainerNpc then closed('npc:' .. trainerNpc) end; trainerNpc = nil end)

------------------------------------------------------------------------------------------------------------ Go now
-- UI-40 (the companion header's "Go now"): in a town, only what a fight needs stays doable, the nearest first; the rest
-- greys "After Go now" in place. It ends on leaving town (with the visit) or with "Full list".
function E.goNow(on)
    local v = E.visit()
    if on == nil then on = not (v and v.goNow) end
    if on and not (v and FS.ask('Travel', 'inTown') == true) then
        say('Go now is for a town: out here the list already shows only what you can do.')
        return
    end
    if not v then return end
    v.goNow = on and true or nil
    v.savedAt = clock()
    if on then session.sayGo = true else say('The full list is back.') end
    E:announce('changed')
end
E:listen('Companion.goNow', function() E.goNow() end)

E:listen('Travel.changed', E.track)
E:listen('PLAYER_CONTROL_GAINED', E.track)                       -- UI-45: landed (Travel's last read)
E:listen('PLAYER_LOGOUT', function() local v = E.visit(); if v then v.savedAt = clock() end end)
E.def.off = function()
    cur = {groups = {}, left = 0, nextCity = 0, stops = {}, lines = {}, town = nil}
    publish({})
end

E:answer('order', function(list, ctx) return E.order(list, ctx) end)
E:answer('lines', function() return cur.lines end)
E:answer('goNow', function() local v = E.visit(); return v ~= nil and v.goNow == true end)
E:answer('visit', function()
    local v = E.visit()
    if not v then return nil end
    return {town = v.name, key = v.key, stops = cur.stops, nextCity = cur.nextCity, journey = v.order, version = v.version,
            goNow = v.goNow == true, left = cur.left, at = v.at, lastRound = v.lastRound}
end)
-- Send debug: the town, its stops in order with their numbers, what each waits for, the places done, the places left.
E:answer('debug', function()
    local v = E.visit()
    local s = store() or {}
    local done, left = {}, {}
    for k in pairs(v and v.done or {}) do done[#done + 1] = k end
    for k in pairs(s.left or {}) do left[#left + 1] = k end
    table.sort(done)
    table.sort(left)
    return {town = v and v.name, key = v and v.key, journey = v and v.order, version = v and v.version,
            frozen = cur.frozen, stops = cur.stops, waits = cur.waits, nextCity = cur.nextCity, left = cur.left,
            goNow = v and v.goNow, done = done, placesLeft = left, open = openKey, lastRound = v and v.lastRound,
            at = v and v.at}
end)
