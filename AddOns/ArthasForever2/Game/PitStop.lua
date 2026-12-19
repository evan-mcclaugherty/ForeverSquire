-- PitStop: JOURNEY-05 (11-27: "Pit stops happen out of plan and timing within the main quest vein. so you are monitoring
-- like bags, ammo, repair, etc and planning the most convenient side veins into the pit stops as needed. remember
-- City/town pitstops are not where we want to be ... so you'd determine the best possible strategy to keep us OUT
-- questing while minimizing vendors, repairs, back space").
--   * Runways: bag room and gear durability are sampled once a minute while he plays; how fast each runs down gives the
--     minutes of questing left (bags to PS.BAG_MIN free slots, gear to PS.DUR_MIN).
--   * A pit stop is due when the shortest runway is under PS.HORIZON minutes, or at once at a hard limit (PS.BAG_HARD
--     free slots, PS.DUR_HARD durability). It takes care of every need close to due (under twice the horizon).
--   * Where: of the places that can do it (a repairer for the gear, which also buys the junk; any vendor for the bags),
--     the one with the least detour from where he stands to the plan's next step.
--   * The fact `pitStop` (per character): {at, needs = {{key, why, runway}}, place, name, kind, arrived}. The rule
--     JOURNEY-05 (Rules/Journey.lua) makes its row; once he is there the town's errands lead (Core/Errands.lua E.veins'
--     'pit' vein) until they are done or he leaves, then the plan leads again.
local _, NS = ...
local G, U = NS.Game, NS.U
local PS = {}
NS.PitStop = PS

NS.Store.KINDS.pitStop = 'character'

PS.EVERY = 60               -- seconds between samples (ours)
PS.KEEP = 25                -- samples kept (ours)
PS.WINDOW = 20              -- minutes the rate is measured over (ours)
PS.HORIZON = 15             -- minutes of runway left that make a pit stop due (ours, adjustable)
PS.BAG_MIN = 1              -- free slots the bags' runway runs down to (ours)
PS.BAG_HARD = 2             -- free slots: due at once (ours)
PS.DUR_MIN = 0.25           -- worst piece's durability the gear's runway runs down to (ours)
PS.DUR_HARD = 0.30          -- due at once (ours)
PS.DUR_OK = 0.95            -- repaired (ours)
PS.BAG_OK = 6               -- free slots that count as room again (ours)
PS.ARRIVE = 60              -- yd from the place that count as there (ours)
PS.LEAVE = 400              -- yd away after arriving that end it (ours)
PS.MIN_WINDOW = 10          -- JOURNEY-05a: minutes of questing samples a rate needs (ours; was 2)
PS.MOVE = 300               -- JOURNEY-05a: yd less detour that move a standing pit stop (ours)
-- JOURNEY-05b (11-27): the supplies watched, by the rule that keeps each, and the kind of vendor that sells it
PS.SUPPLIES = {['FIGHT-07'] = 'food', ['FIGHT-31'] = 'food', ['FIGHT-16'] = 'ammo', ['FIGHT-18a'] = 'ammo',
    ['FIGHT-23'] = 'poison', ['FIGHT-36a'] = 'reagent'}
PS.SUPPLY_WORD = {food = 'food and drink', ammo = 'ammo', poison = 'poisons', reagent = 'reagents'}
PS.HALF = 0.5               -- FIGHT-12b: a supply's trip waits for half its stack

local function store() return NS.store end
local function me() return G.charKey() end

-- JOURNEY-05b: the supplies this character keeps, as the plan holds them: {[kind] = {held, count}} (wants it gets
-- by buying: a mage's conjured food is none of them).
function PS.supplies()
    local plan, me = NS.plan, G.charKey()
    local out = {}
    for _, w in ipairs(type(plan) == 'table' and plan.wants or {}) do
        local kind = w.char == me and PS.SUPPLIES[w.rule]
        if kind and w.acquire and not w.topOff and (w.count or 0) > 0 then
            local e = out[kind] or {held = 0, count = 0}
            out[kind] = e
            e.held, e.count = e.held + (w.have or 0), e.count + (w.count or 0)
        end
    end
    return out
end
-- What the bags and the gear read now: {free, dur}.
function PS.read()
    local key = me()
    local view = store() and store():view(G.now())
    local E = NS.Errands
    local free = view and E and E.freeSlots and E.freeSlots(view, key) or nil
    local worst
    for _, e in pairs(store() and store():get('equipped', key) or {}) do
        if type(e) == 'table' and e.durMax and e.durMax > 0 and e.dur then
            local pct = e.dur / e.durMax
            if not worst or pct < worst then worst = pct end
        end
    end
    local out = {free = free, dur = worst, sup = {}}
    for kind, e in pairs(PS.supplies()) do
        out['sup:' .. kind] = e.held
        out.sup[kind] = e
    end
    return out
end

PS.samples = {}
-- JOURNEY-05a: out questing only (a town's bank, mail and house move the bags in minutes); a town or a flight starts
-- the series again.
function PS.questing()
    local here = NS.Pos and NS.Pos.read() or {}
    if here.instance or G.flying() then return false end
    local town = NS.Pos and NS.Pos.town and NS.Pos.town(here)
    return town == nil
end
function PS.sample()
    if not PS.questing() then PS.samples = {}; return end
    local r = PS.read()
    r.t = G.now()
    table.insert(PS.samples, r)
    while #PS.samples > PS.KEEP do table.remove(PS.samples, 1) end
end

-- A metric's fall a minute over the window (only while it falls: a sale, a repair starts it again), or nil.
function PS.rate(key)
    local s = PS.samples
    if #s < 3 then return nil end
    local now = s[#s]
    local from
    for i = #s - 1, 1, -1 do
        local a = s[i]
        if not (a[key] and now[key]) or (now.t - a.t) / 60 > PS.WINDOW then break end
        if a[key] < s[i + 1][key] then break end                              -- it rose here: measured from after it
        from = a
    end
    if not from or from == now then return nil end
    local mins = (now.t - from.t) / 60
    if mins < PS.MIN_WINDOW then return nil end                               -- JOURNEY-05a
    local fall = from[key] - now[key]
    if fall <= 0 then return 0 end
    return fall / mins
end

-- The runways in minutes: {bags = m or nil, gear = m or nil}, and the readings.
function PS.runways()
    local r = PS.read()
    local out = {free = r.free, dur = r.dur}
    local br = PS.rate('free')
    if r.free and br and br > 0 then out.bags = math.max(0, (r.free - PS.BAG_MIN) / br) end
    local dr = PS.rate('dur')
    if r.dur and dr and dr > 0 then out.gear = math.max(0, (r.dur - PS.DUR_MIN) / dr) end
    out.sup = {}
    for kind, e in pairs(r.sup or {}) do
        local half = math.floor(e.count * PS.HALF)
        local sr = PS.rate('sup:' .. kind)
        out.sup[kind] = {held = e.held, count = e.count, half = half,
            runway = (sr and sr > 0) and math.max(0, (e.held - half) / sr) or nil}
    end
    return out
end

-- The needs close to due: {{key = 'bags'|'gear', why, runway, hard}}.
function PS.needs()
    local w = PS.runways()
    local out = {}
    local bagsHard = w.free ~= nil and w.free <= PS.BAG_HARD
    local gearHard = w.dur ~= nil and w.dur <= PS.DUR_HARD
    if bagsHard or (w.bags and w.bags <= 2 * PS.HORIZON) then
        out[#out + 1] = {key = 'bags', runway = w.bags, hard = bagsHard or nil,
            why = string.format('bags: %d free%s', w.free or 0, w.bags and string.format(', about %d min left', math.floor(w.bags + 0.5)) or '')}
    end
    if gearHard or (w.gear and w.gear <= 2 * PS.HORIZON) then
        out[#out + 1] = {key = 'gear', runway = w.gear, hard = gearHard or nil,
            why = string.format('gear: %d%%%s', math.floor((w.dur or 0) * 100 + 0.5),
                w.gear and string.format(', about %d min left', math.floor(w.gear + 0.5)) or '')}
    end
    -- JOURNEY-05b: a supply at half is due (FIGHT-12b's trip), one running down soon comes along
    for _, kind in ipairs(U.keys(w.sup or {})) do
        local e = w.sup[kind]
        local hard = e.held <= e.half
        if hard or (e.runway and e.runway <= 2 * PS.HORIZON) then
            out[#out + 1] = {key = 'sup:' .. kind, kind = kind, runway = e.runway, hard = hard or nil,
                why = string.format('%s: %d of %d%s', PS.SUPPLY_WORD[kind] or kind, e.held, e.count,
                    e.runway and string.format(', about %d min left', math.floor(e.runway + 0.5)) or '')}
        end
    end
    return out
end

-- Due: a hard limit, or the shortest runway under the horizon.
function PS.due(needs)
    for _, n in ipairs(needs) do
        if n.hard or (n.runway and n.runway <= PS.HORIZON) then return true end
    end
    return false
end

-- Where: the place with the least detour from here to the plan's next step (here when there is none).
-- JOURNEY-05b: what serves each need: gear a repairer, the bags any vendor, a supply its kind of vendor.
local function placeKind(n)
    if n.key == 'gear' then return 'repair' end
    if n.key == 'bags' then return 'anyvendor' end
    return n.kind
end
function PS.where(needs)
    local F, Pos = NS.Find, NS.Pos
    if not (F and F.candidates and Pos) then return nil end
    local here = Pos.read()
    local LP = NS.LevelPlan
    local info = LP and LP.info and LP.info()
    local loc = F.locate
    local nextP = info and info.first and loc({map = info.first.map, x = info.first.x, y = info.first.y}) or here
    local base = Pos.distance(here, nextP) or 0
    -- each place and the needs it serves (a repairer is a vendor too: the bags)
    local places, order = {}, {}
    local function addPlace(c, key)
        local k = c.npc and ('npc:' .. tostring(c.npc)) or (c.place and string.format('%s:%.3f:%.3f', tostring(c.place.map),
            tonumber(c.place.x) or 0, tonumber(c.place.y) or 0))
        if not k then return end
        local e = places[k]
        if not e then e = {c = c, serves = {}}; places[k] = e; order[#order + 1] = k end
        e.serves[key] = true
    end
    local kinds = {}
    for _, n in ipairs(needs) do
        local pk = placeKind(n)
        if pk then kinds[pk] = kinds[pk] or {}; table.insert(kinds[pk], n.key) end
    end
    for _, pk in ipairs(U.keys(kinds)) do
        local ok, list = pcall(F.candidates, pk)
        for _, c in ipairs(ok and list or {}) do
            for _, key in ipairs(kinds[pk]) do addPlace(c, key) end
            if pk == 'repair' and kinds.anyvendor then for _, key in ipairs(kinds.anyvendor) do addPlace(c, key) end end
        end
    end
    local best
    for _, k in ipairs(order) do
        local e = places[k]
        local p = e.c.place and loc(e.c.place)
        local a = p and Pos.distance(here, p)
        local b = p and Pos.distance(p, nextP)
        if a and b then
            local hard, n = 0, 0
            for _, nd in ipairs(needs) do
                if e.serves[nd.key] then n = n + 1; if nd.hard then hard = hard + 1 end end
            end
            local detour = a + b - base
            if not best or hard > best.hard or (hard == best.hard and (n > best.n or (n == best.n and detour < best.detour))) then
                best = {e = e, p = p, hard = hard, n = n, detour = detour}
            end
        end
    end
    if not best then return nil end
    local c = best.e.c
    local gear = best.e.serves.gear
    return {place = {map = c.place.map, x = c.place.x, y = c.place.y}, name = c.name or (gear and 'a repairer' or 'a vendor'),
        npc = c.npc, kind = gear and 'repair' or 'anyvendor', detour = math.floor(best.detour + 0.5),
        serves = U.keys(best.e.serves)}
end

-- Once a minute: sample; a pit stop planned when due, ended when done or left.
function PS.tick()
    if not store() then return end
    PS.sample()
    local key = me()
    local cur = store():get('pitStop', key)
    local here = NS.Pos and NS.Pos.read() or {}
    if type(cur) == 'table' then
        local p = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(cur.place) or cur.place
        local d = NS.Pos.distance(here, p)
        if not cur.arrived and d and d <= PS.ARRIVE then
            cur.arrived = G.now()
            store():set('pitStop', key, cur)
            return
        end
        -- JOURNEY-05a: done once the needs it was made for are met (the bags alone for the bags)
        local r = PS.read()
        local fixed = true
        for _, n in ipairs(type(cur.needs) == 'table' and cur.needs or {}) do
            if n.key == 'bags' and not (r.free == nil or r.free >= PS.BAG_OK) then fixed = false end
            if n.key == 'gear' and not (r.dur == nil or r.dur >= PS.DUR_OK) then fixed = false end
            if n.kind then                                                 -- JOURNEY-05b: above half again
                local e = r.sup and r.sup[n.kind]
                if e and e.held <= math.floor(e.count * PS.HALF) then fixed = false end
            end
        end
        if fixed or (cur.arrived and d and d > PS.LEAVE) then PS.finish(fixed and 'done' or 'left'); return end
        if not cur.arrived then PS.reweigh(cur) end
        return
    end
    if here.instance or G.inCombat() then return end
    if not (NS.LevelPlan and NS.LevelPlan.get and NS.LevelPlan.get()) then return end       -- JOURNEY-05: the plan's
    local needs = PS.needs()
    if #needs == 0 or not PS.due(needs) then return end
    local w = PS.where(needs)
    if not w then return end
    local whys = {}
    for _, n in ipairs(needs) do whys[#whys + 1] = n.why end
    store():set('pitStop', key, {at = G.now(), needs = needs, place = w.place, name = w.name, npc = w.npc, kind = w.kind,
        detour = w.detour, why = table.concat(whys, '; ')})
    local say = G.say                        -- a chat line: he sees it
    pcall(say, 'Pit stop: ' .. tostring(w.name) .. ' (' .. table.concat(whys, '; ') .. '), then back to your plan.')
end
-- JOURNEY-05a: a standing pit stop not yet reached, weighed again: no longer due, it ends; a place with PS.MOVE yd less
-- detour to the plan's step now (a new plan, his travels) takes its place.
function PS.reweigh(cur)
    local needs = PS.needs()
    local hard = false
    for _, n in ipairs(needs) do if n.hard then hard = true end end
    if not hard and not PS.due(needs) then PS.finish('not needed'); return end
    local w = PS.where(#needs > 0 and needs or cur.needs or {})
    if not w then return end
    local F, Pos = NS.Find, NS.Pos
    local here = Pos.read()
    local LP = NS.LevelPlan
    local info = LP and LP.info and LP.info()
    local loc = F.locate
    local nextP = info and info.first and loc({map = info.first.map, x = info.first.x, y = info.first.y}) or here
    local p = loc(cur.place)
    local a, b = p and Pos.distance(here, p), p and Pos.distance(p, nextP)
    local base = Pos.distance(here, nextP) or 0
    local curDetour = (a and b) and (a + b - base) or math.huge
    if w.npc ~= cur.npc and curDetour - w.detour >= PS.MOVE then
        cur.place, cur.name, cur.npc, cur.kind, cur.detour = w.place, w.name, w.npc, w.kind, w.detour
        store():set('pitStop', me(), cur)
        local say = G.say                    -- a chat line: he sees it
        pcall(say, 'Pit stop moved: ' .. tostring(w.name) .. ', on the way to your plan now.')
    end
end
function PS.finish(why)
    local key = me()
    if not store():get('pitStop', key) then return end
    store():forget('pitStop', key)
    local say = G.say                        -- a chat line: he sees it
    pcall(say, (why == 'done' and 'Pit stop done: back to your plan.')
        or (why == 'not needed' and 'Pit stop not needed any more: back to your plan.')
        or 'Pit stop left behind: back to your plan.')
end
-- The pit stop standing now, or nil.
function PS.current()
    local p = store() and store():get('pitStop', me())
    return type(p) == 'table' and p or nil
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(PS.EVERY, function() pcall(PS.tick) end) end
-- The pit stop's row: away, the press is the trip there; there, the place's errands lead.
if NS.Act and NS.Act.kind then
    NS.Act.kind('pit-stop', {
        label = function(row) return row.title or '', 'ready' end,
        press = function(row)
            local p = row.place and NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(row.place) or row.place
            local d = p and NS.Pos and NS.Pos.distance(NS.Pos.read(), p)
            if d == nil or d > PS.ARRIVE then return 'away', 'Go to ' .. tostring(row.placeName or row.title) end
            return 'skip', 'You are there: its errands lead now'
        end})
end

function PS.debug()
    local w = PS.runways()
    local sup = {}
    for _, kind in ipairs(U.keys(w.sup or {})) do                              -- JOURNEY-05b
        local e = w.sup[kind]
        sup[#sup + 1] = string.format('%s %d of %d (half %d), %s', kind, e.held, e.count, e.half,
            e.runway and string.format('about %d min to half', math.floor(e.runway + 0.5)) or 'no rate yet')
    end
    return {free = w.free, dur = w.dur, bags = w.bags, gear = w.gear, samples = #PS.samples, current = PS.current(),
        supplies = table.concat(sup, '; ')}
end
