-- ForeverSquire service: Travel (squire/spec/travel.md).
-- Where he is and how far things are: in a town or not, near or not, minutes away, arrived. It reads his position on
-- zone changes and, only while he moves, twice a second (the one repeating timer on the allowed list). Minutes are the
-- quicker of the walk (the straight line at a run, a quarter more for the way, ROUTE-06c) and a flight through the
-- points he knows; boats and teleports come next, so nothing yet across the sea. On a flight it waits (UI-45): the
-- towns flown over are never entered and he stands, for every module, where the flight lands. Out of a town the nearest
-- of a kind goes by the walk Shortest Path works out in the background (ROUTE-07). It also raises the flight-path rows
-- (ROUTE-16) and the hearthstone's (QUEST-24).
local _, FS = ...
local T = FS.module('Travel', {
    job = 'Where you are and how far things are: in a town or not, near or not, minutes away, arrived.',
    saved = {version = 1, limit = 300000},
    settings = {
        {key = 'townYards', default = 150, min = 50, max = 400, step = 10,
         words = 'Yards from a mailbox, bank or auction house that count as in a town'},
        {key = 'nearYards', default = 300, min = 50, max = 1000, step = 25,
         words = 'Yards that count as near, for what is on the way'},
        {key = 'arriveYards', default = 6, min = 3, max = 30, step = 1, words = 'Yards that count as arrived'},
        {key = 'runYards', default = 7, min = 5, max = 14, step = 1, words = 'Yards a second at a run'},
        {key = 'flightYards', default = 500, min = 100, max = 2000, step = 50,
         words = 'Yards from a flight master whose path you lack that make it a row (ROUTE-16)'},
    },
})
T.PATH = 1.25                -- the straight line, a quarter more for the way (ROUTE-06c)
T.MOVED = 25                 -- yards walked before what is near is weighed again
T.EVERY = 0.5                -- seconds between position reads while he moves
T.OWNER = 'ForeverSquire'    -- our name on Shortest Path's searches

local here, weighedAt, inTownNow, ticker, arrivedId
local flying = false         -- UI-45: on a flight path
local flyMemo = {}
local townSpots

local function world(place)
    if not place then return nil end
    if place.wx then return place.continent, place.wx, place.wy end
    return FS.game.toWorld(place.map, place.x, place.y)
end

local function between(c1, x1, y1, c2, x2, y2)
    if not (x1 and x2) or c1 ~= c2 then return nil end
    local dx, dy = x2 - x1, y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

local function yards(place)
    if not (here and here.wx) then return nil end
    local c, wx, wy = world(place)
    return between(here.continent, here.wx, here.wy, c, wx, wy)
end

local function sideOk(side)
    local me = FS.game.side()
    return not side or side == 'AH' or side:find(me, 1, true) ~= nil
end

-- The places that make a town (CITY-05): his side's mailboxes, banks and auction houses, in yards.
local function spots()
    if townSpots then return townSpots end
    townSpots = {}
    local function add(place)
        local c, wx, wy = world(place)
        if wx then townSpots[#townSpots + 1] = {c, wx, wy} end
    end
    for _, p in ipairs(FS.ask('World', 'places', 'mailbox') or {}) do if sideOk(p.side) then add(p) end end
    for _, kind in ipairs({'bank', 'house'}) do
        local list = FS.ask('World', 'spots', kind)                 -- DATA-06: the ones he opened too, NPC or not
        for _, p in ipairs(list or {}) do if p.map and sideOk(p.side) then add(p) end end
        for _, id in ipairs(list and {} or FS.ask('World', 'places', kind) or {}) do
            local n = FS.ask('World', 'npc', id)
            if n and n.map and sideOk(n.side) then add(n) end
        end
    end
    return townSpots
end

-- 11-30 (his kills at Falaath Village's edge: in and out of the town every few seconds): once in a town he leaves it only
-- T.LEAVE_MORE yards past its reach
T.LEAVE_MORE = 30
local function inTown()
    if not here or here.instance or not here.map then return false end
    if FS.game.CAPITALS[here.map] then return true end
    if not here.wx then return false end
    local reach = T:setting('townYards') + (inTownNow and T.LEAVE_MORE or 0)
    for _, s in ipairs(spots()) do
        local d = between(here.continent, here.wx, here.wy, s[1], s[2], s[3])
        if d and d <= reach then return true end
    end
    return false
end

-- What the button is on: the picked row, else the top row.
-- The row he is going to: the one he picked, else the To do's (OTHER-11o: Director's `arrival`, no copy of the list)
local function checkArrival()
    if flying then return end
    local id, owner, key, place = FS.ask('Director', 'arrival')
    if not (id and type(place) == 'table') then return end
    local d = yards(place)
    if d and d <= T:setting('arriveYards') and arrivedId ~= id then
        arrivedId = id
        T:announce('arrived', owner, key, place)
    end
end

-- DATA-21 (11-30): each map he stands on has its box read from the game once a session and kept for the app's journey
-- (its maps Shortest Path has no box for: Zephras Isle).
local boundsRead = {}
local function noteBounds(map)
    if not map or boundsRead[map] then return end
    boundsRead[map] = true
    local s = T:saved()
    local b = s and FS.game.mapBounds(map)
    if b then s.bounds = s.bounds or {}; s.bounds[map] = b end
end

local readAt = -1e9            -- OTHER-11z: when the spot was last read
local function read(force)
    readAt = FS.game.now()
    here = FS.game.position(true)
    if here and here.map then noteBounds(here.map) end
    local was = inTownNow
    inTownNow = inTown()
    local moved = true
    if weighedAt and here and here.wx then
        moved = (between(weighedAt.continent, weighedAt.wx, weighedAt.wy, here.continent, here.wx, here.wy) or 1e9) >= T.MOVED
    end
    if force or was ~= inTownNow or moved then
        weighedAt = here
        T:announce('changed', inTownNow)
    end
    -- 11-29 (his Ashenvale stutter: Bank, Merchant's Favor and Professions planned again every 25 yd, ~200 ms each):
    -- what only cares whether he is in a town listens to 'Travel.town', said only when that changes.
    -- OTHER-11f (11-30 later, "town is extremely choppy"): a sub-zone or a door in a town (ZONE_CHANGED, _INDOORS: the
    -- Trade District, a shop) said it again, and every town planner listening worked itself out again; only a load, a
    -- landing or a real change says it.
    if force == true or was ~= inTownNow then T:announce('town', inTownNow) end
    T:announce('moved')
    checkArrival()
end

-------------------------------------------------------------------------------------------------- on a flight
-- UI-45 (11-17: "when i am flying from flight path to flight path can you turn it like 'off' or on a standby ... i pass
-- too many towns and its constantly sending messages and recalculating"): on a flight path nothing is read, no town is
-- entered or left and nothing is asked of Shortest Path (UI-45a); the compass shows no stop and To do says it waits.
-- UI-45b (11-27, Ironforge to Stormwind, reloaded on the flight: the To do led to Westfall from over the Burning
-- Steppes): he stands, for every module, where the flight lands: the flight master he took it to, read when it is taken
-- and kept over a reload; a flight read over an hour ago is no guide. Landing catches up once.
T.FLIGHT_FOR = 3600          -- seconds a flight's landing stays a guide (ours)
T.FLYING_WORDS = 'On a flight: To do waits until you land'

local function landingOf()
    local s = T:charSaved()
    local f = s and s.flightTo
    if type(f) ~= 'table' or not (f.map and f.x and f.y) then return nil end
    if FS.game.time() - (tonumber(f.at) or 0) > T.FLIGHT_FOR then return nil end
    local c, wx, wy = FS.game.toWorld(f.map, f.x, f.y)
    if not wx then return nil end
    return {map = f.map, x = f.x, y = f.y, continent = c, wx = wx, wy = wy, zone = f.name, landing = f.name}
end

-- The flight he took (his click or ours), while the flight map is still open.
local function noteFlight(slot)
    for _, n in ipairs(FS.game.taxiMapNodes()) do
        if n.slot == slot and n.map and n.x then
            local spot = FS.game.zoneSpot(n.map, n.x, n.y) or n
            local s = T:charSaved()
            if s then s.flightTo = {name = n.name, map = spot.map, x = spot.x, y = spot.y, at = FS.game.time()} end
            T:announce('flightTaken', n.name)
            return n.name
        end
    end
end

local function startFlight()
    if flying or not FS.game.onTaxi() then return end
    flying = true
    if ticker then ticker.stop(); ticker = nil end
    here = landingOf() or FS.game.position(true)
    local wasTown = inTownNow
    inTownNow = inTown()
    weighedAt = here
    T:need('flying', {words = T.FLYING_WORDS, urgency = 'now', wait = 'on a flight',
                      why = 'UI-45: nothing is re-ordered or asked while you fly; the list is for where you land'})
    T:announce('flying', true, here and here.landing)
    T:announce('changed', inTownNow)                 -- built once, for where it lands
    if wasTown ~= inTownNow then T:announce('town', inTownNow) end
end

local function land()
    if not flying then return end
    flying = false
    T:drop('flying')
    T:announce('flying', false)
    read(true)                                       -- catching up once, for the town he is in
end

function T.update(force)
    if flying then
        if FS.game.onTaxi() then return end
        land()
        return
    end
    read(force)
end

-------------------------------------------------------------------------------------------------------- flights
-- The flight paths a character knows: his own reads at the flight master, and what ArthasForever2 recorded (carried).
T.TALK = 10                   -- seconds at a flight master, each end (ours)
T.CANDIDATES = 3              -- known points tried at each end of a trip (ours)
T.FLIGHTS_V = 2               -- ROUTE-16a: ArthasForever2's record read the right way (DISTANT not learned)

local function known()
    local s = T:charSaved()
    if not s then return {} end
    s.known = s.known or {}
    local carried = T:saved() and T:saved().carried
    local mine = carried and carried.flights and carried.flights[FS.game.me()]
    if mine and mine.v and mine.v.known and not s.carriedTaken then
        -- ROUTE-16a (11-24, his record held Everlook at level 22): a record read the old way is not trusted
        if mine.v.v == T.FLIGHTS_V then
            for name, on in pairs(mine.v.known) do if on then s.known[name] = true end end
            s.mapRead = true
        end
        s.carriedTaken = true
        flyMemo = {}
    end
    return s.known
end
local function mapRead() known(); local s = T:charSaved(); return s ~= nil and s.mapRead == true end

local graph
local function network()
    if graph then return graph end
    graph = {nodes = {}, edges = {}}
    for id, n in pairs(FS.ask('Route data', 'nodes') or {}) do
        graph.nodes[id] = {id = id, continent = n[1], wx = n[2], wy = n[3], name = n[4], side = n[5]}
    end
    for _, p in ipairs(FS.ask('Route data', 'paths') or {}) do
        graph.edges[p[1]] = graph.edges[p[1]] or {}
        table.insert(graph.edges[p[1]], {to = p[2], s = p[3]})
    end
    return graph
end

-- Seconds of flying between two known points (Dijkstra over the paths whose both ends he knows), kept until the flight
-- map is read again.
local function flySeconds(from, to, k)
    local memo = flyMemo[from .. '>' .. to]
    if memo ~= nil then return memo or nil end
    local g = network()
    local dist, done = {[from] = 0}, {}
    while true do
        local best, bestD
        for id, d in pairs(dist) do if not done[id] and (not bestD or d < bestD) then best, bestD = id, d end end
        if not best then flyMemo[from .. '>' .. to] = false; return nil end
        if best == to then flyMemo[from .. '>' .. to] = bestD; return bestD end
        done[best] = true
        for _, e in ipairs(g.edges[best] or {}) do
            local n = g.nodes[e.to]
            if n and k[n.name] and not done[e.to] and (not dist[e.to] or bestD + e.s < dist[e.to]) then dist[e.to] = bestD + e.s end
        end
    end
end

local function nearestKnown(continent, wx, wy, k)
    local list = {}
    local me = FS.game.side()
    for id, n in pairs(network().nodes) do
        if k[n.name] and n.continent == continent and (not n.side or n.side == me) then
            list[#list + 1] = {id = id, d = between(continent, wx, wy, n.continent, n.wx, n.wy)}
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    while #list > T.CANDIDATES do table.remove(list) end
    return list
end

-- Minutes by air between two spots: walk to a known point, fly, walk on; nothing when no flight helps or he knows none.
local function flightBetween(c1, x1, y1, c2, x2, y2)
    if not (x1 and x2) or c1 ~= c2 then return nil end
    local k = known()
    local run = T:setting('runYards')
    local best
    for _, a in ipairs(nearestKnown(c1, x1, y1, k)) do
        for _, b in ipairs(nearestKnown(c2, x2, y2, k)) do
            if a.id ~= b.id then
                local fly = flySeconds(a.id, b.id, k)
                if fly then
                    local s = (a.d + b.d) * T.PATH / run + fly + 2 * T.TALK
                    if not best or s < best then best = s end
                end
            end
        end
    end
    return best and best / 60 or nil
end
local function flightMinutes(place)
    if not (here and here.wx) then return nil end
    local c, wx, wy = world(place)
    return flightBetween(here.continent, here.wx, here.wy, c, wx, wy)
end

-- ROUTE-06c: our own minutes between two places (never Shortest Path's): the quicker of the walk and a flight.
function T.minutesBetween(a, b)
    local c1, x1, y1 = world(a)
    local c2, x2, y2 = world(b)
    local d = between(c1, x1, y1, c2, x2, y2)
    local walk = d and d * T.PATH / T:setting('runYards') / 60 or nil
    local fly = flightBetween(c1, x1, y1, c2, x2, y2)
    if walk and fly then return math.min(walk, fly) end
    return walk or fly
end

-- The flight map names the points of the continent he stands on (Q-EVT-13a): CURRENT and REACHABLE are learned, DISTANT
-- is not; a point it does not list (the other continent) is kept. Read on its opening and a beat later (Q-EVT-13).
-- JOURNEY-16a: a point learned now is said (Travel.learned), so a plan's flight path step is done at once
local function readMap()
    local k = known()
    local listed = FS.game.taxiNodes()
    local learned = {}
    for _, n in ipairs(listed) do
        if type(n.name) == 'string' and n.name ~= '' and type(n.type) == 'string' then
            local on = (n.type == 'CURRENT' or n.type == 'REACHABLE') or nil
            if on and not k[n.name] then learned[#learned + 1] = n.name end
            k[n.name] = on
        end
    end
    for _, name in ipairs(learned) do T:announce('learned', name) end
    if #listed > 0 then
        flyMemo = {}
        local s = T:charSaved()
        if s and not s.mapRead then s.mapRead = true end
        T.flightRows()
    end
end

------------------------------------------------------------------------------------- walking yards (ROUTE-07)
-- ROUTE-07 ("Picking the nearest place", 11-18): out of a town the nearest mailbox, bank, house, vendor, repairer and
-- trainer go by the real walk, in a town by the straight line; the yard limits stay straight-line. The walks come from
-- Shortest Path's EstimateWalks: one search from where he stands to the few nearest by the straight line (ROUTE-07b's 4),
-- run under its own frame budget in the background, never one question a candidate (11-27, Find froze 19 s asking every
-- mailbox in the world). From where he stands they are kept until he moves 10 yd; between two fixed places in the saved
-- file, for one build of its walking maps (its NavVersion). Never on a flight (UI-45a), in a fight or inside.
T.WALK_MOVE = 10             -- yd moved before the walks from where he stands are asked again
T.WALK_FEW = 4               -- the nearest by the straight line whose walks are asked (ROUTE-07b's 4)
T.WALK_MAX = 256             -- places a search at most (its own limit)
T.WALK_RETRY = 5             -- seconds before a search it could not start (a fight, loading) is asked again

local walks = {queue = {}, queued = {}}   -- queue: {key ('here' or the from place's), from, targets, seen}

local function placeKey(p)                -- ArthasForever2's walk book's keys: map and 0-1 coordinates
    return string.format('%d:%.4f:%.4f', p.map, (p.x or 0) / 100, (p.y or 0) / 100)
end
local function walkBook()
    local s = T:saved()
    if not s then return nil end
    local nav = FS.game.spfCall('NavVersion') or '?'
    if type(s.walks) ~= 'table' or s.walks.nav ~= nav then
        s.walks = {nav = nav, pairs = {}}
        local old = s.carried and s.carried.walks                       -- ArthasForever2's, for the same maps
        if type(old) == 'table' and old.nav == nav and type(old.pairs) == 'table' then
            for k, v in pairs(old.pairs) do s.walks.pairs[k] = v end
        end
    end
    return s.walks.pairs
end
local function walkOn()
    return not flying and here ~= nil and here.wx ~= nil and not here.instance and FS.game.spf() ~= nil
        and not FS.game.inCombat()
end

local walkFlush
local function wantWalk(key, from, to)
    local q = walks.queued[key]
    if not q then
        q = {key = key, from = from, targets = {}, seen = {}}
        walks.queued[key] = q
        walks.queue[#walks.queue + 1] = q
    end
    local tk = placeKey(to)
    if not q.seen[tk] and #q.targets < T.WALK_MAX then
        q.seen[tk] = true
        q.targets[#q.targets + 1] = to
    end
    walkFlush()
end

-- From where he stands: the walk's yards when known, else the straight line (and the walk is asked for).
function T.walk(place)
    local d = yards(place)
    if not d or inTownNow or not walkOn() then return d end             -- ROUTE-07: in a town the straight line
    local fh = walks.here
    local near = fh and fh.continent == here.continent and ((here.wx - fh.wx) ^ 2 + (here.wy - fh.wy) ^ 2) <= T.WALK_MOVE ^ 2
    if not near then
        walks.here = {wx = here.wx, wy = here.wy, continent = here.continent, costs = {}}
        fh = walks.here
    end
    local y = fh.costs[placeKey(place)]
    if type(y) == 'number' then return y end
    if y == nil then wantWalk('here', nil, place) end
    return d
end

-- Between two fixed places: the walk kept in the saved file, else the straight line (and it is asked for).
function T.walkBetween(a, b)
    local ca, xa, ya = world(a)
    local cb, xb, yb = world(b)
    local d = between(ca, xa, ya, cb, xb, yb)
    if not d or not (a.map and b.map) or not FS.game.spf() then return d end
    local book = walkBook()
    local y = book and book[placeKey(a) .. '>' .. placeKey(b)]
    if type(y) == 'number' then return y end
    if y == nil and not flying then wantWalk(placeKey(a), a, b) end
    return d
end

-- What Shortest Path answered between two fixed places, either way round: yards, false (no walk) or nil (not yet).
function T.walkKnown(a, b)
    if not (a and b and a.map and b.map) then return nil end
    local book = walkBook()
    if not book then return nil end
    local y = book[placeKey(a) .. '>' .. placeKey(b)]
    if y == nil then y = book[placeKey(b) .. '>' .. placeKey(a)] end
    return y
end

-- The nearest of a list: by the straight line in a town, by the walk out of one (the few nearest by the straight line
-- weighed). Returns the place, its straight-line yards (for the yard limits) and its walking yards.
function T.nearest(list)
    local cands = {}
    for _, p in ipairs(list or {}) do
        local d = type(p) == 'table' and p.map and yards(p)
        if d then cands[#cands + 1] = {p = p, d = d} end
    end
    if #cands == 0 then return nil end
    table.sort(cands, function(a, b) return a.d < b.d end)
    local best, bestW = cands[1], nil
    if not inTownNow and walkOn() then
        for i = 1, math.min(T.WALK_FEW, #cands) do
            local w = T.walk(cands[i].p)
            if w and (not bestW or w < bestW) then best, bestW = cands[i], w end
        end
    end
    return best.p, best.d, bestW or best.d
end

local asking                              -- the search under way: {token, q, snap}
local token = 0
local flushQueued = false
walkFlush = function()
    if flushQueued then return end
    flushQueued = true
    T:task(function()
        flushQueued = false
        if asking or not walkOn() then return nil end
        local q = table.remove(walks.queue, 1)
        if not q then return nil end
        walks.queued[q.key] = nil
        local fromHere = q.key == 'here'
        local origin = fromHere and here or q.from
        local c = world(origin)
        local targets = {}
        for _, t in ipairs(q.targets) do if world(t) == c then targets[#targets + 1] = t end end
        local snap = fromHere and walks.here or nil
        if #targets == 0 then return nil end
        token = token + 1
        local cancel, why = FS.game.spfWalks(T.OWNER .. (fromHere and ':walks' or ':between'), targets, token,
                                             (not fromHere) and q.from or nil)
        if cancel then
            asking = {token = token, q = q, targets = targets, snap = snap, from = q.from}
        elseif why == 'combat' or why == 'loading' then
            table.insert(walks.queue, 1, q)
            walks.queued[q.key] = q
            T:after(T.WALK_RETRY, walkFlush, 'walks again')
        else                                                            -- no walk there: the straight line stands
            local book = (not fromHere) and walkBook() or nil
            for _, t in ipairs(targets) do
                if snap then snap.costs[placeKey(t)] = false end
                if book then book[q.key .. '>' .. placeKey(t)] = false end
            end
        end
        return nil
    end, {label = 'walks'})
end

T:listen('Game.spfWalked', function(tok, costs, reason)
    if not (asking and asking.token == tok) then return end
    local a = asking
    asking = nil
    local book = a.from and walkBook() or nil
    for i, t in ipairs(a.targets) do
        local y = costs and costs[i]
        if type(y) ~= 'number' then y = false end
        if a.snap then a.snap.costs[placeKey(t)] = y end
        if book then book[a.q.key .. '>' .. placeKey(t)] = y end
    end
    T:announce('walks', reason)
    if #walks.queue > 0 then walkFlush() end
end)

------------------------------------------------------------------------------- the flight paths (ROUTE-16)
-- ROUTE-16 (11-24: "why not just go get whatever flight path its talking about?"): a flight master of his side whose
-- path he has not learned is a row while he is within 500 yd of it (ours), out of a town too: "Learn the flight path ·
-- Shellei Brondir"; talking to it learns the path. With a level plan in control its own flight path steps lead
-- (JOURNEY-16). A character whose flight map was never read (or read the old way, ROUTE-16a) gets one row in a town with
-- a flight master: "Open the flight map at Thorgrum Borrelson once". A flight master's path is the flight point within
-- 150 yd of it (ArthasForever2's TV.FM_MATCH: QuestieDB's flight masters matched to Shortest Path's points).
T.FM_MATCH = 150

local fms                                    -- his side's flight masters: {{npc, name, map, x, y, node, continent, wx, wy}}
local function flightMasters()
    local side = FS.game.side()
    if fms and fms.side == side then return fms end
    fms = {side = side}
    local nodes = {}
    for _, n in pairs(network().nodes) do
        if n.name and (not n.side or n.side == side) then nodes[#nodes + 1] = n end
    end
    for _, n in ipairs(FS.ask('Quest data', 'serving', 'FLIGHT_MASTER', side) or {}) do
        local c, wx, wy = FS.game.toWorld(n.map, n.x, n.y)
        if wx then
            local best, bd
            for _, node in ipairs(nodes) do
                local d = between(c, wx, wy, node.continent, node.wx, node.wy)
                if d and d <= T.FM_MATCH and (not bd or d < bd) then best, bd = node, d end
            end
            if best then
                fms[#fms + 1] = {npc = n.id, name = n.name, map = n.map, x = n.x, y = n.y, node = best.name,
                                 continent = c, wx = wx, wy = wy}
            end
        end
    end
    return fms
end

-- JOURNEY-16: the flight points the level plan in control learns itself.
local function planNodes()
    local out = {}
    if FS.ask('Director', 'mode') ~= 'Leveling' then return out end
    local j = FS.ask('Leveling', 'journey')
    for _, v in ipairs(type(j) == 'table' and j.visits or {}) do
        for _, st in ipairs(v.steps or {}) do if st.kind == 'learn' and st.node then out[st.node] = true end end
    end
    return out
end

local flightUp = {}
-- ROUTE-01c (12-03, "3. yes" to "Should I build our own flight legs for far trips when Shortest Path is off?"): without
-- Shortest Path a far trip's legs are ours: a walk to the flight master of the known point that makes the trip
-- quickest, the flight (the network's paths between points he knows, Route data), a walk on to the place; only when the
-- flight saves T.FLY_SAVE seconds or more over walking, else nothing (the straight arrow, ROUTE-01a). The legs are
-- Trips' ({mode, text, seconds, from, to}); a point with no flight master of his side known has its world spot.
T.FLY_SAVE = 60
local function fmAt(node)
    for _, fm in ipairs(flightMasters()) do if fm.node == node.name then return fm end end
end
-- ROUTE-28 (12-15): `anyway`, the flight into the place's own zone whatever the straight walk says (Trips weighs it
-- against Shortest Path's own walk): it lands only at a point whose flight master stands on the place's map.
function T.flightPlan(to, anyway)
    if not (here and here.wx and to) or flying then return nil end
    local c, wx, wy = world(to)
    if not wx or c ~= here.continent then return nil end
    local k = known()
    local run = T:setting('runYards')
    local walk = between(here.continent, here.wx, here.wy, c, wx, wy) * T.PATH / run
    local g0 = anyway and network() or nil
    local function lands(b)
        if not anyway then return true end
        local fm = g0.nodes[b.id] and fmAt(g0.nodes[b.id])
        return fm ~= nil and fm.map == to.map
    end
    local best
    for _, a in ipairs(nearestKnown(here.continent, here.wx, here.wy, k)) do
        for _, b in ipairs(nearestKnown(c, wx, wy, k)) do
            if a.id ~= b.id and lands(b) then
                local fly = flySeconds(a.id, b.id, k)
                if fly then
                    local s = (a.d + b.d) * T.PATH / run + fly + 2 * T.TALK
                    if not best or s < best.s then best = {s = s, a = a, b = b, fly = fly} end
                end
            end
        end
    end
    if not best or (not anyway and best.s > walk - T.FLY_SAVE) then return nil end
    local g = network()
    local na, nb = g.nodes[best.a.id], g.nodes[best.b.id]
    local function spot(n)
        local fm = fmAt(n)
        if fm then return {map = fm.map, x = fm.x, y = fm.y, name = fm.name, npc = fm.npc} end
        return {continent = n.continent, wx = n.wx, wy = n.wy, name = n.name}
    end
    local A, B = spot(na), spot(nb)
    return {seconds = best.s, walk = walk, from = na.name, dest = nb.name, legs = {
        {mode = 'walk', text = 'Go to ' .. tostring(A.name) .. ', the flight master', seconds = best.a.d * T.PATH / run, to = A},
        {mode = 'flight', text = 'Fly to ' .. tostring(nb.name), seconds = best.fly, from = A, to = B},
        {mode = 'walk', text = 'On to ' .. tostring(to.name or 'the place'), seconds = best.b.d * T.PATH / run, from = B, to = to},
    }}
end
T:answer('flightPlan', T.flightPlan)

-- JOURNEY-13e (12-13, Party: the plan's "Fly to Thelsamar, Loch Modan, on to Wetlands · Dungar Longdrink" while he stood
-- in Ironforge, so the way was his Hearthstone back to Stormwind: "LIKE TELLing me to go to loch modan, then wetlands is
-- outrageous"; "just get us to the destination"): the flight points of a zone he knows, by their flight masters there
-- (the quest data's, Q-DATA), the one nearest a place first; and the flight master on the map he stands on whose point
-- he knows and that flies to a named point, the nearest one.
local function nodeId(name)
    local me = FS.game.side()
    for id, n in pairs(network().nodes) do
        if n.name == name and (not n.side or n.side == me) then return id end
    end
end
function T.zoneFlights(map, place)
    local k = known()
    local out, seen = {}, {}
    local c, wx, wy
    if place then c, wx, wy = world(place) end
    for _, fm in ipairs(flightMasters()) do
        if fm.map == map and fm.node and k[fm.node] and not seen[fm.node] then
            seen[fm.node] = true
            out[#out + 1] = {node = fm.node, fm = fm, d = wx and between(c, wx, wy, fm.continent, fm.wx, fm.wy) or 0}
        end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    return out
end
T:answer('zoneFlights', T.zoneFlights)
function T.flies(fromName, toName)
    if not (fromName and toName) or fromName == toName then return false end
    local k = known()
    if not (k[fromName] and k[toName]) then return false end
    local a, b = nodeId(fromName), nodeId(toName)
    return a ~= nil and b ~= nil and flySeconds(a, b, k) ~= nil
end
T:answer('flies', T.flies)
function T.flightMasterTo(toName)
    if not (here and here.map and here.wx and toName) or flying then return nil end
    local best, bd
    for _, fm in ipairs(flightMasters()) do
        if fm.map == here.map and fm.node and T.flies(fm.node, toName) then
            local d = between(here.continent, here.wx, here.wy, fm.continent, fm.wx, fm.wy)
            if d and (not bd or d < bd) then best, bd = fm, d end
        end
    end
    return best
end
T:answer('flightMasterTo', T.flightMasterTo)

function T.flightRows()
    local want = {}
    if not flying and here and here.wx and not here.instance then
        local k = known()
        local reach = T:setting('flightYards')
        local function placeOf(fm) return {map = fm.map, x = fm.x, y = fm.y, name = fm.name, npc = fm.npc, kind = 'flight'} end
        if not mapRead() then
            if inTownNow then
                local best, bd
                for _, fm in ipairs(flightMasters()) do
                    local d = between(here.continent, here.wx, here.wy, fm.continent, fm.wx, fm.wy)
                    if d and (fm.map == here.map or d <= reach) and (not bd or d < bd) then best, bd = fm, d end
                end
                if best then
                    want.flightRead = {words = 'Open the flight map at ' .. tostring(best.name) .. ' once', urgency = 'soon',
                        place = placeOf(best), look = 'learn',
                        why = 'Your flight paths are read from a flight master\'s map: once open, the addon knows which you '
                              .. 'have learned (ROUTE-16)'}
                end
            end
        else
            local plan = planNodes()
            for _, fm in ipairs(flightMasters()) do
                if not k[fm.node] and not plan[fm.node] then
                    local d = between(here.continent, here.wx, here.wy, fm.continent, fm.wx, fm.wy)
                    local capital = FS.game.CAPITALS[here.map] and here.map == fm.map
                    if (d and d <= reach) or capital then
                        want['flight:' .. fm.node] = {words = 'Learn the flight path · ' .. tostring(fm.name), urgency = 'way',
                            near = true, place = placeOf(fm), look = 'learn',
                            why = string.format('You have not learned the flight path at %s. Talk to %s to learn it, free: then '
                                .. 'you can fly here from any flight master (ROUTE-16).', fm.node, tostring(fm.name))}
                    end
                end
            end
        end
    end
    for key in pairs(flightUp) do if not want[key] then T:drop(key) end end
    for key, n in pairs(want) do T:need(key, n) end
    flightUp = want
end

-- OTHER-08c (11-23: a flight master that talks first learns the path without the map opening): the game's "New flight
-- path discovered!" while he talks to a flight master marks its point learned (a map read comes first, ROUTE-16a).
local function learnedHere()
    if not mapRead() then return end
    local npc = FS.game.npc()
    if not npc then return end
    for _, fm in ipairs(flightMasters()) do
        if fm.npc == npc then
            local was = known()[fm.node]
            known()[fm.node] = true
            flyMemo = {}
            T.flightRows()
            if not was then T:announce('learned', fm.node) end                              -- JOURNEY-16a
            return
        end
    end
end
T:listen('UI_INFO_MESSAGE', function(a, b) if FS.game.isNewFlightPath(b) or FS.game.isNewFlightPath(a) then learnedHere() end end)
T:listen('CHAT_MSG_SYSTEM', function(msg) if FS.game.isNewFlightPath(msg) then learnedHere() end end)

------------------------------------------------------------------------------------ the hearthstone (QUEST-24)
-- QUEST-24 (11-24: "can you figure out where the best place to set my hearthstone is to make travel faster for all of
-- our objectives?"; "3. yes"): the inn that saves the most on a hearth's trip between where he quests (the journey's
-- next step) and the town of his errands (the bank he has used nearest it, else his side's nearest): a hearth from the
-- field to the inn and on to the town, or from the town to the inn and on to the field, against going that leg. Times
-- are ours (ROUTE-06c, 11-27: Shortest Path is never asked for the Hearthstone's weighing). Candidates: the innkeepers of
-- his side on the field's map and the town's, and the inn he is bound to (its spot recorded when he binds; the game
-- names it). When the best saves 2 min a trip more than his own, a row (On the way: it surfaces as he passes near that
-- inn, never a trip of its own; the blueprint, 11-29) leads there; done when the game says it is set.
T.HEARTH_GAIN = 2            -- minutes a trip more than his own inn (the rule's)
T.HEARTH_SAME = 60           -- yd: the inn he is bound to already (ArthasForever2's)
T.BIND_WAIT = 10             -- seconds the game's question is ours to answer after our pick (ours)

local function mapName(map)
    local names = FS.ask('Quest data', 'mapNames')
    return (names and names[map]) or FS.game.mapName and FS.game.mapName(map) or nil
end

local function bindPlace()
    local name = FS.game.bindLocation()
    local s = T:charSaved()
    local rec = s and s.bind
    if not rec then
        local carried = T:saved() and T:saved().carried
        local c = carried and carried.hearthBind and carried.hearthBind[FS.game.me()]
        local v = c and c.v
        if type(v) == 'table' and v.place and v.place.map then
            rec = {name = v.name, place = {map = v.place.map, x = v.place.x * 100, y = v.place.y * 100}, at = v.at}
            if s then s.bind = rec end
        end
    end
    if rec and rec.name == name then return name, rec.place end
    return name, nil
end

local function fieldOf()
    local q = FS.ask('Leveling', 'questPlace')                                               -- QUEST-24d
    if type(q) == 'table' and q.map and q.x then return q, mapName(q.map) end
    local st = FS.ask('Leveling', 'nextStep')
    local p = type(st) == 'table' and st.place
    if p and p.map and p.x then return p, mapName(p.map) end
    return nil
end

local function townOf(field)
    local c, wx, wy = world(field)
    local best, bd
    local function try(p)
        local pc, px, py = world(p)
        local d = between(c, wx, wy, pc, px, py)
        if d and (not bd or d < bd) then best, bd = p, d end
    end
    for _, p in pairs((T:saved() or {}).banks or {}) do try(p) end
    if not best then
        for _, id in ipairs(FS.ask('World', 'places', 'bank') or {}) do
            local n = FS.ask('World', 'npc', id)
            if n and n.map and sideOk(n.side) then try({map = n.map, x = n.x, y = n.y}) end
        end
    end
    return best, best and mapName(best.map) or nil
end

-- What a hearth to an inn saves a trip, in minutes (field -> inn -> town against field -> town, or town -> inn ->
-- field against town -> field; one hearth a trip).
local function saves(inn, legs, field, town)
    local tIT, tIF = T.minutesBetween(inn, town), T.minutesBetween(inn, field)
    local a = tIT and legs.ft and (legs.ft - tIT) or 0
    local b = tIF and legs.tf and (legs.tf - tIF) or 0
    return math.max(0, a, b)
end

local inns                                   -- his side's innkeepers (QuestieDB), found once
function T.weighHearth()
    local s = T:charSaved()
    if not s or flying or FS.game.inCombat() then return 'later' end
    local field, fieldName = fieldOf()
    local town, townName = field and townOf(field)
    if not (field and town) then s.hearth = nil; T:drop('hearth'); return field and 'no town' or 'no field' end
    local legs = {ft = T.minutesBetween(field, town), tf = T.minutesBetween(town, field)}
    local maps = {[field.map] = true, [town.map] = true}
    local best, bestS
    local side = FS.game.side()
    if not (inns and inns.side == side) then inns = {side = side, list = FS.ask('Quest data', 'serving', 'INNKEEPER', side) or {}} end
    for _, n in ipairs(inns.list) do
        if maps[n.map] then
            local sv = saves(n, legs, field, town)
            if not bestS or sv > bestS then best, bestS = n, sv end
        end
    end
    local bindName, bind = bindPlace()
    local bindSaves = bind and saves(bind, legs, field, town) or 0
    local out = {bind = bindName, bindSaves = math.floor(bindSaves + 0.5), fieldName = fieldName, townName = townName,
                 at = FS.game.time()}
    if best then
        out.best = {npc = best.id, name = best.name, zone = mapName(best.map), saves = math.floor(bestS + 0.5),
                    place = {map = best.map, x = best.x, y = best.y}}
        local cb, xb, yb = world(best)
        local same = bind and between(cb, xb, yb, world(bind))
        -- his bind's spot not recorded yet: the game's name for it being the inn's city (a capital's) is that inn (ours)
        if not bind and bindName and out.best.zone and bindName == out.best.zone then same = 0 end
        out.gain = (same and same <= T.HEARTH_SAME) and 0 or math.floor(bestS - bindSaves + 0.5)
    end
    s.hearth = out
    local b = out.best
    if b and (out.gain or 0) >= T.HEARTH_GAIN then
        T:need('hearth', {words = 'Set your hearthstone at ' .. tostring(b.name) .. (b.zone and (' · ' .. b.zone) or '')
                              .. ' (saves about ' .. b.saves .. ' min a trip)',
            urgency = 'way', look = 'inn',             -- on the way: shown as he passes near the inn, never a trip of its own
            place = {map = b.place.map, x = b.place.x, y = b.place.y, name = b.name, npc = b.npc, kind = 'inn'},
            why = 'Between ' .. tostring(fieldName or 'where you quest') .. ' and ' .. tostring(townName or 'town')
                .. ', a hearth there saves about ' .. b.saves .. ' min a trip; yours (' .. tostring(bindName or '?')
                .. ') saves ' .. out.bindSaves .. '. Talk to the innkeeper and make it your home (QUEST-24).'})
    else
        T:drop('hearth')
    end
    return 'done'
end

local weighQueued = false
local function weighSoon(delay)
    if weighQueued then return end
    weighQueued = true
    T:after(delay or 5, function() weighQueued = false; T.weighHearth() end, 'hearth')
end

-- QUEST-24a (11-24: "automatically set my inn when i speak to the innkeeper if its asking me to change it ok"): at the
-- innkeeper the row names, the gossip's binder option is picked and the game's question answered yes. Never with Shift
-- held, in the gamepad style (OTHER-14f) or in a fight.
local bindAsked
local function guards()
    return not (FS.game.shiftDown() or FS.game.inCombat() or FS.game.gamepad())
end
-- QUEST-24c (12-02, Ironforge: "you had me go sell junk at an innkeeper and it automatically bound me to the inn here ...
-- there was no step to do this ... it should not do this unless the plan calls for it"): only while the hearth's row is
-- the way he goes (the To do leads it, or he picked it), never because he talks to that innkeeper for something else
local function wantedInn(npc)
    local h = T:charSaved() and T:charSaved().hearth
    if not (type(h) == 'table' and h.best and (h.gain or 0) >= T.HEARTH_GAIN and npc ~= nil
            and tonumber(h.best.npc) == tonumber(npc)) then
        return false
    end
    local lead = FS.ask('Director', 'leading')
    return type(lead) == 'table' and lead.owner == T.name and lead.key == 'hearth'
end
function T.pickBinder()
    if not guards() or not wantedInn(FS.game.npc()) then return false end
    local home = FS.game.homeWord()
    for _, o in ipairs(FS.game.gossipOptions()) do
        local text = tostring(o.name or ''):upper()
        if o.type == 'binder' or ((o.icon == 132052 or o.icon == 136458) and home ~= '' and text:find(home, 1, true)) then
            bindAsked = FS.game.now()
            FS.game.selectGossipOption(o)
            return true
        end
    end
    return false
end
T:listen('GOSSIP_SHOW', function() T.pickBinder() end)
T:listen('CONFIRM_BINDER', function()
    if not (bindAsked and FS.game.now() - bindAsked <= T.BIND_WAIT) or not guards() then return end
    bindAsked = nil
    T:after(0, function() if guards() then FS.game.confirmBinder() end end, 'bind')
end)
T:listen('HEARTHSTONE_BOUND', function()
    local s = T:charSaved()
    local name = FS.game.bindLocation()
    local p = FS.game.position(true)
    if s and name and p and p.map and p.x then s.bind = {name = name, place = {map = p.map, x = p.x, y = p.y}, at = FS.game.time()} end
    weighSoon(2)
end)
-- the town of his errands: the banks he has used
T.BANKS = 30
T:listen('BANKFRAME_OPENED', function()
    local p = here
    local s = T:saved()
    if not (s and p and p.map and p.x) or flying then return end
    s.banks = s.banks or {}
    local key = string.format('%d:%d:%d', p.map, math.floor(p.x), math.floor(p.y))
    if not s.banks[key] then
        local n = 0
        for _ in pairs(s.banks) do n = n + 1 end
        if n >= T.BANKS then s.banks = {} end
        s.banks[key] = {map = p.map, x = p.x, y = p.y}
    end
end)
for _, e in ipairs({'ZONE_CHANGED_NEW_AREA', 'PLAYER_LEVEL_UP'}) do T:listen(e, function() weighSoon(10) end) end

------------------------------------------------------------------------------------------------------ the module
T.def.init = function(m)
    local b = m:imported()                          -- ArthasForever2's flight paths, walks, flight prices, hearth
    if b then m:saved().carried = b end
    FS.game.watchTaxi()                             -- UI-45b: the flight he takes, his click or ours
end

T:listen('TAXIMAP_OPENED', function()
    readMap()
    T:after(0.5, readMap, 'flight map')
end)
T:listen('Game.taxiTaken', function(slot)
    noteFlight(slot)
    T:after(1, startFlight, 'taking off')
end)
T:listen('PLAYER_CONTROL_LOST', function() T:after(0.5, startFlight, 'on a flight?') end)
T:listen('PLAYER_CONTROL_GAINED', function() T:after(0.5, function() if flying and not FS.game.onTaxi() then land() end end, 'landed') end)

T:answer('knows', function(name) return known()[name] == true end)
T:answer('mapRead', mapRead)
T:answer('here', function()
    if not here then return nil end
    local out = {}
    for k, v in pairs(here) do out[k] = v end
    return out
end)
-- Nothing while there is no position yet (the Director then goes by the game's rest state).
T:answer('inTown', function() if here == nil then return nil end return inTownNow == true end)
T:answer('flying', function() return flying end)
T:answer('yards', yards)
-- JOURNEY-08a: the straight yards between two places (nil on two continents): the same on both party copies
T:answer('apart', function(a, b)
    if not (a and b) then return nil end
    local c1, x1, y1 = world(a)
    local c2, x2, y2 = world(b)
    return between(c1, x1, y1, c2, x2, y2)
end)
T:answer('near', function(place) local d = yards(place); return d ~= nil and d <= T:setting('nearYards') end)
T:answer('walk', T.walk)
T:answer('walkBetween', T.walkBetween)
T:answer('walkKnown', T.walkKnown)
T:answer('nearest', T.nearest)
T:answer('minutesBetween', T.minutesBetween)
-- QUEST-32d: yards of a straight line as minutes on foot (the way's quarter more, his run)
T:answer('walkMinutes', function(yd) return tonumber(yd) and yd * T.PATH / T:setting('runYards') / 60 or nil end)
-- JOURNEY-13c: the spot his Hearthstone takes him to (the inn he bound at, recorded then) and the game's name for it.
T:answer('bindPlace', function() local name, place = bindPlace(); return place, name end)
-- The quicker of walking and flying (boats and teleports next).
T:answer('minutes', function(place)
    local d = yards(place)
    local walk = d and d * T.PATH / T:setting('runYards') / 60 or nil
    local fly = flightMinutes(place)
    if walk and fly then return math.min(walk, fly) end
    return walk or fly
end)
-- Which way a place lies: radians from north toward west, as the game's facing counts (Q-MAP-05), and its yards.
-- `fresh` (the compass, each frame while he moves): from where the game puts him this frame, not the last read.
-- Nothing on a flight (UI-45: the arrow hides).
T:answer('bearing', function(place, fresh)
    if flying then return nil end
    local h = here
    if fresh then
        local p = FS.game.position()
        if p and p.wx then h = p end
    end
    if not (h and h.wx) then return nil end
    local c, wx, wy = world(place)
    if not wx or c ~= h.continent then return nil end
    local dx, dy = wx - h.wx, wy - h.wy
    return math.atan2(dy, dx), math.sqrt(dx * dx + dy * dy)
end)
T:answer('flightMasters', function() return flightMasters() end)
T:answer('debug', function()
    local s = T:charSaved() or {}
    local n = 0
    for _ in pairs(walks.here and walks.here.costs or {}) do n = n + 1 end
    return {here = here and {map = here.map, x = here.x, y = here.y, instance = here.instance, landing = here.landing},
            inTown = inTownNow, moving = ticker ~= nil, townSpots = townSpots and #townSpots or 0, flying = flying,
            bounds = (function() local o = {} for m in pairs((T:saved() or {}).bounds or {}) do o[#o + 1] = m end
                table.sort(o) return o end)(),
            flightTo = s.flightTo, mapRead = s.mapRead, walksHere = n, walksQueued = #walks.queue, walking = asking ~= nil,
            hearth = s.hearth, bind = s.bind, flightRows = (function() local o = {} for k in pairs(flightUp) do o[#o + 1] = k end
                table.sort(o) return o end)()}
end)

for _, e in ipairs({'ZONE_CHANGED_NEW_AREA', 'ZONE_CHANGED', 'ZONE_CHANGED_INDOORS'}) do
    T:listen(e, function() T.update('zone') end)                -- OTHER-11f: weighed again, the town said only on a change
end
-- A loading screen: on a flight already (a reload in the air), it waits from here.
T:listen('PLAYER_ENTERING_WORLD', function()
    if FS.game.onTaxi() then startFlight() else T.update(true) end
end)
-- ROUTE-01b (11-30): once per account, Shortest Path keeps to the roads as much as it can (his "4b"); a change he makes
-- after it stands.
T.SPF_ROAD_DETOUR = 200
T:listen('Core.ready', function()
    local s = T:saved()
    if not s or s.spfRoads then return end
    local was = FS.game.spfRoads(T.SPF_ROAD_DETOUR)
    if was then
        s.spfRoads = {at = FS.game.time(), was = was}
        FS.game.say(string.format('Shortest Path: follow roads on, road detour %d%% (its most; was %s%%), so it keeps to '
            .. 'the roads where it knows them (ROUTE-01b).', T.SPF_ROAD_DETOUR, tostring(was.roadDetour or 50)))
    end
end)
T:listen('Core.ready', function()
    if FS.game.onTaxi() then startFlight() else T.update(true) end
    T.flightRows()
    weighSoon(4)
end)
T:listen('PLAYER_STARTED_MOVING', function()
    if flying then return end
    if not ticker then ticker = T:every(T.EVERY, function() T.update() end, 'moving') end
end)
-- OTHER-11z (12-05, Lenna's debug: her game says "started moving" and "stopped moving" in one frame 50 to 75 times a
-- second, standing or following, and each stop read her spot and told a dozen modules she moved): a stop reads the spot
-- at most every T.EVERY; one inside it is read when the time is up, so the last spot is always read.
local stopLater = false
T:listen('PLAYER_STOPPED_MOVING', function()
    if ticker then ticker.stop(); ticker = nil end
    local wait = readAt + T.EVERY - FS.game.now()
    if wait <= 0 then T.update(); return end
    if stopLater then return end
    stopLater = true
    T:after(wait, function()
        stopLater = false
        if not ticker then T.update() end
    end, 'stopped')
end)
T:listen('Travel.changed', function() T.flightRows() end)
T:listen('Director.mode', function() T.flightRows() end)
-- A new pick or top row may already be where he stands.
T:listen('Director.list', function() arrivedId = nil; checkArrival() end)
-- DATA-06: a mailbox, bank or house he opened (or forgot with /fsnothere, DATA-08) makes or unmakes a town at once.
T:listen('World.places', function() townSpots = nil; if here then T.update(true) end end)
