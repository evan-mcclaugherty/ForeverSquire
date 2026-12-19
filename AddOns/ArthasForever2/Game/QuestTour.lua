-- QuestTour: the quest router's loop (RULES.md QUEST-07j..07l; 11-25: "are you considering distance when questing? like
-- how many yards away, time to run, get there, get back?"; "1. yes. 2. ends at turn ins."):
--   * one loop from where he stands through his log's quests and the ones the route takes: each quest's pickup, then its
--     objectives, then its turn-in; it ends at the turn-ins, never back where it began;
--   * a leg's time: Shortest Path's walk on one map, its travel time between two maps, once it has answered; else the
--     straight line at running speed (another continent: QT.FAR_CONTINENT);
--   * a quest costs what it adds to the loop (the detours to its giver, its objectives and its turn-in, and the work
--     there): quests in one camp share the walk;
--   * the legs the loop leans on are asked of Shortest Path (QT.ASK_LEGS a weighing), never every pair.
-- Each stop goes in beside the loop's nearest points only (QT.NEAR), so a weighing stays quick.
local _, NS = ...
local QT = {}
NS.QuestTour = QT

-- QUEST-27: the quest data's spawn spots in yards, the game's way (C_Map's world position, UI/Arrow.lua).
if NS.QData then
    NS.QData.toWorld = function(map, x, y)
        local w = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate({map = map, x = x, y = y})
        if w and w.wx then return w.wx, w.wy end
        return nil
    end
end

QT.RUN = 7                  -- yd a second (the router's R.RUN)
QT.FAR = 180                -- seconds a leg nothing can place (ours, the router's R.FAR_MAP)
QT.FAR_CONTINENT = 900      -- seconds to another continent while Shortest Path has no time for it (QUEST-07g's 15 min)
QT.ALTS = 3                 -- an objective's spots tried in the loop: the nearest to the stop before it (ours)
QT.SPOTS = 80               -- an objective's spots looked at for those (ours)
QT.NEAR = 6                 -- a stop tried beside the loop's nearest points only (ours)
QT.ASK_LEGS = 30            -- legs asked of Shortest Path a weighing (ours)
QT.SHOW_LEGS = 12           -- legs kept for Send debug

-- Points: one table a place, with its world position and an id for the legs' memo.
local cache, nextId = {}, 0
function QT.point(p)
    if not (p and p.map and p.x and p.y) then return nil end
    local k = tostring(p.map) .. ':' .. tostring(p.x) .. ':' .. tostring(p.y)
    local v = cache[k]
    if v == nil then
        local w = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate({map = p.map, x = p.x, y = p.y}) or nil
        nextId = nextId + 1
        v = {id = nextId, map = p.map, x = p.x, y = p.y, wx = w and w.wx or nil, wy = w and w.wy or nil,
            continent = w and w.continent or nil}
        cache[k] = v
    end
    return v
end
local function dist2(a, b)
    if not (a and b and a.wx and b.wx) or (a.continent and b.continent and a.continent ~= b.continent) then return 1e18 end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return dx * dx + dy * dy
end

-- A leg's seconds (QUEST-07j): Shortest Path's answer when it has one, else the straight line at running speed.
function QT.plainSecs(a, b)
    local R = NS.Route
    if a.continent and b.continent and a.continent ~= b.continent then
        local s = R and R.betweenKnown and R.betweenKnown(a, b)
        return (type(s) == 'number' and s > 0) and s or QT.FAR_CONTINENT
    end
    if a.map ~= b.map then
        local s = R and R.betweenKnown and R.betweenKnown(a, b)
        if type(s) == 'number' and s > 0 then return s end
    else
        local y = R and R.walkKnown and R.walkKnown(a, b)
        if type(y) == 'number' and y > 0 then return y / QT.RUN end
    end
    local d = dist2(a, b)
    if d < 1e18 then return math.sqrt(d) / QT.RUN end
    return QT.FAR
end
-- JOURNEY-13 (11-27: "lots of gold wasted on flights and stuff"): a flight or a mage's teleport when quicker, its gold
-- counted as time (Game/Travel.lua)
function QT.legSecs(a, b)
    if a == b then return 0 end
    local s = QT.plainSecs(a, b)
    local TV = NS.Travel
    if TV and TV.legSecs and a.wx and b.wx then
        local t = TV.legSecs(a, b, s)
        if t and t < s then return t end
    end
    return s
end
local function secs(tour, a, b)
    local row = tour.memo[a.id]
    if not row then row = {}; tour.memo[a.id] = row end
    local v = row[b.id]
    if v == nil then v = QT.legSecs(a, b); row[b.id] = v end
    return v
end
QT.secs = secs

-- A loop from where he stands (nil when that is not known).
function QT.new(here)
    local start = here and QT.point(here)
    if not start then return nil end
    return {nodes = {{pt = start, kind = 'start'}}, memo = {}}
end

-- A quest's stops ({kind = 'pick'|'obj'|'turn', q, spots, work}, in their order) as points: each stop's spots the
-- QT.ALTS nearest to the stop before it (the first: to `anchor`). A stop with no spot found passes its work on.
function QT.prepare(stops, anchor)
    local out, a, carry = {}, anchor, 0
    for _, st in ipairs(stops or {}) do
        local cands, n = {}, 0
        for _, s in ipairs(st.spots or {}) do
            n = n + 1
            if n > QT.SPOTS then break end
            local p = QT.point(s)
            if p then cands[#cands + 1] = p end
        end
        if a and a.wx and #cands > QT.ALTS then
            local ref = a
            table.sort(cands, function(x, y) return dist2(ref, x) < dist2(ref, y) end)
        end
        local pts = {}
        for i = 1, math.min(QT.ALTS, #cands) do pts[i] = cands[i] end
        if #pts > 0 then
            out[#out + 1] = {kind = st.kind, q = st.q, pts = pts, work = (st.work or 0) + carry}
            carry, a = 0, pts[1]
        else
            carry = carry + (st.work or 0)
        end
    end
    return out
end

-- Where a point may go in: beside the QT.NEAR nearest points of the list (before or after each), at or after `from`.
local function positions(list, from, pt)
    local out, seen = {}, {}
    local function add(i) if i >= from and i <= #list + 1 and not seen[i] then seen[i] = true; out[#out + 1] = i end end
    if pt.wx then
        local near = {}
        for i = 1, #list do
            local d = dist2(list[i], pt)
            if #near < QT.NEAR or d < near[#near].d then
                local at = #near + 1
                while at > 1 and near[at - 1].d > d do at = at - 1 end
                table.insert(near, at, {i = i, d = d})
                if #near > QT.NEAR then near[#near] = nil end
            end
        end
        for _, e in ipairs(near) do add(e.i); add(e.i + 1) end
        add(from); add(#list + 1)
    else
        for i = from, #list + 1 do add(i) end
    end
    return out
end

-- A stop's cheapest place from `from` on: {pt, i, d} (ties: the earlier place, leaving room for the stops after it).
local function cheapest(tour, list, from, st)
    local best
    for _, pt in ipairs(st.pts) do
        for _, i in ipairs(positions(list, from, pt)) do
            local prev, nxt = list[i - 1], list[i]
            local d = secs(tour, prev, pt) + (nxt and (secs(tour, pt, nxt) - secs(tour, prev, nxt)) or 0)
            if not best or d < best.d - 1e-6 or (math.abs(d - best.d) <= 1e-6 and i < best.i) then best = {pt = pt, i = i, d = d} end
        end
    end
    return best
end
-- The rest of a quest's stops, from stop k on, each after the one before; the seconds and where each goes, or nil.
local function rest(tour, list, from, stops, k, at)
    local total = 0
    for j = k, #stops do
        local c = cheapest(tour, list, from, stops[j])
        if not c then return nil end
        table.insert(list, c.i, c.pt)
        at[j] = {i = c.i, pt = c.pt}
        from = c.i + 1
        total = total + math.max(0, c.d) + (stops[j].work or 0)
    end
    return total
end
QT.LOOK = 3                 -- the first stop's best places each tried with the rest of the quest after it (ours)
-- What a quest's prepared stops add to the loop (seconds: the detours and the work), each stop after the one before
-- (pickup, objectives, turn-in), and where each goes; nil when nothing can be placed. The loop is not changed. The
-- first stop's QT.LOOK cheapest places are each tried with the rest after it (a giver near the loop's end would
-- otherwise push its camp past the turn-ins).
function QT.plan(tour, stops)
    if not (tour and stops and #stops > 0) then return nil end
    local base = {}
    for i, nd in ipairs(tour.nodes) do base[i] = nd.pt end
    local firsts = {}
    for _, pt in ipairs(stops[1].pts) do
        for _, i in ipairs(positions(base, 2, pt)) do
            local prev, nxt = base[i - 1], base[i]
            local d = secs(tour, prev, pt) + (nxt and (secs(tour, pt, nxt) - secs(tour, prev, nxt)) or 0)
            firsts[#firsts + 1] = {pt = pt, i = i, d = d}
        end
    end
    table.sort(firsts, function(a, b) if math.abs(a.d - b.d) > 1e-6 then return a.d < b.d end return a.i < b.i end)
    local best, bestAt
    for j = 1, math.min(QT.LOOK, #firsts) do
        local f = firsts[j]
        local list = {}
        for i, pt in ipairs(base) do list[i] = pt end
        table.insert(list, f.i, f.pt)
        local at = {[1] = {i = f.i, pt = f.pt}}
        local r = rest(tour, list, f.i + 1, stops, 2, at)
        if r then
            local total = r + math.max(0, f.d) + (stops[1].work or 0)
            if not best or total < best - 1e-6 then best, bestAt = total, at end
        end
    end
    return best, bestAt
end

-- Puts a quest in the loop; the seconds it added, or nil.
function QT.add(tour, stops)
    local total, at = QT.plan(tour, stops)
    if not total then return nil end
    for k, st in ipairs(stops) do table.insert(tour.nodes, at[k].i, {pt = at[k].pt, q = st.q, kind = st.kind}) end
    return total
end

-- QUEST-07k: each kept quest's stops in the loop's order: {['pick:id'] = rank, ['obj:id'] = rank, ['turn:id'] = rank}.
-- QUEST-26k: keep[q] true keeps all its stops, 'pick' its pickup alone.
local function kept(keep, nd)
    if not keep then return true end
    local k = keep[nd.q]
    return k == true or (k == 'pick' and nd.kind == 'pick')
end
QT.kept = kept
function QT.order(tour, keep)
    local out, rank = {}, 0
    for i = 2, #tour.nodes do
        local nd = tour.nodes[i]
        if kept(keep, nd) then
            rank = rank + 1
            local k = nd.kind .. ':' .. tostring(nd.q)
            if not out[k] then out[k] = rank end
        end
    end
    return out
end

-- The kept stops in order, each with the leg to it from the stop before: {kind, q, secs}; and the loop's minutes.
function QT.walk(tour, keep)
    local out, prev, total = {}, tour.nodes[1].pt, 0
    for i = 2, #tour.nodes do
        local nd = tour.nodes[i]
        if kept(keep, nd) then
            local s = secs(tour, prev, nd.pt)
            total = total + s
            out[#out + 1] = {kind = nd.kind, q = nd.q, secs = math.floor(s + 0.5), a = prev, b = nd.pt}
            prev = nd.pt
        end
    end
    return out, total
end

-- QUEST-07m (11-25: "as i run its switching between like 3 different quests"): the order the last weighing gave (its
-- ranks), kept for the stops still in the loop unless the new order is QT.KEEP seconds quicker; a stop new to the loop
-- goes after the one before it in the new order. Each quest's pickup still comes before its objectives, and they
-- before its turn-in. True when the old order was kept.
QT.KEEP = 60
function QT.keepOrder(tour, old, slack)
    local nodes = tour and tour.nodes
    if not (nodes and #nodes > 2 and type(old) == 'table' and next(old)) then return false end
    local cur = {}
    for i = 2, #nodes do cur[#cur + 1] = nodes[i] end
    local function walk(list)
        local t, prev = 0, nodes[1].pt
        for _, nd in ipairs(list) do t = t + secs(tour, prev, nd.pt); prev = nd.pt end
        return t
    end
    local keyed, last, any = {}, 0, false
    for i, nd in ipairs(cur) do
        local r = tonumber(old[nd.kind .. ':' .. tostring(nd.q)])
        if r then last, any = r, true; keyed[i] = {nd = nd, k = r, i = i}
        else keyed[i] = {nd = nd, k = last + 0.5, i = i} end
    end
    if not any then return false end
    table.sort(keyed, function(a, b) if a.k ~= b.k then return a.k < b.k end return a.i < b.i end)
    local alt = {}
    for i, e in ipairs(keyed) do alt[i] = e.nd end
    local first, lastAt = {}, {}
    for i, nd in ipairs(alt) do
        local q = nd.q
        first[q] = first[q] or {}
        lastAt[q] = lastAt[q] or {}
        first[q][nd.kind] = first[q][nd.kind] or i
        lastAt[q][nd.kind] = i
    end
    for q, f in pairs(first) do
        local l = lastAt[q]
        if f.obj and l.pick and l.pick > f.obj then return false end
        if f.turn and ((l.obj and l.obj > f.turn) or (l.pick and l.pick > f.turn)) then return false end
    end
    if walk(alt) > walk(cur) + (slack or QT.KEEP) then return false end
    for i, nd in ipairs(alt) do nodes[i + 1] = nd end
    return true
end

-- QUEST-07l: the loop's legs asked of Shortest Path, the first QT.ASK_LEGS (a walk on one map, else its travel time).
function QT.askLegs(tour, keep)
    local R = NS.Route
    if not (R and R.askLeg and R.on and R.on()) then return 0 end
    local legs = QT.walk(tour, keep)
    local n = 0
    for _, l in ipairs(legs) do
        if n >= QT.ASK_LEGS then break end
        if l.a ~= l.b then R.askLeg(l.a, l.b); n = n + 1 end
    end
    return n
end

---------------------------------------------------------------------------------------------------
-- JOURNEY-14 (11-27: "are you considering the start, the quest location itself, and the turn in when you are calculating
-- routes for the entire level? like any combination of routing between all possible quests and each of their start,
-- quest, and end"): the whole loop rearranged once its quests are chosen. Each stop, and each run of two or three, is
-- tried at every other place, keeping each quest's pickup before its objectives and they before its turn-in, and the
-- order whole by gateOk(nodes) (JOURNEY-11: an objective over his level after the point the loop reaches it), while it
-- makes the loop quicker by more than a second. Passes until none gains (QT.PASSES at most). How many moves were made.
QT.PASSES = 6
QT.SEG = 3
QT.GAIN = 1                 -- s a move must save (ours)
QT.IMPROVE_SLICE = 400      -- places weighed between yields (ours)

-- The loop's seconds as it stands (the kept stops: all).
function QT.length(tour)
    local t, prev = 0, tour.nodes[1].pt
    for i = 2, #tour.nodes do t = t + secs(tour, prev, tour.nodes[i].pt); prev = tour.nodes[i].pt end
    return t
end

-- Whether the block nodes[i..last] may go in before nodes[j] (j outside the block): the order of each of its quests'
-- stops outside it kept.
local MUST_BEFORE = {pick = {obj = true, turn = true}, obj = {turn = true}, turn = {}}
local function fits(nodes, i, last, j)
    for b = i, last do
        local nd = nodes[b]
        if j < i then
            -- the nodes in [j, i - 1] now follow the block: none of them may need to come before this one
            for x = j, i - 1 do
                local o = nodes[x]
                if o.q == nd.q and MUST_BEFORE[o.kind] and MUST_BEFORE[o.kind][nd.kind] then return false end
            end
        else
            -- the nodes in [last + 1, j - 1] now come before the block: none of them may need to follow this one
            for x = last + 1, j - 1 do
                local o = nodes[x]
                if o.q == nd.q and MUST_BEFORE[nd.kind] and MUST_BEFORE[nd.kind][o.kind] then return false end
            end
        end
    end
    return true
end
QT.fits = fits
-- The order with the block moved, for gateOk (the loop itself unchanged).
local function movedCopy(nodes, i, last, j)
    local out = {}
    for x = 1, #nodes + 1 do
        if x == j then for b = i, last do out[#out + 1] = nodes[b] end end
        if x <= #nodes and (x < i or x > last) then out[#out + 1] = nodes[x] end
    end
    return out
end

local function moveBlock(nodes, i, last, j)
    local block = {}
    for b = last, i, -1 do table.insert(block, 1, table.remove(nodes, b)) end
    if j > last then j = j - #block end
    for x, nd in ipairs(block) do table.insert(nodes, j + x - 1, nd) end
end
QT.moveBlock = moveBlock

function QT.improve(tour, gateOk, yield, passes)
    local nodes = tour.nodes
    if #nodes < 4 then return 0 end
    local function S(a, b) return secs(tour, a.pt, b.pt) end
    local moved, evals = 0, 0
    for _ = 1, passes or QT.PASSES do
        local gained = false
        local i = 2
        while i <= #nodes do
            for k = 1, QT.SEG do
                local last = i + k - 1
                if last > #nodes then break end
                local first, lastNd = nodes[i], nodes[last]
                local prev, nxt = nodes[i - 1], nodes[last + 1]
                local cut = S(prev, first) + (nxt and (S(lastNd, nxt) - S(prev, nxt)) or 0)
                local best, bestJ
                for j = 2, #nodes + 1 do
                    if j < i or j > last + 1 then
                        local a, b = nodes[j - 1], nodes[j]
                        local d = S(a, first) + (b and (S(lastNd, b) - S(a, b)) or 0) - cut
                        if d < -QT.GAIN and (not best or d < best) and fits(nodes, i, last, j)
                                and (not gateOk or gateOk(movedCopy(nodes, i, last, j))) then best, bestJ = d, j end
                    end
                    evals = evals + 1
                    if yield and evals % QT.IMPROVE_SLICE == 0 then yield() end
                end
                if bestJ then
                    moveBlock(nodes, i, last, bestJ)
                    moved, gained = moved + 1, true
                    break
                end
            end
            i = i + 1
        end
        if not gained then break end
    end
    return moved
end

-- JOURNEY-11: the nodes at idx (in their order) taken out and put back each at its cheapest place after index `from`
-- (and after the one before it). False when there is no such place (from past the end: they stay out).
function QT.reinsert(tour, idx, from)
    local nodes = tour.nodes
    table.sort(idx)
    local out = {}
    for x = #idx, 1, -1 do
        table.insert(out, 1, table.remove(nodes, idx[x]))
        if idx[x] <= from then from = from - 1 end
    end
    local at = from
    for _, nd in ipairs(out) do
        local best, bestI
        for i = math.max(2, at + 1), #nodes + 1 do
            local a, b = nodes[i - 1], nodes[i]
            local d = secs(tour, a.pt, nd.pt) + (b and (secs(tour, nd.pt, b.pt) - secs(tour, a.pt, b.pt)) or 0)
            if not best or d < best then best, bestI = d, i end
        end
        if not bestI then return false end
        table.insert(nodes, bestI, nd)
        at = bestI
    end
    return true
end
