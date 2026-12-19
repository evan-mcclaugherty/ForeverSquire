-- Sched: the plan is rebuilt when the facts change, a slice a frame, never in combat
-- (docs/history/REDESIGN.md, "One cache"). A change during a build starts it again.
local _, NS = ...
local G = NS.Game
local S = {listeners = {}}
-- UI-47b (11-24: "i don't like that it 'forgets' what i was currently doing after i /reload every time. before the reload
-- i was going to pick up a quest and after reload in the exact same spot i'm now going to the bank"): the stop the arrow
-- leads to (UI-42b) and the junk vendor kept are taken back after a /reload, as UI-47's keepers are
NS.keepers = NS.keepers or {}
NS.keepers[#NS.keepers + 1] = {key = 'lead',
    save = function() return {first = S.firstKeep, junk = S.junkKeep} end,
    load = function(t) S.firstKeep = S.firstKeep or t.first; S.junkKeep = S.junkKeep or t.junk end}
NS.Sched = S

S.QUIET = 0.3        -- seconds without a change before a build starts
S.MAX_WAIT = 2       -- a stream of changes (scores weighed every frame) still rebuilds every 2 s
S.BUDGET_MS = 4      -- planner time a frame
S.READ_WAIT = 3      -- a build waits this long at most for the game reads already queued
-- UI-52 (11-24: "the addon does a lot of thinking in betweeen button presses.... can you give some kind of animation or
-- waiting visual after a button press until the next todo is calculated ... it literally took abut 15 seconds or so before
-- it switched to mail"): his press, or a counter window opened or closed, hurries the builds after it (S.HURRY_MS a frame,
-- a short hitch instead of seconds of waiting) and the companion shows "Working" until a build begun after it is shown.
S.HURRY_MS = 20      -- planner time a frame while he waits (ours)
S.HURRY_FOR = 10     -- seconds a press hurries the builds (ours)
S.SETTLE = 1.5       -- seconds after a press that asked for no build before "Working" goes (ours)
-- QUEST-13j: kinds of fact no rule reads, whose changes never rebuild the plan (his partner's own record: Game/Partner.lua)
S.QUIET_KINDS = {partner = true}
if debugprofilestop and NS.Planner then NS.Planner.clock = debugprofilestop end   -- P.SLICE_MS
if NS.Planner then NS.Planner.TRACE = false end     -- OTHER-11a: the "why" lines only for /af why (Game/Boot.lua)

local dirtyAt, firstDirty, co, coRev, coView, coStart

-- OTHER-14c (11-21, Ashgrove's stutter report: "plan" ran in nearly every frame of 47 minutes): what started each
-- build this session, for the debug report: the builds, and for each kind of fact how many builds its change began.
S.stats = {builds = 0, startedBy = {}, since = nil}
local pendingKinds = {}
function S.dirty(kind)
    local t = G.clock()
    dirtyAt = t
    firstDirty = firstDirty or t
    pendingKinds[kind and tostring(kind) or 'other'] = true
end
local function started()
    local st = S.stats
    st.since = st.since or G.now()
    st.builds = st.builds + 1
    for k in pairs(pendingKinds) do st.startedBy[k] = (st.startedBy[k] or 0) + 1 end
    pendingKinds = {}
end
function S.onPlan(fn) S.listeners[#S.listeners + 1] = fn end

-- UI-52: his press (Game/Act.lua) or a counter window: the builds after it hurry, and "Working" shows.
function S.hurry()
    local t = G.clock()
    S.hurryUntil = t + S.HURRY_FOR
    S.waitingSince = t
end
function S.working()
    local w = S.waitingSince
    if not w then return false end
    local t = G.clock()
    if t > (S.hurryUntil or 0) then S.waitingSince = nil; return false end
    if S.heldNow then return false end                                    -- UI-52a: held still, nothing is worked out
    if dirtyAt or co then return true end
    if (S.doneStart or -1) >= w or t - w >= S.SETTLE then S.waitingSince = nil; return false end
    return true
end
for _, ev in ipairs({'MAIL_SHOW', 'MAIL_CLOSED', 'MERCHANT_SHOW', 'MERCHANT_CLOSED', 'BANKFRAME_OPENED', 'BANKFRAME_CLOSED',
    'AUCTION_HOUSE_SHOW', 'AUCTION_HOUSE_CLOSED', 'TRAINER_SHOW', 'TRAINER_CLOSED'}) do
    G.on(ev, function() S.hurry() end)
end

-- A place with map coordinates only (the guide's) gets world coordinates, once.
local located = {}
local function locate(p)
    if not p or p.wx or not (p.map and p.x) then return p end
    local key = p.map .. ':' .. p.x .. ':' .. p.y
    local hit = located[key]
    if hit == nil then
        local vec = CreateVector2D and CreateVector2D(p.x, p.y) or {x = p.x, y = p.y}
        local cont, w = G.call('C_Map.GetWorldPosFromMapPos', p.map, vec)
        if w then
            local wx, wy = w.x, w.y
            if (not wx) and w.GetXY then wx, wy = w:GetXY() end
            hit = {continent = cont, wx = wx, wy = wy}
        else
            hit = false
        end
        located[key] = hit
    end
    if not hit then return p end
    local out = {}
    for k, v in pairs(p) do out[k] = v end
    out.continent, out.wx, out.wy = hit.continent, hit.wx, hit.wy
    return out
end

-- CITY-08a (11-18: "it would be nice in cities if i just had the whole journey planned and it didn't change"): the town
-- visit's journey, set once: {town, at, order = the stop keys in order, junk = the junk vendor}. It is set by the first
-- build once Shortest Path Forever's walks for the town are known (S.FREEZE_WAIT at most), and kept until he leaves.
S.FREEZE_WAIT = 3
S.CHECKPOINT = 3            -- seconds after a counter window closes in which new errands join the journey (ours)
-- CITY-08f (11-23, Idlewood in Nighthaven, sent back to Kharedon 46 s after repairing there, a /reload between: "just
-- repaired and its stuck on repair"; and "seems like you are patchin instead of looking at the whole process"): the
-- visit (its journey, the places done, the junk sold) is kept in the saved file for each character, so a /reload or a
-- switch of character in the town goes on with the same visit; leaving the town, or S.VISIT_KEEP away, ends it.
S.VISIT_KEEP = 1800         -- seconds a saved visit waits for him to come back to the game in that town (ours)
local function savedVisits()
    if type(ArthasForever2DB) ~= 'table' then return nil end
    if type(ArthasForever2DB.visits) ~= 'table' then ArthasForever2DB.visits = {} end
    return ArthasForever2DB.visits
end
function S.saveVisit()
    local all = savedVisits()
    if not all then return end
    local v = S.visit
    if not v then all[G.charKey()] = nil; return end
    all[G.charKey()] = {town = v.town, order = v.order, junk = v.junk, version = v.version, done = v.done,
        act = v.act, goNow = v.goNow, age = G.clock() - (v.at or G.clock()), savedAt = G.now()}
end
-- CITY-08g: the saved visit of this character, and whether it still stands for `town`.
local function savedOf()
    local all = savedVisits()
    local s = all and all[G.charKey()]
    return type(s) == 'table' and s or nil
end
local function restoreVisit(town)
    local s = savedOf()
    if not s or s.town ~= town or G.now() - (s.savedAt or 0) > S.VISIT_KEEP then return nil end
    return {town = town, at = G.clock() - (s.age or 0), version = s.version or 1, order = s.order, junk = s.junk,
        done = s.done, act = type(s.act) == 'table' and s.act or nil, goNow = s.goNow, restored = true}
end

-- CITY-08g (11-23, the whole-process review: the house's passes, his vendor and mail skips, "the bank is full", the
-- bank's back-and-forth guard and Go now each kept their own idea of the visit, in memory, ended only by an in-memory
-- "left the town" that a /reload forgot and a flight or hearth from town to town never passed): one visit holds them
-- all. It ends when the town changes (to another town or to none) and when a saved visit is found to be over (another
-- town, or older than S.VISIT_KEEP); then each listener forgets its part. `act` is the actions' table for the visit
-- (NS.Act.visit), kept with it.
S.visitEnd = {}
function S.onVisitEnd(fn) S.visitEnd[#S.visitEnd + 1] = fn end
local function endVisit(old)
    for _, fn in ipairs(S.visitEnd) do pcall(fn, old) end
end
local function bind(v)
    if NS.Act then NS.Act.visit = v and v.act or {} end
    for _, fn in ipairs(S.visitBound or {}) do pcall(fn, v) end
end
S.visitBound = {}
function S.onVisitBound(fn) S.visitBound[#S.visitBound + 1] = fn end

function S.visitFor(town)
    if not town then
        if S.visit then                                             -- he left the town (never the login's unknown place)
            local old = S.visit
            S.visit = nil
            S.saveVisit()
            endVisit(old)
            bind(nil)
        end
        return nil
    end
    if not S.visit or S.visit.town ~= town then
        local old = S.visit
        local v = not old and restoreVisit(town) or nil
        if old then endVisit(old)
        elseif not v and savedOf() then endVisit(savedOf()) end     -- the visit saved before is over
        S.visit = v or {town = town, at = G.clock(), version = 1}
        S.visit.act = S.visit.act or {}
        S.saveVisit()
        bind(S.visit)
    end
    return S.visit
end
if G.on then G.on('PLAYER_LOGOUT', function() pcall(S.saveVisit) end) end      -- a /reload keeps the visit's last state

-- 11-18 ("do your recommendation"): the journey changes only when he finishes a stop: closing a counter's window (the
-- house, the mailbox, the bank, a vendor, a trainer) lets what that stop left behind join it, once.
function S.checkpoint()
    local v = S.visit
    if v and v.order then v.insertUntil = G.clock() + S.CHECKPOINT end
end
-- CITY-08c: a closed window marks its place done for this visit, with the steps it still had (Core/Errands.lua
-- defers what is new there). A vendor's close marks the visit's junk sold too.
local function stepId(s) return table.concat({tostring(s.kind), tostring(s.item), tostring(s.rule)}, '|') end
-- CITY-08i: the window he has open now, as the errands name its stop: {kind, npc}, or nil.
S.WINDOW_KIND = {vendor = 'vendor', bank = 'bank', mailbox = 'mailbox', ['auction house'] = 'house'}
function S.openWindow()
    local A = NS.Act
    local where = A and A.counterOpen and A.counterOpen()
    local kind = where and S.WINDOW_KIND[where]
    if not kind then return nil end
    local npc = kind == 'vendor' and NS.Readers and NS.Readers.npc and NS.Readers.npc() or nil
    return {kind = kind, npc = npc}
end
function S.markDone(keys, junk)
    local v = S.visit
    if not v then return end
    v.done = v.done or {}
    local e = NS.errands
    for _, key in ipairs(keys) do
        local had = {}
        for _, st in ipairs(e and e.stops or {}) do
            if st.key == key or st.key == key .. '#now' then
                -- CITY-08h (11-24): a step put off to the next visit (CITY-08c) is not had here: counted as had, it came
                -- back as new work the moment the window closed (his Stormwind bank: "Take 9" greyed, then "Take 5", "2", "2")
                for _, s in ipairs(st.steps or {}) do if not s.nextVisit then had[stepId(s)] = true end end
            end
        end
        local old = v.done[key]
        if old then for k in pairs(old.had or {}) do had[k] = true end end
        v.done[key] = {at = G.clock(), had = had}
    end
    if junk then
        local had = {}
        for _, st in ipairs(e and e.stops or {}) do
            for _, s in ipairs(st.steps or {}) do if s.kind == 'vendor-sell' and not s.nextVisit then had[stepId(s)] = true end end
        end
        local old = v.done.junk
        if old then for k in pairs(old.had or {}) do had[k] = true end end
        v.done.junk = {at = G.clock(), had = had}
    end
    S.saveVisit()                                                          -- CITY-08f
end
S.merchantNpc = nil
if G.on then
    G.on('MERCHANT_SHOW', function()
        local npc = NS.Readers and NS.Readers.npc and NS.Readers.npc()
        S.merchantNpc = npc
    end)
end
local DONE_KEYS = {
    MAIL_CLOSED = function() return {'mailbox'} end,
    BANKFRAME_CLOSED = function() return {'bank', 'bank#put'} end,
    AUCTION_HOUSE_CLOSED = function() return {'house'} end,
    MERCHANT_CLOSED = function() return S.merchantNpc and {'vendor:' .. S.merchantNpc} or {} end,
}
for _, e in ipairs({'MERCHANT_CLOSED', 'MAIL_CLOSED', 'BANKFRAME_CLOSED', 'AUCTION_HOUSE_CLOSED', 'TRAINER_CLOSED'}) do
    if G.on then G.on(e, function()
        local keys = DONE_KEYS[e]
        if keys then pcall(S.markDone, keys(), e == 'MERCHANT_CLOSED') end
        S.checkpoint()
    end) end
end

-- The stops a new journey order added, named for the chat ("Journey: + Collect your mail").
local function added(old, new, e)
    local had, out = {}, {}
    for _, k in ipairs(old or {}) do had[k] = true end
    local names = {}
    for _, r in ipairs(e and e.rows or {}) do
        if r.stop and not names[r.stop] then names[r.stop] = r.title end
    end
    for _, k in ipairs(new or {}) do
        if not had[k] then out[#out + 1] = tostring(names[k] or k) end
    end
    return out
end

-- QUEST-20b (11-24: "it stays pointed mostly just one spot even though the mobs are in more an area"): an objective's
-- spawn spot he comes within S.SWEEP_REACH of counts as reached for its quest (the errands then lead to the next).
S.SWEEP_REACH = 40          -- yd (ours)
S.visited = {}
function S.sweep(here)
    local e = NS.errands
    for _, r in ipairs(e and e.rows or {}) do
        local q = r.kind == 'quest-obj' and r.steps and r.steps[1] and tonumber(r.steps[1].quest)
        if q and r.spotKey and r.place then
            local d = NS.Pos.distance(here, NS.Arrow and NS.Arrow.locate(r.place) or r.place)
            if d and d <= S.SWEEP_REACH then
                S.visited[q] = S.visited[q] or {}
                S.visited[q][r.spotKey] = true
            end
        end
    end
    return S.visited
end

-- QUEST-07k: the router's loop order for the map he is on (nil: none, or weighed on another map).
-- JOURNEY-01..03: the level plan's header and counts for the errands (the main vein leads), nil without one.
function S.planInfo()
    local LP = NS.LevelPlan
    if not (LP and LP.info) then return nil end
    local ok, info = pcall(LP.info)
    return ok and info or nil
end
function S.loopOrder()
    -- JOURNEY-01, JOURNEY-02: a level plan's order is the main vein's; the router's loop only without one
    local LP = NS.LevelPlan
    if LP and LP.get and LP.get() then
        local ok, o = pcall(LP.order)
        if ok and o then return o end
    end
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    if type(r) ~= 'table' or type(r.order) ~= 'table' then return nil end
    local here = NS.Pos and NS.Pos.read() or {}
    if r.map and here.map and r.map ~= here.map then return nil end
    return r.order
end

-- UI-45b (11-27, Ironforge to Stormwind: reloaded on the flight, the To do led to Redridge and Westfall from over the
-- Burning Steppes; "there were times when the todo at first wasnt' even pointing to stormwind for most of the trip"): on a
-- flight the To do is built from where it lands, the flight master he took it to, read when the flight is taken (kept
-- over a reload); that town's stops as if he stood there, its journey set only once he is on the ground (CITY-08a).
NS.Store.KINDS.flightTo = 'character'     -- UI-45b: {name, map, x, y, at}: where the flight he took last lands
S.FLIGHT_FOR = 3600                       -- s: a flight read longer ago is no guide (ours)
function S.noteFlight(slot)
    local taxiMap = G.call('GetTaxiMapID')
    local x, y = G.call('TaxiNodePosition', slot)
    if not (x and y) and taxiMap then
        for _, node in ipairs(G.call('C_TaxiMap.GetAllTaxiNodes', taxiMap) or {}) do
            local pos = type(node) == 'table' and node.slotIndex == slot and node.position
            if pos then x, y = pos.x, pos.y end
        end
    end
    if not (taxiMap and x and y and NS.store) then return end
    NS.store:set('flightTo', G.charKey(), {name = G.call('TaxiNodeName', slot), map = taxiMap, x = x, y = y, at = G.now()})
    if C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(S.errands) end) end
end
if type(hooksecurefunc) == 'function' and type(_G.TakeTaxiNode) == 'function' then
    hooksecurefunc('TakeTaxiNode', function(slot) pcall(S.noteFlight, slot) end)
end
-- Where the flight he is on lands ({map, x, y, wx, wy, zone, landing}), on its own map (a capital's), else nil.
function S.landing()
    if not (G.flying() and NS.store) then return nil end
    local f = NS.store:get('flightTo', G.charKey())
    if type(f) ~= 'table' or not (f.map and f.x and f.y) or G.now() - (tonumber(f.at) or 0) > S.FLIGHT_FOR then return nil end
    local p = locate({map = f.map, x = f.x, y = f.y})
    if not (p and p.wx) then return nil end
    local out = {map = f.map, x = f.x, y = f.y, wx = p.wx, wy = p.wy, continent = p.continent, zone = f.name, landing = f.name}
    local info = G.call('C_Map.GetMapInfoAtPosition', f.map, f.x, f.y)
    local child = type(info) == 'table' and tonumber(info.mapID)
    if child and child ~= f.map and p.continent then
        local vec = CreateVector2D and CreateVector2D(p.wx, p.wy) or {x = p.wx, y = p.wy}
        local _, pos = G.call('C_Map.GetMapPosFromWorldPos', p.continent, vec, child)
        local x, y
        if type(pos) == 'table' then
            x, y = pos.x, pos.y
            if (not x) and pos.GetXY then x, y = pos:GetXY() end
        end
        if x and y then out.map, out.x, out.y, out.zone = child, x, y, info.name or out.zone end
    end
    return out
end

-- The errands for where he stands now (Core/Errands.lua); rebuilt with each plan and as he walks.
local errandsAt
function S.errands()
    if not NS.plan or not NS.planView then return nil end
    local landing = S.landing()                                                             -- UI-45b
    local here = landing or NS.Pos.read()
    local town, capital = NS.Pos.town(here)
    local visit = (not landing) and S.visitFor(not here.instance and town or nil) or nil
    -- ROUTE-07: choosing and ordering by Shortest Path Forever's real walking yards (the straight line without it)
    -- ROUTE-07 (11-18: its city walks went 781 yd for 68): in a town the straight line
    local inTown = town ~= nil and not here.instance
    local cost = NS.Route and NS.Route.on() and function(a, b) return NS.Route.cost(a, b, a == here, inTown) end or nil
    NS.errands = NS.Errands.build(NS.plan, NS.planView, {char = G.charKey(), here = here, dist = NS.Pos.distance,
        cost = cost, locate = locate, town = town, capitalMap = capital and here.map or nil, instance = here.instance,
        trip = NS.Route and NS.Route.on() and function(p) return NS.Route.seconds(p) end or nil,     -- QUEST-19b
        zone = here.zone, junkKeep = S.junkKeep, firstKeep = S.firstKeep,
        visitOrder = visit and visit.order or nil, visitJunk = visit and visit.junk or nil, visited = S.sweep(here),
        visitInsert = visit and visit.insertUntil and G.clock() <= visit.insertUntil or nil,
        visitDone = visit and visit.done or nil,
        openWindow = S.openWindow(),                                                       -- CITY-08i
        bankMoves = NS.Act and NS.Act.visit and NS.Act.visit.bankMoves or nil,            -- BANK-12a
        keep = NS.Route and NS.Route.keepSteps and NS.Route.keepSteps() or nil,             -- ROUTE-04a
        questOrder = S.loopOrder(),                                                         -- QUEST-07k
        levelPlan = S.planInfo(),                                                           -- JOURNEY-01..03
        pit = NS.PitStop and NS.PitStop.current and NS.PitStop.current() or nil,            -- JOURNEY-05
        craftMode = NS.CraftMode and NS.CraftMode.opts and NS.CraftMode.opts(NS.plan) or nil})   -- JOURNEY-06, 07
    if NS.Together and NS.Together.filter then pcall(NS.Together.filter, NS.errands) end   -- QUEST-13l: theirs
    S.junkKeep = NS.errands and NS.errands.junkKey or nil                   -- the junk vendor stays put
    S.firstKeep = NS.errands and NS.errands.firstKey or nil                 -- UI-42b: the arrow's stop stays first
    -- CITY-08a: the journey is set once the walks are known (or after a few seconds), from this build's own order
    if visit and not visit.order and NS.errands and NS.errands.inTown then
        local R = NS.Route
        local settled = not (R and R.on()) or (R.walksSettled and R.walksSettled()) or G.clock() - visit.at >= S.FREEZE_WAIT
        if settled then
            visit.order, visit.junk = NS.errands.routeOrder or {}, NS.errands.junkKey
            NS.errands.frozen = true
            S.saveVisit()                                                  -- CITY-08f
        end
    elseif visit and visit.order and visit.insertUntil and G.clock() <= visit.insertUntil and NS.errands then
        -- a checkpoint: what joined is kept in the journey, which Shortest Path is sent again (Game/Route.lua R.sync)
        local new = NS.errands.routeOrder or {}
        local plus = added(visit.order, new, NS.errands)
        if #plus > 0 then
            visit.order = new
            visit.version = (visit.version or 1) + 1
            S.saveVisit()                                                  -- CITY-08f
            local say = NS.Companion and NS.Companion.say or G.say
            pcall(say, 'Journey: + ' .. table.concat(plus, ', '))
        end
    end
    if NS.errands then NS.errands.journey = visit and visit.version or nil end
    errandsAt = (not landing) and here or nil                     -- UI-45b: landed, built again from the ground
    for _, fn in ipairs(S.errandListeners) do pcall(fn, NS.errands) end
    return NS.errands
end
S.errandListeners = {}
function S.onErrands(fn) S.errandListeners[#S.errandListeners + 1] = fn end

-- The plan in use, the view it read through, and the facts' version it was built from.
-- MONEY-24a: what this plan sells to vendors, for the next plan's gold while he is in this town. Written
-- only when it moves by 1s or more (or the town changes), at most every 20 s: a plan that keeps what the gold
-- buys sells less, and the two would rebuild each other forever.
S.SALE_STEP, S.SALE_EVERY = 100, 20
local saleAt = 0
function S.noteSales(plan)
    local store, me = NS.store, G.charKey()
    if not store or not plan then return end
    local town = NS.Pos and NS.Pos.town and NS.Pos.town() or nil
    local gold = 0
    if town then
        for _, s in pairs(plan.stacks or {}) do
            if s.stack and s.stack.char == me and (s.stack.place == 'bags' or s.stack.place == 'bank') then
                for _, p in ipairs(s.parts or {}) do
                    if p.fate == 'vendor' then gold = gold + math.max(0, math.floor(tonumber(p.value) or 0)) end
                end
            end
        end
    end
    local old = store:get('saleIncome', me)
    local oldGold, oldTown = type(old) == 'table' and old.gold or 0, type(old) == 'table' and old.town or nil
    if town == oldTown and math.abs(gold - oldGold) < S.SALE_STEP then return end
    if town == oldTown and G.clock() - saleAt < S.SALE_EVERY then return end
    saleAt = G.clock()
    store:set('saleIncome', me, {gold = gold, town = town})
end

-- DATA-18 (11-22: "20 item 765" on his partner's Farm tab): an item the plan names that the game has not loaded is asked
-- for once a session (its name comes from the addon's item list meanwhile, U.itemName; Forever's own items only from
-- the game), at most S.NAMES_PER_PLAN a plan; the reader keeps its info once the game sends it (Q-ITEM-02, Q-ITEM-03).
S.NAMES_PER_PLAN = 40
local namesAsked = {}
function S.askNames(plan)
    local R = NS.Readers
    if not (R and R.readInfo and NS.store and plan) then return 0 end
    local n = 0
    local function ask(item)
        local id = NS.U.itemId(item)
        if id and n < S.NAMES_PER_PLAN and not namesAsked[id] and not NS.store:get('iteminfo', tostring(id)) then
            namesAsked[id], n = true, n + 1
            R.readInfo(id)
        end
    end
    for _, w in ipairs(plan.wants or {}) do for _, it in ipairs(w.items or {}) do ask(it) end end
    for _, r in ipairs(plan.reminders or {}) do if r.item then ask(r.item) end end
    return n
end

local function finish(plan, view, rev)
    NS.plan, NS.planView, NS.planRev = plan, view, rev
    pcall(S.askNames, plan)
    pcall(S.noteSales, plan)
    for _, fn in ipairs(S.listeners) do pcall(fn, plan) end
    local ok, err = pcall(S.errands)
    if not ok then G.say('the errands failed: ' .. tostring(err)) end
end

-- Walking 15 yards or more re-orders the stops (once a second at most).
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(1, function()
        if not NS.plan or G.inCombat() or G.flying() then return end     -- UI-45: nothing re-ordered in flight
        local here = NS.Pos.read()
        local d = errandsAt and NS.Pos.distance(errandsAt, here)
        local unset = S.visit and (not S.visit.order                          -- CITY-08a: the journey waits to be set
            or (S.visit.insertUntil and G.clock() <= S.visit.insertUntil))     -- or a checkpoint is open
        if unset or not errandsAt or (d and d >= 15) or (here.zone ~= errandsAt.zone) then pcall(S.errands) end
    end)
end

-- Build now, all at once (tests, /af commands).
function S.buildNow()
    S.doneStart = G.clock()                                                -- UI-52
    local rev = NS.store:rev()
    local view = NS.store:view()
    local plan = NS.Planner.build(view, G.charKey())
    dirtyAt, firstDirty, co = nil, nil, nil
    finish(plan, view, rev)
    return plan
end

-- The plan for the facts as they are now (a snapshot must pair the two exactly).
function S.current()
    if not NS.plan or NS.planRev ~= NS.store:rev() then return S.buildNow() end
    return NS.plan
end

-- Holds: while any says true the plan is not rebuilt (UI-11: rows hold still while crafting).
S.holds = S.holds or {}
function S.hold(fn) S.holds[#S.holds + 1] = fn end
local function held()
    for _, fn in ipairs(S.holds) do
        local ok, yes = pcall(fn)
        if ok and yes then return true end
    end
    return false
end

function S.step()
    S.heldNow = G.inCombat() or held()                                    -- UI-52a
    if S.heldNow then return end
    local store = NS.store
    if not store then return end
    -- A build in progress always finishes, even when the facts move under it: a change during it
    -- marks one more build (restarting it lost every plan while scores were weighed each frame).
    if not co then
        if not dirtyAt then return end
        local t = G.clock()
        if t - dirtyAt < S.QUIET and t - (firstDirty or t) < S.MAX_WAIT then return end
        -- a read already queued lands first (11-17: a mail collected cleared what was on its way before the
        -- bags were read again, and for a moment the plan saw the Crawler Claws nowhere: "Buy 11" again)
        if NS.Readers and NS.Readers.busy and NS.Readers.busy() and t - (firstDirty or t) < S.READ_WAIT then return end
        dirtyAt, firstDirty = nil, nil
        started()                                                           -- OTHER-14c
        coRev = store:rev()
        coView = store:view()
        coView:hold()                       -- one read of each fact for the whole build (Core/Store.lua)
        local view, char = coView, G.charKey()
        co = coroutine.create(function() return NS.Planner.build(view, char) end)
        coStart = G.clock()
    end
    local start = debugprofilestop and debugprofilestop() or 0
    local budget = G.clock() <= (S.hurryUntil or 0) and S.HURRY_MS or S.BUDGET_MS          -- UI-52
    repeat
        local ok, plan = coroutine.resume(co)
        if not ok then
            co = nil
            coView:release()
            G.say('the plan failed: ' .. tostring(plan))
            return
        end
        if coroutine.status(co) == 'dead' then
            co = nil
            coView:release()
            S.doneStart = coStart                                          -- UI-52: a build begun after his press
            finish(plan, coView, coRev)
            return
        end
    until not debugprofilestop or debugprofilestop() - start >= budget
end

G.frame:SetScript('OnUpdate', function() S.step() end)
