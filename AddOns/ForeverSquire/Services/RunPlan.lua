-- ForeverSquire service: Run planner (squire/spec/farming.md; ArthasForever2's Rules/RunPlan.lua, the logic of
-- UI/RunPlanner.lua and Game/Farm.lua's run checks and laps: FARM-31, 32, 32a, 32b, 34, 35, 36).
-- Plans a gathering run (11-18: "i'm wondering how we could 'build a route' or 'build a farm' questionaiire?"; 11-20:
-- "1. run planner"): three questions, each answered already (FARM-31); up to 3 runs, best first for the goal, each a
-- zone and the area of it whose nodes come round most for the goal a minute, its lap, its spots by node and what the time
-- should bring (FARM-32); what else that zone holds for him (FARM-34); mid-run, the next goal or area suggested, never
-- switched by itself (FARM-35); each lap's take kept for its run, the runs he kept by name, and the better gatherer named
-- (FARM-36). A press on a run makes it Farming's pick (its zone, area and first plan item); the trip there is the pick's
-- (Shortest Path when far, ending at its circuit's spot nearest him), and its circuit leads round the spots (FARM-33,
-- ROUTE-09: Services/Circuits.lua; the HUD's next-spot marker too, FARM-42i). Worked out in slices only when the window
-- asks (nothing runs on a clock); the window
-- (UI/RunPlanner.lua) shows what this answers and sends only its choices.
local _, FS = ...
local R = FS.module('Run planner', {
    job = 'Plans a gathering run: three questions, up to 3 runs best first, what else is there, and what each lap brought.',
    saved = {version = 1, limit = 60000},
})
-- Numbers. "Ours" are ArthasForever2's own, adjustable.
R.GOALS = {'mix', 'needs', 'skill', 'gold', 'kills'}
R.KINDS = {'both', 'herb', 'mine'}
R.MINUTES = {15, 30, 60}
R.KIND_SKILL = {herb = 'Herbalism', mine = 'Mining'}
R.SPEED = 7                  -- yards a second on foot
R.RESPAWN = 5                -- minutes: a lap shorter than this meets nodes not back yet (FARM-33's, ours)
R.SPOT_YIELD = 0.25          -- FARM-32a: the share of spawn spots with their node up as he passes, until his laps say (ours)
R.MEASURED_LAPS = 2          -- FARM-36: laps before a run's own take replaces the guess
R.YIELD = {herb = 2, mine = 1.5}   -- FARM-32a: units a node gives when it gives the item (Gathering's)
R.YELLOW, R.GREEN, R.GREY = 25, 50, 100    -- FARM-32: the gathering colours over the node's skill
R.RADII = {150, 250, 400, 600, 900}        -- yards: the areas tried round each centre (ours)
R.CENTERS = 30               -- spots tried as an area's centre (ours)
R.TOUR_POINTS = 90           -- spots a lap is walked through at most when worked out (the rest estimated, ours)
R.TOP = 3
R.NEED_VALUE = 3000          -- FARM-32a, mix: a unit the plans need counts this much over its worth (30s, ours)
R.POINT_VALUE = 2000         -- FARM-32a, mix: a skill point counts 20s (ours)
R.NEAR = 60                  -- FARM-34: a mob within this many yards of the run's area (ours)
R.MERGE = 10                 -- FARM-33, FARM-42: spots this close are one
R.FAR_TRIP = 20              -- FARM-09: minutes to a place Travel cannot time (ours)
R.LAPS_KEPT = 20             -- FARM-36: the laps kept a run
R.THIN = 0.5                 -- FARM-35: a lap under half what was expected
R.RATE_MINUTES = 3           -- FARM-36: minutes a session runs before its gold an hour is kept with a run (ours)
R.SLICE_MS = 3               -- milliseconds of planning a frame (OTHER-14, 11-27)
R.STEP = 200                 -- work between two looks at the clock
R.CAP = 300
R.ZONE_ABOVE = 2             -- a zone in reach while its mobs top out by his level + 2 (Gathering's, ours)
-- FARM-51 (11-29: "while i'm killing i can farm ore and herbs ... pair it with monsters that drop high value auction
-- house loot"): the 'kills' goal: the gold lap, and the mobs standing along it worth the time of a fight
R.KILL_BELOW, R.KILL_ABOVE = 4, 2   -- the mobs from 4 under his level to 2 over (the quest fight cap's +2, ours)
R.KILL_PACE = 35             -- seconds a kill until Pace has measured his (Mob drops' guess, ours)
R.KILL_RESPAWN = 300         -- seconds a mob takes to come back when the data does not say
R.KILL_CHANCE = 2            -- FARM-02: a drop counts from 2%
R.KILL_SHARE = 0.5           -- FARM-51a: a mob on the route pays half the best one's kill or more (ours)
R.KILL_ZONE_ABOVE = 5        -- the kills goal also weighs zones topping out by his level + 5: their lower parts are his
                             -- band (Wetlands, Hillsbrad at 25); the fights still never count a mob over his level + 2
-- FARM-34: ArthasForever2's lockpicking places (its Data/NodeData.lua, SKILL-11): {from skill, to skill, side or false,
-- place, {{spot, zone}}}.
R.LOCKPICKING = {
    {1, 100, 'A', "Alther's Mill practice lockboxes, NE Redridge Mountains", {{"Alther's Mill", 'Redridge Mountains'}}},
    {1, 100, 'H', "Buccaneer's Strongboxes on the pirate ship SE of Ratchet", {{'the pirate ship SE of Ratchet', 'The Barrens'}}},
    {100, 150, false, 'Waterlogged Footlockers', {{'Lake Everstill', 'Redridge Mountains'}, {'Zoram Strand', 'Ashenvale'},
                                                 {'Durnholde Keep', 'Hillsbrad Foothills'}}},
    {150, 175, false, 'Battered Footlockers upstairs in Angor Fortress', {{'Angor Fortress', 'Badlands'}}},
    {175, 200, false, 'Dented Footlockers downstairs in Angor Fortress', {{'Angor Fortress', 'Badlands'}}},
    {200, 250, false, 'Footlockers in the Slag Pit', {{'the Slag Pit', 'Searing Gorge'}}},
    {250, 300, false, "Scarlet Footlockers at Tyr's Hand", {{"Tyr's Hand", 'Eastern Plaguelands'}}},
}

local function me() return FS.game.me() end
local function clock() return FS.game.time() end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item) or item) or ('item ' .. tostring(item)) end
local function money(c) return FS.ask('House prices', 'money', math.floor(math.max(0, c or 0))) or (tostring(math.floor(c or 0)) .. 'c') end
local function account() return R:saved() end
local function mine() return R:charSaved() end
local function tick(state)
    state.n = (state.n or 0) + 1
    if state.n % R.STEP == 0 and coroutine.running() and FS.game.ms() - (state.t0 or 0) >= R.SLICE_MS then coroutine.yield() end
end

------------------------------------------------------------------------------------------------- the colours
-- FARM-32b: a node of skill 1 counts its colours from 0 (grey at 100); every other at its skill + 100.
local function base(skill) skill = tonumber(skill) or 1; return skill <= 1 and 0 or skill end
-- FARM-32: a node's colour for a rank, or nil when it cannot be gathered.
function R.colour(rank, skill)
    rank, skill = tonumber(rank) or 0, tonumber(skill) or 1
    if rank < skill then return nil end
    local d = rank - base(skill)
    if d < R.YELLOW then return 'orange' end
    if d < R.GREEN then return 'yellow' end
    if d < R.GREY then return 'green' end
    return 'grey'
end
-- The chance of a point: orange sure; yellow and green Classic's rule, (grey - rank) / (grey - yellow), corrected by his
-- own records where Craft routes keeps them (PROF-61's measure).
function R.chance(prof, rank, skill)
    local c = R.colour(rank, skill)
    local k = c and FS.ask('Craft routes', 'correction', prof, c) or 1
    if c == 'orange' then return math.min(5, k or 1) end
    if c ~= 'yellow' and c ~= 'green' then return 0 end
    local b = base(skill)
    local grey, yellow = b + R.GREY, b + R.YELLOW
    return math.max(0, math.min(5, math.max(0, math.min(1, (grey - rank) / (grey - yellow))) * (k or 1)))
end

------------------------------------------------------------------------------------------------- who plans
-- His level, side, keep-out lands and the ranks (and caps) of his herb and ore skills.
function R.who()
    local c = FS.ask('Characters', 'me') or {}
    local out = {level = c.level or FS.game.level() or 1, side = c.side or FS.game.side() or 'A', rank = {}, max = {}}
    for kind, prof in pairs(R.KIND_SKILL) do
        local rank, max = FS.ask('Characters', 'skill', prof)
        if rank and rank > 0 then out.rank[kind], out.max[kind] = rank, tonumber(max) end
    end
    return out
end

-- FARM-31: the plans' items he gathers himself (Farming's wants that a herb or ore node gives).
function R.needs()
    local out = {}
    for _, e in ipairs(FS.ask('Farming', 'wants') or {}) do
        local kind = FS.ask('Gathering', 'gives', e.item)
        if kind == 'herb' or kind == 'mine' then out[#out + 1] = {item = e.item, count = e.count, need = e.need, name = e.name} end
    end
    return out
end

------------------------------------------------------------------------------------------------- the state
-- The questions as answered, the runs found, and whether they are being worked out.
local S = {goal = 'mix', kinds = 'both', minutes = 30, ticked = nil, runs = {}, working = false}
R.S = S

local function ticked()
    local out = {}
    for _, e in ipairs(S.needList or {}) do
        if S.ticked == nil or S.ticked[tostring(e.item)] then out[#out + 1] = e end
    end
    return out
end

------------------------------------------------------------------------------------------------- the zones' spots
local function dist(a, b)
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end

-- What one node gives a pick: units an item, the gold (FARM-07, Farming's worth), the plan units.
local function nodeValue(n, need, memo)
    local items, gold, planUnits = {}, 0, 0
    local function add(item, k)
        items[item] = k
        local w = memo[item]
        if w == nil then w = FS.ask('Farming', 'worth', item) or 0; memo[item] = w end
        gold = gold + k * w
        if need[item] then planUnits = planUnits + k end
    end
    -- FARM-51: what the node gave the account itself (10 picks or more: the Scarce finds in it), else the data's chances
    local per = FS.ask('Gathering', 'picked', n.name)
    if per then
        for item, k in pairs(per) do add(tostring(item), k) end
        return {items = items, gold = gold, planUnits = planUnits, measured = true}
    end
    local d = n.drops or {}
    for i = 1, #d - 1, 2 do add(tostring(d[i]), (d[i + 1] or 0) / 100 * (R.YIELD[n.kind] or 1)) end
    return {items = items, gold = gold, planUnits = planUnits}
end

-- FARM-51: the mobs of his band standing in a run's area (QuestieDB's spawn points, else the drop data's one spot), each
-- worth its drops of 2% and up at Farming's worth a kill: {{npc, name, l1, l2, spawns, perKill, respawn}}.
local function mobsIn(map, area, who, memo, state)
    local out = {}
    local reach = (area.radius or 0) + R.NEAR
    for _, u in ipairs(FS.ask('Drops', 'units', who.level - R.KILL_BELOW, who.level + R.KILL_ABOVE) or {}) do
        if u.map == map then
            local perKill = 0
            local d = u.drops or {}
            for i = 1, #d - 1, 2 do
                if (d[i + 1] or 0) >= R.KILL_CHANCE then
                    local item = tostring(d[i])
                    local w = memo[item]
                    if w == nil then w = FS.ask('Farming', 'worth', item) or 0; memo[item] = w end
                    perKill = perKill + (d[i + 1] / 100) * w
                end
            end
            if perKill > 0 then
                local n = 0
                for _, sp in ipairs(FS.ask('Quest data', 'spots', 'mob', u.npc) or {}) do
                    tick(state)
                    if sp.map == map and sp.x then
                        local _, wx, wy = FS.game.toWorld(map, sp.x, sp.y)
                        if wx and dist(area.center, {wx = wx, wy = wy}) <= reach then n = n + (sp.n or 1) end
                    end
                end
                if n == 0 and u.x then
                    local _, wx, wy = FS.game.toWorld(map, u.x, u.y)
                    if wx and dist(area.center, {wx = wx, wy = wy}) <= reach then n = u.spawns or 1 end
                end
                if n > 0 then
                    out[#out + 1] = {npc = u.npc, name = u.name, l1 = u.l1, l2 = u.l2, spawns = n, perKill = perKill,
                                     respawn = tonumber(u.respawn) or R.KILL_RESPAWN}
                end
            end
        end
    end
    return out
end

-- A zone's spawn spots of one node, in world yards, close ones (10 yd) one: Gather data's and his own finds.
local function spotsOf(name, kind, map, state)
    local raw = {}
    local data = FS.ask('Gather data', 'spots', kind, map) or {}
    local mineList = FS.ask('Gathering', 'found', kind, map) or {}
    for _, list in ipairs({data[name] or {}, mineList[name] or {}}) do
        for i = 1, #list - 1, 2 do raw[#raw + 1] = {list[i], list[i + 1]} end
    end
    local out, grid = {}, {}
    for _, p in ipairs(raw) do
        tick(state)
        local cont, wx, wy = FS.game.toWorld(map, p[1], p[2])
        if wx then
            local gx, gy = math.floor(wx / R.MERGE), math.floor(wy / R.MERGE)
            local dup = false
            for ix = gx - 1, gx + 1 do
                for iy = gy - 1, gy + 1 do
                    for _, o in ipairs(grid[ix .. ':' .. iy] or {}) do
                        local dx, dy = o.wx - wx, o.wy - wy
                        if dx * dx + dy * dy < R.MERGE * R.MERGE then dup = true end
                    end
                end
            end
            if not dup then
                local s = {map = map, x = p[1], y = p[2], wx = wx, wy = wy, continent = cont, node = name}
                local k = gx .. ':' .. gy
                grid[k] = grid[k] or {}
                table.insert(grid[k], s)
                out[#out + 1] = s
            end
        end
    end
    return out
end

-- A closed walk through the spots: the nearest next, then shortened by turning stretches round (2-opt); its yards.
function R.tour(pts, state)
    local n = #pts
    if n < 2 then return 0, pts end
    local order, used = {1}, {[1] = true}
    for _ = 2, n do
        local last, best, bestD = order[#order], nil, nil
        for j = 1, n do
            if not used[j] then
                tick(state or {})
                local d = dist(pts[last], pts[j])
                if not bestD or d < bestD then best, bestD = j, d end
            end
        end
        order[#order + 1] = best
        used[best] = true
    end
    local function c(a, b) return dist(pts[a], pts[b]) end
    if n >= 4 then
        for _ = 1, 20 do
            local better = false
            for a = 1, n - 2 do
                for b = a + 2, n do
                    tick(state or {})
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
    local len = 0
    for k = 1, n do len = len + c(order[k], order[k % n + 1]) end
    local ring = {}
    for _, i in ipairs(order) do ring[#ring + 1] = pts[i] end
    return len, ring
end

-- An area's lap in yards, without walking it: about 0.75 x the square root of the spots times the ground they cover,
-- never under the walk out to the farthest and back.
local function lapEstimate(sub, center)
    local far = 0
    for _, s in ipairs(sub) do far = math.max(far, dist(center, s)) end
    return math.max(2 * far, 0.75 * math.sqrt(#sub * math.pi * far * far))
end

-- Where in a zone the goal comes round most each minute: {sub = spots, center, radius, rate}.
local function bestArea(spots, state)
    local n = #spots
    if n == 0 then return nil end
    local step = math.max(1, math.floor(n / R.CENTERS))
    local best
    for ci = 1, n, step do
        local c = spots[ci]
        local last
        for _, rad in ipairs(R.RADII) do
            local sub, w = {}, 0
            for _, s in ipairs(spots) do
                tick(state)
                if s.continent == c.continent and dist(c, s) <= rad then sub[#sub + 1] = s; w = w + s.weight end
            end
            if #sub ~= last and w > 0 then
                last = #sub
                local lap = math.max(lapEstimate(sub, c) / R.SPEED / 60, R.RESPAWN)
                local rate = w / lap
                if not best or rate > best.rate then best = {rate = rate, sub = sub, center = c, radius = rad} end
            end
        end
    end
    return best
end

-- FARM-36: what a run's laps measured: the share of its spots that gave a node, or nil before R.MEASURED_LAPS laps.
function R.measuredYield(runKey)
    local c = (account().circuits or {})[runKey]
    local laps = type(c) == 'table' and c.laps or nil
    if type(laps) ~= 'table' or #laps < R.MEASURED_LAPS then return nil end
    local nodes, spots = 0, 0
    for _, l in ipairs(laps) do nodes, spots = nodes + (l.nodes or 0), spots + (l.spots or 0) end
    if spots <= 0 then return nil end
    return math.max(0.02, math.min(1, nodes / spots)), #laps
end
function R.runKey(zone, kinds) return 'run:' .. tostring(zone) .. ':' .. tostring(kinds) end

------------------------------------------------------------------------------------------------- the runs
-- The zones a run may be in: the zones of the nodes his skills gather that his level reaches (Gathering's reach: the
-- zone's mobs top out by his level + 2; ArthasForever2's roadmap bands are not carried) and not the other side's home
-- lands: {[map] = {zone, area, l1, l2, nodes = {node}}}.
local function zones(who, wantKind, above)
    local keepOut = (FS.ask('Farming', 'keepOut', who.side)) or {}
    local out = {}
    for _, n in ipairs(FS.ask('Drops', 'nodes') or {}) do
        local rank = who.rank[n.kind]
        if wantKind[n.kind] and rank and rank >= (tonumber(n.skill) or 0) then
            local seen = {}
            for _, sp in ipairs(n.spots or {}) do
                local z = not seen[sp.area] and FS.ask('Drops', 'zone', sp.area)
                seen[sp.area] = true
                if z and z.map and (z.l2 or 0) <= who.level + (above or R.ZONE_ABOVE) and not keepOut[sp.area] then
                    local e = out[z.map]
                    if not e then e = {zone = z.name, area = sp.area, l1 = z.l1, l2 = z.l2, map = z.map, nodes = {}}; out[z.map] = e end
                    e.nodes[#e.nodes + 1] = n
                end
            end
        end
    end
    return out
end

-- FARM-32: up to 3 runs for the questions as answered, best first. Pausing inside (a coroutine): call it from a task.
function R.runs(opts, state)
    state = state or {}
    local goal, minutes, kindsAsked = opts.goal or 'mix', opts.minutes or 30, opts.kinds or 'both'
    local who = R.who()
    local wantKind = {herb = kindsAsked ~= 'mine', mine = kindsAsked ~= 'herb'}
    local need = {}
    for _, e in ipairs(opts.needs or {}) do need[tostring(e.item)] = (need[tostring(e.item)] or 0) + (e.count or 0) end
    local memo, out = {}, {}
    local maps = zones(who, wantKind, goal == 'kills' and R.KILL_ZONE_ABOVE or R.ZONE_ABOVE)
    local order = {}
    for map in pairs(maps) do order[#order + 1] = map end
    table.sort(order)
    for _, map in ipairs(order) do
        local z = maps[map]
        local list, spots = {}, {}
        for _, n in ipairs(z.nodes) do
            local v = nodeValue(n, need, memo)
            v.kind, v.name, v.skill = n.kind, n.name, tonumber(n.skill) or 1
            v.points = R.chance(R.KIND_SKILL[n.kind], who.rank[n.kind], v.skill)
            local w
            if goal == 'needs' then w = v.planUnits
            elseif goal == 'skill' then w = v.points
            elseif goal == 'gold' or goal == 'kills' then w = v.gold
            else w = v.gold + v.planUnits * R.NEED_VALUE + v.points * R.POINT_VALUE end
            v.weight = w
            if w > 0 then
                list[#list + 1] = v
                for _, s in ipairs(spotsOf(v.name, v.kind, map, state)) do s.weight = w; s.v = v; spots[#spots + 1] = s end
            end
        end
        local area = #spots > 0 and bestArea(spots, state) or nil
        if area then
            local sub = area.sub
            local pts = sub
            if #sub > R.TOUR_POINTS then
                pts = {}
                for _, s in ipairs(sub) do pts[#pts + 1] = s end
                table.sort(pts, function(a, b) return a.weight > b.weight end)
                for i = #pts, R.TOUR_POINTS + 1, -1 do pts[i] = nil end
            end
            local yards = #pts >= 2 and R.tour(pts, state) or 0
            if #sub > #pts then yards = math.max(yards, lapEstimate(sub, area.center)) end
            local lap = math.max(yards / R.SPEED / 60, R.RESPAWN)
            local place = {map = map, x = area.center.x, y = area.center.y, name = z.zone}
            local trip = FS.ask('Travel', 'minutes', place)
            if not trip then
                local h = FS.ask('Travel', 'here') or {}
                trip = (h.zone == z.zone) and 0 or R.FAR_TRIP
            end
            local runMinutes = math.max(0, minutes - trip)                     -- FARM-32a: the trip there is in the time
            local runKey = R.runKey(z.zone, kindsAsked)
            local yield, laps = R.measuredYield(runKey)
            local spotYield = yield or R.SPOT_YIELD
            local byNode = {}
            for _, s in ipairs(sub) do byNode[s.node] = (byNode[s.node] or 0) + 1 end
            -- FARM-51a (11-29: "the route should include the nodes + monsters"): the mobs of his band along the lap are on
            -- it, the best first, each spawn once a lap at most, once a respawn: those paying half the best one's kill or
            -- more (trash left off: every mob took a Wetlands lap to 68 min of 24c fights); one is left off too once what he
            -- made on this run himself (FARM-28, measured) beats its loot a second of fighting, never the plan's estimate
            local kills, killLap, killGoldLap = {}, 0, 0
            if goal == 'kills' then
                local pace = FS.ask('Pace', 'cycle')
                pace = (type(pace) == 'number' and pace > 0) and pace or R.KILL_PACE
                local made = FS.ask('Farming', 'rate', runKey)
                made = (type(made) == 'number' and made > 0) and made / 3600 or nil
                local mobs = mobsIn(map, area, who, memo, state)
                table.sort(mobs, function(a, b) if a.perKill ~= b.perKill then return a.perKill > b.perKill end return a.npc < b.npc end)
                local floor = mobs[1] and mobs[1].perKill * R.KILL_SHARE or 0
                for _, m in ipairs(mobs) do
                    local lapSeconds = lap * 60 + killLap
                    if m.perKill >= floor and (not made or m.perKill / pace >= made) then
                        local each = m.spawns * math.min(1, lapSeconds / m.respawn)
                        kills[#kills + 1] = {npc = m.npc, name = m.name, l1 = m.l1, l2 = m.l2, perLap = each, perKill = m.perKill}
                        killLap = killLap + each * pace
                        killGoldLap = killGoldLap + each * m.perKill
                    end
                end
                lap = lap + killLap / 60
            end
            local lapsIn = runMinutes / lap
            local items, gold, points, nodesTotal, got = {}, 0, {}, 0, {}
            for _, v in ipairs(list) do
                local n = (byNode[v.name] or 0) * spotYield * lapsIn
                if n > 0 then
                    got[#got + 1] = {v = v, n = n}
                    nodesTotal = nodesTotal + n
                    for item, k in pairs(v.items) do items[item] = (items[item] or 0) + k * n end
                    gold = gold + v.gold * n
                end
            end
            -- the points, a node at a time in turn, the rank rising as they come; none past the cap (FARM-32a)
            local ranks, left = {herb = who.rank.herb, mine = who.rank.mine}, {}
            for i, o in ipairs(got) do left[i] = o.n end
            local guard = 0
            repeat
                local any = false
                for i, o in ipairs(got) do
                    if left[i] > 0 then
                        any = true
                        tick(state)
                        local take = math.min(1, left[i])
                        left[i] = left[i] - take
                        local kind = o.v.kind
                        local cap = who.max[kind] and who.max[kind] > 0 and who.max[kind] or R.CAP
                        local ch = (ranks[kind] or 0) >= cap and 0 or R.chance(R.KIND_SKILL[kind], ranks[kind], o.v.skill) * take
                        ch = math.min(ch, cap - (ranks[kind] or 0))
                        points[kind] = (points[kind] or 0) + ch
                        ranks[kind] = (ranks[kind] or 0) + ch
                    end
                end
                guard = guard + 1
            until not any or guard > 2000
            local plan, covered, planUnits = {}, 0, 0
            local keys = {}
            for item in pairs(need) do keys[#keys + 1] = item end
            table.sort(keys)
            for _, item in ipairs(keys) do
                local g = items[item] or 0
                if g > 0 then
                    plan[#plan + 1] = {item = item, n = g, need = need[item], done = g >= need[item] or nil}
                    covered = covered + math.min(g, need[item]) / math.max(1, need[item])
                    planUnits = planUnits + math.min(g, need[item])
                end
            end
            -- the bags: a slot a stack of what it brings, against his free slots
            local slots = 0
            for item, n in pairs(items) do
                local it = FS.ask('Item data', 'item', FS.game.itemId(item))
                slots = slots + math.ceil(n / math.max(1, it and it.stack or 20))
            end
            local skillTo, pts2 = {}, 0
            for kind, p in pairs(points) do
                pts2 = pts2 + p
                if who.rank[kind] then skillTo[R.KIND_SKILL[kind]] = {from = who.rank[kind], to = math.floor(who.rank[kind] + p + 1e-6)} end
            end
            local killGold, killList = 0, {}
            for _, k in ipairs(kills) do
                local n = k.perLap * lapsIn
                killGold = killGold + n * k.perKill
                killList[#killList + 1] = {npc = k.npc, name = k.name, l1 = k.l1, l2 = k.l2, n = n, perKill = k.perKill}
            end
            gold = gold + killGold
            -- FARM-03a (11-29: "5. yes"): what he made on this run himself (10 minutes or more, FARM-28) replaces the
            -- estimate, as a spot's does (FARM-03)
            local made = FS.ask('Farming', 'rate', runKey)
            made = (type(made) == 'number' and made > 0) and made or nil
            if made then gold = made * runMinutes / 60 end
            local score
            if goal == 'needs' then score = covered * 1000 + gold / 1e6
            elseif goal == 'skill' then score = pts2 * 1000 + gold / 1e6
            elseif goal == 'gold' or goal == 'kills' then score = gold
            else score = gold + planUnits * R.NEED_VALUE + pts2 * R.POINT_VALUE end
            if runMinutes <= 0 then score = score * 1e-6 end
            local names = {}
            for _, v in ipairs(list) do if byNode[v.name] then names[#names + 1] = v.name end end
            table.sort(names, function(a, b) if byNode[a] ~= byNode[b] then return byNode[a] > byNode[b] end return a < b end)
            local free = opts.free
            out[#out + 1] = {key = runKey, zone = z.zone, kinds = kindsAsked, goal = goal, place = place, radius = area.radius,
                center = {wx = area.center.wx, wy = area.center.wy, continent = area.center.continent},
                nodes = names, spots = byNode, spotCount = #sub, lap = lap, trip = trip, minutes = minutes,
                runMinutes = runMinutes, nodesExpected = nodesTotal, items = items, gold = gold, points = points,
                skillTo = skillTo, plan = plan, score = score, measured = (yield ~= nil or made ~= nil) or nil, measuredLaps = laps,
                made = made,
                mobs = (z.l1 and z.l2) and {z.l1, z.l2} or nil, level = who.level, slots = slots, freeSlots = free,
                bagsFull = (free ~= nil and slots > free) or nil, kills = #killList > 0 and killList or nil,
                killGold = killGold > 0 and killGold or nil}
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.zone < b.zone
    end)
    local top = {}
    for i = 1, math.min(R.TOP, #out) do top[i] = out[i] end
    return top
end

------------------------------------------------------------------------------------------------- while you're there
-- FARM-34 (11-18: "maybe we just ask qeustions to find out like what else i can do while i'm there"; "yes" to quests and
-- plan drops on by default, chests for Lockpicking only): his quests in that zone (his log), the drops his plans need
-- from mobs near the run's area, and for one with Lockpicking the chests there.
function R.whileThere(run, needs)
    local out = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        if e.zone == run.zone and not e.complete then out[#out + 1] = {kind = 'quest', text = 'Quest: ' .. tostring(e.title)} end
    end
    local c = run.center
    for _, e in ipairs(needs or {}) do
        for _, s in ipairs(FS.ask('Drops', 'droppers', tonumber(e.item)) or {}) do
            if s.kind == 'm' and s.zone == run.zone then
                local near = true
                if c and c.wx and s.map and s.x then
                    local _, wx, wy = FS.game.toWorld(s.map, s.x, s.y)
                    near = wx ~= nil and dist(c, {wx = wx, wy = wy}) <= (run.radius or 0) + R.NEAR
                end
                if near then
                    local lo, hi = s.l1 or 0, s.l2 or s.l1 or 0
                    out[#out + 1] = {kind = 'drop', item = tostring(e.item), text = string.format('Kill %s (%d%s) for %s (%d%%)',
                        tostring(s.name), lo, hi ~= lo and ('-' .. hi) or '', nameOf(e.item), math.floor((s.chance or 0) + 0.5))}
                end
            end
        end
    end
    local lock = FS.ask('Characters', 'skill', 'Lockpicking')
    if lock and lock > 0 then
        local side = (FS.ask('Characters', 'me') or {}).side or FS.game.side()
        for _, band in ipairs(R.LOCKPICKING) do
            if lock >= band[1] and lock < band[2] and (band[3] == false or band[3] == side) then
                for _, sp in ipairs(band[5]) do
                    if sp[2] == run.zone then out[#out + 1] = {kind = 'chest', text = 'Chests: ' .. band[4] .. ' (' .. sp[1] .. ')'} end
                end
            end
        end
    end
    return out
end

-- FARM-36 (FARM-22, FARM-23, FARM-32c): the run's first plan item, when every node of his that gives it is grey for him
-- and another playing character still gets skill from one: that one (a gatherer first, then the highest rank).
function R.betterGatherer(run)
    local first = run and run.plan and run.plan[1]
    if not first then return nil end
    local kind = FS.ask('Gathering', 'gives', first.item)
    local prof = R.KIND_SKILL[kind or '']
    if not prof then return nil end
    local nodes = {}
    for _, n in ipairs(FS.ask('Drops', 'nodes') or {}) do
        local d = n.drops or {}
        for i = 1, #d - 1, 2 do if tostring(d[i]) == tostring(first.item) and n.kind == kind then nodes[#nodes + 1] = n end end
    end
    local function gives(rank)
        for _, n in ipairs(nodes) do
            local c = R.colour(rank, n.skill)
            if c and c ~= 'grey' then return true end
        end
        return false
    end
    if gives(FS.ask('Characters', 'skill', prof) or 0) then return nil end
    local best, bestRank, bestGatherer
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        if c ~= me() then
            local rank = FS.ask('Characters', 'skill', prof, c) or 0
            if rank > 0 and gives(rank) then
                local g = FS.ask('Craft routes', 'onlyGathers', c) == true
                if not best or (g and not bestGatherer) or (g == bestGatherer and rank > bestRank) then
                    best, bestRank, bestGatherer = c, rank, g
                end
            end
        end
    end
    return best
end

-- FARM-36: the runs he kept, by name: {name, run, perHour (what it brought), at}, the newest first.
function R.kept()
    local out = {}
    for name, r in pairs(account().kept or {}) do
        if type(r) == 'table' and r.run then out[#out + 1] = {name = name, run = r.run, perHour = r.perHour, at = r.at} end
    end
    table.sort(out, function(a, b) if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end return a.name < b.name end)
    return out
end

------------------------------------------------------------------------------------------------- a run in words
local function short(key) return tostring(key or ''):match('^(.-)%-') or tostring(key) end
function R.lines(run, needs)
    local trip = (run.trip or 0) < 1 and 'here' or (math.floor(run.trip + 0.5) .. ' min away')
    local spots = {}
    for _, n in ipairs(run.nodes or {}) do spots[#spots + 1] = string.format('%s %d', n, (run.spots or {})[n] or 0) end
    local l1 = string.format('%s · %s · lap %d min · %s', tostring(run.zone), trip, math.floor((run.lap or 0) + 0.5),
        table.concat(spots, ', '))
    -- 11-29 (his window: the gold cut off at the line's end, the arrow a box in his font): the gold first, plain words
    local bring = {run.made and ('about ' .. money(run.gold) .. ' (what you made there, FARM-03a)')
        or ('about ' .. money(run.gold) .. (run.killGold and (' (' .. money(run.killGold) .. ' from kills)') or ''))}
    for _, e in ipairs(run.plan or {}) do
        bring[#bring + 1] = string.format('%s %d%s', nameOf(e.item), math.floor(e.n + 0.5), e.done and ' (done)' or (' of ' .. e.need))
    end
    local profs = {}
    for prof in pairs(run.skillTo or {}) do profs[#profs + 1] = prof end
    table.sort(profs)
    for _, prof in ipairs(profs) do
        local s = run.skillTo[prof]
        if s.to > s.from then bring[#bring + 1] = string.format('%s %d to %d', prof, s.from, s.to) end
    end
    local fights = {}
    for i, k in ipairs(run.kills or {}) do
        if i <= 3 then fights[#fights + 1] = string.format('%s x%d (~%s)', tostring(k.name), math.floor(k.n + 0.5), money(k.perKill)) end
    end
    if #fights > 0 then bring[#bring + 1] = 'kill ' .. table.concat(fights, ', ') end
    local l2 = string.format('In %d min%s: %s', run.minutes or 0, (run.trip or 0) >= 1 and (' (' .. math.floor((run.runMinutes or 0) + 0.5)
        .. ' there)') or '', table.concat(bring, ' · '))
    local l3 = {}
    if run.mobs then l3[#l3 + 1] = string.format('Mobs %d-%d (you %d)', run.mobs[1], run.mobs[2], run.level or 0) end
    l3[#l3 + 1] = run.measured and string.format('from your %d laps', run.measuredLaps or 0) or 'estimated'
    if run.bagsFull then l3[#l3 + 1] = string.format('bags: %d free for about %d stacks', run.freeSlots or 0, run.slots or 0) end
    local extra = {}
    for i, e in ipairs(R.whileThere(run, needs)) do if i <= 3 then extra[#extra + 1] = e.text end end
    local other = R.betterGatherer(run)
    if other then extra[#extra + 1] = short(other) .. ' is set to gather ' .. nameOf(run.plan[1].item) end
    return {l1, l2, table.concat(l3, ' · '), #extra > 0 and ('While there: ' .. table.concat(extra, '; ')) or nil}
end

------------------------------------------------------------------------------------------------- working it out
-- In slices, only when the window asks: a new answer while one is worked out starts it again.
local job
function R.compute()
    S.needList = R.needs()
    local opts = {goal = S.goal, kinds = S.kinds, minutes = S.minutes, needs = ticked(), free = FS.ask('Characters', 'free')}
    local mine = {opts = opts}
    job = mine
    S.working, S.err = true, nil
    local co = coroutine.create(function() return R.runs(opts, mine) end)
    R:task(function()
        if job ~= mine then return nil end
        mine.t0 = FS.game.ms()
        local ok, res = coroutine.resume(co)
        if not ok then
            S.working, S.err, S.runs = false, tostring(res), {}
            job = nil
            R:announce('runs')
            return nil
        end
        if coroutine.status(co) == 'dead' then
            S.runs, S.working = res or {}, false
            for _, r in ipairs(S.runs) do r.lines = R.lines(r, opts.needs) end
            job = nil
            R:announce('runs')
            return nil
        end
        return true
    end, {label = 'runs'})
end

-- FARM-31: opened with the defaults each time, or with one item ticked (a gather row's) and the goal on the plans' items;
-- one with a single gathering skill gathers that.
function R.open(item)
    S.ticked, S.goal, S.kinds, S.minutes = nil, 'mix', 'both', 30
    if FS.ask('Director', 'mode') == 'Farming' then S.goal = 'kills' end   -- FARM-50, FARM-51: farming is for gold
    if item then S.ticked = {[tostring(item)] = true}; S.goal = 'needs' end
    local who = R.who()
    if not (who.rank.herb and who.rank.mine) then S.kinds = who.rank.herb and 'herb' or (who.rank.mine and 'mine' or 'both') end
    R:announce('open')
    R.compute()
    return true
end

-- What the window shows: {goal, kinds, minutes, kindsAsked (nil with one skill), rank, needs (with on), runs (each with
-- its lines), working, err, kept, free, running (a run picked: it may be kept)}.
function R.view()
    local who = R.who()
    local needs = {}
    for _, e in ipairs(S.needList or {}) do
        needs[#needs + 1] = {item = e.item, count = e.count, name = e.name, on = S.ticked == nil or S.ticked[tostring(e.item)] == true}
    end
    local kept = R.kept()
    for _, k in ipairs(kept) do k.line = k.name .. (k.perHour and (' · about ' .. money(k.perHour) .. ' an hour') or '') end
    local p = FS.ask('Farming', 'pick')
    return {goal = S.goal, kinds = S.kinds, minutes = S.minutes, both = (who.rank.herb and who.rank.mine) and true or nil,
            rank = who.rank, needs = needs, runs = S.runs, working = S.working, err = S.err, kept = kept,
            free = FS.ask('Characters', 'free'), running = p and p.kind == 'run' or nil,
            empty = (not S.working and #S.runs == 0) and R.emptyWhy(who) or nil}
end
function R.emptyWhy(who)
    if S.err then return 'The planner failed: ' .. S.err end
    if not (who.rank.herb or who.rank.mine) then return 'You gather no herbs or ore: the planner is for Herbalism and Mining.' end
    if S.goal == 'needs' and #(S.needList or {}) == 0 then
        return 'Your plans ask for nothing you gather right now: pick "A bit of everything", "Skill" or "Gold".'
    end
    return 'No run for that: no herb or ore of your skill in a zone in reach gives it. Try another goal.'
end

------------------------------------------------------------------------------------------------- the window's choices
R:listen('Run window.set', function(k, v)
    if k == 'goal' or k == 'kinds' or k == 'minutes' then S[k] = v; R.compute() end
end)
R:listen('Run window.tick', function(item)
    item = tostring(item)
    if S.ticked == nil then
        S.ticked = {}
        for _, e in ipairs(S.needList or {}) do S.ticked[tostring(e.item)] = true end
    end
    S.ticked[item] = not S.ticked[item] or nil
    R.compute()
end)
-- FARM-32: a press on a run starts it: Farming's pick of it (the trip there is the pick's), the chat line.
function R.go(run)
    if not run then return false end
    R:announce('go', run)
    local lines = run.lines or R.lines(run, ticked())
    FS.game.say('Run: ' .. tostring(lines[1]) .. '. ' .. tostring(lines[2]) .. '.')
    mine().notice, mine().lap, mine().said = nil, nil, nil
    R:drop('next')
    return true
end
R:listen('Run window.go', function(i) R.go(S.runs[tonumber(i) or 0]) end)
R:listen('Run window.goKept', function(i) local k = R.kept()[tonumber(i) or 0]; if k then R.go(k.run) end end)
-- FARM-36: the run under way kept by name (its zone and kinds), with what the session brought an hour so far.
function R.keep()
    local p = FS.ask('Farming', 'pick')
    if not (p and p.kind == 'run' and p.run) then return false end
    local s = FS.ask('Farming', 'session')
    local perHour
    if s and s.start then
        local mins = (clock() - s.start) / 60
        if mins >= R.RATE_MINUTES then
            local worth = 0
            for item, n in pairs(s.loot or {}) do worth = worth + (FS.ask('Farming', 'worth', item) or 0) * n end
            perHour = math.floor((worth + (s.coin or 0)) * 60 / mins)
        end
    end
    local a = account()
    a.kept = a.kept or {}
    local name = string.format('%s (%s)', tostring(p.run.zone), ({both = 'herbs and ore', herb = 'herbs', mine = 'ore'})[p.run.kinds or 'both'] or '')
    a.kept[name] = {run = p.run, perHour = perHour, at = clock(), char = me()}
    FS.game.say('Kept: ' .. name .. (perHour and (', about ' .. money(perHour) .. ' an hour so far') or '') .. '.')
    R:announce('runs')
    return true
end
R:listen('Run window.keep', R.keep)
R:listen('Run window.shown', function() if not S.working and #S.runs == 0 then R.compute() end end)

------------------------------------------------------------------------------------------------- mid-run (FARM-35)
-- FARM-35 (11-18: "yes"): on a run under way, when its goal is met, a skill turns grey for all its nodes, its minutes are
-- up, the bags are full, or a lap brought under half what was expected (others got there first): the next goal or area is
-- suggested, a Quick-button row and a chat line, once each a session; it never switches by itself. Its press opens the
-- planner.
local function runPick()
    local p = FS.ask('Farming', 'pick')
    if p and p.kind == 'run' and type(p.run) == 'table' then return p end
end
function R.check(why)
    local p = runPick()
    local s = FS.ask('Farming', 'session')
    if not (p and s) then return nil end
    local run = p.run
    local reason, text
    if why == 'thin' then
        reason, text = 'thin', 'this lap brought under half what it should (others may be gathering here)'
    elseif s.goal and (s.goal.count or 0) > 0
            and math.max(0, ((s.loot or {})[s.goal.item] or 0) - (s.goal.base or 0)) >= s.goal.count then
        reason, text = 'goal', tostring(s.goal.name or nameOf(s.goal.item)) .. ' done'
    else
        local grey, any = true, false
        for _, name in ipairs(run.nodes or {}) do
            local n = FS.ask('Gathering', 'node', name)
            local prof = n and R.KIND_SKILL[n.kind]
            if prof then
                any = true
                if R.colour(FS.ask('Characters', 'skill', prof) or 0, n.skill) ~= 'grey' then grey = false end
            end
        end
        local mins = (clock() - (s.start or clock())) / 60
        if any and grey then reason, text = 'grey', 'your skill has outgrown these nodes'
        elseif run.minutes and mins >= run.minutes then reason, text = 'time', string.format('your %d minutes are up', run.minutes)
        elseif (FS.ask('Characters', 'free') or 1) <= 0 then reason, text = 'bags', 'your bags are full' end
    end
    if not reason then return nil end
    local m = mine()
    m.said = m.said or {}
    if m.said[reason] == s.start then return nil end
    m.said[reason] = s.start
    m.notice = {reason = reason, text = text, at = clock(),
        why = string.format('On your run in %s: %s. Press for the next goal or area; nothing changes by itself (FARM-35).',
            tostring(run.zone), text)}
    FS.game.say('Run: ' .. text .. '. "Plan the next run" is on your Quick button.')
    R.notice()
    return reason
end
local shown                         -- the notice the row shows, so an unchanged one is not raised again
function R.notice()
    local n = mine().notice
    local now = type(n) == 'table' and n.text and runPick() and n or nil
    if now == shown then return end
    shown = now
    if now then
        R:need('next', {words = 'Plan the next run: ' .. tostring(now.text), why = now.why, urgency = 'now', quick = true})
    else
        R:drop('next')
    end
end
R:listen('Director.pressed', function(owner, key)
    if owner == 'Run planner' and key == 'next' then R.open() end
end)

------------------------------------------------------------------------------------------------- the laps (FARM-36)
-- A lap of a run: every spot of its area checked once (the finders' range passed over it, FARM-42b: Gathering says so),
-- with what it brought (the herb and ore loots of the run's nodes since the last lap); kept with the run, the last 20. A
-- lap under half what was expected says so (FARM-35). A lap is the area covered, whatever order he walked it in (the
-- circuit, Services/Circuits.lua, leads round it and learns its own spots and bends, FARM-33).
local function lapState(p)
    local m = mine()
    local s = FS.ask('Farming', 'session')
    if not (p and s) then return nil end
    if type(m.lap) ~= 'table' or m.lap.key ~= p.key or m.lap.session ~= s.start then
        m.lap = {key = p.key, session = s.start, checked = {}, n = 0, nodes = 0, start = clock()}
    end
    return m.lap
end
R:listen('Gathering.checked', function(spot)
    local p = runPick()
    local l = lapState(p)
    if not (l and spot and spot.id and not l.checked[spot.id]) then return end
    local run = p.run
    local c = run.center
    local inArea = false
    for _, name in ipairs(run.nodes or {}) do if name == spot.node then inArea = true end end
    if inArea and c and c.wx and spot.wx then inArea = dist(c, spot) <= (run.radius or 0) + R.MERGE end
    if not inArea then return end
    l.checked[spot.id] = true
    l.n = l.n + 1
    if l.n >= math.max(1, run.spotCount or 1) then R.lapDone(p, l) end
end)
function R.lapDone(p, l)
    local run = p.run
    local a = account()
    a.circuits = a.circuits or {}
    local c = a.circuits[run.key] or {}
    a.circuits[run.key] = c
    c.laps = c.laps or {}
    c.laps[#c.laps + 1] = {at = clock(), nodes = l.nodes, spots = run.spotCount or l.n, minutes = math.floor((clock() - l.start) / 60 + 0.5)}
    while #c.laps > R.LAPS_KEPT do table.remove(c.laps, 1) end
    mine().lap = nil
    local yield = R.measuredYield(run.key) or R.SPOT_YIELD
    if (run.spotCount or 0) > 0 and l.nodes < R.THIN * run.spotCount * yield then R.check('thin') end
    return c.laps[#c.laps]
end
R:listen('Farming.looted', function(rec)
    local p = runPick()
    if not (p and rec) then return end
    if (rec.kind == 'herb' or rec.kind == 'mine') and rec.zone == p.run.zone then
        local l = lapState(p)
        if l then
            for _, name in ipairs(p.run.nodes or {}) do if name == rec.name then l.nodes = l.nodes + 1; break end end
        end
    end
    R.check()
end)
-- The minutes up are looked at once, when they are due (a one-off, nothing repeating).
R:listen('Farming.session', function(s)
    if type(s) == 'table' and s.start and runPick() then
        local run = runPick().run
        if run.minutes then R:after(run.minutes * 60 + 1, function() R.check() end, 'run time') end
    elseif s == nil then
        mine().notice = nil
        R.notice()
    end
end)
R:listen('Characters.bags', function() if runPick() then R.check() end end)
R:listen('Characters.profSkills', function() if runPick() then R.check() end end)
R:listen('Farming.target', function() R.notice() end)
R:listen('Farming.steps', function() R.notice() end)                 -- a pick dropped takes its notice with it
R:listen('Core.ready', function() R.notice() end)

R:slash('fsrun', function() R.open() end)
R:listen('Money board.plan', function() R.open() end)
R:listen('Big window.plan', function() R.open() end)                -- its Make money page's button (UI/BigWindow.lua)
R:listen('Gathering.planRun', function(item) R.open(item) end)

------------------------------------------------------------------------------------------------- asks
R:answer('view', R.view)
R:answer('runs', function() return S.runs end)
R:answer('working', function() return S.working end)
R:answer('kept', R.kept)
R:answer('measuredYield', function(key) return R.measuredYield(key) end)
R:answer('whileThere', function(run) return R.whileThere(run, ticked()) end)
R:answer('colour', function(rank, skill) return R.colour(rank, skill) end)
R:answer('betterGatherer', function(run) return R.betterGatherer(run) end)
R:answer('debug', function()
    local laps = 0
    for _, c in pairs(account().circuits or {}) do laps = laps + #(c.laps or {}) end
    local l = mine().lap
    return {goal = S.goal, kinds = S.kinds, minutes = S.minutes, runs = #S.runs, working = S.working, err = S.err,
            laps = laps, kept = #R.kept(), lap = l and {n = l.n, nodes = l.nodes}, notice = mine().notice}
end)
