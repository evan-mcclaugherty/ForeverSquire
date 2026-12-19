-- Travel: the level plan's legs (RULES.md JOURNEY-13; 11-27: "lots of gold wasted on flights and stuff"; "11. yes, and
-- teleportation cost"). A leg is the quickest of:
--   * the walk (the straight line at a run, QuestTour's);
--   * a flight between flight points he knows (Data/TaxiData.lua, Shortest Path's network and its measured flight
--     times; the flight map's own record of what he knows, Game/Find.lua's 'flights'), the walk to and from them;
--   * for a mage, a class teleport he knows (its cast and the way on from where it lands), only when it saves the
--     Settings page's teleport minimum (JOURNEY-09).
-- Gold counts as time: a flight's price (the flight master's, recorded at every flight map: 'flightCosts'; one not
-- priced yet at the copper a second of those priced) and a teleport's rune (its vendor's price) are seconds at his
-- farming gold an hour (Game/Pantry.lua's best measured Make Money spot; none measured: the gold counts nothing).
local _, NS = ...
local G, U = NS.Game, NS.U
local TV = {}
NS.Travel = TV

NS.Store.KINDS.flightCosts = 'account'    -- {['From>To'] = copper, ...}: the flight master's price, by the map's names

TV.RUN = 7                  -- yd a second (QuestTour's QT.RUN)
TV.STOP = 20                -- s at each end of a flight: the talk, the take-off, the landing (ours)
TV.NEAR = 3                 -- his flight points tried at each end of a leg (ours)
TV.KEEP = 60                -- s a network stands before it is read again (ours)
TV.SIDES = {Alliance = 'A', Horde = 'H'}

local function store() return NS.store end
local function walk(a, b)
    if not (a and b and a.wx and b.wx) then return nil end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy) / TV.RUN
end

-- JOURNEY-13: the copper a second of his farming (nil: none measured).
function TV.copperSec()
    local PT = NS.Pantry
    local ok, gm = pcall(function() return PT and PT.goldMinute and PT.goldMinute() end)
    gm = ok and tonumber(gm) or nil
    if not gm or gm <= 0 then
        local p = store() and store():get('pantry', G.charKey())                   -- the last weighing's
        gm = type(p) == 'table' and tonumber(p.goldHour) and p.goldHour / 60 or nil
    end
    if not gm or gm <= 0 then return nil end
    return gm / 60
end
-- Seconds a price in copper stands for (0 without a farming rate).
function TV.goldSecs(copper, cps)
    copper = tonumber(copper) or 0
    if copper <= 0 or not cps or cps <= 0 then return 0 end
    return copper / cps
end

-- The network for the character he plays: his flight points (by the flight map's names), the quickest flight between
-- each two of them (seconds, through his points only), the prices, his teleports. Read again after TV.KEEP seconds.
TV.cache = nil
function TV.fresh() TV.cache = nil end
-- extra: {[name] = true}, flight points counted as learned too (JOURNEY-16: what learning one would save).
local function build(extra)
    local D = NS.TaxiData
    if not (D and D.nodes and store()) then return nil end
    local me = G.charKey()
    local f = store():get('flights', me)
    local known = type(f) == 'table' and type(f.known) == 'table' and f.known or {}
    if extra then
        local k2 = {}
        for n, v in pairs(known) do k2[n] = v end
        for n in pairs(extra) do k2[n] = true end
        known = k2
    end
    local side = TV.SIDES[tostring(G.call('UnitFactionGroup', 'player') or '')]
    local pts, byId, byName = {}, {}, {}
    for id, n in pairs(D.nodes) do
        if known[n[4]] and (not n[5] or not side or n[5] == side) then
            local p = {id = id, continent = n[1], wx = n[2], wy = n[3], name = n[4]}
            pts[#pts + 1] = p
            byId[id] = p
            byName[n[4]] = p
        end
    end
    table.sort(pts, function(a, b) return a.id < b.id end)
    for i, p in ipairs(pts) do p.i = i end
    -- the quickest flight between each two (Floyd-Warshall over his points' hops)
    local n, F = #pts, {}
    for i = 1, n do F[i] = {}; F[i][i] = 0 end
    for _, h in ipairs(D.paths or {}) do
        local a, b = byId[h[1]], byId[h[2]]
        if a and b and (not F[a.i][b.i] or h[3] < F[a.i][b.i]) then F[a.i][b.i] = h[3] end
    end
    for k = 1, n do
        local Fk = F[k]
        for i = 1, n do
            local Fi = F[i]
            local ik = Fi[k]
            if ik then
                for j = 1, n do
                    local kj = Fk[j]
                    if kj and (not Fi[j] or ik + kj < Fi[j]) then Fi[j] = ik + kj end
                end
            end
        end
    end
    -- the prices: the flight master's, else the copper a second of those priced
    local costs = store():get('flightCosts', 'account')
    costs = type(costs) == 'table' and costs or {}
    local cs, ss = 0, 0
    for k, c in pairs(costs) do
        local from, to = tostring(k):match('^(.-)>(.*)$')
        local a, b = byName[from or ''], byName[to or '']
        local s = a and b and F[a.i][b.i]
        if s and s > 0 and tonumber(c) then cs, ss = cs + c, ss + s end
    end
    local net = {pts = pts, byId = byId, byName = byName, F = F, costs = costs, perSec = ss > 0 and cs / ss or nil,
        cps = TV.copperSec(), near = {}, at = G.clock(), char = me, priced = 0, tps = {}}
    for _ in pairs(costs) do net.priced = net.priced + 1 end
    -- his class teleports (a mage's), with their rune's price
    local ctx
    for spell, t in pairs(D.teleports or {}) do
        local knows = G.call('IsPlayerSpell', spell)
        if knows == nil then knows = G.call('IsSpellKnown', spell) end
        if knows then
            local price = 0
            if t[4] then
                if not ctx then
                    local ok, c = pcall(NS.Rules.context, store():view(G.now()), me, me, {id = 'JOURNEY-13'},
                        {holdingsOf = function() return {} end})
                    ctx = ok and c or false
                end
                local ok, p = pcall(function() return ctx and ctx:vendorBuyPrice(t[4]) end)
                price = ok and tonumber(p) or 0
            end
            net.tps[#net.tps + 1] = {spell = spell, continent = t[1], wx = t[2], wy = t[3], rune = t[4], price = price,
                cast = t[5] or 10}
        end
    end
    return net
end
function TV.net()
    local c = TV.cache
    local now = G.clock()
    if c and c.seen == now then return c end                      -- asked again this frame (a plan's many legs)
    if c and c.char == G.charKey() and now - c.at <= TV.KEEP then c.seen = now; return c end
    local ok, net = pcall(build)
    TV.cache = ok and net or nil
    return TV.cache
end
-- JOURNEY-16: the network as if the flight points in extra were learned too (never kept).
function TV.netWith(extra)
    local ok, net = pcall(build, extra)
    return ok and net or nil
end

-- A flight's price A to B (copper): the flight master's, else the copper a second of those priced, else 0.
function TV.price(net, a, b)
    local c = net.costs[a.name .. '>' .. b.name]
    if tonumber(c) then return c end
    local s = net.F[a.i][b.i]
    if s and net.perSec then return math.floor(s * net.perSec + 0.5) end
    return 0
end

-- His TV.NEAR nearest flight points on a point's continent.
local function nearOf(net, p)
    local key = p.id or p
    local v = net.near[key]
    if v then return v end
    local list = {}
    for _, q in ipairs(net.pts) do
        if q.continent == p.continent then
            local d = walk(p, q)
            if d then list[#list + 1] = {q = q, d = d} end
        end
    end
    table.sort(list, function(x, y) return x.d < y.d end)
    v = {}
    for i = 1, math.min(TV.NEAR, #list) do v[i] = list[i] end
    net.near[key] = v
    return v
end

-- The quickest flight from a to b (seconds, the gold counted) and the two flight points, or nil.
function TV.fly(net, a, b)
    if not (a.wx and b.wx) or a.continent ~= b.continent then return nil end
    local best, ba, bb
    for _, x in ipairs(nearOf(net, a)) do
        for _, y in ipairs(nearOf(net, b)) do
            local s = x.q ~= y.q and net.F[x.q.i][y.q.i]
            if s then
                local t = x.d + TV.STOP + s + TV.STOP + y.d + TV.goldSecs(TV.price(net, x.q, y.q), net.cps)
                if not best or t < best then best, ba, bb = t, x.q, y.q end
            end
        end
    end
    return best, ba, bb
end

-- A leg's seconds by flight or teleport, when one is quicker than `plain` (the walk, or QuestTour's time across the
-- sea): the seconds and how ('flight', 'teleport'), else nil.
function TV.legSecs(a, b, plain)
    return TV.legNet(TV.net(), a, b, plain)
end
function TV.legNet(net, a, b, plain)
    if not (net and a and b and a.wx and b.wx) then return nil end
    local best, how = plain, nil
    local f = TV.fly(net, a, b)
    if f and (not best or f < best) then best, how = f, 'flight' end
    if #net.tps > 0 then
        local Set = NS.SettingsPage
        local minSave = ((Set and Set.teleportMin and tonumber(Set.teleportMin())) or 10) * 60
        for _, t in ipairs(net.tps) do
            if t.continent == b.continent then
                local on = walk(t, b)
                local f2 = TV.fly(net, t, b)
                if f2 and (not on or f2 < on) then on = f2 end
                if on then
                    local s = t.cast + TV.goldSecs(t.price, net.cps) + on
                    if (not best or s <= best - minSave) then best, how = s, 'teleport' end
                end
            end
        end
    end
    if how then return best, how end
    return nil
end

-- JOURNEY-16: the flight masters of his side whose path he has not learned: QuestieDB's flight masters friendly to him
-- (where Find places them), each matched to the flight point within TV.FM_MATCH yd of it (Data/TaxiData.lua: Forever's
-- own points too); {{name, npc, who, place, pt}}. None before his flight map was read once (ROUTE-16, ROUTE-16a), nor
-- one whose flight master is marked not here (QUEST-22c).
TV.FM_MATCH = 150           -- yd (ours)
function TV.unlearned(yield)
    local D, QS, F = NS.TaxiData, NS.QuestieData, NS.Find
    if not (D and D.nodes and QS and QS.npcs and F and F.questieHas and store()) then return {} end
    local f = store():get('flights', G.charKey())
    if not (type(f) == 'table' and f.v == 2 and type(f.known) == 'table') then return {} end
    local sideWord = tostring(G.call('UnitFactionGroup', 'player') or '')
    local side = TV.SIDES[sideWord]
    local nodes = {}
    for _, n in pairs(D.nodes) do
        if not n[5] or not side or n[5] == side then
            nodes[#nodes + 1] = {continent = n[1], wx = n[2], wy = n[3], name = n[4]}
        end
    end
    local T = NS.QuestTour
    local out, seenName, k = {}, {}, 0
    for _, npc in ipairs(U.keys(QS.npcs)) do
        k = k + 1
        if yield and k % 400 == 0 then yield() end
        local row = QS.npcs[npc]
        if type(row) == 'table' and F.questieHas(row, 'FLIGHT_MASTER') and (not F.friendly or F.friendly(row[3], side)) then
            local nh = store():get('notHere', npc)
            local place, name = F.npcPlace(npc)
            local pt = place and not U.notHereLive(nh, G.now()) and T and T.point(place) or nil
            if pt and pt.wx then
                local best, bd
                for _, n in ipairs(nodes) do
                    if n.continent == pt.continent then
                        local d = walk(pt, n) * TV.RUN
                        if d <= TV.FM_MATCH and (not bd or d < bd) then best, bd = n, d end
                    end
                end
                if best and not f.known[best.name] and not seenName[best.name] then
                    seenName[best.name] = true
                    out[#out + 1] = {name = best.name, npc = npc, who = name or row[1],
                        place = {map = place.map, x = place.x, y = place.y}, pt = pt}
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- JOURNEY-13: the flight map's prices, from where he stands to each flight he can take (Game/Find.lua reads the map).
function TV.notePrices(current, list)
    if not (current and store() and type(list) == 'table') then return false end
    local old = store():get('flightCosts', 'account')
    local costs = type(old) == 'table' and U.copy(old) or {}
    local changed = false
    for to, copper in pairs(list) do
        local k = current .. '>' .. to
        if tonumber(copper) and copper > 0 and costs[k] ~= copper then costs[k] = copper; changed = true end
    end
    if changed then store():set('flightCosts', 'account', costs); TV.fresh() end
    return changed
end

-- For Send debug.
function TV.debug()
    local net = TV.net()
    if not net then return {none = true, data = NS.TaxiData ~= nil} end
    local tps = {}
    for _, t in ipairs(net.tps) do tps[#tps + 1] = tostring(t.spell) .. ' (' .. U.money(t.price or 0) .. ')' end
    return {known = #net.pts, priced = net.priced, perSec = net.perSec and string.format('%.2f', net.perSec) or nil,
        goldHour = net.cps and U.money(math.floor(net.cps * 3600)) or 'none measured: gold counts nothing',
        teleports = #tps > 0 and table.concat(tps, ', ') or nil}
end
