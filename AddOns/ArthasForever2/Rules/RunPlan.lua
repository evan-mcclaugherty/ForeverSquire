-- RunPlan: the gathering run planner (RULES.md FARM-31, FARM-32, FARM-34, FARM-36; 11-18: "i'm wondering how we could
-- 'build a route' or 'build a farm' questionaiire?"; 11-20: "1. run planner"). Pure: facts, data and the caller's place
-- functions (locate, the trip, GatherMate2's spots), never the game; the window is UI/RunPlanner.lua.
--   * FARM-31: three questions, each answered already: what for (the plans' items, a gathering skill, gold, or a bit of
--     everything, the default); herbs, ore or both (asked only of one with both); 15, 30 or 60 minutes (30).
--   * FARM-32: up to 3 runs, best first for the goal: a zone, the area of it whose nodes come round most for the goal
--     each minute, its lap, its spots by node, and what the time should bring: the plans' items, the skill points (by
--     the gathering colours: orange to 25 over the node's skill, yellow to 50, green to 100, grey after; the chance
--     Classic's rule, corrected by his own gathers once counted), and the gold at the house's net (FARM-07: the gems
--     from ore too); the zone's mob levels beside his. The time asked is the whole run, the trip there included.
--   * FARM-34: while you're there: his quests in that zone, his plans' drops from mobs near the circuit, and for one with
--     Lockpicking the chests there.
--   * FARM-36: a circuit's laps (Game/Farm.lua records each) replace the guess of how many spots have their node up
--     once 2 laps are in; a kept run is offered first, with what it really brought an hour; another character set to
--     gather the goal (FARM-22, FARM-23) is named.
local _, NS = ...
local U = NS.U
local RP = {}
NS.RunPlan = RP

RP.GOALS = {'mix', 'needs', 'skill', 'gold'}
RP.MINUTES = {15, 30, 60}
RP.KIND_SKILL = {herb = 'Herbalism', mine = 'Mining'}
RP.SPEED = 7                 -- yards a second on foot
RP.RESPAWN = 5               -- minutes: a lap shorter than this meets nodes not back yet (FARM-33's)
-- FARM-32a: the planner's own numbers until his laps say (the rest of them below, each marked ours)
RP.SPOT_YIELD = 0.25         -- the share of spawn spots with their node up as he passes, until his laps say (ours)
RP.MEASURED_LAPS = 2         -- FARM-36: laps before a circuit's own take replaces the guess
RP.YIELD = {herb = 2, mine = 1.5}   -- units a node gives when it gives the item (Rules/Gather.lua G.YIELD's)
RP.YELLOW, RP.GREEN, RP.GREY = 25, 50, 100   -- FARM-32: the gathering colours over the node's skill
RP.RADII = {150, 250, 400, 600, 900}         -- yards: the areas tried round each centre (ours)
RP.CENTERS = 30              -- spots tried as an area's centre (ours)
RP.TOUR_POINTS = 90          -- spots a lap is walked through at most when worked out (the rest estimated, ours)
RP.TOP = 3
RP.NEED_VALUE = 3000         -- mix: a unit the plans need counts this much over its worth (30s, ours)
RP.POINT_VALUE = 2000        -- mix: a skill point counts 20s (ours)
RP.NEAR = 60                 -- FARM-34: a mob within this many yards of the circuit's area (ours)

local function key(item) return tostring(U.itemId(item) or item) end

-- FARM-32: a node's colour for a gathering skill of rank `rank`, or nil when it cannot be gathered.
function RP.colour(rank, skill)
    rank, skill = tonumber(rank) or 0, tonumber(skill) or 1
    if rank < skill then return nil end
    local d = rank - ((NS.Gather and NS.Gather.colourBase) and NS.Gather.colourBase(skill) or skill)    -- FARM-32b
    if d < RP.YELLOW then return 'orange' end
    if d < RP.GREEN then return 'yellow' end
    if d < RP.GREY then return 'green' end
    return 'grey'
end
-- The chance of a point: orange sure; yellow and green Classic's rule, (grey - rank) / (grey - yellow), corrected by his
-- own gathers once enough are counted (PROF-61's measure, kept per gathering skill).
function RP.chance(ctx, prof, rank, skill)
    local c = RP.colour(rank, skill)
    local RT = NS.Routes
    local max = RT and RT.MAX_POINTS or 1
    -- PROF-61a: a gather's points follow his own past one too (the legacy points' extra skill-ups)
    if c == 'orange' then return math.min(max, RT and RT.correction and RT.correction(ctx, prof, 'orange') or 1) end
    if c ~= 'yellow' and c ~= 'green' then return 0 end
    local base = (NS.Gather and NS.Gather.colourBase) and NS.Gather.colourBase(skill) or skill          -- FARM-32b
    local grey, yellow = base + RP.GREY, base + RP.YELLOW
    local base = math.max(0, math.min(1, (grey - rank) / (grey - yellow)))
    local k = RT and RT.correction and RT.correction(ctx, prof, c) or 1
    return math.max(0, math.min(max, base * k))
end

-- Who plans: level, side, the ranks of his herb and ore skills.
function RP.who(ctx)
    local me = ctx:me()
    local skills = ctx:mine('skills') or {}
    local out = {level = me.level or 1, faction = me.faction, side = ({Alliance = 'A', Horde = 'H'})[me.faction or ''],
        rank = {}, max = {}}
    for kind, prof in pairs(RP.KIND_SKILL) do
        local s = skills[prof]
        if type(s) == 'table' and (s.rank or 0) > 0 then out.rank[kind], out.max[kind] = s.rank, tonumber(s.max) end
    end
    return out
end

-- FARM-31: the questions as asked of this character: the goals, whether herbs or ore is asked, the needs to tick.
function RP.questions(ctx, needs)
    local who = RP.who(ctx)
    local both = who.rank.herb ~= nil and who.rank.mine ~= nil
    local nodeNeeds = {}
    local G = NS.Gather
    for _, e in ipairs(needs or {}) do
        local ok = G and G.places and #G.places(ctx, ctx.char, e.item) > 0
        if ok then nodeNeeds[#nodeNeeds + 1] = e end
    end
    return {goals = RP.GOALS, kinds = both and {'both', 'herb', 'mine'} or nil, minutes = RP.MINUTES,
        needs = nodeNeeds, who = who}
end

---------------------------------------------------------------------------------------------------
-- A zone's nodes and their spots.

-- What one node gives, for a character: units an item, the gold (FARM-07), the plan units, the skill points.
local function nodeValue(ctx, row, need, memo)
    local kind = row[1]
    local drops = row[8] or {}
    local items, gold, planUnits = {}, 0, 0
    local F = NS.Farm
    for i = 1, #drops, 2 do
        local item = tostring(drops[i])
        local n = (drops[i + 1] or 100) / 100 * (RP.YIELD[kind] or 1)
        items[item] = n
        local w = memo.worth[item]
        if w == nil then w = F and F.worth and (F.worth(ctx, item)) or (ctx:vendorPrice(item) or 0); memo.worth[item] = w end
        gold = gold + n * (w or 0)
        if need[item] then planUnits = planUnits + n end
    end
    return {items = items, gold = gold, planUnits = planUnits}
end

-- Spawn spots of a node in a zone, located (world yards): Data/FarmLoops.lua's, and the caller's (GatherMate2's).
local function spotsOf(name, zone, map, kind, opts)
    local raw = {}
    local ours = NS.FarmLoops and NS.FarmLoops.nodes and NS.FarmLoops.nodes[name .. '|' .. zone]
    for i = 1, #(ours or {}) - 1, 2 do raw[#raw + 1] = {x = ours[i] / 100, y = ours[i + 1] / 100} end
    if opts.extraSpots then
        local ok, more = pcall(opts.extraSpots, map, kind, name)
        for _, p in ipairs(ok and more or {}) do raw[#raw + 1] = p end
    end
    local out = {}
    for _, p in ipairs(raw) do
        local q = opts.locate and opts.locate({map = map, x = p.x, y = p.y})
        if q and q.wx and q.wy then
            local dup = false
            for _, o in ipairs(out) do
                local dx, dy = o.wx - q.wx, o.wy - q.wy
                if dx * dx + dy * dy < 100 then dup = true; break end
            end
            if not dup then out[#out + 1] = {map = map, x = p.x, y = p.y, wx = q.wx, wy = q.wy, node = name} end
        end
    end
    return out
end

local function dist(a, b)
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end

-- A closed walk through the spots: the nearest next, then shortened by turning stretches round (2-opt); its yards.
function RP.tour(pts)
    local n = #pts
    if n < 2 then return 0, pts end
    local order, used = {1}, {[1] = true}
    for _ = 2, n do
        local last, best, bestD = order[#order], nil, nil
        for j = 1, n do
            if not used[j] then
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

-- An area's lap in yards, without walking it: about 0.75 x the square root of the spots times the ground they cover
-- (the classic estimate of a shortest walk through scattered points), never under the walk out to the farthest and back.
local function lapEstimate(sub, center)
    local far = 0
    for _, s in ipairs(sub) do far = math.max(far, dist(center, s)) end
    return math.max(2 * far, 0.75 * math.sqrt(#sub * math.pi * far * far))
end

-- Where in a zone the goal comes round most each minute: {sub = spots, center, radius, value a lap (spots' weights)}.
local function bestArea(spots)
    local n = #spots
    if n == 0 then return nil end
    local step = math.max(1, math.floor(n / RP.CENTERS))
    local best
    for ci = 1, n, step do
        local c = spots[ci]
        local last
        for _, rad in ipairs(RP.RADII) do
            local sub, w = {}, 0
            for _, s in ipairs(spots) do
                if dist(c, s) <= rad then sub[#sub + 1] = s; w = w + s.weight end
            end
            if #sub ~= last and w > 0 then
                last = #sub
                local lap = math.max(lapEstimate(sub, c) / RP.SPEED / 60, RP.RESPAWN)
                local rate = w / lap
                if not best or rate > best.rate then best = {rate = rate, sub = sub, center = c, radius = rad} end
            end
        end
    end
    return best
end

-- FARM-36: what a circuit's laps measured: the share of its spots that gave a node, or nil before RP.MEASURED_LAPS laps.
function RP.measuredYield(circuits, runKey)
    local c = type(circuits) == 'table' and circuits[runKey]
    local laps = type(c) == 'table' and c.laps or nil
    if type(laps) ~= 'table' or #laps < RP.MEASURED_LAPS then return nil end
    local nodes, spots = 0, 0
    for _, l in ipairs(laps) do nodes, spots = nodes + (l.nodes or 0), spots + (l.spots or 0) end
    if spots <= 0 then return nil end
    return math.max(0.02, math.min(1, nodes / spots)), #laps
end

function RP.runKey(zone, kinds) return 'run:' .. tostring(zone) .. ':' .. tostring(kinds) end

---------------------------------------------------------------------------------------------------
-- The runs (FARM-32).
-- opts: {goal, kinds ('both'|'herb'|'mine'), minutes, needs = {{item, count}} ticked, here, locate, faction, travel,
-- extraSpots(map, kind, name), circuits (the saved laps), freeSlots, records}.

function RP.runs(ctx, opts)
    opts = opts or {}
    local goal = opts.goal or 'mix'
    local minutes = opts.minutes or 30
    local who = RP.who(ctx)
    local kindsAsked = opts.kinds or 'both'
    local wantKind = {herb = kindsAsked ~= 'mine', mine = kindsAsked ~= 'herb'}
    local need = {}
    for _, e in ipairs(opts.needs or {}) do need[key(e.item)] = (need[key(e.item)] or 0) + (e.count or 0) end
    local zones = ctx:ref('guide.nodes', 'zones') or {}
    local nodes = ctx:ref('guide.nodes', 'nodes') or {}
    local F = NS.Farm
    local memo = {worth = {}}
    local out = {}
    for _, zone in ipairs(U.keys(nodes)) do
        local z = zones[zone]
        local inReach = z and (z[1] or 99) <= who.level and not (z[4] and who.side and z[4] ~= who.side)
        local map = inReach and F and F.mapOfZone and F.mapOfZone(zone)
        if map then
            -- the nodes he can gather there, each valued for the goal
            local list, spots = {}, {}
            for _, r in ipairs(nodes[zone]) do
                local kind = r[1]
                local rank = who.rank[kind]
                if (kind == 'herb' or kind == 'mine') and wantKind[kind] and rank and rank >= (r[3] or 1) then
                    local v = nodeValue(ctx, r, need, memo)
                    v.kind, v.name, v.skill = kind, r[2], r[3] or 1
                    v.points = RP.chance(ctx, RP.KIND_SKILL[kind], rank, v.skill)
                    local w
                    if goal == 'needs' then w = v.planUnits
                    elseif goal == 'skill' then w = v.points
                    elseif goal == 'gold' then w = v.gold
                    else w = v.gold + v.planUnits * RP.NEED_VALUE + v.points * RP.POINT_VALUE end
                    v.weight = w
                    if w > 0 then
                        list[#list + 1] = v
                        for _, s in ipairs(spotsOf(v.name, zone, map, kind, opts)) do s.weight = w; s.v = v; spots[#spots + 1] = s end
                    end
                end
            end
            local area = #spots > 0 and bestArea(spots) or nil
            if area then
                -- its lap: walked through its spots (the most worth first when there are many), else the estimate
                local sub = area.sub
                local pts = sub
                if #sub > RP.TOUR_POINTS then
                    pts = {}
                    for _, s in ipairs(sub) do pts[#pts + 1] = s end
                    table.sort(pts, function(a, b) return a.weight > b.weight end)
                    for i = #pts, RP.TOUR_POINTS + 1, -1 do pts[i] = nil end
                end
                local yards = #pts >= 2 and RP.tour(pts) or 0
                if #sub > #pts then yards = math.max(yards, lapEstimate(sub, area.center)) end
                local lap = math.max(yards / RP.SPEED / 60, RP.RESPAWN)
                local place = {map = map, x = area.center.x, y = area.center.y, zone = zone}
                local trip = F.trip and F.trip(opts.here, place, opts.faction or who.faction, opts) or 0
                local runMinutes = math.max(0, minutes - (trip or 0))
                local runKey = RP.runKey(zone, kindsAsked)
                local yield, laps = RP.measuredYield(opts.circuits, runKey)
                local spotYield = yield or RP.SPOT_YIELD
                -- what the time brings: nodes, then items, gold, points (each skill climbing as it goes), plan items
                local byNode = {}
                for _, s in ipairs(sub) do byNode[s.node] = (byNode[s.node] or 0) + 1 end
                local lapsIn = runMinutes / lap
                local items, gold, points, nodesTotal = {}, 0, {}, 0
                local ranks = {herb = who.rank.herb, mine = who.rank.mine}
                local order = {}
                for _, v in ipairs(list) do
                    local n = (byNode[v.name] or 0) * spotYield * lapsIn
                    if n > 0 then order[#order + 1] = {v = v, n = n} end
                end
                for _, o in ipairs(order) do
                    nodesTotal = nodesTotal + o.n
                    for item, k in pairs(o.v.items) do items[item] = (items[item] or 0) + k * o.n end
                    gold = gold + o.v.gold * o.n
                end
                -- the points, a node at a time in turn, the rank rising as they come
                local left = {}
                for i, o in ipairs(order) do left[i] = o.n end
                local guard = 0
                repeat
                    local any = false
                    for i, o in ipairs(order) do
                        if left[i] > 0 then
                            any = true
                            local take = math.min(1, left[i])
                            left[i] = left[i] - take
                            local kind = o.v.kind
                            -- no point past the cap: the next rank is trained first (FARM-21)
                            local capped = who.max[kind] and who.max[kind] > 0 and ranks[kind] >= who.max[kind]
                            local ch = capped and 0 or RP.chance(ctx, RP.KIND_SKILL[kind], ranks[kind], o.v.skill) * take
                            if who.max[kind] and who.max[kind] > 0 then ch = math.min(ch, who.max[kind] - ranks[kind]) end
                            points[kind] = (points[kind] or 0) + ch
                            ranks[kind] = (ranks[kind] or 0) + ch
                        end
                    end
                    guard = guard + 1
                until not any or guard > 2000
                local plan, covered = {}, 0
                for _, item in ipairs(U.keys(need)) do
                    local got = items[item] or 0
                    if got > 0 then
                        plan[#plan + 1] = {item = item, n = got, need = need[item], done = got >= need[item]}
                        covered = covered + math.min(got, need[item]) / math.max(1, need[item])
                    end
                end
                -- the bags: a slot a stack of what it brings, against his free slots
                local slots = 0
                for item, n in pairs(items) do
                    local info = ctx:info(item)
                    slots = slots + math.ceil(n / math.max(1, info and info.stack or 20))
                end
                local skillTo = {}
                for kind, p in pairs(points) do
                    if who.rank[kind] then
                        skillTo[RP.KIND_SKILL[kind]] = {from = who.rank[kind], to = math.floor(who.rank[kind] + p + 1e-6)}
                    end
                end
                local pts2 = 0
                for _, p in pairs(points) do pts2 = pts2 + p end
                local score
                if goal == 'needs' then score = covered * 1000 + gold / 1e6
                elseif goal == 'skill' then score = pts2 * 1000 + gold / 1e6
                elseif goal == 'gold' then score = gold
                else
                    local planUnits = 0
                    for _, e in ipairs(plan) do planUnits = planUnits + math.min(e.n, e.need) end
                    score = gold + planUnits * RP.NEED_VALUE + pts2 * RP.POINT_VALUE
                end
                if runMinutes <= 0 then score = score * 1e-6 end
                local names = {}
                for _, v in ipairs(list) do if byNode[v.name] then names[#names + 1] = v.name end end
                table.sort(names, function(a, b) return (byNode[a] or 0) > (byNode[b] or 0) end)
                out[#out + 1] = {key = runKey, zone = zone, kinds = kindsAsked, goal = goal, place = place,
                    radius = area.radius, nodes = names, spots = byNode, spotCount = #sub, lap = lap, trip = trip,
                    minutes = minutes, runMinutes = runMinutes, nodesExpected = nodesTotal, items = items, gold = gold,
                    points = points, skillTo = skillTo, plan = plan, score = score, measured = yield ~= nil,
                    measuredLaps = laps, mobs = z and {z[1], z[2]} or nil, level = who.level,
                    slots = slots, freeSlots = opts.freeSlots, bagsFull = opts.freeSlots ~= nil and slots > opts.freeSlots or nil}
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.zone < b.zone
    end)
    local top = {}
    for i = 1, math.min(RP.TOP, #out) do top[i] = out[i] end
    return top
end

---------------------------------------------------------------------------------------------------
-- FARM-34: while you're there.

function RP.whileThere(ctx, run, opts)
    opts = opts or {}
    local out = {}
    -- his quests in that zone (the quest log's zone headers)
    local q = ctx:mine('quests')
    for _, e in ipairs(type(q) == 'table' and q.quests or {}) do
        if e.zone == run.zone and not e.complete then out[#out + 1] = {kind = 'quest', text = 'Quest: ' .. tostring(e.title)} end
    end
    -- his plans' drops from mobs near the circuit (the drop table's mobs in that zone, within its area)
    local F = NS.Farm
    local d = F and F.data and F.data() or {}
    local center = run.place and opts.locate and opts.locate(run.place)
    for _, e in ipairs(opts.needs or {}) do
        local id = tonumber(U.itemId(e.item) or e.item)
        for _, src in ipairs((d.sources or {})[id or -1] or {}) do
            local kind, name, lo, hi, zone, x, y, chance = src[1], src[2], src[3], src[4], src[5], src[6], src[7], src[8]
            local zname = d.zones and d.zones[zone] and d.zones[zone][1]
            if kind == 'm' and zname == run.zone then
                local near = true
                if center and center.wx and opts.locate then
                    local p = opts.locate({map = run.place.map, x = x / 100, y = y / 100})
                    near = p and p.wx and dist(center, p) <= (run.radius or 0) + RP.NEAR or false
                end
                if near then
                    out[#out + 1] = {kind = 'drop', item = key(e.item), text = string.format('Kill %s (%d%s) for %s (%d%%)', name,
                        lo, hi ~= lo and ('-' .. hi) or '', tostring(ctx:name(e.item)), math.floor((chance or 0) + 0.5))}
                end
            end
        end
    end
    -- chests for one with Lockpicking (Data/NodeData.lua: his lockpicking places)
    local lock = ctx:skill('Lockpicking')
    if lock and lock > 0 then
        local places = ctx:ref('guide.nodes', 'lockpicking') or {}
        for _, band in ipairs(places) do
            if type(band) == 'table' and lock >= (band[1] or 0) and (band[3] == false or band[3] == nil
                    or band[3] == RP.who(ctx).side) then
                for _, sp in ipairs(type(band[5]) == 'table' and band[5] or {}) do
                    if sp[2] == run.zone then
                        out[#out + 1] = {kind = 'chest', text = 'Chests: ' .. tostring(sp[1] or band[4] or run.zone)}
                    end
                end
            end
        end
    end
    return out
end

-- FARM-36 (FARM-22, FARM-23): another character set to gather the goal's first item, else nil.
function RP.betterGatherer(ctx, run)
    local G = NS.Gather
    if not (G and G.gatherer) or not run or not run.plan or not run.plan[1] then return nil end
    local ok, who = pcall(G.gatherer, ctx, run.plan[1].item)
    if ok and who and who ~= ctx.char then return who end
    return nil
end

-- FARM-36: the runs he kept, by name: {name, run (as RP.runs gives it), perHour (what it brought), kept}.
function RP.kept(saved)
    local out = {}
    for name, r in pairs(type(saved) == 'table' and saved or {}) do
        if type(r) == 'table' and r.run then out[#out + 1] = {name = name, run = r.run, perHour = r.perHour, kept = r.at} end
    end
    table.sort(out, function(a, b) return (a.kept or 0) > (b.kept or 0) end)
    return out
end

---------------------------------------------------------------------------------------------------
-- FARM-35: a run's mid-run suggestion, from the game's notice (Game/Farm.lua writes it): a row and a chat line; it never
-- switches by itself.
NS.Store.KINDS.runNotice = 'character'   -- {reason, text, at}: what the run under way says now (Game/Farm.lua)
NS.Rules.add{id = 'FARM-35', title = 'What next on a run',
    wants = function(ctx)
        if not ctx.current then return end
        local n = ctx:mine('runNotice')
        if type(n) ~= 'table' or not n.text then return end
        ctx:remind{id = 'run-next', kind = 'runplan', text = 'Plan the next run: ' .. tostring(n.text), tier = 'money',
            where = 'field', why = tostring(n.why or n.text)}
    end}
