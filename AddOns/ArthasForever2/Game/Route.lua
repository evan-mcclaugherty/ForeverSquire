-- Route: Shortest Path Forever, another author's addon (ROUTE-01..13; 11-18: "i just installed shortest path
-- forever... can you integrate with this and use for stuff like where to farm, vendors, anything at all?"), kept for
-- the far trips since its city walks went wrong ("it really does well out in the open just not in cities and towns").
-- Optional: without it, or with its API under version 2, nothing here answers and the companion keeps its own
-- arrow, yards and minutes (ROUTE-01). Its public API (ShortestPathForever.API, Core/API.lua there) takes places
-- as the client's map id and 0-1 x, y, as ours are.
--   * R.far(place): whether a trip there is Shortest Path's (far, outside this town) or ours (ROUTE-12);
--   * R.auto(row) / R.go(row) / R.goPlace(place, title): a far trip by his farm pick, his click or a pin (ROUTE-02);
--   * R.walkCheck(errands): at a picked farm spot, our waypoints round its circuit, lap after lap (ROUTE-09);
--   * R.townLead(row, errands): in his town a click's waypoint comes off once its place is done (ROUTE-03a);
--   * R.sync(errands): a row's trip ends once the row is done (ROUTE-04);
--   * R.guide(): what our arrow shows: its next bend, the yards along its path and its step (ROUTE-05);
--   * R.hearthRow(): the big button's Hearthstone when that is the quickest step (ROUTE-05a);
--   * R.seconds(place): real travel time from where he stands, one asked a frame (ROUTE-06);
--   * R.cost(a, b): real walking yards for choosing places out of town (ROUTE-07).
local _, NS = ...
local G = NS.Game
local R = {}
NS.Route = R

R.OWNER = 'ArthasForever2'     -- our name on its routes (its API's owner)
R.MOVE = 100                   -- yards: a travel time is asked again once he has moved this far (ROUTE-06, ours)
R.AGE = 60                     -- seconds: or once it is this old (ours)
R.RETRY = 5                    -- seconds before a question it could not answer ("combat", "loading") is asked again
R.KEEP = 400                   -- travel times remembered at most (the rest are forgotten, ours)
R.GUIDE_EVERY = 0.25           -- seconds between two reads of its guidance while he moves (its own arrow is off)
R.GUIDE_IDLE = 2               -- and while he stands still
R.HERE_MOVE = 10               -- yards: walking costs from where he stands are asked again once he moved this far
R.WALK_REBUILD = 2             -- seconds: the errands are rebuilt with new walking costs at most this often
R.HEARTHSTONE = 6948
R.NEAR = 500                   -- ROUTE-12: yards: nearer than this (or in his town) a trip is ours (ours, adjustable)
R.ARRIVE = 25                  -- yards: a pin's place is reached this near (ROUTE-04, 11-26: "maybe like 25 yards can
                               -- count it as visited"; was 10)
R.NO_WAY = 12                  -- UI-14b: seconds a trip of ours may show no way before our straight arrow leads (ours)
R.SLOW_ASK = 250               -- ROUTE-06a: ms: an answer this slow holds the next question (ours)
R.SLOW_WAIT = 10               -- seconds it holds it (ours)
R.NEVER_AGAIN = 2000           -- ROUTE-06b: ms: an answer this slow is not asked again this session (ours)

-- Our stop kinds as its map icons (UI/Looks.lua there: vendor, trainer, innkeeper, flightmaster, ...).
R.KINDS = {vendor = 'vendor', trainer = 'trainer', inn = 'innkeeper', innkeeper = 'innkeeper', flight = 'flightmaster'}

local S = {times = {}, count = 0, queue = {}, queued = {}, follow = false, sig = nil, waitUntil = 0,
    walkQueue = {}, walkQueued = {}, fromHere = {costs = {}}, slowPlaces = {}}          -- ROUTE-06b: slowPlaces
R.state = S
-- UI-47 (11-23, the whole-process review): a trip of ours over a /reload: the row he clicked it for stays with it
-- (ROUTE-04a), one he ended is not sent again by itself (autoKey), a circuit he stopped stays stopped (walkOff), and the
-- guide's route is still given back (handBack). `follow` is ours again only while Shortest Path still runs our route
-- (R.ours asks it).
NS.keepers = NS.keepers or {}
NS.keepers[#NS.keepers + 1] = {key = 'route',
    save = function() return {follow = S.follow, clicked = S.clicked, keep = S.keep, autoKey = S.autoKey, walkOff = S.walkOff,
        handBack = S.handBack, dest = S.dest, hold = S.hold} end,
    load = function(t)
        for _, k in ipairs({'clicked', 'keep', 'autoKey', 'walkOff', 'handBack', 'dest', 'hold'}) do
            if S[k] == nil then S[k] = t[k] end
        end
        if t.follow and not S.follow then S.follow = true end
    end}

local function api()
    local spf = rawget(_G, 'ShortestPathForever')
    local a = type(spf) == 'table' and spf.API or nil
    if type(a) == 'table' and (tonumber(a.version) or 0) >= 2 then return a end
    return nil
end
R.api = api

-- ROUTE-01: whether it is there to use.
function R.on() return api() ~= nil end
-- ROUTE-01b (11-25: "My trip to westfall is not using shortest route": its "Enable journeys" off, every trip refused):
-- whether it takes trips at all; off, every trip is ours, as without it, said once a session.
function R.journeysOn()
    local db = rawget(_G, 'ShortestPathForeverDB')
    return not (type(db) == 'table' and db.journey == false)
end
function R.canRoute()
    if not R.on() then return false end
    if R.journeysOn() then return true end
    if not R.saidJourneys then
        R.saidJourneys = true
        G.say('Shortest Path\'s journeys are switched off, so far trips point straight at the place. To route them: '
            .. '/path, Guidance page, tick "Enable journeys".')
    end
    return false
end
R.REFUSED_WAIT = 30         -- seconds before a refused trip is asked again (ROUTE-01b, ours)

-- Its calls, each guarded: an error in another addon never stops ours (and no table made: our arrow asks ten
-- times a second, Q-UI-07).
local function answer(ok, ...)
    if not ok then return nil end
    return ...
end
local function call(name, ...)
    local a = api()
    local f = a and a[name]
    if type(f) ~= 'function' then return nil end
    if G.acts(name) then G.trace('ShortestPath.' .. name, (...)) end                     -- OTHER-14l
    return answer(pcall(f, ...))
end
R.call = call

-- ROUTE-15 (11-22, Ashgrove off the Deeprun Tram into Ironforge on Shortest Path's trip to his shaman trainer: "it started
-- flip flopping waypoints and i lost the shortest path route"; the report had only the state at its end): each change
-- of who leads (sent, handed over, paused again, lost, cancelled, ours on or off) is kept with where he stood (a
-- read-out, Send debug shows the last 30).
function R.note(what, why)
    if not (NS.store and NS.store.append) then return end
    local p = NS.Pos and NS.Pos.read() or {}
    pcall(NS.store.append, NS.store, 'route', {char = G.charKey(), what = tostring(what), why = why and tostring(why) or nil,
        zone = p.zone, sub = p.sub, map = p.map, instance = p.instance,
        guided = call('Active') == true or nil, ours = (S.follow and call('CurrentStop', R.OWNER) ~= nil) or nil})
end

local keys = setmetatable({}, {__mode = 'k'})          -- a place table's key, made once (no string a draw)
local function placeKey(p)
    local k = keys[p]
    if k and k[1] == p.map and k[2] == p.x and k[3] == p.y then return k[4] end
    local s = string.format('%d:%.4f:%.4f', p.map, p.x, p.y)
    keys[p] = {p.map, p.x, p.y, s}
    return s
end
R.placeKey = placeKey

local function located(p)
    return NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(p) or p
end

local function redraw()
    if NS.Arrow then NS.Arrow.state.dirty = true end
end

---------------------------------------------------------------------------------------------------
-- The worker: one question to it a frame (its author: "at most one uncached call per frame"), never in combat.

local worker
local function wake()
    if not worker then
        worker = CreateFrame('Frame')
        if worker.Show then worker:Show() end
    end
    worker:SetScript('OnUpdate', function() R.work() end)
end
local function sleep()
    if worker then worker:SetScript('OnUpdate', nil) end
end

---------------------------------------------------------------------------------------------------
-- ROUTE-06: travel times.

function R.ask(k, place)
    if S.queued[k] then return end
    S.queued[k] = place
    S.queue[#S.queue + 1] = k
    wake()
end

-- Seconds of real travel from where he stands to a place {map, x, y (0-1)}: the last answer while it is fresh
-- (he is within R.MOVE yd of where it was asked, under R.AGE s ago), else it is asked again and the last answer
-- stands meanwhile; nil when none is known yet (or he is on another continent than when it was asked), false
-- when it found no way. ROUTE-07a: `here` (Find's ranking) takes only an answer asked within R.MOVE yd of where he
-- stands now: one asked elsewhere is the time from there.
-- noAsk (ROUTE-07b): the answer as known, never a new question.
-- ROUTE-06c (11-27: "why is shortest path so integrates with every single thing we do?"; "2. yes"): our own travel
-- time: the straight line at a run, a quarter more for the way, on his continent (nil across the sea: Find's boat legs);
-- the trip Shortest Path guides to that place now: its own time left. Shortest Path is never asked for one.
R.DETOUR = 1.25
R.TRIP_SAME = 40               -- yd: the trip's place and this one are the same place (ours)
function R.tripLeft(p)
    if not (S.follow and S.dest and p and p.wx) then return nil end
    local d = NS.Pos.distance(located({map = S.dest.map, x = S.dest.x, y = S.dest.y}), p)
    if not (d and d <= R.TRIP_SAME) then return nil end
    local t = G.clock()
    if S.leftAt and t - S.leftAt < 1 then return S.left end
    S.leftAt = t
    local j = call('Journey')
    S.left = (type(j) == 'table' and not R.pinTrip(j) and tonumber(j.secondsLeft)) or nil
    return S.left
end
function R.straightSeconds(a, b)
    local d = NS.Pos and NS.Pos.distance(a, b)
    if not d then return nil end
    return d * R.DETOUR / ((NS.Arrow and NS.Arrow.YARDS_PER_SEC) or 7)
end
function R.seconds(place, here, noAsk)
    if not (place and place.map and place.x and place.y) then return nil end
    local p = located(place)
    local left = R.tripLeft(p)
    if left then return left end
    return R.straightSeconds(NS.Pos and NS.Pos.read() or {}, p)
end

-- Minutes of real travel to a place, or nil (unknown yet, or no Shortest Path).
function R.minutes(place)
    local s = R.seconds(place)
    if type(s) == 'number' then return s / 60 end
    return nil
end

-- QUEST-24: seconds of real travel between two places {map, x, y (0-1)}, asked like the rest (one a tick, never in a
-- fight); nil until answered, false when no way was found. Answers stand R.BETWEEN_AGE.
R.BETWEEN_AGE = 1800
S.between = {}
function R.between(a, b)                                                        -- ROUTE-06c: our own, never asked
    if not (a and b and a.map and a.x and a.y and b.map and b.x and b.y) then return nil end
    return R.straightSeconds(located(a), located(b))
end

local function estimateOne()
    local here = NS.Pos and NS.Pos.read() or {}
    local k = table.remove(S.queue, 1)
    local place = k and S.queued[k]
    if not place then if k then S.queued[k] = nil end return true end
    if place.from then                                                       -- QUEST-24: from another place
        S.queued[k] = nil
        local f = place.from
        local s, why = call('Estimate', f.map, f.x, f.y, place.map, place.x, place.y)
        if s == nil and (why == 'combat' or why == 'loading') then
            S.waitUntil = G.clock() + R.RETRY
            R.ask(k, place)
            return true
        end
        S.between[k] = {s = type(s) == 'number' and s or false, at = G.clock()}
        return true
    end
    if not (here.map and here.x and here.y) then table.insert(S.queue, 1, k); return false end   -- an instance
    S.queued[k] = nil
    local s, why = call('Estimate', here.map, here.x, here.y, place.map, place.x, place.y)
    if s == nil and (why == 'combat' or why == 'loading') then
        S.waitUntil = G.clock() + R.RETRY
        R.ask(k, place)
        return true
    end
    if not S.times[k] then
        S.count = S.count + 1
        if S.count > R.KEEP then S.times, S.count = {}, 1 end
    end
    S.times[k] = {s = type(s) == 'number' and s or false, at = G.clock(), wx = here.wx, wy = here.wy,
        continent = here.continent}
    redraw()
    return true
end

---------------------------------------------------------------------------------------------------
-- ROUTE-07: walking yards, from its EstimateWalks (one search from one place to up to 256 on its continent, run
-- under its own frame budget, one at a time). Between two fixed places (a bank and a vendor) the yards never change
-- for one build of its walking maps: kept in the saved file by its NavVersion. From where he stands: kept while he is
-- within R.HERE_MOVE yd of where they were asked.

local function walkBook()
    local db = NS.store and NS.store.db
    if not db then return nil end
    local nav = call('NavVersion') or '?'
    if type(db.walks) ~= 'table' or db.walks.nav ~= nav then db.walks = {nav = nav, pairs = {}} end
    return db.walks.pairs
end

-- A search wanted: from a place (or from where he stands) to a target.
local wantWalk
-- QUEST-07j (11-25: "time to run, get there, get back?"): what Shortest Path has answered between two places, never asked
-- here (nil: not known yet).
function R.walkKnown(a, b)
    local book = walkBook()
    local y = book and book[placeKey(a) .. '>' .. placeKey(b)]
    return type(y) == 'number' and y or nil
end
function R.betweenKnown(a, b)
    local t = S.between['from:' .. placeKey(a) .. '>' .. placeKey(b)]
    if t and G.clock() - t.at <= R.BETWEEN_AGE and type(t.s) == 'number' then return t.s end
    return nil
end
-- QUEST-07l: one leg of the quest loop asked of it: a walk on one map, else its travel time between the two.
function R.askLeg(a, b)
    if not (R.on() and a and b and a.map and a.x and a.y and b.map and b.x and b.y) then return end
    if a.map == b.map then
        local book = walkBook()
        if book and book[placeKey(a) .. '>' .. placeKey(b)] == nil then
            wantWalk(placeKey(a), {map = a.map, x = a.x, y = a.y}, {map = b.map, x = b.x, y = b.y})
        end
    end                                                                       -- ROUTE-06c: another map: never asked
end
wantWalk = function(fromKey, from, to)
    local q = S.walkQueued[fromKey]
    if not q then
        q = {key = fromKey, from = from, targets = {}, seen = {}}
        S.walkQueued[fromKey] = q
        S.walkQueue[#S.walkQueue + 1] = q
    end
    local tk = placeKey(to)
    if not q.seen[tk] and #q.targets < 256 then
        q.seen[tk] = true
        q.targets[#q.targets + 1] = {map = to.map, x = to.x, y = to.y}
    end
    wake()
end

local function rebuildSoon()
    local now = G.clock()
    if S.rebuildAt and now - S.rebuildAt < R.WALK_REBUILD then
        S.rebuildDue = true
        return
    end
    S.rebuildAt, S.rebuildDue = now, nil
    if NS.Sched and NS.Sched.errands then pcall(NS.Sched.errands) end
end

local function walkOne()
    if S.walking then return false end
    local q = table.remove(S.walkQueue, 1)
    if not q then return false end
    S.walkQueued[q.key] = nil
    local here = q.key == 'here'
    local from = here and (NS.Pos and NS.Pos.read() or {}) or q.from
    if not (from and from.map and from.x and from.y) then return true end
    local snapshot = here and {wx = from.wx, wy = from.wy, continent = from.continent} or nil
    local targets = q.targets
    local cancel, why = call('EstimateWalks', R.OWNER .. ':walks', {map = from.map, x = from.x, y = from.y}, targets,
        function(costs)
            S.walking = nil
            if here then
                local fh = S.fromHere
                if not (fh.wx == snapshot.wx and fh.wy == snapshot.wy) then
                    S.fromHere = {wx = snapshot.wx, wy = snapshot.wy, continent = snapshot.continent, costs = {}}
                    fh = S.fromHere
                end
                for i, t in ipairs(targets) do fh.costs[placeKey(t)] = costs and costs[i] or false end
            else
                local book = walkBook()
                if book then
                    for i, t in ipairs(targets) do book[q.key .. '>' .. placeKey(t)] = costs and costs[i] or false end
                end
            end
            rebuildSoon()
            wake()
        end)
    if not cancel then
        if why == 'combat' or why == 'loading' then
            S.waitUntil = G.clock() + R.RETRY
            table.insert(S.walkQueue, 1, q)
            S.walkQueued[q.key] = q
        end
        return true
    end
    S.walking = true
    return true
end

-- The yards to walk from a to b: real walking when known, else the straight line (and the walk is asked for, so the
-- next build has it). fromHere: a is where he stands. inTown: in a town the straight line (ROUTE-07, 11-18: its city
-- walks went 781 yd for 68). nil when they are not on one continent.
function R.cost(a, b, fromHere, inTown)
    local d = NS.Pos and NS.Pos.distance(a, b) or nil
    if inTown or not (d and R.on() and a.map and a.x and b and b.map and b.x) then return d end
    local bk = placeKey(b)
    local function walked(y) return y end
    if fromHere then
        local fh = S.fromHere
        local near = fh.wx and fh.continent == a.continent
            and ((a.wx - fh.wx) ^ 2 + (a.wy - fh.wy) ^ 2) <= R.HERE_MOVE * R.HERE_MOVE
        if near then
            local y = fh.costs[bk]
            if type(y) == 'number' then return walked(y) end
            if y == false then return d end                               -- no walk found: the straight line
        end
        wantWalk('here', a, b)
        return d
    end
    local book = walkBook()
    local y = book and book[placeKey(a) .. '>' .. bk]
    if type(y) == 'number' then return walked(y) end
    if y == nil then wantWalk(placeKey(a), {map = a.map, x = a.x, y = a.y}, b) end
    return d
end

-- CITY-08a: whether every walk asked for is answered (the town's journey is set once they are, Game/Sched.lua).
function R.walksSettled()
    return #S.walkQueue == 0 and not S.walking
end

-- ROUTE-06a: a synchronous answer timed; one that took R.SLOW_ASK ms or more holds the next question R.SLOW_WAIT s
local function profileMs()
    local f = rawget(_G, 'debugprofilestop')
    return type(f) == 'function' and f() or nil
end
function R.work()
    if G.clock() < S.waitUntil then return end
    if G.inCombat() then return end
    if G.flying() then return end                                -- UI-45a: on a flight nothing is asked; after landing
    if S.rebuildDue then rebuildSoon() end
    if #S.queue > 0 then
        local t0, k = profileMs(), S.queue[1]
        estimateOne()
        local t1 = t0 and profileMs()
        if t1 and t1 - t0 >= R.SLOW_ASK then
            S.waitUntil = math.max(S.waitUntil, G.clock() + R.SLOW_WAIT)
            R.note('a slow answer: ' .. math.floor(t1 - t0 + 0.5) .. ' ms', tostring(k))
            if t1 - t0 >= R.NEVER_AGAIN and k then S.slowPlaces[k] = true end                  -- ROUTE-06b
        end
        return
    end
    if walkOne() then return end
    if #S.queue == 0 and #S.walkQueue == 0 and not S.walking and not S.rebuildDue then sleep() end
end

---------------------------------------------------------------------------------------------------
-- ROUTE-02, ROUTE-12, ROUTE-13: trips. Far ones go to Shortest Path; in his town, and near, ours lead: our arrow
-- straight at the place and our waypoint on it.

local function npcOf(stopKey)
    return tonumber(tostring(stopKey or ''):match(':(%d+)$'))
end

-- A place's stop from our rows there: named for the place, what is done there, its NPC and map icon.
local function stopOf(rows)
    local first = rows[1]
    local p = first and first.place
    if not (p and p.map and p.x and p.y) then return nil end
    local lines = {}
    -- ROUTE-12d (11-24: "Quest in Wetlands: 9 quests, about 13,448 XP an hour" under Shortest Path's arrow): named by
    -- where it goes, its zone with it; a quest map's row as "Quest in Wetlands" alone
    for _, r in ipairs(rows) do
        lines[#lines + 1] = r.kind == 'quest-go' and (tostring(r.title):match('^(Quest in [^:]+)') or tostring(r.title))
            or tostring(r.title)
    end
    local kind = tostring(first.stop or ''):match('^(%a+)')
    local info = G.call('C_Map.GetMapInfo', p.map)
    local zone = type(info) == 'table' and info.name or nil
    local name = tostring(first.placeName or first.title)
    local here = NS.Pos and NS.Pos.read() or {}
    if zone and first.placeName and here.map ~= p.map and not name:find(zone, 1, true) then name = name .. ' · ' .. zone end
    return {map = p.map, x = p.x, y = p.y, title = name, lines = lines,               -- ROUTE-13b: the bubble's
        tooltip = table.concat(lines, '\n'), info = table.concat(lines, ', '),
        -- ROUTE-12e (11-24, Wetlands: "going down the road to a quest giver ... it had me going into the hills"): a quest
        -- giver's stop names its NPC, so Shortest Path ends on that NPC's own floor, not the cheapest surface at its spot
        npc = npcOf(first.stop) or (first.steps and first.steps[1] and tonumber(first.steps[1].giverNpc)) or nil,
        kind = R.KINDS[kind or ''], key = tostring(first.stop or first.id)}
end
R.stopOf = stopOf

local function sigOf(stops)
    local list = {}
    for i, st in ipairs(stops) do list[i] = st.key end
    return table.concat(list, '|')
end

-- What a trip for `row` is, for not sending the same twice.
local function keyFor(row)
    return 'row:' .. tostring(row.stop or row.id) .. ':' .. placeKey(row.place)
end

-- ROUTE-13: our arrow and waypoint lead to a place: {key, title, info, place (located), kind}. kind 'town': the errand
-- in his town the arrow points at (R.townLead); 'dest': a far trip's place once he is in its town (ROUTE-12).
local function lead(st, kind)
    if not st then return end
    local was = S.straight
    if was and was.key == st.key and was.kind == kind then return end
    R.note('ours leads (' .. tostring(kind) .. ')', st.title)                                    -- ROUTE-15
    local place = located({map = st.map, x = st.x, y = st.y})
    S.straight = {key = st.key, title = st.title, info = st.info, place = place, kind = kind}
    if NS.Arrow and NS.Arrow.mapPin then pcall(NS.Arrow.mapPin, place, st.title, st.lines or st.info) end   -- ROUTE-13b
    redraw()
end
-- Ours stops leading: our waypoint is taken off (only ours), and the guide's it replaced is given back (ROUTE-03a).
local function unlead()
    S.handed = nil
    if not S.straight then return end
    R.note('ours stops leading', S.straight.title)                                                 -- ROUTE-15
    S.straight = nil
    if NS.Arrow and NS.Arrow.clearPin then pcall(NS.Arrow.clearPin) end
    redraw()
end
R.lead, R.unlead = lead, unlead

-- JOURNEY-09 (11-27: "we need to get rid of shortest path showing up in the mini map and being in charge of the journey.
-- ... doesn't shortest path give the steps to complete the journey? can't we list those in our companion and just set our
-- own way points to complete each step?"): with a level plan (and the Settings page's "Travel: our arrow leads every leg",
-- on unless he turns it off) Shortest Path only works out a trip's route. Once it has, its own guidance is paused (no
-- waypoint, arrow or marker of its own) and ours leads each leg: our arrow and waypoint at the leg's end, the next leg
-- once he is there (a walk within R.LEG_ARRIVE yd, a ride's landing within R.RIDE_ARRIVE), the big button doing a leg's
-- action (a teleport, the Hearthstone, the flight at the flight master).
R.LEG_ARRIVE = 25           -- yd: a walk's end reached (ours)
R.RIDE_ARRIVE = 200         -- yd: a ride's landing reached (a flight, a boat, the tram, a teleport; ours)
function R.legsOurs()
    local s = NS.store and NS.store:get('settings', 'account')
    if type(s) == 'table' and s.travelOurs == false then return false end
    local LP = NS.LevelPlan
    return LP ~= nil and LP.get ~= nil and LP.get() ~= nil
end
-- The trip's legs as Shortest Path planned them, taken once, and its guidance paused.
function R.takeLegs()
    if S.legs or not R.legsOurs() then return end
    local j = call('Journey')
    if not (type(j) == 'table' and type(j.legs) == 'table' and #j.legs > 0) or R.pinTrip(j) then return end
    local legs = {}
    for _, l in ipairs(j.legs) do
        if type(l) == 'table' and type(l.to) == 'table' and l.to.map and l.to.x and l.to.y then
            legs[#legs + 1] = {mode = tostring(l.mode or 'walk'), text = tostring(l.text or ''), seconds = tonumber(l.seconds) or 0,
                to = {map = l.to.map, x = l.to.x, y = l.to.y}}
        end
    end
    if #legs == 0 then return end
    S.legs, S.legI, S.legsAt = legs, 1, G.clock()
    local ok = call('Pause', R.OWNER)
    R.note('legs ours', ok and (#legs .. ' legs') or (#legs .. ' legs; its pause refused'))           -- ROUTE-15
    R.leadLeg()
end
function R.leadLeg()
    local l = S.legs and S.legs[S.legI]
    if not l then return end
    lead({key = 'leg:' .. tostring(S.legI) .. ':' .. l.text, title = l.text, map = l.to.map, x = l.to.x, y = l.to.y}, 'leg')
end
-- The leg under way done: the next one leads; the last one done, the trip's own end takes over.
function R.legTick()
    local l = S.legs and S.legs[S.legI]
    if not l then return end
    local here = NS.Pos and NS.Pos.read() or {}
    local d = NS.Pos.distance(here, located(l.to))
    if d and d <= (l.mode == 'walk' and R.LEG_ARRIVE or R.RIDE_ARRIVE) then
        R.note('leg done', l.text)                                                                  -- ROUTE-15
        S.legI = S.legI + 1
        if S.legs[S.legI] then R.leadLeg()
        else
            S.legs, S.legI = nil, nil
            if S.straight and S.straight.kind == 'leg' then unlead() end
        end
    end
end
function R.clearLegs()
    S.legs, S.legI = nil, nil
    if S.straight and S.straight.kind == 'leg' then unlead() end
end
-- The leg under way, ours (nil when Shortest Path leads as before).
function R.legNow() return S.legs and S.legs[S.legI] or nil end
-- For the companion's strip (QUEST-18e, UI-58): {goal, left, legs (from the one under way), done (the last two)}.
function R.ourTrip()
    if not (S.legs and S.legI) then return nil end
    local out = {goal = S.dest and S.dest.title or 'your stop', legs = {}, done = {}, left = 0}
    for i, l in ipairs(S.legs) do
        if i >= S.legI then
            out.legs[#out.legs + 1] = {mode = l.mode, text = l.text, seconds = l.seconds}
            out.left = out.left + l.seconds
        elseif i >= S.legI - 2 then
            out.done[#out.done + 1] = {mode = l.mode, text = l.text, seconds = l.seconds}
        end
    end
    local total = 0
    for _, l in ipairs(S.legs) do total = total + l.seconds end
    out.part = total > 0 and math.max(0, math.min(1, 1 - out.left / total)) or 0
    return out
end

local function send(stops)
    -- ROUTE-20k (11-27, Stormwind: "my thing said repair, nothing pointed to repair it pointed me to the flight path ...
    -- the waypoint was on the shortest path taking me to the flight master"): a pin of ours from an earlier stop comes off
    -- BEFORE the trip goes: Shortest Path keeps the pin it finds to give back when its trip ends, and with its "Route to
    -- your map pin" on it then starts a trip of its own there (his Belann trip ended in Stormwind; the Westfall pin came
    -- back as "Journey to Westfall", its waypoint on the flight master)
    local A = NS.Arrow
    local ast = A and A.state
    if ast and ast.wpTag and A.pinIsOurs and A.pinIsOurs() then
        pcall(A.clearPin)
        S.tagLive = nil
    end
    R.clearLegs()                                                                         -- JOURNEY-09: a new trip
    local out = {}
    for i, st in ipairs(stops) do
        out[i] = {map = st.map, x = st.x, y = st.y, title = st.title, tooltip = st.tooltip, npc = st.npc, kind = st.kind,
            hold = st.hold, radius = st.radius}
    end
    local ok = call('NavigateRoute', R.OWNER, out) == true
    R.note(ok and 'sent' or 'send refused', stops[1] and stops[1].title)                        -- ROUTE-15
    if ok then
        S.sig, S.stops = sigOf(stops), stops
        S.guideAt = nil
        S.sentAt, S.noWay = G.clock(), nil                             -- UI-14b
        if S.straight then unlead() end                                -- its markers now
        redraw()
    end
    return ok
end

-- Whether our route is the one it runs now. Its own answer: nil once he replaced it, cancelled it or it ended.
function R.ours()
    if not (S.follow and R.on()) then return false end
    return call('CurrentStop', R.OWNER) ~= nil
end

-- A journey's owner: nil or Shortest Path's own (his Shift-click, its Nearby tab, a corpse run) is his; any other
-- addon's (RestedXP, Guidelime, ...) is a guide's.
local function guideOwner(owner)
    return owner ~= nil and owner ~= R.OWNER and owner ~= 'Shortest Path Forever'
end

-- When ours ends nothing is handed back (ROUTE-02a retired with RestedXP, 11-24).
local function handBack()
    S.handBack = nil
end

-- Ours has stopped: replaced by a route of his own, arrived, or ended by him.
local function lost()
    local why = S.follow and call('Ended', R.OWNER) or nil
    if S.follow then R.note('lost', why or 'no stop of ours') end                                 -- ROUTE-15
    if why == 'replaced' then S.autoKey, S.handBack = nil, nil
    elseif S.follow then handBack() end
    S.follow, S.sig, S.stops, S.single, S.pin, S.clicked = false, nil, nil, nil, nil, nil
    S.dest = nil
    if S.straight and S.straight.kind == 'dest' then unlead() end
    R.clearLegs()                                                                         -- JOURNEY-09
end

-- Before ours replaces another route: remember a guide's, to hand back to it.
local function noteGuide()
    local j = call('Journey')
    if j and guideOwner(j.owner) then S.handBack = j.owner end
end

-- ROUTE-12 (11-18: "use shortest path for anything over a certain distance... like maybe... over 500 yards"; "so it can
-- START in cities"): a trip is Shortest Path's when its place is outside the town he stands in and more than R.NEAR yd
-- away (or on another continent); else ours. Decided when the trip starts.
function R.far(place, here)
    -- ROUTE-01a (11-24: "an alternate for people who don't have shortest path enabled and just use standard arrow"):
    -- without it every trip is ours, on any map; ROUTE-01b: its journeys off, the same
    if not (place and place.map and place.x and place.y and R.canRoute()) then return false end
    here = here or (NS.Pos and NS.Pos.read()) or {}
    if here.instance then return false end
    local to = located(place)
    -- ROUTE-12f (11-24: "if i have to leave a zone, major city, travel to another zone or cross continents... just
    -- activate shortest path"): another map is Shortest Path's; his own map, ours, however far (was: over R.NEAR yd)
    if not (here.map and to.map) then return false end
    -- ROUTE-12h (11-25, Blackfathom Deeps' entrance reads Kalimdor: "shortest path is on when it shouldn't be"): within
    -- R.NEAR yd in a straight line it is ours whatever map the game names, across a border or on the continent's map
    local d = NS.Pos and NS.Pos.distance(here, to)
    if d and d <= R.NEAR then return false end
    return to.map ~= here.map
end

-- ROUTE-12i (11-25: "shortest path is on when it shouldn't be"): a near place leads now: a trip of ours to another
-- place ends, so its arrow and marker leave the screen; one to this same place runs on.
local function nearLeads(place)
    if S.follow and R.ours() and not R.goingTo(place) then R.cancel() end
end

-- Where a far trip ends, kept so ours takes over in its town.
local function destOf(place, title, info)
    return {key = 'dest:' .. placeKey(place), title = tostring(title or 'There'), info = info,
        map = place.map, x = place.x, y = place.y}
end

-- ROUTE-02: his click on a row (or a press away from its place) hands a far place's trip to Shortest Path, over any
-- route (ROUTE-12). True when taken; false: near, ours (the caller sets our pin).
-- ROUTE-21 (11-25: "the shortest path thing is just out of control i can't turn it off"): his Stop holds: nothing points
-- and no trip or waypoint starts by itself until he picks something again.
function R.hold()
    S.hold = true
    R.cancel()
    R.trackQuest(nil)
    R.note('stopped by him: held until he picks something')                                   -- ROUTE-15
    redraw()
end
function R.held() return S.hold == true end
-- ROUTE-22: he let go of his pick: the list's row starts its trip again at once.
function R.unpicked() S.questKey = nil end
function R.release()
    if not S.hold then return false end
    S.hold, S.questKey = nil, nil
    R.note('picked again: the hold ends')
    redraw()
    return true
end

function R.go(row, errands)
    if not S.autoGo then R.release() end                                                       -- ROUTE-21: his pick
    if not (R.on() and row and row.place) then return false end
    if not R.far(row.place) then nearLeads(row.place); return false end                 -- ROUTE-12i
    local st = stopOf({row})
    if not st then return false end
    if not R.ours() then noteGuide() end
    if not send({st}) then return false, 'refused' end                                -- ROUTE-01b: asked again later
    S.follow, S.single, S.pin = true, row.id, nil
    S.dest = destOf(row.place, row.placeName or row.title, row.title)
    S.clicked = row.id                                                     -- ROUTE-02c: a second click ends it
    S.autoKey = keyFor(row)
    -- ROUTE-04a: the steps he clicked for: their trip and their row stay until they are done
    local keep = {}
    for _, s in ipairs(row.steps or {}) do keep[NS.Errands.stepId(s)] = true end
    S.keep = next(keep) and keep or nil
    return true
end

-- ROUTE-04a: the steps of the trip he clicked, while it leads (Game/Sched.lua keeps their row on the list).
function R.keepSteps()
    if S.follow and S.keep and R.ours() then return S.keep end
    return nil
end

---------------------------------------------------------------------------------------------------
-- ROUTE-09 (11-18, asked: "Yes, after the basics"): farming the picked spot, it walks him round where its mobs (or
-- nodes) stand, a loop from Data/FarmLoops.lua, from the point nearest him, and round again when it ends.
R.LOOP_RADIUS = 25     -- yards: a loop point counts as reached this near (its stop's own radius, ours)
R.LOOP_NEAR = 400      -- yards: within this of a loop point he is farming there (ours)
R.PUT_BACK = 2         -- seconds: a circuit's waypoint gone (cleared, or another addon's put on it) comes back this soon

-- What a pick farms: its target, else read from its label ("Skin Highland Scytheclaw (25-26) in Wetlands").
function R.targetOf(pick)
    if pick.target then return pick.target end
    local s = tostring(pick.label or '')
    s = s:gsub(' %(%a+ land%)$', '')                                   -- "(Horde land)": the far side's zone
    s = s:gsub('^Kill elite ', ''):gsub('^Kill ', ''):gsub('^Skin ', ''):gsub('^Pick ', ''):gsub('^Mine ', ''):gsub('^Loot ', '')
    s = s:gsub(' in [^%(]-$', ''):gsub(' %(.-%)$', '')
    return s ~= '' and s or nil
end

-- The loop of a mob or beast pick: {key, name, label, points = {{map, x, y, wx, wy, continent}, ...}}, or nil.
function R.loopFor(pick)
    local loops = NS.FarmLoops and NS.FarmLoops.loops
    local name = pick and R.targetOf(pick)
    local key = name and pick.zone and (name .. '|' .. pick.zone)
    local list = key and loops and loops[key]
    local map = pick and pick.place and pick.place.map
    if not (list and map) then return nil end
    -- its points located once (the circuit is looked at every refresh)
    local memo = S.loopMemo
    if memo and memo.key == key and memo.map == map and memo.list == list then
        return {key = key, name = name, label = pick.label, points = memo.points}
    end
    local points = {}
    for i = 1, #list - 1, 2 do
        points[#points + 1] = located({map = map, x = list[i] / 100, y = list[i + 1] / 100})
    end
    S.loopMemo = {key = key, map = map, list = list, points = points}
    return {key = key, name = name, label = pick.label, points = points}
end

---------------------------------------------------------------------------------------------------
-- FARM-30, FARM-33 (11-18: "is it possible for you to calculate a route with many waypoints that takes me through the
-- nodes not to them"; "lapsize doesn't matter, at all, getting the resource is what matter"; the other nodes his
-- skills can gather near the path: "yes"): a herb or ore pick's circuit goes through the node spots themselves. Its
-- spots: every spawn spot of the node in the zone (Data/FarmLoops.lua nodes, the classic spawns) and GatherMate2's
-- (its Forever data and his own finds, read only), close ones merged. Its area: where the most nodes come round each
-- minute (a lap shorter than R.RESPAWN meets nodes not back yet). Its order: the shortest walk round them; with
-- Shortest Path its walking maps' real yards (hills, water and one-way-in places: "how can we account for the actual
-- runnable map"), a spot it finds no walk to left out. It learns from his laps: a spot he passes by without reaching
-- on R.MISSED_DROP laps is left out; where he walks round something between two spots, a bend is put in.

R.SPOT_MERGE = 10       -- yards: spots closer than this are one (ours)
R.RESPAWN = 5           -- minutes: about how long a gathered node takes to come back (ours)
R.SPEED = 7             -- yards a second on foot
R.NEAR_PATH = 40        -- yards: another node his skills can gather joins when this near the path (ours)
R.CENTERS = 24          -- spots tried as an area's middle
R.RADII = {200, 350, 500, 750, 1000, 1500}
R.WALK_NEIGHBOURS = 12  -- each spot's real walks asked to its nearest this many
R.SKIP_AHEAD = 3        -- a later spot reached within this many on: the ones before it were passed by
R.MISSED_DROP = 2       -- laps a spot is passed by without reaching it before it is left out
R.BEND_RATIO, R.BEND_EXTRA, R.BEND_SEEN = 1.6, 60, 2   -- a bend: walked this much longer, this many yd more, seen twice
R.TRACK_STEP = 10       -- yards between two remembered steps of his walk

local GM_KIND = {herb = 'Herb Gathering', mine = 'Mining'}
local SKILL_OF = {herb = 'Herbalism', mine = 'Mining'}

-- The node's kind ('herb', 'mine') and skill in a zone (Data/NodeData.lua), else nil: a mob or beast pick.
function R.nodeOf(zone, name)
    local nd = NS.NodeData
    for _, r in ipairs(nd and nd.nodes and nd.nodes[zone] or {}) do
        if r[2] == name and (r[1] == 'herb' or r[1] == 'mine') then return r[1], r[3] end
    end
    return nil
end

-- FARM-42m (11-24: "do we actually need the Gathermate2 addon if all we are using is the database? I'd like to get rid
-- of it"): a node's spots on a map, {x, y} 0-1: GatherMate2_Data's Forever set with his old GatherMate2 finds
-- (Data/GatherData.lua), the finds the addon kept since (the 'gatherSpots' fact, Game/Farm.lua), and while GatherMate2
-- is still loaded its own finds (read, never written).
function R.gmSpots(map, kind, name)
    local out = {}
    local function addPct(list)
        for i = 1, #(list or {}) - 1, 2 do out[#out + 1] = {x = list[i] / 100, y = list[i + 1] / 100} end
    end
    local gd = NS.GatherData
    addPct(gd and gd[kind] and gd[kind][map] and gd[kind][map][name])
    local kept = NS.store and NS.store:get('gatherSpots', 'account')
    addPct(type(kept) == 'table' and kept[kind] and kept[kind][map] and kept[kind][map][name])
    local gm = rawget(_G, 'GatherMate2')
    local gk = GM_KIND[kind]
    if gk and type(gm) == 'table' and type(gm.GetIDForNode) == 'function' and type(gm.GetNodesForZone) == 'function' then
        local okId, id = pcall(gm.GetIDForNode, gm, gk, name)
        if okId and id then
            pcall(function()
                for coord, nid in gm:GetNodesForZone(map, gk, true) do
                    if nid == id and type(coord) == 'number' then
                        out[#out + 1] = {x = math.floor(coord / 1000000) / 10000, y = math.floor(coord % 1000000 / 100) / 10000}
                    end
                end
            end)
        end
    end
    return out
end

-- Every spot of a node in a zone, located, close ones merged; each knows its node.
function R.nodeSpots(map, zone, kind, name)
    local raw = {}
    local ours = NS.FarmLoops and NS.FarmLoops.nodes and NS.FarmLoops.nodes[name .. '|' .. zone]
    for i = 1, #(ours or {}) - 1, 2 do raw[#raw + 1] = {x = ours[i] / 100, y = ours[i + 1] / 100} end
    for _, p in ipairs(R.gmSpots(map, kind, name)) do raw[#raw + 1] = p end
    local out = {}
    for _, p in ipairs(raw) do
        local q = located({map = map, x = p.x, y = p.y})
        if q.wx then
            local into
            for _, o in ipairs(out) do
                local d = NS.Pos.distance(o, q)
                if d and d < R.SPOT_MERGE then into = o; break end
            end
            if into then
                -- FARM-42j: the points one spot stands for, so its dark dot can reach over each
                into.pts = into.pts or {{wx = into.wx, wy = into.wy}}
                into.pts[#into.pts + 1] = {wx = q.wx, wy = q.wy}
            else
                local s = {map = map, x = q.x, y = q.y, wx = q.wx, wy = q.wy, continent = q.continent, node = name}
                out[#out + 1] = s
            end
        end
    end
    -- FARM-42j (11-23: "when 2 or more gathermate2 points are like on eachother, overlapping. can you expand the cover dot
    -- to cover the red circles in gathermate2"): a spot made of several points has their middle (cwx, cwy) and the yards
    -- from it to the farthest (spread)
    for _, s in ipairs(out) do
        local pts = s.pts
        if pts then
            local sx, sy = 0, 0
            for _, p in ipairs(pts) do sx, sy = sx + p.wx, sy + p.wy end
            s.cwx, s.cwy = sx / #pts, sy / #pts
            local far = 0
            for _, p in ipairs(pts) do
                local dx, dy = p.wx - s.cwx, p.wy - s.cwy
                far = math.max(far, math.sqrt(dx * dx + dy * dy))
            end
            s.spread, s.pts = far, nil
        end
    end
    return out
end

local function yd(a, b) return NS.Pos.distance(a, b) or 1e9 end

-- A closed tour of n places: the nearest next from `first`.
local function nnTour(n, cost, first)
    local order, used = {first}, {[first] = true}
    for _ = 2, n do
        local last, best, bestC = order[#order], nil, nil
        for j = 1, n do
            if not used[j] then
                local c = cost(last, j)
                if not bestC or c < bestC then best, bestC = j, c end
            end
        end
        order[#order + 1] = best
        used[best] = true
    end
    return order
end
local function tourLength(order, cost)
    local s = 0
    for k = 1, #order do s = s + cost(order[k], order[k % #order + 1]) end
    return s
end
-- Shorter by turning a stretch round wherever that helps (2-opt), the first place kept first.
local function twoOpt(order, cost)
    local n = #order
    if n < 4 then return order end
    for _ = 1, 30 do
        local better = false
        for a = 1, n - 2 do
            for b = a + 2, n do
                if not (a == 1 and b == n) then
                    local i, i2, j, j2 = order[a], order[a + 1], order[b], order[b % n + 1]
                    if cost(i, j) + cost(i2, j2) < cost(i, i2) + cost(j, j2) - 0.5 then
                        local lo, hi = a + 1, b
                        while lo < hi do order[lo], order[hi] = order[hi], order[lo]; lo, hi = lo + 1, hi - 1 end
                        better = true
                    end
                end
            end
        end
        if not better then break end
    end
    return order
end
R.nnTour, R.tourLength, R.twoOpt = nnTour, tourLength, twoOpt

-- Where the most nodes come round each minute: {sub = {spot index...}, center, radius}.
function R.chooseArea(spots)
    local n = #spots
    if n < 4 then
        local all = {}
        for i = 1, n do all[i] = i end
        return {sub = all, center = spots[1], radius = math.huge}
    end
    -- the yards between every two spots, worked out once (a dense zone's search stays a few frames' worth)
    local D, sqrt = {}, math.sqrt
    for i = 1, n do
        local a = spots[i]
        D[(i - 1) * n + i] = 0
        for j = i + 1, n do
            local b = spots[j]
            local dx, dy = a.wx - b.wx, a.wy - b.wy
            local d = sqrt(dx * dx + dy * dy)
            D[(i - 1) * n + j], D[(j - 1) * n + i] = d, d
        end
    end
    local step = math.max(1, math.floor(n / R.CENTERS))
    local best
    for ci = 1, n, step do
        local c = spots[ci]
        local lastCount
        for _, rad in ipairs(R.RADII) do
            local sub = {}
            for i = 1, n do if D[(ci - 1) * n + i] <= rad then sub[#sub + 1] = i end end
            if #sub >= 3 and #sub ~= lastCount then
                lastCount = #sub
                local cost = function(a, b) return D[(sub[a] - 1) * n + sub[b]] end
                local len = tourLength(nnTour(#sub, cost, 1), cost)
                local rate = #sub / math.max(len / R.SPEED / 60, R.RESPAWN)
                if not best or rate > best.rate then best = {rate = rate, sub = sub, center = c, radius = rad} end
            end
        end
    end
    return best
end

-- What he learned on a circuit (kept in the saved file): {missed = {[spot] = laps}, bends = {[from>to] = {map, x, y, seen}}}.
local function learned(key)
    local db = NS.store and NS.store.db
    if not db then return {missed = {}, bends = {}} end
    db.circuits = type(db.circuits) == 'table' and db.circuits or {}
    local c = db.circuits[key]
    if type(c) ~= 'table' then c = {missed = {}, bends = {}}; db.circuits[key] = c end
    c.missed, c.bends = c.missed or {}, c.bends or {}
    return c
end
R.learned = learned

-- The real walk between two spots when Shortest Path told it (true yards, or false: no walk), else nil.
local function walked(a, b)
    local book = S.walkBookCache
    if not book then return nil end
    local v = book['c:' .. placeKey(a) .. '>' .. placeKey(b)]
    if v == nil then v = book['c:' .. placeKey(b) .. '>' .. placeKey(a)] end
    return v
end

-- The circuit of a herb or ore pick: {key, name, label, points, node = true}, or nil (no such node, no spots).
-- FARM-32: a run of the planner walks its own area: every spot of its nodes there (within its radius of its centre),
-- the ones he never reaches left out, in the shortest walking order, the bends he showed it put in, as any circuit.
function R.runCircuit(pick)
    local run = pick.run
    local zone, map = pick.zone, pick.place and pick.place.map
    if not (zone and map and type(run.nodes) == 'table') then return nil end
    local key = run.key or ('run:' .. zone)
    local L = learned(key)
    local sig = string.format('%s|%d|%d', key, L.rev or 0, S.terrainRev or 0)
    local memo = S.runMemo
    if memo and memo.sig == sig then return memo.circuit end
    S.walkBookCache = (function() local db = NS.store and NS.store.db; return db and db.walks and db.walks.pairs end)()
    local center = located({map = map, x = pick.place.x, y = pick.place.y})
    local pts = {}
    for _, name in ipairs(run.nodes) do
        local kind = R.nodeOf(zone, name)
        if kind then
            for _, s in ipairs(R.nodeSpots(map, zone, kind, name)) do
                local inArea = not (center and center.wx) or yd(center, s) <= (run.radius or math.huge)
                local dup = false
                for _, o in ipairs(pts) do if yd(o, s) < R.SPOT_MERGE then dup = true; break end end
                if inArea and not dup and (L.missed[placeKey(s)] or 0) < R.MISSED_DROP then pts[#pts + 1] = s end
            end
        end
    end
    if #pts == 0 then S.runMemo = {sig = sig}; return nil end
    local function cost(a, b)
        local w = walked(pts[a], pts[b])
        if w == false then return 1e6 end
        return w or yd(pts[a], pts[b])
    end
    local order = twoOpt(nnTour(#pts, cost, 1), cost)
    local out = {}
    for k, i in ipairs(order) do
        local s = pts[i]
        out[#out + 1] = s
        local nxt = pts[order[k % #order + 1]]
        local b = L.bends[placeKey(s) .. '>' .. placeKey(nxt)]
        if type(b) == 'table' and (b.seen or 0) >= R.BEND_SEEN and b.map and b.x and b.y then
            local q = located({map = b.map, x = b.x, y = b.y})
            out[#out + 1] = {map = b.map, x = b.x, y = b.y, wx = q.wx, wy = q.wy, continent = q.continent, bend = true}
        end
    end
    local circuit = {key = key, name = 'Run in ' .. tostring(zone), label = pick.label, points = out, node = true, kind = 'run'}
    S.runMemo = {sig = sig, circuit = circuit}
    return circuit
end

function R.circuitFor(pick)
    if pick and pick.kind == 'run' and type(pick.run) == 'table' then return R.runCircuit(pick) end
    local name = pick and R.targetOf(pick)
    local zone, map = pick and pick.zone, pick and pick.place and pick.place.map
    if not (name and zone and map) then return nil end
    local kind = R.nodeOf(zone, name)
    if not kind then return nil end
    local key = name .. '|' .. zone
    local skills = NS.store and NS.store:get('skills', G.charKey()) or {}
    local L = learned(key)
    local sig = string.format('%s|%s|%s|%d', key, tostring((skills.Herbalism or {}).rank), tostring((skills.Mining or {}).rank),
        L.rev or 0)
    local memo = S.circuitMemo
    if memo and memo.sig == sig and memo.terrain == (S.terrainRev or 0) then return memo.circuit end
    S.walkBookCache = (function() local db = NS.store and NS.store.db; return db and db.walks and db.walks.pairs end)()
    -- its own node's spots, the ones he never reaches left out
    local spots = {}
    for _, s in ipairs(R.nodeSpots(map, zone, kind, name)) do
        if (L.missed[placeKey(s)] or 0) < R.MISSED_DROP then spots[#spots + 1] = s end
    end
    local area = #spots > 0 and R.chooseArea(spots) or nil
    if not area then S.circuitMemo = {sig = sig, terrain = S.terrainRev or 0, circuit = nil}; return nil end
    local pts = {}
    for _, i in ipairs(area.sub) do pts[#pts + 1] = spots[i] end
    -- the shortest walk round them: Shortest Path's real yards where known (no walk: left out), else the straight line
    local function cost(a, b)
        local w = walked(pts[a], pts[b])
        if w == false then return 1e6 end
        return w or yd(pts[a], pts[b])
    end
    -- a spot every answered walk says there is no way to is left out
    local keep = {}
    for i, p in ipairs(pts) do
        local known, reach = 0, 0
        for j, q in ipairs(pts) do
            if i ~= j then
                local w = walked(p, q)
                if w ~= nil then known = known + 1 end
                if type(w) == 'number' then reach = reach + 1 end
            end
        end
        if known == 0 or reach > 0 then keep[#keep + 1] = p end
    end
    pts = keep
    if #pts == 0 then S.circuitMemo = {sig = sig, terrain = S.terrainRev or 0, circuit = nil}; return nil end
    local order = twoOpt(nnTour(#pts, cost, 1), cost)
    local ring = {}
    for _, i in ipairs(order) do ring[#ring + 1] = pts[i] end
    -- the other nodes his skills can gather, where they lie near the path (cheapest place in it)
    for _, r in ipairs(NS.NodeData and NS.NodeData.nodes and NS.NodeData.nodes[zone] or {}) do
        local sk = SKILL_OF[r[1]]
        local rank = sk and skills[sk] and tonumber(skills[sk].rank)
        if sk and r[2] ~= name and rank and rank >= (tonumber(r[3]) or 0) then
            for _, s in ipairs(R.nodeSpots(map, zone, r[1], r[2])) do
                if yd(area.center, s) <= (area.radius or 0) + R.NEAR_PATH and (L.missed[placeKey(s)] or 0) < R.MISSED_DROP then
                    local bestK, bestAdd
                    for k = 1, #ring do
                        local a, b = ring[k], ring[k % #ring + 1]
                        local add = yd(a, s) + yd(s, b) - yd(a, b)
                        if not bestAdd or add < bestAdd then bestK, bestAdd = k, add end
                    end
                    local dup = false
                    for _, o in ipairs(ring) do if yd(o, s) < R.SPOT_MERGE then dup = true; break end end
                    if bestK and not dup and bestAdd <= 2 * R.NEAR_PATH then table.insert(ring, bestK + 1, s) end
                end
            end
        end
    end
    -- the bends he showed it (seen R.BEND_SEEN times), between the two spots they lie between
    local out = {}
    for k, s in ipairs(ring) do
        out[#out + 1] = s
        local nxt = ring[k % #ring + 1]
        local b = L.bends[placeKey(s) .. '>' .. placeKey(nxt)]
        if type(b) == 'table' and (b.seen or 0) >= R.BEND_SEEN and b.map and b.x and b.y then
            local q = located({map = b.map, x = b.x, y = b.y})
            out[#out + 1] = {map = b.map, x = b.x, y = b.y, wx = q.wx, wy = q.wy, continent = q.continent, bend = true}
        end
    end
    local circuit = {key = key, name = name, label = pick.label, points = out, node = true, kind = kind}
    S.circuitMemo = {sig = sig, terrain = S.terrainRev or 0, circuit = circuit}
    return circuit
end

-- With Shortest Path, its real walks between the circuit's spots are asked once (kept in the saved file by its walking
-- maps' version); once they are in, the circuit is worked out again with them.
function R.askTerrain(c)
    if not (c and R.on()) or c.terrainAsked then return end
    c.terrainAsked = true
    local pts = {}
    for _, p in ipairs(c.points) do if not p.bend then pts[#pts + 1] = p end end
    local asked = {}
    for _, p in ipairs(pts) do
        local near = {}
        for _, q in ipairs(pts) do if q ~= p then near[#near + 1] = q end end
        table.sort(near, function(a, b) return yd(p, a) < yd(p, b) end)
        for k = 1, math.min(R.WALK_NEIGHBOURS, #near) do
            local q = near[k]
            if walked(p, q) == nil then
                wantWalk('c:' .. placeKey(p), {map = p.map, x = p.x, y = p.y}, q)
                asked[#asked + 1] = {p, q}
            end
        end
    end
    c.asked = asked
end
-- Whether every walk asked for the circuit has come back.
function R.terrainIn(c)
    local db = NS.store and NS.store.db
    S.walkBookCache = db and db.walks and db.walks.pairs or S.walkBookCache
    for _, pq in ipairs(c and c.asked or {}) do
        if walked(pq[1], pq[2]) == nil then return false end
    end
    return true
end

-- The pick's loop or circuit while he is at it (in its zone, within R.LOOP_NEAR of a point), with the point nearest
-- him; else nil.
function R.loopHere()
    local FG = NS.Farming
    local pick = FG and FG.picked and FG.picked()
    if not pick then return nil end
    local here = NS.Pos and NS.Pos.read() or {}
    if not (here.wx and here.zone == pick.zone) then return nil end
    local loop = R.circuitFor(pick) or R.loopFor(pick)
    if not loop or #loop.points == 0 then return nil end
    local best, bestD
    for i, p in ipairs(loop.points) do
        local d = NS.Pos.distance(here, p)
        if d and (not p.bend) and (not bestD or d < bestD) then best, bestD = i, d end
    end
    if not best or bestD > R.LOOP_NEAR then return nil end
    loop.start = best
    return loop
end

-- Where a far trip for the pick should end: its circuit's spot nearest him (a herb or ore pick), else nil.
function R.circuitEntry(pick)
    local c = pick and R.circuitFor(pick)
    if not c then return nil end
    local here = NS.Pos and NS.Pos.read() or {}
    local best, bestD
    for _, p in ipairs(c.points) do
        local d = NS.Pos.distance(here, p)
        if not p.bend and (not bestD or (d and d < bestD)) then best, bestD = p, d end
    end
    return best and {map = best.map, x = best.x, y = best.y} or nil
end

-- ROUTE-09 (11-18: "i like the waypoints way better. shortest path i think really in total for this addon its sole job
-- is just travel large distances getting me to where i want to go. then we use waypoints to get me around the circuit
-- that will just keep repeating once i've done a full looop"): at the picked spot our waypoint and arrow lead round its
-- circuit, from the point nearest him, each reached within R.LOOP_RADIUS, then the next; after the last, round again.
-- Shortest Path never walks it (its trip that brought him there ends); it works without Shortest Path too.

-- The farm pick's row on the list, not greyed, else nil.
local function farmRow(errands)
    for _, r in ipairs(errands and errands.rows or {}) do
        if r.kind == 'farm-spot' and not r.grey and r.place then return r end
    end
    return nil
end

-- Our waypoint and arrow on the walk's point. quiet: no sound (every point after the first).
local function walkPin(quiet)
    local w = S.walk
    local p = w.points[w.i]
    local n = #w.points
    local step = (w.done or 0) % n + 1
    local title = p.bend and string.format('%s · on the way', tostring(w.name))
        or string.format('%s · %d of %d', tostring(p.node or w.name), step, n)
    if w.laps > 0 then title = title .. string.format(' · lap %d', w.laps + 1) end
    w.guide = {title = title, point = p, final = true, straight = true, tail = 0}
    if NS.Arrow and NS.Arrow.mapPin then
        -- ROUTE-13b: its point, then the circuit (R.clearCircuitPin finds "Farm circuit" in it)
        local where = p.bend and 'On the way' or tostring(p.node or w.name)
        pcall(NS.Arrow.mapPin, p, where, string.format('Farm circuit: %s, %d of %d', tostring(w.label or w.name), step, n), quiet)
    end
    redraw()
end

function R.startWalk(loop, laps)
    -- the trip of ours that brought him here has done its work; a guide's route it took over from leads again only
    -- once the walk ends (ROUTE-02a)
    local hand = S.handBack
    if S.follow and R.ours() then
        S.handBack = nil
        R.cancel()
    end
    if S.walk and S.walk.handBack then hand = S.walk.handBack end
    S.walk = {key = loop.key, name = loop.name, label = loop.label, points = loop.points, i = loop.start,
        start = loop.start, laps = laps or 0, done = 0, handBack = hand, node = loop.node, circuit = loop, track = {},
        lapAt = G.now()}
    if loop.node then R.askTerrain(loop) end
    walkPin(false)
end

-- A circuit's waypoint still up (its second line "Farm circuit: ...", ROUTE-13b), ours: taken off (11-18: hearthed to
-- Stormwind, "the map pin never cleared the route"). ROUTE-20a: the game's own waypoint, no Waypoint UI.
function R.clearCircuitPin()
    local A = NS.Arrow
    local wp = A and A.state and A.state.wp
    if wp and tostring(wp.name or ''):find('Farm circuit', 1, true) and A.pinIsOurs() then
        return A.clearPin() and true or false
    end
    return false
end

function R.endWalk()
    local w = S.walk
    if not w then return end
    S.walk, S.walkAt = nil, nil
    if NS.Arrow and NS.Arrow.clearPin then pcall(NS.Arrow.clearPin) end     -- the guide's waypoint given back
    R.clearCircuitPin()
    redraw()
end

-- His walk since the last spot, a step every R.TRACK_STEP yd (for the bends).
local function track(w, here)
    local t = w.track
    local last = t[#t]
    if here.wx and (not last or (NS.Pos.distance(last, here) or 0) >= R.TRACK_STEP) and #t < 300 then
        t[#t + 1] = {map = here.map, x = here.x, y = here.y, wx = here.wx, wy = here.wy, continent = here.continent}
    end
end

-- Yards from p to the line a-b (world positions).
local function offLine(p, a, b)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local len2 = dx * dx + dy * dy
    if len2 == 0 then return yd(p, a) end
    local t = math.max(0, math.min(1, ((p.wx - a.wx) * dx + (p.wy - a.wy) * dy) / len2))
    local x, y = a.wx + t * dx, a.wy + t * dy
    return math.sqrt((p.wx - x) ^ 2 + (p.wy - y) ^ 2)
end

-- A spot reached: no longer missed; from the spot before it straight on, a walk much longer than the line is a bend
-- (where his walk lay farthest from the line), counted, used once seen R.BEND_SEEN times.
local function reachedSpot(w, from, to)
    if not w.node then w.track = {}; return end
    local L = learned(w.key)
    if w.node and not to.bend and L.missed[placeKey(to)] then L.missed[placeKey(to)] = nil end
    if w.node and from and not from.bend and not to.bend and #w.track > 1 then
        local len, prev = 0, from
        for _, p in ipairs(w.track) do len = len + yd(prev, p); prev = p end
        len = len + yd(prev, to)
        local straight = yd(from, to)
        if len > straight * R.BEND_RATIO and len - straight > R.BEND_EXTRA then
            local far, farD
            for _, p in ipairs(w.track) do
                local d = offLine(p, from, to)
                if not farD or d > farD then far, farD = p, d end
            end
            local k = placeKey(from) .. '>' .. placeKey(to)
            local b = L.bends[k]
            if type(b) ~= 'table' then b = {seen = 0} end
            b.map, b.x, b.y, b.seen = far.map, far.x, far.y, (b.seen or 0) + 1
            L.bends[k] = b
            if b.seen == R.BEND_SEEN then L.rev = (L.rev or 0) + 1 end
        end
    end
    w.track = {}
end

-- Within R.LOOP_RADIUS of its point (or of one of the next R.SKIP_AHEAD, the ones before it passed by): the next one;
-- after a whole lap, round again (worked out anew with what the lap taught). Its waypoint gone before he got there
-- (11-18: "the waypoints kind of just... disappeared before i got to them?"): put back.
function R.walkStep()
    local w = S.walk
    if not w then return end
    local here = NS.Pos.read()
    track(w, here)
    local n = #w.points
    local reached
    for k = 0, math.min(R.SKIP_AHEAD, n - 2) do                -- never round to the one just reached
        local p = w.points[(w.i - 1 + k) % n + 1]
        local d = NS.Pos.distance(here, p)
        if d and d <= R.LOOP_RADIUS then reached = k; break end
    end
    if not reached then
        local A = NS.Arrow
        local t = G.clock()
        if A and A.pinIsOurs and not A.pinIsOurs() and t - (w.putAt or 0) >= R.PUT_BACK then
            w.putAt, w.putBack = t, (w.putBack or 0) + 1
            walkPin(true)
        end
        return
    end
    local L = w.node and learned(w.key)
    for k = 0, reached - 1 do                                   -- passed by without reaching them
        local p = w.points[(w.i - 1 + k) % n + 1]
        if L and not p.bend and (NS.Pos.distance(here, p) or 0) > 2 * R.LOOP_RADIUS then
            local pk = placeKey(p)
            L.missed[pk] = (L.missed[pk] or 0) + 1
            if L.missed[pk] == R.MISSED_DROP then L.rev = (L.rev or 0) + 1 end
        end
    end
    local idx = (w.i - 1 + reached) % n + 1
    reachedSpot(w, reached == 0 and w.from or nil, w.points[idx])
    w.from = w.points[idx]
    w.i = idx % n + 1
    w.done = (w.done or 0) + reached + 1
    if w.done >= n then
        w.laps, w.done = w.laps + 1, w.done - n
        G.say(string.format('%s: lap %d done, round again.', tostring(w.name), w.laps))
        -- FARM-36: the lap's take kept with its circuit (its spots, not the bends)
        if w.node and NS.Farming and NS.Farming.lapDone then
            local spots = 0
            for _, p in ipairs(w.points) do if not p.bend then spots = spots + 1 end end
            pcall(NS.Farming.lapDone, w.key, spots, (G.now() - (w.lapAt or G.now())) / 60)
        end
        w.lapAt = G.now()
        -- what the lap taught (spots never reached, bends) and the real walks: the circuit worked out anew
        if w.node then
            local loop = R.loopHere()
            if loop and loop.key == w.key and loop.points ~= w.points then
                local laps = w.laps
                S.walk = nil
                R.startWalk(loop, laps)
                return
            end
        end
    end
    walkPin(true)
end

-- Starts, keeps or ends the walk: on while the farm pick's row is on the list and he is at its spot (R.loopHere);
-- once he stopped it (a right-click on the arrow) not again until he has left the spot.
function R.walkCheck(errands)
    if G.flying() then return end
    -- a town on the way never ends it (11-18, Sentinel Hill on his copper circuit): once walking, the pick keeps it on
    local picked = NS.Farming and NS.Farming.picked and NS.Farming.picked()
    local on = farmRow(errands) or (S.walk ~= nil and picked ~= nil)
    local loop = on and R.loopHere() or nil
    local w = S.walk
    if not loop then
        if w then R.endWalk() end
        if not R.loopHere() then S.walkOff = nil end
        return
    end
    if S.walkOff == loop.key then return end
    if w and w.key == loop.key then
        -- Shortest Path's real walks came in: the circuit worked out with them, from where he is now
        if w.node and w.circuit and w.circuit.asked and not w.terrainDone and R.terrainIn(w.circuit) then
            w.terrainDone = true
            S.terrainRev = (S.terrainRev or 0) + 1
            local fresh = R.loopHere()
            if fresh and fresh.points ~= w.points then
                local laps = w.laps
                S.walk = nil
                R.startWalk(fresh, laps)
                S.walk.terrainDone = true
                return
            end
        end
        R.walkStep()
        return
    end
    if w then R.endWalk() end
    R.startWalk(loop)
end

-- ROUTE-02: nothing of ours starts on its own but his farm pick: a far spot's trip, Shortest Path's (ROUTE-12), and
-- at the spot our circuit (ROUTE-09, R.walkCheck). Never over a route of his own: it waits until that one ends. The same
-- trip is never sent twice (arrived, or he ended it).
-- QUEST-20 (11-24: "the waypoint should automatically be set when the quest router moves on. i'm manually clicking the
-- button now on the todo to set it"): a quest row that leads the arrow sets the waypoint by itself, as his click would
-- (ROUTE-12: a far one's trip to Shortest Path, a near one our waypoint), once each time the router moves on to it.
R.QUEST_KINDS = {['quest-obj'] = true, ['quest-pickup'] = true, ['quest-turnin'] = true, ['quest-go'] = true}   -- ROUTE-12f
function R.autoQuest(row, errands)
    if S.hold then return end                                                                  -- ROUTE-21
    -- ROUTE-22: his pick sticks: no other row starts a trip; his own pin from Find leads alone
    local C, Ar = NS.Companion, NS.Arrow
    local locked = C and C.lockRow and C.lockRow()
    if locked and locked.id ~= row.id then return end
    local pin = Ar and Ar.state and Ar.state.pin
    if pin and pin.manual and G.now() - (pin.at or 0) <= (Ar.MANUAL_SECONDS or 0) then return end
    if G.inCombat() or G.flying() or row.grey or not (row.place and row.place.map and row.place.x) then return end
    local key = 'quest:' .. tostring(row.id) .. ':' .. tostring(row.spotKey or '')         -- QUEST-20b: a new spot leads
    if key == S.questKey then return end
    if S.refusedAt and G.clock() - S.refusedAt < R.REFUSED_WAIT then return end              -- ROUTE-01b
    S.questKey = key
    S.autoGo = true
    local okGo, routed, why = pcall(R.go, row, errands)
    S.autoGo = nil
    if not okGo then routed, why = false, nil end
    if why == 'refused' then S.questKey, S.refusedAt = nil, G.clock() else S.refusedAt = nil end
    -- QUEST-20a: an objective's quest is the game's tracked quest (its own area shows), unless a trip of ours runs
    local q = row.kind == 'quest-obj' and row.steps and row.steps[1] and tonumber(row.steps[1].quest) or nil
    if q and not routed then
        R.trackQuest(q)
        return true
    end
    R.trackQuest(nil)
    if not routed and NS.Arrow and NS.Arrow.mapPin then
        NS.Arrow.mapPin(NS.Arrow.locate(row.place), row.placeName or row.title, row.title)
    end
    return true
end
-- QUEST-20a: the quest the game tracks for us (nil: none of ours, the one we set given back).
function R.trackQuest(q)
    if q then
        if G.call('C_SuperTrack.GetSuperTrackedQuestID') ~= q then G.call('C_SuperTrack.SetSuperTrackedQuestID', q) end
        S.tracked = q
    elseif S.tracked then
        if G.call('C_SuperTrack.GetSuperTrackedQuestID') == S.tracked then G.call('C_SuperTrack.SetSuperTrackedQuestID', 0) end
        S.tracked = nil
    end
end

-- ROUTE-17 (11-24: "can you automatically take flight paths you recommend?"): at a flight master, the flight our trip
-- takes next is taken: of the points he has (REACHABLE), the one nearest that step's end. Never with Shift held, in the
-- gamepad style (OTHER-14f) or in a fight; another addon's trip is left to him.
R.FLIGHT_MATCH = 300        -- yd: a flight point this near the step's end is its point (ours)
-- ROUTE-17a (11-24: "a way to turn off auto flight somewhere in the settings"): the account's switch, on at first.
function R.autoFlight()
    local st = NS.store and NS.store:get('settings', 'account')
    return not (type(st) == 'table' and st.noAutoFlight == true)
end
-- The flight his trip takes next (Shortest Path's journey, any owner's): {slot, name, seconds} or nil (ROUTE-17, ROUTE-23).
function R.flightNode()
    local j = call('Journey')
    local legs = type(j) == 'table' and j.legs or {}
    local leg
    if S.legs and S.legI then                                                             -- JOURNEY-09: ours
        for i = S.legI, math.min(S.legI + 1, #S.legs) do if S.legs[i].mode == 'flight' then leg = S.legs[i]; break end end
    end
    for i = 1, math.min(2, #legs) do if not leg and legs[i].mode == 'flight' then leg = legs[i]; break end end
    local to = leg and leg.to
    if not (to and to.map and to.x) then return nil end
    local taxiMap = G.call('GetTaxiMapID')
    local nodes = taxiMap and G.call('C_TaxiMap.GetAllTaxiNodes', taxiMap) or {}
    local locate = NS.Arrow and NS.Arrow.locate or function(p) return p end
    local dest = locate({map = to.map, x = to.x, y = to.y})
    local best, bd
    for _, node in ipairs(type(nodes) == 'table' and nodes or {}) do
        local slot = node.slotIndex
        local pos = node.position
        local px, py = pos and (pos.x or (pos.GetXY and pos:GetXY())), pos and (pos.y or select(2, pos:GetXY()))
        if slot and px and G.call('TaxiNodeGetType', slot) == 'REACHABLE' then
            local d = NS.Pos.distance(dest, locate({map = taxiMap, x = px, y = py}))
            if d and d <= R.FLIGHT_MATCH and (not bd or d < bd) then best, bd = node, d end
        end
    end
    if not best then return nil end
    return {slot = best.slotIndex, name = tostring(G.call('TaxiNodeName', best.slotIndex) or best.name), seconds = leg.seconds}
end
function R.takeFlight()
    if not R.autoFlight() then return nil end                                          -- ROUTE-17a
    if not (S.follow and R.ours()) or G.inCombat() or G.call('IsShiftKeyDown') then return nil end
    if G.gamepadUI and G.gamepadUI() then return nil end
    local node = R.flightNode()
    if not node then return nil end
    G.call('TakeTaxiNode', node.slot)
    R.note('flight taken', node.name)
    return node.slot
end
G.on('TAXIMAP_OPENED', function()
    if C_Timer and C_Timer.After then C_Timer.After(0.6, function() pcall(R.takeFlight) end) else pcall(R.takeFlight) end
end)

function R.auto(row, errands)
    if row and R.QUEST_KINDS[row.kind] then return R.autoQuest(row, errands) end
    pcall(R.walkCheck, errands)
    if S.walk then return end
    if not R.on() or G.inCombat() or G.flying() then return end
    if S.follow and not R.ours() then lost() end
    if not (row and row.kind == 'farm-spot' and row.place and row.place.map and row.place.x) then return end
    local key = keyFor(row)
    if key == S.autoKey then return end
    -- FARM-33: a herb or ore pick's trip ends at its circuit's spot nearest him, not the zone's middle
    local pick = NS.Farming and NS.Farming.picked and NS.Farming.picked()
    local entry = pick and R.circuitEntry(pick)
    if entry then
        local r2 = {}
        for k, v in pairs(row) do r2[k] = v end
        r2.place = entry
        row = r2
    end
    if not R.far(row.place) then return end                               -- ROUTE-12: near: ours
    -- his press already sent this spot's trip from town (UI/GatherPick.lua): never sent again on the way
    if R.goingTo(row.place) then S.autoKey = key; return end
    if not R.ours() then
        local j = call('Journey')
        if j and j.owner ~= R.OWNER then
            if not guideOwner(j.owner) then return end                  -- his own route leads
            S.handBack = j.owner
        end
    end
    local st = stopOf({row})
    if st and send({st}) then
        S.follow, S.single, S.pin = true, row.id, nil
        S.dest = destOf(row.place, row.placeName or row.title, row.title)
        S.autoKey = key
    end
end

-- ROUTE-03, ROUTE-03a: our waypoint comes off, the one it replaced given back, once that place has nothing left, he
-- is caught up, or he leaves; the NPCs carry their numbers (ROUTE-14, UI/Plates.lua).
-- ROUTE-03b (11-18: "if restedXP is NOT installed, then also use waypoitns"; RestedXP deleted 11-24): nothing else uses
-- the waypoint: ours follows the arrow's place in town by itself, named for what is done there.

function R.townLead(row, errands)
    local A = NS.Arrow
    local ast = A and A.state
    if not ast or S.hold then return end                                                       -- ROUTE-21
    if S.follow and R.ours() then                                     -- a far trip of ours leads (ROUTE-12)
        -- ROUTE-20j (11-27: "compass pointing to what was my last quest. i dinged and hit 20. now its telling me to turn
        -- in hogger"): the stop before's pin of ours comes off (the trip's own in its town has no stop's tag)
        if ast.wpTag and A.pinIsOurs() then
            local C = NS.Companion
            local aim = C and C.state and C.state.aim and C.rowById and C.rowById(C.state.aim)
            if not (aim and aim.stop == ast.wpTag) then pcall(A.clearPin); S.tagLive = nil end
        end
        return
    end
    local here = NS.Pos and NS.Pos.read() or {}
    local inTown = errands and errands.inTown and not here.instance
    -- ROUTE-03b (11-26: "upon reload, the first todo doesn't place a waypoint ... after i repiar/vendor, doesn't
    -- automatically place a waypoint for whats after"): out of a town too (a farm circuit's own waypoints aside)
    local field = errands ~= nil and not errands.inTown and not here.instance and not S.walk
    if row and ast.quiet and row.stop ~= ast.quiet then ast.quiet = nil end   -- UI-39: off until the next place
    -- ROUTE-20g (11-26: "something we are doing is wrong with shortest path"): never for an NPC's stop
    local npc = A.npcRow and A.npcRow(row)
    -- ROUTE-20h (11-27, Ironforge: "the waypoints weren't sending me to where we wanted to go"): and none of ours stays
    -- from an earlier stop either, his own click's aim on a greyed row aside (CITY-19)
    if npc and ast.wpTag and A.pinIsOurs() then
        local C = NS.Companion
        local aim = C and C.state and C.state.aim and C.rowById and C.rowById(C.state.aim)
        if not (aim and aim.stop == ast.wpTag) then pcall(A.clearPin); S.tagLive = nil end
    end
    if row and not npc and row.place and row.stop and row.stop ~= 'here' and not row.grey and row.stop ~= ast.quiet
        and ((inTown and not errands.caughtUp) or (field and row.kind ~= 'farm-spot')) then   -- a farm spot: its circuit's
        local place = A.locate and A.locate(row.place) or row.place
        local wp = ast.wp
        -- on it already: the same stop, ours, at the same spot (a quest's next spot moves it)
        local on = ast.wpTag == row.stop and A.pinIsOurs() and wp ~= nil and wp.map == place.map
            and math.abs((wp.x or 0) - (place.x or 0)) < 0.0005 and math.abs((wp.y or 0) - (place.y or 0)) < 0.0005
        if not on then
            local lines = {}
            for _, r in ipairs(errands.rows or {}) do
                if r.stop == row.stop and not r.grey then lines[#lines + 1] = tostring(r.title) end
            end
            pcall(A.mapPin, place, row.placeName or row.title, lines, nil, row.stop)            -- ROUTE-13b: a list
        end
    end
    local tag = ast.wpTag
    if not tag then S.tagLive = nil; return end
    if not (inTown or field) then pcall(A.clearPin); S.tagLive = nil; return end
    -- that place is done: nothing left there; or, set on a row he could do (11-19: the house's waypoint stayed after
    -- the Heavy Armor Kit was bought, its greyed "Waits for gold" rows still there), nothing doable left there
    local any, doable = false, false
    for _, r in ipairs(errands.rows or {}) do
        if r.stop == tag then
            any = true
            if not r.grey then doable = true end
        end
    end
    if ast.wpTagDoable == nil then ast.wpTagDoable = doable end
    -- ROUTE-13a (11-24, his debug: our waypoint on the house "set while doable: no" and never off, the buys done before the
    -- next look and the rest greyed): nothing doable left there takes it off, whenever it was set, unless his own click on a
    -- greyed row aims at that place (CITY-19; UI-25b ends that aim once he is there)
    local C = NS.Companion
    local aim = C and C.state and C.state.aim and C.rowById and C.rowById(C.state.aim)
    local held = aim ~= nil and aim.stop == tag
    if not any or (not doable and not held) then pcall(A.clearPin); S.tagLive = nil; return end
    if not inTown then S.tagLive = tag; return end                                    -- ROUTE-03b: out there
    -- caught up after the waypoint was set while errands were left (a click on a greyed row stays)
    if not errands.caughtUp then S.tagLive = tag
    elseif S.tagLive == tag then pcall(A.clearPin); S.tagLive = nil end
end

-- ROUTE-02c (11-18: "how do i clear it and get back to restedxp manually?... just clicking it again removes it"):
-- whether our trip was started by his click on this row.
function R.routing(row)
    return row ~= nil and S.clicked == row.id and S.follow and R.ours() or false
end

-- A pin from Find or Browse (ROUTE-02): the one place, when far (ROUTE-12); a near one is ours (false: the caller pins
-- it).
function R.goPlace(place, title, npc, kind)
    if not (R.on() and place and place.map and place.x and place.y) then return false end
    if not R.far(place) then nearLeads(place); return false end                         -- ROUTE-12i
    local st = {map = place.map, x = place.x, y = place.y, title = tostring(title or 'The pinned spot'),
        npc = tonumber(npc), kind = R.KINDS[kind or ''], key = 'pin:' .. placeKey(place)}
    if not R.ours() then noteGuide() end
    if not send({st}) then return false end
    S.follow, S.single, S.pin, S.clicked = true, nil, true, nil
    S.dest = destOf(place, title, nil)
    S.autoKey = 'pin:' .. placeKey(place)
    return true
end

-- Whether Shortest Path runs our trip to this place now (a pin's, R.goPlace).
function R.goingTo(place)
    if not (place and place.map and place.x and place.y and S.follow and S.dest) then return false end
    return S.dest.key == 'dest:' .. placeKey(place) and R.ours() or false
end

-- ROUTE-04: a trip for a row ends once the row is gone (done); a pin's ends at its place. Once he replaced or
-- cancelled it, ours stops following.
function R.sync(errands)
    if not (S.follow and R.on()) then return end
    if not R.ours() then lost(); return end
    if S.pin then return end
    if S.single then
        for _, r in ipairs(errands and errands.rows or {}) do if r.id == S.single then return end end
        -- ROUTE-04a (11-19, Ashgrove in Lakeshire at 20 clicked "Train level 20 spells"; walking out of town its row folded
        -- into "Next city" and the trip ended: "when i clicked on a row i expect that to take me there and it to stick"):
        -- the row changed, not the work: the trip follows its steps to whatever row holds them now
        if S.keep then
            for _, r in ipairs(errands and errands.rows or {}) do
                for _, s in ipairs(r.steps or {}) do
                    if S.keep[NS.Errands.stepId(s)] then
                        S.single = r.id
                        if S.clicked then S.clicked = r.id end
                        return
                    end
                end
            end
        end
        R.cancel()
    end
end

function R.cancel()
    if S.walk then                                                     -- UI-39: his right-click stops the circuit here
        S.walkOff = S.walk.key
        R.endWalk()
    end
    local was = S.follow and R.ours()
    if was then call('Cancel', R.OWNER); R.note('cancelled') end                                   -- ROUTE-15
    S.follow, S.sig, S.stops, S.single, S.pin, S.clicked = false, nil, nil, nil, nil, nil
    S.dest, S.keep = nil, nil
    if S.straight and S.straight.kind == 'dest' then unlead() end
    R.clearLegs()                                                                         -- JOURNEY-09
    if was then handBack() end                                     -- ROUTE-02a: a guide's route leads again
    redraw()
end

-- Whether his Shortest Path arrow is on (its setting; on unless he switched it off).
function R.spfArrow()
    local db = rawget(_G, 'ShortestPathForeverDB')
    return not (type(db) == 'table' and db.arrow == false)
end

function R.leading()
    return S.walk ~= nil or (S.follow and R.ours()) or false
end

---------------------------------------------------------------------------------------------------
-- ROUTE-05 (11-18: "just keep OUR arrow but the engine behind it is the shortest path arrow"): our arrow shows what
-- its arrow would: the next bend of any route it runs (ours, his own from the map, a corpse run), the yards along its
-- path, its step and the time left. Its own arrow may be off: its guidance runs without it (UI/Arrow.lua there,
-- GuideState), and reading it moves the bends on as he passes them, so it is read four times a second while he moves.

local function minutesText(s)
    local m = (s or 0) / 60
    if m < 1 then return 'under a minute' end
    return 'about ' .. math.floor(m + 0.5) .. ' min'
end
R.minutesText = minutesText

-- The yards along the rest of its walk after the bend he heads for (a tail, worked out once per bend).
local function tailOf(g)
    local pts, i = g.waypoints or {}, tonumber(g.index) or 1
    local last = pts[#pts]
    local sig = tostring(i) .. ':' .. #pts .. ':' .. (last and (tostring(last.map) .. tostring(last.x) .. tostring(last.y)) or '')
    if S.tailSig == sig then return S.tail end
    local sum, prev = 0, nil
    for k = i, #pts do
        local p = located(pts[k])
        if prev and prev.wx and p.wx and prev.continent == p.continent then
            sum = sum + math.sqrt((p.wx - prev.wx) ^ 2 + (p.wy - prev.wy) ^ 2)
        end
        prev = p
    end
    S.tailSig, S.tail = sig, sum
    return sum
end

-- ROUTE-20c (11-26: "we're just back to shortest path addon being like almost always wrong"; his screenshots: "Journey to
-- Westfall" leading while the beacon stood on Riverpaw Taskmaster, and still after our waypoint came off): Shortest Path
-- plans a trip of its own to any map pin, ours too, and it outlives the pin. A trip with no owner (or its Nearby
-- services') is no trip to follow, but for his corpse run.
function R.pinTrip(j)
    if type(j) ~= 'table' or (j.owner ~= nil and j.owner ~= 'Shortest Path Forever') then return false end
    return not G.call('UnitIsDeadOrGhost', 'player')
end

local function readGuide()
    local g, why = call('Guidance')
    local j = call('Journey')
    if R.pinTrip(j) then return nil end                                                    -- ROUTE-20c
    -- UI-14b (11-20: "nothing happens at all"): still searching is said ("Shortest Path is finding the way..."), never
    -- an empty arrow (ours only: a guide's search is not ours to show)
    if not g and not j then return (why == 'loading' and S.follow) and {why = why, owner = R.OWNER} or nil end
    local out = {why = why, owner = j and j.owner or (g and g.owner) or nil}
    out.title = j and j.goal and j.goal.title or nil
    out.left = j and tonumber(j.secondsLeft) or nil
    local leg = j and j.legs and j.legs[1] or nil
    out.leg = leg
    out.final = j and j.legs and #j.legs <= 1 or false
    if g and g.point then
        out.point = located(g.point)
        out.tail = tailOf(g)
    end
    return out
end

-- ROUTE-12: a far trip's place in a town: once he is in that town (the same capital, or within R.NEAR yd of it in a
-- town) ours takes over, its guidance paused; a pin's trip ends when he reaches it.
R.REPAUSE_EVERY = 2                -- ROUTE-12a: seconds between pauses of its guidance while ours leads (ours)
local function handOver()
    local d = S.dest
    -- ROUTE-12a (11-22, Ashgrove into Ironforge off the tram: "it started flip flopping waypoints"): while ours leads in the
    -- destination's town its guidance stays paused: one that comes back on is paused again, so one waypoint leads
    if d and S.follow and S.straight and S.straight.kind == 'dest' then
        local t = G.clock()
        if call('Active') == true and call('CurrentStop', R.OWNER) ~= nil and not G.inCombat()
                and (not S.repausedAt or t - S.repausedAt >= R.REPAUSE_EVERY) then
            S.repausedAt = t
            local ok = call('Pause', R.OWNER)
            R.note('its guidance came back: paused again', ok and nil or 'refused')
        end
        return
    end
    if not (d and S.follow) or S.straight then return end
    local here = NS.Pos and NS.Pos.read() or {}
    if not (NS.Pos.town and NS.Pos.town(here)) then return end
    local to = located({map = d.map, x = d.x, y = d.y})
    local same = here.map and NS.Pos.CAPITALS and NS.Pos.CAPITALS[here.map] and to.map == here.map
    local dist = NS.Pos.distance(here, to)
    if not (same or (dist and dist <= R.NEAR)) then return end
    local ok = call('Pause', R.OWNER)
    -- ROUTE-12g (11-24, Thelsamar: ours and its arrow swapped every 2 s): it will not pause: our trip ends here and our
    -- town arrow leads
    if not ok then
        R.note('in its town, it would not pause: our trip ends here')                                 -- ROUTE-15
        R.cancel()
        return
    end
    R.note('handed over in its town: its guidance paused')                                          -- ROUTE-15
    S.handed = true
    lead(d, 'dest')
end
local function arrived()
    if not (S.pin and S.straight and S.follow) then return end
    local here = NS.Pos and NS.Pos.read() or {}
    local dist = NS.Pos.distance(here, S.straight.place)
    if dist and dist <= R.ARRIVE then R.cancel() end
end

-- UI-14b (11-20, Sparkwright in Loch Modan, Find > Class trainer: "nothing happens at all"; Shortest Path took the trip to
-- Bink and showed no way there 15 s on): a trip of ours that Shortest Path has shown no way for R.NO_WAY s is led by our
-- straight arrow, the status line saying so; once it shows a way, its arrow leads again.
function R.noWayCheck(now)
    if not (S.follow and S.dest and S.sentAt) or S.handed then return end              -- ROUTE-12g: ours leads by design
    local g = S.guide
    if g and (g.point or g.leg) then
        if S.noWay then
            S.noWay = nil
            if S.straight and S.straight.kind == 'dest' then unlead() end
        end
        return
    end
    if S.noWay or now - S.sentAt < R.NO_WAY or (S.straight and S.straight.kind ~= 'dest') then return end
    S.noWay = (g and g.why) or 'none'
    lead(S.dest, 'dest')
    local text = string.format('Shortest Path found no way to %s yet%s: the arrow points straight at it.', tostring(S.dest.title),
        S.noWay == 'loading' and ' (still searching)' or '')
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
end

-- What our arrow shows now, or nil when it runs nothing (our arrow then points as before).
function R.guide()
    if S.walk then                                                     -- ROUTE-09: the circuit's point, ours
        local t = G.clock()
        if not S.walkAt or t - S.walkAt >= R.GUIDE_EVERY then
            S.walkAt = t
            pcall(R.walkStep)
        end
        if S.walk then return S.walk.guide end
    end
    if not R.on() then return nil end
    if S.follow and S.legs then pcall(R.legTick)                                          -- JOURNEY-09
    elseif S.follow and R.ours() then pcall(R.takeLegs) end
    local now = G.clock()
    local here = NS.Pos and NS.Pos.read() or {}
    local moved = S.gx ~= here.wx or S.gy ~= here.wy
    local every = moved and R.GUIDE_EVERY or R.GUIDE_IDLE
    if not (S.guideAt and now - S.guideAt < every and not S.guideDirty) then
        S.guideAt, S.guideDirty, S.gx, S.gy = now, nil, here.wx, here.wy
        pcall(handOver)
        pcall(arrived)
        S.guide = (not (S.straight and S.follow) or S.noWay) and readGuide() or nil
        pcall(R.noWayCheck, now)
    end
    if S.straight and S.follow then                                     -- ROUTE-03, ROUTE-12: ours leads, straight
        local s = S.straight
        s.guide = s.guide or {title = s.title, point = s.place, final = true, straight = true, tail = 0}
        local h = R.hop(s.place)                                                  -- ROUTE-20b: by the path's turns
        s.guide.point, s.guide.tail = h and h.point or s.place, h and h.tail or 0
        if NS.Arrow and NS.Arrow.followPin then pcall(NS.Arrow.followPin, s.place, h) end
        return s.guide
    end
    -- ROUTE-05 (11-18: "lets go back to our own arrow that just points the straight line"): a guide's route
    -- (RestedXP) is not ours to show: our arrow points at our row
    if S.guide and guideOwner(S.guide.owner) then return nil end
    return S.guide
end

---------------------------------------------------------------------------------------------------
-- ROUTE-20b (11-25, B: "It walks Shortest Path's path, corner to corner"): a place on his own map goes by the next turn of
-- Shortest Path's walking path to it (its WalkPath: the turns as map places); a turn within R.HOP_PASSED yd is passed;
-- {point, tail (the path's yards after it), left (turns left)} or nil (no path: straight at the place).
R.HOP_PASSED = 25           -- yd: a turn reached (Shortest Path's own, its arrow's PASSED)
R.HOP_STRAY = 60            -- yd past a turn's leg: off the path, asked again (ours)
R.HOP_AGAIN = 5             -- seconds between two asks for one place (ours)
R.HOP_OWNER = R.OWNER .. ':hop'
local hopS = {}
R.hopState = function() return hopS end
function R.hop(dest)
    if not (dest and dest.map and dest.x and dest.y) or not R.on() then return nil end
    local here = NS.Pos and NS.Pos.read() or {}
    if here.instance or not (here.map and here.x and here.y) then return nil end
    local to = located(dest)
    local direct = NS.Pos.distance(here, to)
    if not direct or direct <= R.HOP_PASSED then return nil end                  -- here, or another continent
    local key = string.format('%s:%.4f:%.4f', tostring(dest.map), dest.x, dest.y)
    if hopS.key ~= key then hopS = {key = key} end
    local now = G.clock()
    local function ask()
        if hopS.asking or (hopS.at and now - hopS.at < R.HOP_AGAIN) or G.inCombat() then return end
        hopS.at, hopS.asking, hopS.from = now, true, {wx = here.wx, wy = here.wy, continent = here.continent}
        local mine = key
        local cancel, refusal = call('WalkPath', R.HOP_OWNER, {map = here.map, x = here.x, y = here.y},
            {map = dest.map, x = dest.x, y = dest.y}, function(path, reason)
                if hopS.key ~= mine then return end
                hopS.asking = nil
                local pts = type(path) == 'table' and type(path.waypoints) == 'table' and path.waypoints or nil
                if pts and #pts > 0 then
                    local list = {}
                    for _, p in ipairs(pts) do list[#list + 1] = located(p) end
                    hopS.points, hopS.i, hopS.why = list, 1, nil
                else
                    hopS.points, hopS.why = nil, reason
                end
                redraw()
            end)
        if not cancel then hopS.asking, hopS.why = nil, refusal end
    end
    local pts = hopS.points
    if not pts then ask(); return nil end
    while hopS.i < #pts and (NS.Pos.distance(here, pts[hopS.i]) or math.huge) <= R.HOP_PASSED do hopS.i = hopS.i + 1 end
    local i = hopS.i
    local p = pts[i]
    local d = NS.Pos.distance(here, p)
    local leg = NS.Pos.distance(i > 1 and pts[i - 1] or hopS.from or here, p) or 0
    if not d or d > (leg or 0) + R.HOP_STRAY then hopS.points = nil; ask(); return nil end     -- off the path
    if i >= #pts then return nil end                                         -- its last stretch: straight at the place
    local tail = 0
    for k = i, #pts - 1 do tail = tail + (NS.Pos.distance(pts[k], pts[k + 1]) or 0) end
    tail = tail + (NS.Pos.distance(pts[#pts], to) or 0)
    return {point = p, tail = tail, left = #pts - i}
end

---------------------------------------------------------------------------------------------------
-- ROUTE-05a (11-18: "hearthstone is a good addition"): when its quickest step is the Hearthstone, the big button uses it.

local hearthRow = {id = 'route:hearth', kind = 'hearth', title = 'Use your Hearthstone', stop = 'here', steps = {},
    rule = 'ROUTE-05a', why = 'Shortest Path: the quickest way from here starts with your Hearthstone'}

function R.hearthRow()
    local g = R.guide()
    local leg = R.legNow() or (g and g.leg)                                               -- JOURNEY-09: ours first
    if not (leg and leg.mode == 'teleport') then return nil end
    local name = G.call('C_Item.GetItemNameByID', R.HEARTHSTONE) or 'Hearthstone'
    if not tostring(leg.text or ''):find(name, 1, true) then return nil end
    if not R.hearthReady() then return nil end                                   -- ROUTE-05b
    return hearthRow
end

-- ROUTE-05d (11-27: "3. yes" to casting a teleport for a trip when it saves 5 minutes or more and a rune is in the bags;
-- "shortest path already uses teleport"): Shortest Path plans the class teleports itself (its "Use class teleports", the
-- reagent in the bags, its "Minimum teleport saving" set to 5 min, OTHER-16); when its quickest step is one of his
-- teleports, the big button casts it ("Cast Teleport: Stormwind").
local teleRow = {id = 'route:teleport', kind = 'teleport', stop = 'here', steps = {}, rule = 'ROUTE-05d'}
function R.teleportRow()
    local g = R.guide()
    local leg = R.legNow() or (g and g.leg)                                               -- JOURNEY-09: ours first
    if not (leg and leg.mode == 'teleport') then return nil end
    local text = tostring(leg.text or ''):gsub('|T.-|t', '')
    local sp = NS.store and NS.store:get('spells', G.charKey())
    local name
    for n in pairs(type(sp) == 'table' and type(sp.known) == 'table' and sp.known or {}) do
        n = tostring(n)
        if n:find('^Teleport') and text:find(n, 1, true) and (not name or #n > #name) then name = n end
    end
    if not name then return nil end
    teleRow.title, teleRow.spell = 'Cast ' .. name, name
    teleRow.why = string.format('Shortest Path: the quickest way to %s starts with %s%s', tostring(g.title or 'your stop'),
        name, g.left and string.format(' (about %d min in all)', math.floor(g.left / 60 + 0.5)) or '')
    return teleRow
end
R.teleportKind = {
    label = function(row) return row.title, G.call('UnitCastingInfo', 'player') and 'grey' or 'ready' end,
    secure = function(row)
        if G.call('UnitCastingInfo', 'player') or not row.spell then return nil end
        return {type = 'spell', spell = row.spell}
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if G.call('UnitCastingInfo', 'player') then return 'busy', 'Casting: press again when it ends' end
        return 'skip', 'Press the big button: the game wants that press for the teleport'
    end,
}
if NS.Act and NS.Act.kind then NS.Act.kind('teleport', R.teleportKind) end

-- ROUTE-05b (11-23, the whole-process review: the Hearthstone took the button ahead of every row while it was on its
-- cooldown, each press "Item is not ready yet"): the stone in the bags and off its cooldown, as the client reads it
-- (a client that cannot say counts as ready, as before).
function R.hearthReady()
    if not R.hearthSlot() then return false end
    local start, duration = G.call('C_Container.GetItemCooldown', R.HEARTHSTONE)
    if start == nil then start, duration = G.call('GetItemCooldown', R.HEARTHSTONE) end
    if G.secret(start, duration) then return true end                        -- OTHER-14n: cannot say: ready
    start, duration = tonumber(start) or 0, tonumber(duration) or 0
    if start > 0 and duration > 2 and start + duration > (G.call('GetTime') or 0) then return false end
    return true
end

-- The Hearthstone's bag and slot, or nil.
function R.hearthSlot()
    for bag = 0, 4 do
        local n = G.call('C_Container.GetContainerNumSlots', bag) or 0
        for slot = 1, n do
            local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
            local id = type(info) == 'table' and info.itemID or G.call('C_Container.GetContainerItemID', bag, slot)
            if id == R.HEARTHSTONE then return bag, slot end
        end
    end
    return nil
end

R.hearthKind = {
    label = function(row) return row.title, R.hearthReady() and 'ready' or 'grey' end,      -- ROUTE-05b
    secure = function()
        local bag, slot = R.hearthSlot()
        if bag then return {type = 'item', item = bag .. ' ' .. slot} end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        return 'skip', 'Press the big button: the game wants that press for the Hearthstone'
    end,
}
if NS.Act and NS.Act.kind then NS.Act.kind('hearth', R.hearthKind) end

---------------------------------------------------------------------------------------------------

-- For "Send debug" (Game/Debug.lua): the stops we sent, its journey's steps now, its walking settings.
function R.debug()
    local circuit = S.walk and string.format('%s; waypoint put back %d times', tostring(S.walk.guide and S.walk.guide.title
        or S.walk.name), S.walk.putBack or 0) or nil                                                      -- ROUTE-09
    if not R.on() then return {on = false, circuit = circuit} end
    local out = {on = true, circuit = circuit, follow = S.follow, ours = R.ours(), stops = {}, legs = {}, auto = S.autoKey}
    if S.straight then out.lead = tostring(S.straight.kind) .. ': ' .. tostring(S.straight.title) end   -- ROUTE-12
    if S.dest then out.dest = tostring(S.dest.title) end
    for i, st in ipairs(S.stops or {}) do
        out.stops[i] = string.format('%s (map %s, %.1f, %.1f)%s%s', tostring(st.title), tostring(st.map), (st.x or 0) * 100,
            (st.y or 0) * 100, st.npc and (' npc ' .. st.npc) or '', st.hold and ' held' or '')
    end
    -- 11-18 (Carla Granger 840 yd along its path, about 40 yd away): the walk it leads along, measured
    local g, gwhy = call('Guidance')
    out.guideWhy = gwhy
    out.sentAgo = S.sentAt and math.floor(G.clock() - S.sentAt + 0.5) or nil       -- UI-14b
    out.noWay = S.noWay
    if g and g.point then
        local p = located(g.point)
        local here = NS.Pos and NS.Pos.read() or {}
        local d = NS.Pos.distance(here, p) or 0
        out.walk = string.format('next bend %d yd, then %d yd more over %d bends (bend %s of %d)', math.floor(d + 0.5),
            math.floor(tailOf(g) + 0.5), #(g.waypoints or {}), tostring(g.index), #(g.waypoints or {}))
    end
    local j, jwhy = call('Journey')
    out.journeyWhy = jwhy
    if j then
        out.goal = j.goal and j.goal.title or nil
        out.owner = j.owner
        out.secondsLeft = j.secondsLeft
        for i, leg in ipairs(j.legs or {}) do
            out.legs[i] = string.format('%s: %s, %d s', tostring(leg.mode), tostring(leg.text), tonumber(leg.seconds) or 0)
        end
    end
    out.ended = call('Ended', R.OWNER)
    local db = rawget(_G, 'ShortestPathForeverDB')
    if type(db) == 'table' then
        out.settings = string.format('arrow %s, followRoads %s, roadDetour %s, arrivalDistance %s, useHearthstone %s',
            tostring(db.arrow), tostring(db.followRoads), tostring(db.roadDetour), tostring(db.arrivalDistance),
            tostring(db.useHearthstone))
    end
    return out
end

-- Its changes (a bend passed, a stop reached, a replan, a route of his own started or ended) redraw our arrow at once,
-- and the companion looks again (a route of his that ended lets ours start).
function R.register()
    local a = api()
    if not (a and type(a.Subscribe) == 'function') or S.subscribed then return end
    local ok = pcall(a.Subscribe, function(changes)
        S.guideDirty = true
        redraw()
        if type(changes) == 'table' and (changes.ended or changes.started or changes.changed) and NS.Companion
            and NS.Companion.refresh then
            pcall(NS.Companion.refresh)
        end
    end)
    S.subscribed = ok
end

if G and G.on then
    G.on('PLAYER_LOGIN', function() pcall(R.register) end)
    G.on('PLAYER_REGEN_ENABLED', function()                              -- after combat: what waited goes on
        if #S.queue > 0 or #S.walkQueue > 0 then wake() end
        if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    end)
end
