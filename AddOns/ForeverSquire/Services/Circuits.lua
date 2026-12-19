-- ForeverSquire service: Circuits (squire/spec/travel.md; ArthasForever2's Game/Route.lua R.runCircuit, R.circuitFor,
-- R.chooseArea, R.walkStep: FARM-33, ROUTE-09).
-- FARM-33 (11-18: "is it possible for you to calculate a route with many waypoints that takes me through the nodes not to
-- them"; "how can we account for the actual runnable map thats possible"; "lapsize doesn't matter, at all, getting the
-- resource is what matter"): a herb or ore pick's circuit goes through the node spots themselves, one waypoint a spot:
-- a run's area from the run planner (its nodes there), or a node pick's every spot in the zone in the area where the most
-- nodes come round each minute; close ones (10 yd) merged; the shortest walk round them, by Shortest Path's real walking
-- yards between the spots where it has answered (Travel's walks, kept in the saved file), else the straight line; a spot
-- it finds no walk to left out. The other nodes his skills gather join where they lie within 40 yd of the path. It learns
-- from his laps (kept in the saved file): a spot passed by without reaching it on 2 laps is left out; where he walks much
-- longer than the line between two spots (1.6x and 60 yd more, seen twice) a bend goes in where he turned. Each lap's end
-- works it out again with what it taught.
-- ROUTE-09 (11-18: "then we use waypoints to get me around the circuit that will just keep repeating once i've done a
-- full looop"): at the picked spot (his map, within 400 yd of a point) while the farm pick's row leads, our waypoint and
-- compass lead round it (Trips pins its point, Wayfinding shows it): from the point nearest him, the next once he is
-- within 25 yd, after the last round again, a chat line at each lap's end. Shortest Path never walks it: Trips' trip there
-- ends once it starts, and a far trip to it ends at its spot nearest him. It ends when he leaves the spot or the pick ends;
-- his Stop holds it until he has left the spot. Worked out in slices, only when the pick or what it learned changes.
local _, FS = ...
local C = FS.module('Circuits', {
    job = 'Leads round a picked herb or ore spot: a waypoint a node spot, lap after lap, learning from his laps.',
    saved = {version = 1, limit = 150000},
})
C.PICK_ROW = 'Farming:pick'  -- the farm pick's row, as the Director names it (Farming's need, or its mode's step)
C.MERGE = 10                 -- yd: spots this close are one (FARM-33)
C.RESPAWN = 5                -- minutes: a lap shorter than this meets nodes not back yet (FARM-33, ours)
C.SPEED = 7                  -- yards a second on foot
C.NEAR_PATH = 40             -- yd: another node his skills gather joins this near the path (FARM-33)
C.RADII = {200, 350, 500, 750, 1000, 1500}  -- an area's reach round a centre (ArthasForever2's)
C.CENTERS = 24               -- spots tried as an area's centre (ArthasForever2's)
C.WALK_NEIGHBOURS = 12       -- each spot's real walks asked to its nearest this many (ArthasForever2's)
C.REACH = 25                 -- ROUTE-09: yd, a point reached
C.NEAR = 400                 -- ROUTE-09: yd from a point, he is at the spot
C.SKIP_AHEAD = 3             -- a later point reached within this many on: the ones before it were passed by
C.MISSED_DROP = 2            -- FARM-33: laps a spot is passed by before it is left out
C.BEND_RATIO, C.BEND_EXTRA, C.BEND_SEEN = 1.6, 60, 2   -- FARM-33: a bend, walked this much longer and more, seen twice
C.TRACK_STEP = 10            -- yd between two remembered steps of his walk
C.SLICE_MS = 3               -- milliseconds of working out a frame (OTHER-14)
C.STEP = 200                 -- work between two looks at the clock
C.KIND_SKILL = {herb = 'Herbalism', mine = 'Mining'}

local circuit                -- the circuit worked out: {key, sig, map, name, label, points = {{map, x, y, wx, wy, node, bend}}}
local building               -- the sig being worked out
local walk                   -- the walk round it: {key, points, i, done, laps, from, track, lapAt}
local walkOff                -- ROUTE-09: the circuit his Stop held, until he has left its spot
local entry                  -- {key, place}: where a far trip to it ends

local function now() return FS.game.now() end
local function yd(a, b)
    if not (a and b and a.wx and b.wx) or (a.continent and b.continent and a.continent ~= b.continent) then return 1e9 end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end
local function pk(p) return string.format('%d:%.4f:%.4f', p.map, (p.x or 0) / 100, (p.y or 0) / 100) end
local function tick(st)
    st.n = (st.n or 0) + 1
    if st.n % C.STEP == 0 and coroutine.running() and FS.game.ms() - (st.t0 or 0) >= C.SLICE_MS then coroutine.yield() end
end

-- What he learned on a circuit (kept in the saved file): {missed = {[spot] = laps}, bends = {[from>to] = {map, x, y,
-- seen}}, rev}.
local function learned(key)
    local s = C:saved()
    if not s then return {missed = {}, bends = {}} end
    s.circuits = s.circuits or {}
    local c = s.circuits[key]
    if type(c) ~= 'table' then c = {missed = {}, bends = {}}; s.circuits[key] = c end
    c.missed, c.bends = c.missed or {}, c.bends or {}
    return c
end
C.learned = learned

-- What the pick farms: a run's area and nodes, or a herb or ore node's every spot in its zone; nil for a mob's.
function C.target()
    local p = FS.ask('Farming', 'pick')
    local map = p and p.place and p.place.map
    if not map then return nil end
    if p.kind == 'run' and type(p.run) == 'table' and type(p.run.nodes) == 'table' and #p.run.nodes > 0 then
        return {key = p.run.key or ('run:' .. tostring(p.zone)), map = map, zone = p.zone, nodes = p.run.nodes,
                center = p.place, radius = p.run.radius, label = p.label, name = 'Run in ' .. tostring(p.zone)}
    end
    local kind, name = tostring(p.key or ''):match('^(%a+):(.-):')
    if p.kind == 'spot' and C.KIND_SKILL[kind or ''] and name and name ~= '' then
        return {key = name .. '|' .. tostring(p.zone), map = map, zone = p.zone, nodes = {name}, choose = true, label = p.label,
                name = name, others = true}
    end
    return nil
end

------------------------------------------------------------------------------------------------- the circuit
-- A node's spots on a map, in world yards, close ones one: Gather data's and his own finds (FARM-30).
local function spotsOf(name, kind, map, st)
    local raw = {}
    local data = FS.ask('Gather data', 'spots', kind, map) or {}
    local found = FS.ask('Gathering', 'found', kind, map) or {}
    for _, list in ipairs({data[name] or {}, found[name] or {}}) do
        for i = 1, #list - 1, 2 do raw[#raw + 1] = {list[i], list[i + 1]} end
    end
    local out = {}
    for _, q in ipairs(raw) do
        tick(st)
        local cont, wx, wy = FS.game.toWorld(map, q[1], q[2])
        if wx then
            local s = {map = map, x = q[1], y = q[2], wx = wx, wy = wy, continent = cont, node = name}
            local dup = false
            for _, o in ipairs(out) do if yd(o, s) < C.MERGE then dup = true; break end end
            if not dup then out[#out + 1] = s end
        end
    end
    return out
end

local function lapYards(sub, center)
    local far = 0
    for _, s in ipairs(sub) do far = math.max(far, yd(center, s)) end
    return math.max(2 * far, 0.75 * math.sqrt(#sub * math.pi * far * far))
end
-- Where the most nodes come round each minute (a lap under C.RESPAWN meets nodes not back yet): {sub, center, radius}.
function C.chooseArea(spots, st)
    local n = #spots
    if n < 4 then return {sub = spots, center = spots[1], radius = math.huge} end
    local step = math.max(1, math.floor(n / C.CENTERS))
    local best
    for ci = 1, n, step do
        local c = spots[ci]
        local last
        for _, rad in ipairs(C.RADII) do
            local sub = {}
            for _, s in ipairs(spots) do tick(st); if yd(c, s) <= rad then sub[#sub + 1] = s end end
            if #sub >= 3 and #sub ~= last then
                last = #sub
                local rate = #sub / math.max(lapYards(sub, c) / C.SPEED / 60, C.RESPAWN)
                if not best or rate > best.rate then best = {rate = rate, sub = sub, center = c, radius = rad} end
            end
        end
    end
    return best
end

-- The walk between two spots: Shortest Path's real yards when it answered (false: no walk), else the straight line.
local function cost(a, b)
    local w = FS.ask('Travel', 'walkKnown', a, b)
    if w == false then return 1e6 end
    return w or yd(a, b)
end
-- A closed walk through the points: the nearest next from the first, then shortened by turning stretches round (2-opt).
function C.tour(pts, st)
    local n = #pts
    if n < 2 then return pts end
    local memo = {}
    local function c(i, j)
        local k = i * 10000 + j
        local v = memo[k]
        if not v then v = cost(pts[i], pts[j]); memo[k] = v end
        return v
    end
    local order, used = {1}, {[1] = true}
    for _ = 2, n do
        local last, best, bestC = order[#order], nil, nil
        for j = 1, n do
            if not used[j] then
                tick(st)
                local v = c(last, j)
                if not bestC or v < bestC then best, bestC = j, v end
            end
        end
        order[#order + 1] = best
        used[best] = true
    end
    if n >= 4 then
        for _ = 1, 30 do
            local better = false
            for a = 1, n - 2 do
                for b = a + 2, n do
                    tick(st)
                    if not (a == 1 and b == n) then
                        local i, i2, j, j2 = order[a], order[a + 1], order[b], order[b % n + 1]
                        if c(i, j) + c(i2, j2) < c(i, i2) + c(j, j2) - 0.5 then
                            local lo, hi = a + 1, b
                            while lo < hi do order[lo], order[hi] = order[hi], order[lo]; lo, hi = lo + 1, hi - 1 end
                            better = true
                        end
                    end
                end
            end
            if not better then break end
        end
    end
    local ring = {}
    for _, i in ipairs(order) do ring[#ring + 1] = pts[i] end
    return ring
end

local function sigOf(t)
    local L = learned(t.key)
    local ranks = {}
    for kind, prof in pairs(C.KIND_SKILL) do ranks[#ranks + 1] = kind .. tostring((FS.ask('Characters', 'skill', prof))) end
    table.sort(ranks)
    return string.format('%s|%d|%d|%s', t.key, L.rev or 0, C.terrainRev or 0, table.concat(ranks, ','))
end

function C.build(t, st)
    local L = learned(t.key)
    local pts = {}
    for _, name in ipairs(t.nodes) do
        local n = FS.ask('Drops', 'node', name)
        if n and C.KIND_SKILL[n.kind] then
            for _, s in ipairs(spotsOf(name, n.kind, t.map, st)) do
                local dup = false
                for _, o in ipairs(pts) do if yd(o, s) < C.MERGE then dup = true; break end end
                if not dup and (L.missed[pk(s)] or 0) < C.MISSED_DROP then pts[#pts + 1] = s end
            end
        end
    end
    local center, radius
    if t.choose then
        local area = #pts > 0 and C.chooseArea(pts, st) or nil
        if not area then return nil end
        pts, center, radius = area.sub, area.center, area.radius
    elseif t.center then
        local cont, wx, wy = FS.game.toWorld(t.center.map, t.center.x, t.center.y)
        center, radius = {wx = wx, wy = wy, continent = cont}, t.radius or math.huge
        local keep = {}
        for _, s in ipairs(pts) do if not wx or yd(center, s) <= radius then keep[#keep + 1] = s end end
        pts = keep
    end
    -- a spot every answered walk says there is no way to is left out
    local keep = {}
    for i, p in ipairs(pts) do
        local known, reach = 0, 0
        for j, q in ipairs(pts) do
            if i ~= j then
                tick(st)
                local w = FS.ask('Travel', 'walkKnown', p, q)
                if w ~= nil then known = known + 1 end
                if type(w) == 'number' then reach = reach + 1 end
            end
        end
        if known == 0 or reach > 0 then keep[#keep + 1] = p end
    end
    pts = keep
    if #pts == 0 then return nil end
    local ring = C.tour(pts, st)
    -- the other nodes his skills gather, where they lie near the path (the cheapest place in it)
    if t.others and center then
        local mine = {}
        for _, name in ipairs(t.nodes) do mine[name] = true end
        for kind, prof in pairs(C.KIND_SKILL) do
            local rank = FS.ask('Characters', 'skill', prof)
            if rank and rank > 0 then
                for name in pairs(FS.ask('Gather data', 'spots', kind, t.map) or {}) do
                    local n = not mine[name] and FS.ask('Drops', 'node', name)
                    if n and n.kind == kind and rank >= (tonumber(n.skill) or 0) then
                        for _, s in ipairs(spotsOf(name, kind, t.map, st)) do
                            if yd(center, s) <= (radius or 0) + C.NEAR_PATH and (L.missed[pk(s)] or 0) < C.MISSED_DROP then
                                local bestK, bestAdd
                                for k = 1, #ring do
                                    tick(st)
                                    local a, b = ring[k], ring[k % #ring + 1]
                                    local add = yd(a, s) + yd(s, b) - yd(a, b)
                                    if not bestAdd or add < bestAdd then bestK, bestAdd = k, add end
                                end
                                local dup = false
                                for _, o in ipairs(ring) do if yd(o, s) < C.MERGE then dup = true; break end end
                                if bestK and not dup and bestAdd <= 2 * C.NEAR_PATH then table.insert(ring, bestK + 1, s) end
                            end
                        end
                    end
                end
            end
        end
    end
    -- the bends he showed it (seen twice), between the two spots they lie between
    local out = {}
    for k, s in ipairs(ring) do
        out[#out + 1] = s
        local nxt = ring[k % #ring + 1]
        local b = L.bends[pk(s) .. '>' .. pk(nxt)]
        if type(b) == 'table' and (b.seen or 0) >= C.BEND_SEEN and b.map and b.x and b.y then
            local cont, wx, wy = FS.game.toWorld(b.map, b.x, b.y)
            out[#out + 1] = {map = b.map, x = b.x, y = b.y, wx = wx, wy = wy, continent = cont, bend = true}
        end
    end
    return {key = t.key, map = t.map, name = t.name, label = t.label, points = out}
end

-- With Shortest Path, the real walks between the circuit's spots are asked once (Travel keeps them by its walking maps'
-- version); once they are in, the circuit is worked out again with them.
local asked
local function askTerrain(c)
    if not FS.game.spf() or (asked and asked.key == c.key) then return end
    asked = {key = c.key, pairs = {}}
    local pts = {}
    for _, p in ipairs(c.points) do if not p.bend then pts[#pts + 1] = p end end
    for _, p in ipairs(pts) do
        local near = {}
        for _, q in ipairs(pts) do if q ~= p then near[#near + 1] = q end end
        table.sort(near, function(a, b) return yd(p, a) < yd(p, b) end)
        for k = 1, math.min(C.WALK_NEIGHBOURS, #near) do
            local q = near[k]
            if FS.ask('Travel', 'walkKnown', p, q) == nil then
                FS.ask('Travel', 'walkBetween', p, q)
                asked.pairs[#asked.pairs + 1] = {p, q}
            end
        end
    end
end
local function terrainIn()
    if not asked or asked.done or #asked.pairs == 0 then return false end
    for _, pq in ipairs(asked.pairs) do if FS.ask('Travel', 'walkKnown', pq[1], pq[2]) == nil then return false end end
    asked.done = true
    return true
end

-- The circuit for the pick, once worked out (a task works it out in slices); nil meanwhile, or when it has none.
function C.circuit()
    local t = C.target()
    if not t then circuit = nil; return nil end
    local sig = sigOf(t)
    if circuit and circuit.sig == sig then return circuit.points and #circuit.points > 0 and circuit or nil end
    if building == sig then return circuit and circuit.key == t.key and circuit.points and circuit or nil end
    building = sig
    local st = {}
    local co = coroutine.create(function() return C.build(t, st) end)
    C:task(function()
        if building ~= sig then return nil end
        st.t0 = FS.game.ms()
        local ok, res = coroutine.resume(co)
        if not ok then building = nil; error(res) end
        if coroutine.status(co) == 'dead' then
            building = nil
            circuit = res or {key = t.key, points = {}}
            circuit.sig = sig
            if res then askTerrain(res) end
            C.update()
            return nil
        end
        return true                                    -- more next frame
    end, {label = 'circuit'})
    return circuit and circuit.key == t.key and circuit.points and #circuit.points > 0 and circuit or nil
end

------------------------------------------------------------------------------------------------------ the walk
local function here() return FS.ask('Travel', 'here') end
local function nearestPoint(c, h)
    local best, bestD
    for i, p in ipairs(c.points) do
        local d = yd(h, p)
        if not p.bend and (not bestD or d < bestD) then best, bestD = i, d end
    end
    return best, bestD
end

-- Whether he is at the pick's circuit with its row leading (ROUTE-09); the circuit then.
local function atCircuit()
    if FS.ask('Travel', 'flying') then return nil end
    local h = here()
    if not (h and h.wx and h.map) or h.instance then return nil end
    local c = C.circuit()
    if not (c and c.map == h.map) then return nil end
    local i, d = nearestPoint(c, h)
    if not i or d > C.NEAR then return nil end
    return c, i
end
local function leads()
    local r = FS.ask('Director', 'leading')
    return r ~= nil and r.id == C.PICK_ROW and not r.wait
end

local function say(text) FS.game.say(text) end

local function startWalk(c, i, laps)
    walk = {key = c.key, name = c.name, label = c.label, points = c.points, i = i, laps = laps or 0, done = 0,
            track = {}, lapAt = FS.game.time()}
    C:announce('point', C.way())
end
local function endWalk()
    if not walk then return end
    walk = nil
    C:announce('point', nil)
end

-- His walk since the last spot, a step every C.TRACK_STEP yd (for the bends).
local function track(w, h)
    local t = w.track
    local last = t[#t]
    if h.wx and (not last or yd(last, h) >= C.TRACK_STEP) and #t < 300 then
        t[#t + 1] = {map = h.map, x = h.x, y = h.y, wx = h.wx, wy = h.wy, continent = h.continent}
    end
end
local function offLine(p, a, b)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local len2 = dx * dx + dy * dy
    if len2 == 0 then return yd(p, a) end
    local t = math.max(0, math.min(1, ((p.wx - a.wx) * dx + (p.wy - a.wy) * dy) / len2))
    return math.sqrt((p.wx - (a.wx + t * dx)) ^ 2 + (p.wy - (a.wy + t * dy)) ^ 2)
end
-- A spot reached: no longer missed; from the spot before it straight on, a walk much longer than the line is a bend
-- (where his walk lay farthest from the line), counted, used once seen twice.
local function reachedSpot(w, from, to)
    local L = learned(w.key)
    if not to.bend and L.missed[pk(to)] then L.missed[pk(to)] = nil end
    if from and not from.bend and not to.bend and #w.track > 1 then
        local len, prev = 0, from
        for _, p in ipairs(w.track) do len = len + yd(prev, p); prev = p end
        len = len + yd(prev, to)
        local straight = yd(from, to)
        if len > straight * C.BEND_RATIO and len - straight > C.BEND_EXTRA then
            local far, farD
            for _, p in ipairs(w.track) do
                local d = offLine(p, from, to)
                if not farD or d > farD then far, farD = p, d end
            end
            local k = pk(from) .. '>' .. pk(to)
            local b = type(L.bends[k]) == 'table' and L.bends[k] or {seen = 0}
            b.map, b.x, b.y, b.seen = far.map, far.x, far.y, (b.seen or 0) + 1
            L.bends[k] = b
            if b.seen == C.BEND_SEEN then L.rev = (L.rev or 0) + 1 end
        end
    end
    w.track = {}
end

-- Within 25 yd of its point (or of one of the next 3: the ones before it passed by): the next one; after a whole lap,
-- round again, worked out anew with what the lap taught.
function C.step()
    local w = walk
    local h = here()
    if not (w and h and h.wx) then return end
    track(w, h)
    local n = #w.points
    local reached
    for k = 0, math.min(C.SKIP_AHEAD, n - 2 >= 0 and n - 2 or 0) do                  -- never round to the one just reached
        local p = w.points[(w.i - 1 + k) % n + 1]
        if yd(h, p) <= C.REACH then reached = k; break end
    end
    if not reached then return end
    local L = learned(w.key)
    for k = 0, reached - 1 do                                                       -- passed by without reaching them
        local p = w.points[(w.i - 1 + k) % n + 1]
        if not p.bend and yd(h, p) > 2 * C.REACH then
            local key = pk(p)
            L.missed[key] = (L.missed[key] or 0) + 1
            if L.missed[key] == C.MISSED_DROP then L.rev = (L.rev or 0) + 1 end
        end
    end
    local idx = (w.i - 1 + reached) % n + 1
    reachedSpot(w, reached == 0 and w.from or nil, w.points[idx])
    w.from = w.points[idx]
    w.i = idx % n + 1
    w.done = w.done + reached + 1
    if w.done >= n then
        w.laps, w.done = w.laps + 1, w.done - n
        say(string.format('%s: lap %d done, round again.', tostring(w.name), w.laps))
        local spots = 0
        for _, p in ipairs(w.points) do if not p.bend then spots = spots + 1 end end
        C:announce('lap', w.key, w.laps, spots, (FS.game.time() - (w.lapAt or FS.game.time())) / 60)
        w.lapAt = FS.game.time()
        local c = C.circuit()                                     -- what the lap taught: worked out anew
        if c and c.points ~= w.points then
            local i = nearestPoint(c, h)
            startWalk(c, i or 1, w.laps)
            return
        end
    end
    C:announce('point', C.way())
end

-- Starts, keeps or ends the walk.
function C.update()
    local c, i = nil, nil
    if leads() then c, i = atCircuit() end
    if not c then
        if walk then endWalk() end
        if walkOff and not atCircuit() then walkOff = nil end            -- he has left the spot: his Stop is spent
        return
    end
    if walkOff == c.key then return end
    if walk and walk.key == c.key then
        if walk.points ~= c.points then                                    -- the real walks came in: worked out anew
            startWalk(c, (nearestPoint(c, here())), walk.laps)
            return
        end
        C.step()
        return
    end
    startWalk(c, i)
end

-- What leads now, for Trips and Wayfinding: the point he heads for, named for its node, "3 of 12", the lap.
function C.way()
    local w = walk
    if not w then return nil end
    local p = w.points[w.i]
    if not p then return nil end
    local n = #w.points
    local words = p.bend and string.format('%s · on the way', tostring(w.name))
        or string.format('%s · %d of %d', tostring(p.node or w.name), w.done % n + 1, n)
    if w.laps > 0 then words = words .. string.format(' · lap %d', w.laps + 1) end
    return {id = C.PICK_ROW, place = {map = p.map, x = p.x, y = p.y, name = p.bend and 'On the way' or p.node},
            words = words, mode = 'walk', n = w.done % n + 1, of = n, lap = w.laps + 1, circuit = true}
end

-- FARM-33: a far trip to the pick ends at its circuit's spot nearest him (worked out once a circuit).
function C.entry()
    local c = C.circuit()
    if not c then return nil end
    if entry and entry.key == c.key then return entry.place end
    local h = here()
    if not (h and h.wx) then return nil end
    local i = nearestPoint(c, h)
    local p = i and c.points[i]
    if not p then return nil end
    entry = {key = c.key, place = {map = p.map, x = p.x, y = p.y, name = p.node}}
    return entry.place
end

for _, e in ipairs({'Director.list', 'Travel.changed', 'Travel.moved', 'Farming.steps', 'Characters.profSkills'}) do
    C:listen(e, function() C.update() end)
end
C:listen('Travel.walks', function()
    if terrainIn() then C.terrainRev = (C.terrainRev or 0) + 1; C.update() end
end)
-- ROUTE-09: his Stop holds the circuit until he has left its spot.
C:listen('Companion.stop', function() if walk then walkOff = walk.key; endWalk() end end)
C.def.off = function() endWalk() end

C:answer('way', C.way)
C:answer('entry', C.entry)
C:answer('circuit', function() local c = C.circuit(); return c end)
C:answer('debug', function()
    local c = circuit
    return {key = c and c.key, points = c and c.points and #c.points or 0, building = building ~= nil,
            walk = walk and {i = walk.i, done = walk.done, laps = walk.laps, n = #walk.points} or nil, off = walkOff,
            terrain = asked and {asked = #asked.pairs, done = asked.done} or nil}
end)
