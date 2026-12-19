-- Farm: where to farm for gold, and where the plans' needs come from (RULES.md FARM-01..16, FARM-26).
-- Pure: no game calls. Spots are worked out for the Make Money tab and the "Go farm" button from the
-- farm log (what he really earned, Game/Farm.lua records it), the drop table (Data/FarmData.lua,
-- pfQuest and VMaNGOS), the prices and where he stands; the caller passes the log, his position and a
-- distance and a locate function (as Core/Errands.lua takes them), so the same inputs give the same list.
--   * FARM-01: two lists, "what we need to farm" (F.needs: the plans' wants that gathering or killing
--     fills) and farming for gold (F.spots), never mixed.
--   * FARM-02, FARM-03: a spot's silver an hour starts from the drop table and is replaced by what the
--     log measured there (F.estimates, F.measured, F.spots).
--   * FARM-06, FARM-13: only a spot (or a need) he picked is on the companion, as the big button with
--     the arrow (the FARM-06 rule below); the pick and the farm session are facts Game/Farm.lua writes.
local _, NS = ...
local U = NS.U
local F = {}
NS.Farm = F

-- The facts this area keeps (written by Game/Farm.lua, read here and by the tab).
NS.Store.KINDS.farmPick = 'character'     -- what he picked to farm (FARM-06, FARM-13):
    -- {kind = 'spot'|'item', key, item, count, label, zone, place = {map, x, y}, tier, at}
NS.Store.KINDS.farmSession = 'character'  -- a farm session running (FARM-04): {start, zone}; nil when none

-- Numbers. "Ours" are the old addon's, adjustable (RULES.md).
F.CUT = 0.05                 -- Q-AH-04: the faction house keeps 5%
F.FAST_DAYS = 1              -- FARM-07: full price when the listings clear within a day
F.SLOW_DAYS = 3              -- FARM-07: half within 3 days, else the vendor's price (days ours)
F.LEVEL_BELOW = 4            -- FARM-08: mobs from 4 under the character's level (4 ours)
F.LEVEL_ABOVE = 0            -- FARM-08: and at most its own
F.TOO_HIGH = 2               -- a need's mob more than 2 levels over is listed last (ours)
F.PACE_AT, F.PACE_LOW = 40, 30   -- seconds a kill takes at the level and 4 under, until measured (ours)
F.ELITE_PACE = 2.5           -- an elite takes this many times as long (ours)
F.NODES_AN_HOUR = 20         -- herb or ore nodes an hour (ours)
F.ZONE_ABOVE = 2             -- a node only in a zone whose mobs top out by level + 2 (ours)
F.MIN_LOOTS, F.MIN_SECONDS = 3, 120   -- a spot is measured after 3 timed loots and 2 minutes (ours)
F.GAP = 180                  -- seconds between two loots that still count as farming (ours)
F.GUIDE_LOOTS = 20           -- FARM-10: loots before a spot is held against the guide (ours)
F.UNDER_GUIDE = 0.5          -- FARM-10: dropping its item at under half the guide's rate is marked
F.RECENT = 2 * 3600          -- FARM-11: the last 2 hours (ours)
F.HERE_WEIGHT = 2            -- FARM-12: the zone he is in counts double
F.YARDS_PER_SEC = 7          -- FARM-09: running speed (ours)
F.BOAT = 6                   -- FARM-09: a boat or zeppelin, with the wait (ours)
F.FAR_TRIP = 20              -- FARM-09: a spot in an unknown place (ours)
F.SESSION = 60               -- minutes of farming a trip is spread over (ours)
F.FALL_FLOOR = 0.5           -- FARM-16: a falling price is discounted by its fall, never under half (ours)
F.PICK_HOURS = 2             -- FARM-06: a pick lasts 2 hours from its last loot or the pick (ours)
F.TOP = 12                   -- spots the tab lists (ours)

F.VERB = {mob = 'Kill', skin = 'Skin', herb = 'Pick', mine = 'Mine', fish = 'Fish'}
F.NEEDS = {herb = 'Herbalism', mine = 'Mining', skin = 'Skinning', fish = 'Fishing'}
-- FARM-15: only a place he can go back to is a spot: a mob, its skin, a node or a water. A chest, a
-- clam, a disenchant or a bag opened ('other', 'item') never is.
F.PLACE_KIND = {mob = true, skin = true, herb = true, mine = true, fish = true}
-- FARM-09: the other faction's home zones are never suggested (FarmData area ids).
F.KEEP_OUT = {Alliance = {[14] = true, [215] = true, [85] = true, [130] = true, [17] = true},
              Horde = {[12] = true, [1] = true, [141] = true, [40] = true, [38] = true, [148] = true, [44] = true}}
-- FARM-09: the boats and zeppelins, each dock {map, x, y in percent, name}.
F.CROSSINGS = {
    Alliance = {{{1439, 32.5, 43.5, 'the boat at Auberdine'}, {1437, 5.0, 60.0, 'the boat at Menethil Harbor'}},
                {{1445, 71.5, 56.3, 'the boat at Theramore'}, {1437, 5.0, 60.0, 'the boat at Menethil Harbor'}}},
    Horde = {{{1411, 50.7, 13.2, "Orgrimmar's zeppelin"}, {1420, 60.7, 58.8, "Tirisfal's zeppelin"}},
             {{1411, 50.7, 13.2, "Orgrimmar's zeppelin"}, {1434, 31.5, 29.5, "Grom'gol's zeppelin"}}},
    both = {{{1413, 63.6, 38.6, 'the boat at Ratchet'}, {1434, 25.9, 73.1, 'the boat at Booty Bay'}}},
}
-- Leather and hides with no place known: what to skin (the old addon's levels).
F.SKIN = {[2934] = {1, 20}, [783] = {1, 20}, [2318] = {1, 20}, [4232] = {15, 30}, [2319] = {15, 30},
    [4235] = {25, 40}, [4234] = {25, 40}, [8169] = {35, 50}, [4304] = {35, 50}, [8171] = {45, 60}, [8170] = {45, 60}}

local function key(item) return tostring(U.itemId(item) or item) end
local function money(c) return U.money(c) end

---------------------------------------------------------------------------------------------------
-- The data: the drop table and the zones.

-- The drop table (Data/FarmData.lua; a test may hand its own).
function F.data() return F.override or NS.FarmData or {} end

-- Zone names, map ids and drop-table area ids, matched by name (the guide's zones give the map ids).
local maps = setmetatable({}, {__mode = 'k'})
function F.zones()
    local guide = NS.GuideData and NS.GuideData.zones or {}
    local d = F.data()
    local hit = maps[guide]
    if hit and hit.data == d then return hit end
    local z = {data = d, nameOfMap = {}, mapOfName = {}, areaOfName = {}}
    for _, e in ipairs(guide) do
        if type(e) == 'table' and e[1] and e[2] then
            z.nameOfMap[e[2]] = z.nameOfMap[e[2]] or e[1]
            z.mapOfName[e[1]] = z.mapOfName[e[1]] or e[2]
        end
    end
    for area, e in pairs(d.zones or {}) do z.areaOfName[e[1]] = area end
    maps[guide] = z
    return z
end
function F.zoneOfMap(map) return map and F.zones().nameOfMap[map] or nil end
function F.mapOfZone(name) return name and F.zones().mapOfName[name] or nil end

-- A place with world yards, through the caller's locate (nil when it has none).
local function locate(opts, p)
    if not p then return nil end
    if p.wx then return p end
    if opts and opts.locate and p.map and p.x then
        local ok, out = pcall(opts.locate, p)
        if ok and out and out.wx then return out end
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- What an item is worth to a farmer (FARM-07, FARM-16).

-- One unit: what the house nets as far as it takes it (full price when the listings clear within a day,
-- half within 3 days), else the vendor's price. Returns copper, how ('fast', 'slow', 'flooded',
-- 'unsold', 'grey', 'unpriced'), the units the house takes from us an hour, and the days to clear.
-- FARM-16: a listing of ours that came back unsold counts as more stock ahead (each return in a row
-- adds the same again, ours); the house's sales are split between the characters selling it (opts.split);
-- a falling price (the feed's trend) is discounted by its fall, never under half.
function F.worth(ctx, item, opts)
    local vendor = ctx:vendorPrice(item) or 0
    local info = ctx:info(item)
    if info and info.quality == 0 then return vendor, 'grey' end
    local usual = ctx:usual(item)
    if not usual then return vendor, 'unpriced' end
    local p = ctx:price(item) or {}
    local perDay = p.v and p.v >= 0 and p.v / 100 * 24 or nil
    if not perDay or perDay <= 0 then return vendor, 'unsold' end
    local listed = p.qty or p.listings or 0
    local days = listed / perDay
    local rec = ctx.houseRecord and ctx:houseRecord(item) or {}
    days = days * (1 + (rec.streak or 0))
    local split = math.max(1, (opts and opts.split and opts.split(item)) or 1)
    local fall = 1
    if (p.trend or 0) < 0 then fall = math.max(F.FALL_FLOOR, 1 + p.trend / 100) end
    local net = math.floor(usual * (1 - F.CUT) * fall)
    local take = perDay / 24 / split
    if days <= F.FAST_DAYS then return math.max(vendor, net), 'fast', take, days end
    if days <= F.SLOW_DAYS then return math.max(vendor, math.floor(net / 2)), 'slow', take, days end
    return vendor, 'flooded', take, days
end

-- Copper an hour from n of an item an hour: the house takes no more an hour than it sells; the rest goes
-- at the vendor's price.
function F.rate(ctx, item, perHour, opts, memo)
    local w
    if memo then w = memo[item] end
    if not w then
        local v, how, take = F.worth(ctx, item, opts)
        w = {v = v, how = how, take = take, vendor = ctx:vendorPrice(item) or 0}
        if memo then memo[item] = w end
    end
    if (w.how == 'fast' or w.how == 'slow') and w.take and perHour > w.take then
        return w.take * w.v + (perHour - w.take) * w.vendor
    end
    return perHour * w.v
end

-- The Skinning a beast of a level needs: 1 to level 10, then 10 a level to 20, then 5 a level.
function F.skinNeed(level)
    level = level or 1
    if level <= 10 then return 1 end
    if level <= 20 then return (level - 10) * 10 end
    return level * 5
end

---------------------------------------------------------------------------------------------------
-- Who farms: level, side and gathering skills.

function F.who(ctx)
    local me = ctx:me()
    local skills = ctx:mine('skills') or {}
    local has = {}
    for kind, prof in pairs(F.NEEDS) do
        local s = skills[prof]
        if type(s) == 'table' and (s.rank or 0) > 0 then has[kind] = s.rank end
    end
    return {char = ctx.char, level = me.level or 1, faction = me.faction, skills = has,
        keepOut = F.KEEP_OUT[me.faction or ''] or {}}
end

---------------------------------------------------------------------------------------------------
-- Measured spots (FARM-03): the farm log summed by spot. A record is {at, char, kind, npc, name, level,
-- money, secs, items = {{item, count}}, place = {map, x, y}, zone, sub}; the import's records carry no
-- zone or name (the map and the drop table give them).

function F.spotKey(kind, npc, zone)
    return (kind == 'skin' and 'mob' or kind) .. ':' .. tostring(npc or 0) .. ':' .. tostring(zone or '?')
end

local function nameOf(r)
    if r.name and r.name ~= '' and r.name ~= 'Loot' then return r.name end
    local u = (F.data().units or {})[r.npc or -1]
    return u and u[1] or nil
end

function F.measured(records)
    local by, order = {}, {}
    for _, r in ipairs(records or {}) do
        if type(r) == 'table' and F.PLACE_KIND[r.kind or ''] then
            local zone = r.zone or F.zoneOfMap(r.place and r.place.map)
            if zone then
                local kind = r.kind == 'skin' and 'mob' or r.kind
                local sk = F.spotKey(kind, r.npc, zone)
                local s = by[sk]
                if not s then
                    s = {key = sk, kind = kind, npc = r.npc, zone = zone, map = r.place and r.place.map, sx = 0, sy = 0,
                        np = 0, loots = 0, timed = 0, secs = 0, coin = 0, items = {}, skins = {}, levels = {}, subs = {},
                        chars = {}}
                    by[sk] = s
                    order[#order + 1] = sk
                end
                s.name = s.name or nameOf(r)
                if r.kind == 'skin' then
                    for _, it in ipairs(r.items or {}) do s.skins[it.item] = (s.skins[it.item] or 0) + (it.count or 1) end
                else
                    s.loots = s.loots + 1
                    if r.secs and r.secs > 0 and r.secs <= F.GAP then s.timed = s.timed + 1; s.secs = s.secs + r.secs end
                    s.coin = s.coin + (r.money or 0)
                    for _, it in ipairs(r.items or {}) do s.items[it.item] = (s.items[it.item] or 0) + (it.count or 1) end
                    if (r.level or 0) > 0 then s.levels[#s.levels + 1] = r.level end
                end
                local p = r.place
                if p and p.x and p.y and p.map == s.map then s.sx, s.sy, s.np = s.sx + p.x, s.sy + p.y, s.np + 1 end
                if r.sub and r.sub ~= '' then s.subs[r.sub] = (s.subs[r.sub] or 0) + 1 end
                if r.char then s.chars[r.char] = math.max(s.chars[r.char] or 0, r.at or 0) end
            end
        end
    end
    local out = {}
    for _, sk in ipairs(order) do
        local s = by[sk]
        table.sort(s.levels)
        s.level = s.levels[math.max(1, math.ceil(#s.levels / 2))]
        if s.np > 0 then s.x, s.y = s.sx / s.np, s.sy / s.np end
        local top, n = nil, 0
        for _, sub in ipairs(U.keys(s.subs)) do if s.subs[sub] > n then top, n = sub, s.subs[sub] end end
        s.sub = top
        if s.timed > 0 then s.each = s.secs / s.timed; s.hours = s.each * s.loots / 3600 end
        s.ready = s.timed >= F.MIN_LOOTS and s.secs >= F.MIN_SECONDS
        out[#out + 1] = s
    end
    return out
end

-- FARM-10: a measured mob dropping its best guide drop at under half the guide's rate (after 20 loots).
function F.underGuide(s)
    local u = s.kind == 'mob' and (F.data().units or {})[s.npc or -1]
    if not u or s.loots < F.GUIDE_LOOTS then return nil end
    local drops = u[9] or {}
    local top, chance = nil, 0
    for i = 1, #drops, 2 do if (drops[i + 1] or 0) > chance then top, chance = tostring(drops[i]), drops[i + 1] end end
    if top and (s.items[top] or 0) < s.loots * chance / 100 * F.UNDER_GUIDE then return top end
    return nil
end

-- A measured spot for a character, or nil: a mob in its level range (FARM-08), a node or water of a
-- gathering skill it has; a skin counts for one who skins.
function F.measuredFor(ctx, s, who, opts, memo)
    if not s.ready then return nil end
    if s.kind == 'mob' and s.level and (s.level > who.level + F.LEVEL_ABOVE or s.level < who.level - F.LEVEL_BELOW) then return nil end
    if s.kind ~= 'mob' and not who.skills[s.kind] then return nil end
    local area = F.zones().areaOfName[s.zone]
    if area and who.keepOut[area] then return nil end
    local function rateOf(items)
        local total, best, bestV = 0, nil, 0
        for _, item in ipairs(U.keys(items)) do
            local v = F.rate(ctx, item, items[item] / s.hours, opts, memo)
            total = total + v
            if v > bestV then best, bestV = item, v end
        end
        return total, best, bestV
    end
    local itemsV, best, bestV = rateOf(s.items)
    local skinV, skinBest, skinBestV = 0, nil, 0
    if who.skills.skin then skinV, skinBest, skinBestV = rateOf(s.skins) end
    local perHour = s.coin / s.hours + itemsV + skinV
    if perHour <= 0 then return nil end
    return {key = s.key, kind = s.kind, npc = s.npc, name = s.name, zone = s.zone, sub = s.sub, level = s.level,
        place = s.map and s.x and {map = s.map, x = s.x, y = s.y} or nil, perHour = perHour, measured = true,
        loots = s.loots, best = (skinBestV > bestV) and skinBest or best, underGuide = F.underGuide(s)}
end

---------------------------------------------------------------------------------------------------
-- The guide's estimates (FARM-02): mobs in the character's range on its own side's zones, at a guessed
-- pace (faster on lower mobs, never faster than they spawn); herb and ore nodes its skill reaches.

function F.estimates(ctx, who, opts, memo)
    local d = F.data()
    local zones = d.zones or {}
    local out = {}
    for _, uid in ipairs(U.keys(d.units or {})) do
        local u = d.units[uid]
        local name, lo, hi, zone, spawns, x, y, respawn, drops = u[1], u[2], u[3], u[4], u[5], u[6], u[7], u[8], u[9]
        local z = zones[zone]
        if z and not who.keepOut[zone] and hi <= who.level + F.LEVEL_ABOVE and lo >= who.level - F.LEVEL_BELOW then
            local under = math.max(0, math.min(4, who.level - (lo + hi) / 2))
            local pace = F.PACE_AT - (F.PACE_AT - F.PACE_LOW) * under / 4
            pace = math.max(pace, (respawn or 300) / math.max(1, spawns or 1))
            local kills = 3600 / pace
            local total, best, bestV = 0, nil, 0
            for i = 1, #(drops or {}), 2 do
                local item = tostring(drops[i])
                local v = F.rate(ctx, item, kills * (drops[i + 1] or 0) / 100, opts, memo)
                total = total + v
                if v > bestV then best, bestV = item, v end
            end
            if total > 0 then
                out[#out + 1] = {key = F.spotKey('mob', uid, z[1]), kind = 'mob', npc = uid, name = name, zone = z[1],
                    level = hi, place = {map = F.mapOfZone(z[1]), x = x / 100, y = y / 100}, perHour = total,
                    best = best, estimate = true}
            end
        end
    end
    for _, oid in ipairs(U.keys(d.nodes or {})) do
        local n = d.nodes[oid]
        local name, kind, skill, spots, drops = n[1], n[2], n[3], n[4] or {}, n[5] or {}
        local rank = who.skills[kind]
        if rank and rank >= (skill or 1) then
            for i = 1, #spots, 4 do
                local zone, x, y = spots[i], spots[i + 2], spots[i + 3]
                local z = zones[zone]
                if z and not who.keepOut[zone] and (z[3] or 0) <= who.level + F.ZONE_ABOVE then
                    local total, best, bestV = 0, nil, 0
                    for j = 1, #drops, 2 do
                        local item = tostring(drops[j])
                        local v = F.rate(ctx, item, F.NODES_AN_HOUR * (drops[j + 1] or 0) / 100, opts, memo)
                        total = total + v
                        if v > bestV then best, bestV = item, v end
                    end
                    if total > 0 then
                        out[#out + 1] = {key = F.spotKey(kind, oid, z[1]), kind = kind, npc = oid, name = name, zone = z[1],
                            place = {map = F.mapOfZone(z[1]), x = x / 100, y = y / 100}, perHour = total, best = best,
                            estimate = true}
                    end
                    break
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- The trip (FARM-09): minutes from where he stands, in a straight line at run speed on one continent;
-- across the sea by the nearest boat or zeppelin of his side, or the neutral one; an unknown place in
-- another zone is 20 minutes. nil when his own spot is unknown (an instance).

local function walk(a, b)
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy) / F.YARDS_PER_SEC / 60
end

function F.trip(here, place, faction, opts)
    if not (here and here.wx and here.wy) then return nil end
    -- ROUTE-08 (11-18, asked: "Farm spot picker"): Shortest Path Forever's real travel time once it has answered
    -- (opts.travel: minutes, or nil while it is not known or not installed)
    if opts and opts.travel and place and place.map and place.x then
        local m = opts.travel(place)
        if type(m) == 'number' then return m end
    end
    local to = locate(opts, place)
    if not to then
        local same = place and place.zone ~= nil and (place.zone == here.zone or place.zone == here.sub)
        return same and 0 or F.FAR_TRIP
    end
    if not to.continent or not here.continent or to.continent == here.continent then return walk(here, to) end
    local best
    for _, side in ipairs({faction or '', 'both'}) do
        for _, cr in ipairs(F.CROSSINGS[side] or {}) do
            local a = locate(opts, {map = cr[1][1], x = cr[1][2] / 100, y = cr[1][3] / 100})
            local b = locate(opts, {map = cr[2][1], x = cr[2][2] / 100, y = cr[2][3] / 100})
            if a and b and a.continent ~= here.continent then a, b = b, a end
            if a and b and a.continent == here.continent and b.continent == to.continent then
                local m = walk(here, a) + F.BOAT + walk(b, to)
                if not best or m < best then best = m end
            end
        end
    end
    return best or F.FAR_TRIP
end

local function inZone(here, zone)
    return here ~= nil and zone ~= nil and (zone == here.zone or zone == here.sub)
end

---------------------------------------------------------------------------------------------------
-- The spots for a character, best first (FARM-03, FARM-07..12, FARM-26).
-- opts: {records, here, locate, faction, split(item) -> characters selling it}. Each spot: {key, kind,
-- npc, name, zone, place, perHour, measured | estimate, underGuide, best, trip, score, here}.

function F.spots(ctx, opts)
    opts = opts or {}
    local who = F.who(ctx)
    local memo = {}
    local out, seen = {}, {}
    for _, s in ipairs(F.measured(opts.records)) do
        local row = F.measuredFor(ctx, s, who, opts, memo)
        if row then out[#out + 1] = row; seen[row.key] = true end
    end
    for _, e in ipairs(F.estimates(ctx, who, opts, memo)) do
        if not seen[e.key] then out[#out + 1] = e end           -- FARM-03: what he earned there replaces the guess
    end
    for _, r in ipairs(out) do
        if r.place and not r.place.map then r.place.map = F.mapOfZone(r.zone) end
        if r.place then r.place.zone = r.zone end
        r.trip = F.trip(opts.here, r.place or {zone = r.zone}, opts.faction or who.faction, opts)
        r.score = r.trip and (r.perHour * F.SESSION / (F.SESSION + r.trip)) or r.perHour
        r.here = inZone(opts.here, r.zone) or nil
        if r.here then r.score = r.score * F.HERE_WEIGHT end    -- FARM-12
        r.label = F.label(r)
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.key < b.key
    end)
    return out
end

-- How a spot reads: "Kill Defias Thug in Westfall", "Fish in Stranglethorn Vale".
function F.label(r)
    local verb = F.VERB[r.kind] or 'Farm'
    local where = r.sub or r.zone or '?'
    if r.kind == 'fish' then return 'Fish in ' .. where end
    local name = r.name or (r.level and ('level ' .. r.level .. ' mobs')) or 'mobs'
    return verb .. ' ' .. name .. ' in ' .. where
end

---------------------------------------------------------------------------------------------------
-- Where an item comes from (FARM-11, FARM-12, FARM-14), for a character that needs qty of it: its own
-- loot of the last 2 hours first however few kills (FARM-11), then what the account's loot measured
-- and the drop table's mobs and nodes, quickest first with the trip counted, the zone he is in counting
-- double (FARM-12); mobs far over his level and the other side's lands last. Each row: {text, place,
-- zone, minutes, perHour, measured, recent, here, elite, dungeon, far, tooHigh}.

function F.where(ctx, item, qty, opts)
    opts = opts or {}
    item = key(item)
    local id = tonumber(item)
    local who = F.who(ctx)
    local d = F.data()
    local out, seen = {}, {}
    local now = opts.now or ctx.now or 0
    -- measured, and this character's own recent loot (FARM-11)
    local recent = {}
    for _, r in ipairs(opts.records or {}) do
        if r.char == ctx.char and (r.at or 0) >= now - F.RECENT and F.PLACE_KIND[r.kind or ''] then
            for _, it in ipairs(r.items or {}) do
                if it.item == item then
                    local zone = r.zone or F.zoneOfMap(r.place and r.place.map)
                    recent[F.spotKey(r.kind, r.npc, zone)] = true
                end
            end
        end
    end
    for _, s in ipairs(F.measured(opts.records)) do
        local n = (s.items[item] or 0) + (s.skins[item] or 0)
        local isRecent = recent[s.key] ~= nil
        if n > 0 and (s.timed > 0 or isRecent) then
            local hours = math.max((s.each or F.PACE_AT) * s.loots / 3600, 0.01)
            local verb = (s.skins[item] or 0) > 0 and 'Skin' or (F.VERB[s.kind] or 'Kill')
            local row = {text = verb .. ' ' .. (s.name or (s.level and ('level ' .. s.level .. ' mobs')) or 'mobs') .. ' in ' .. (s.sub or s.zone),
                zone = s.zone, place = s.map and s.x and {map = s.map, x = s.x, y = s.y, zone = s.zone} or nil,
                perHour = n / hours, measured = true, recent = isRecent or nil, kind = s.kind, level = s.level}
            if s.kind == 'fish' then row.text = 'Fish in ' .. (s.sub or s.zone) end
            out[#out + 1] = row
            seen[tostring(s.name) .. '|' .. tostring(s.zone)] = true
        end
    end
    -- the drop table: mobs (elites said so), nodes, a dungeon by its entrance
    local farName = {}
    for zid in pairs(who.keepOut) do local z = d.zones and d.zones[zid]; if z then farName[z[1]] = true end end
    -- FARM-27a: in the gather picker, the herbs and ore his own skill gathers, one row a zone in reach (its
    -- biggest patch, Data/NodeData.lua), lead the kills; the drop table's few node rows are left out there
    -- (they may be the other side's, or a skill he has not got). The player, 11-16: "i'm on idlewood, an
    -- herbalist, i expected this peacebloom to actually tell me where to gather it, not kill for it".
    local picker = opts.order == 'level'
    if picker and NS.Gather and NS.Gather.places then
        local ok, places = NS.Planner.pcall(NS.Gather.places, ctx, ctx.char, item, true)      -- FARM-32c: all he can pick
        local best = {}
        for _, e in ipairs(ok and places or {}) do
            if (e.kind == 'herb' or e.kind == 'mine') and e.x and e.y then
                local b = best[e.zone]
                if not b or (e.spawns or 0) > (b.spawns or 0) then best[e.zone] = e end
            end
        end
        local nz = NS.Gather.data and NS.Gather.data(ctx).zones or {}
        for _, zname in ipairs(U.keys(best)) do
            local e = best[zname]
            out[#out + 1] = {text = (e.kind == 'herb' and 'Pick ' or 'Mine ') .. e.name .. ' in ' .. zname, zone = zname,
                place = {map = F.mapOfZone(zname), x = e.x / 100, y = e.y / 100, zone = zname},
                perHour = F.NODES_AN_HOUR * (e.chance or 0) / 100, kind = 'node', gather = true, spawns = e.spawns,
                level = nz[zname] and nz[zname][2] or nil}
            seen[tostring(e.name) .. '|' .. zname] = true
        end
    end
    for _, src in ipairs((d.sources or {})[id or -1] or {}) do
        local kind, name, lo, hi, zone, x, y, chance, spawns, elite = src[1], src[2], src[3], src[4], src[5], src[6], src[7], src[8], src[9], src[10]
        local dg = d.dungeons and d.dungeons[zone]
        local zname = dg and dg[2] or (d.zones and d.zones[zone] and d.zones[zone][1]) or nil
        if picker and (kind == 'h' or kind == 'n') then zname = nil end              -- FARM-27a
        if zname and not seen[tostring(name) .. '|' .. tostring(zname)] then
            local perHour
            if kind == 'm' then
                local under = math.max(0, math.min(4, who.level - (lo + hi) / 2))
                local pace = F.PACE_AT - (F.PACE_AT - F.PACE_LOW) * under / 4
                if elite == 1 then pace = pace * F.ELITE_PACE end
                pace = math.max(pace, 300 / math.max(1, spawns or 1))
                perHour = 3600 / pace * (chance or 0) / 100
            else
                perHour = F.NODES_AN_HOUR * (chance or 0) / 100
            end
            local what
            if kind == 'm' then
                what = string.format('Kill %s%s (%d%s)', elite == 1 and 'elite ' or '', name, lo, hi ~= lo and ('-' .. hi) or '')
            else
                what = (kind == 'h' and 'Pick ' or (kind == 'n' and 'Mine ' or 'Loot ')) .. name
            end
            local at = dg and (dg[1] .. ', entrance in ' .. zname) or zname
            local far = who.keepOut[zone] or (dg and farName[dg[2]]) or nil
            local zl = d.zones and d.zones[zone]
            out[#out + 1] = {text = what .. ' in ' .. at, zone = zname, target = not dg and name or nil,   -- ROUTE-09
                place = {map = F.mapOfZone(zname), x = (dg and dg[3] or x) / 100, y = (dg and dg[4] or y) / 100, zone = zname},
                perHour = perHour, elite = elite == 1 or nil, dungeon = dg ~= nil or nil, far = far and true or nil,
                tooHigh = kind == 'm' and lo > who.level + F.TOO_HIGH or nil, kind = kind == 'm' and 'mob' or 'node',
                level = kind == 'm' and hi or (zl and zl[3]) or nil}
        end
    end
    -- Skins (Data/SkinData.lua, 11-16): the beasts this character's Skinning opens that give the item
    local skinRank = who.skills.skin
    for _, sk in ipairs(skinRank and NS.SkinData and NS.SkinData[id or -1] or {}) do
        local name, lo, hi, zone, x, y, chance, spawns = sk[1], sk[2], sk[3], sk[4], sk[5], sk[6], sk[7], sk[8]
        local zname = d.zones and d.zones[zone] and d.zones[zone][1]
        if zname and skinRank >= F.skinNeed(hi) and not seen[tostring(name) .. '|' .. tostring(zname)] then
            local under = math.max(0, math.min(4, who.level - (lo + hi) / 2))
            local pace = F.PACE_AT - (F.PACE_AT - F.PACE_LOW) * under / 4
            pace = math.max(pace, 300 / math.max(1, spawns or 1))
            out[#out + 1] = {text = string.format('Skin %s (%d%s) in %s', name, lo, hi ~= lo and ('-' .. hi) or '', zname),
                zone = zname, target = name, place = {map = F.mapOfZone(zname), x = x / 100, y = y / 100, zone = zname},
                perHour = 3600 / pace * (chance or 0) / 100, far = who.keepOut[zone] or nil,
                tooHigh = lo > who.level + F.TOO_HIGH or nil, kind = 'skin', level = hi}
        end
    end
    for _, o in ipairs(out) do
        o.trip = F.trip(opts.here, o.place or {zone = o.zone}, opts.faction or who.faction, opts)
        o.minutes = (o.trip or 0) + (qty or 1) / math.max(o.perHour or 0, 0.01) * 60
        o.here = inZone(opts.here, o.zone) or nil
        o.rank = o.here and o.minutes / F.HERE_WEIGHT or o.minutes        -- FARM-12
        -- FARM-27: ranked by level, a mob more than 2 over his level goes last however high (a zone of
        -- his own gathering is in reach by its band's start: Rules/Gather.lua G.inReach)
        if opts.order == 'level' and not o.gather and o.level and o.level > who.level + F.TOO_HIGH then o.tooHigh = true end
        if o.far then o.text = o.text .. ((opts.faction or who.faction) == 'Horde' and ' (Alliance land)' or ' (Horde land)') end
    end
    table.sort(out, function(a, b)
        local la, lb = (a.far and 2 or 0) + (a.tooHigh and 1 or 0), (b.far and 2 or 0) + (b.tooHigh and 1 or 0)
        if la ~= lb then return la < lb end
        -- the gather picker (FARM-27): his own gathering first (FARM-27a), then the highest level first,
        -- for experience a kill (a patch's zone: the most there is to kill on the way)
        if opts.order == 'level' and (a.gather or false) ~= (b.gather or false) then return a.gather == true end
        if opts.order == 'level' and (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        -- patches of one level: the nearer first (the trip counts, FARM-12)
        if opts.order == 'level' and a.gather and b.gather and a.rank ~= b.rank then return a.rank < b.rank end
        if opts.order == 'level' and a.perHour ~= b.perHour then return (a.perHour or 0) > (b.perHour or 0) end
        if opts.order == 'level' and (a.spawns or 0) ~= (b.spawns or 0) then return (a.spawns or 0) > (b.spawns or 0) end
        if (a.recent or false) ~= (b.recent or false) then return a.recent == true end   -- FARM-11
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.text < b.text
    end)
    if #out == 0 and id and F.SKIN[id] then
        out[1] = {text = string.format('Skin beasts of level %d to %d', F.SKIN[id][1], F.SKIN[id][2]), hint = true}
    end
    return out
end

-- What the log has looted from a place, indexed once per log length (the log only grows at its end).
local looted = setmetatable({}, {__mode = 'k'})
local function lootedSet(records)
    if not records then return {} end
    local hit = looted[records]
    if hit and hit.n == #records then return hit.set end
    local set = {}
    for _, r in ipairs(records) do
        if F.PLACE_KIND[r.kind or ''] then
            for _, it in ipairs(r.items or {}) do set[it.item] = true end
        end
    end
    looted[records] = {n = #records, set = set}
    return set
end

-- Whether anything farmable gives an item: the drop table, a node of the guide, or the account's loot.
function F.canFarm(ctx, item, records)
    item = key(item)
    local id = tonumber(item)
    local d = F.data()
    if id and d.sources and d.sources[id] then return true end
    if id and F.SKIN[id] then return true end
    if NS.Gather and NS.Gather.isNodeItem and NS.Gather.isNodeItem(ctx, item) then return true end
    return lootedSet(records)[item] or false
end

---------------------------------------------------------------------------------------------------
-- What we need to farm (FARM-01): the plans' wants this character gathers or kills for, apart from
-- farming for gold. A want of this character's that no source covers, or that gathering covers; and
-- what this character gathers for another (FARM-22). One row an item: {item, count, why, tier, gather,
-- forChars}. Bought, mailed or crafted needs are not here.

function F.needs(plan, char, ctx, records)
    local out, by = {}, {}
    local function add(item, n, w, gather, forChar)
        if n <= 0 then return end
        local e = by[item]
        if not e then
            e = {item = item, count = 0, why = w.why, tier = w.tier, gather = false, forChars = {}, wants = {}}
            by[item] = e
            out[#out + 1] = e
        end
        e.count = e.count + n
        e.gather = e.gather or gather
        if forChar then e.forChars[#e.forChars + 1] = forChar end
        e.wants[#e.wants + 1] = w.n
        if NS.Planner.TIER_RANK[w.tier] < NS.Planner.TIER_RANK[e.tier] then e.tier, e.why = w.tier, w.why end
    end
    for _, w in ipairs(plan and plan.wants or {}) do
        if w.acquire and not w.flip then                        -- a flip is bought to resell, never farmed
            local item = w.sources and w.sources[1] and w.sources[1].item or w.items[1]
            if w.char == char then
                local n = 0
                local any = false
                for _, s in ipairs(w.sources or {}) do
                    any = true
                    if s.kind == 'gather' and not s.from then n = n + (s.count or 0) end
                end
                local gather = n > 0
                if not any and (w.unmet or 0) > 0 then n = w.unmet end
                if n > 0 and (gather or (ctx and F.canFarm(ctx, item, records))) then add(item, n, w, gather) end
            else
                for _, s in ipairs(w.sources or {}) do
                    if s.kind == 'gather' and s.from == char and not s.waiting then add(s.item or item, s.count or 0, w, true, w.char) end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local ta, tb = NS.Planner.TIER_RANK[a.tier] or 9, NS.Planner.TIER_RANK[b.tier] or 9
        if ta ~= tb then return ta < tb end
        -- PROF-71 (11-21: "whatever can be gathered the easiest should go first"): what this character gathers itself
        -- first, then the fewest asked
        if (a.gather and 1 or 2) ~= (b.gather and 1 or 2) then return a.gather and true or false end
        if a.count ~= b.count then return a.count < b.count end
        return a.item < b.item
    end)
    return out
end

-- How many of an item this character's plans still need from farming (FARM-25: the pickup chat).
function F.left(plan, char, item, ctx, records)
    for _, e in ipairs(F.needs(plan, char, ctx, records)) do
        if e.item == key(item) then return e.count end
    end
    return 0
end

---------------------------------------------------------------------------------------------------
-- The pick (FARM-06, FARM-13): what he picked, while it lasts (2 hours from the pick or its last loot).

function F.pickOf(ctx)
    local pick = ctx:mine('farmPick')
    if type(pick) ~= 'table' then return nil end
    if (ctx.now or 0) - (pick.at or 0) > F.PICK_HOURS * 3600 then return nil end
    return pick
end

-- FARM-06: farming for gold is on the list only when he picked a spot (and keeps farming it: the pick
-- lasts while he loots there); FARM-13: the pick is the big button, with the companion's arrow at it;
-- FARM-04: a running farm session shows there too. Out in the world only: in a town the town's work
-- comes first (CITY-16, FIELD-01). A picked need is the need's own tier.
-- FARM-38 (11-19, "do what you recommend": the auction house analysis found starter materials rising while the rest fell,
-- Copper Ore +45% in a week): a material this character can gather now that rose 25% or more in a week (the newest 3 days
-- against 7-9 days ago, the price feed's daily history), selling 24 or more a day and worth 10c or more: one quiet line
-- naming it and where. The best two, by the gold a day the rise adds.
F.RISE = 0.25
F.RISE_PER_DAY = 24
F.RISE_MIN = 10
F.RISE_SHOWN = 2
function F.history(p)
    local out = {}
    if type(p) ~= 'table' or type(p.h) ~= 'string' then return out end
    for part in p.h:gmatch('[^;]+') do
        local d, price = part:match('^(%d+):(%d+)')
        if d then out[tonumber(d)] = tonumber(price) end
    end
    return out
end
local function median(list)
    if #list == 0 then return nil end
    table.sort(list)
    local m = math.floor((#list + 1) / 2)
    if #list % 2 == 1 then return list[m] end
    return (list[m] + list[m + 1]) / 2
end
function F.rising(ctx, char)
    local Ga = NS.Gather
    if not (Ga and Ga.data and Ga.places) then return {} end
    local HR = NS.HouseRules
    local out = {}
    for item in pairs(Ga.data(ctx).byItem) do
        local p = ctx:price(item)
        local per = p and HR and HR.perDay(ctx, item) or 0
        if p and p.h and per >= F.RISE_PER_DAY then
            local h = F.history(p)
            local new, old = {}, {}
            for d = 1, 3 do if h[d] then new[#new + 1] = h[d] end end
            for d = 7, 9 do if h[d] then old[#old + 1] = h[d] end end
            local n, o = median(new), median(old)
            if n and o and o > 0 and n >= F.RISE_MIN and n / o - 1 >= F.RISE then
                local places = Ga.places(ctx, char, item)
                if #places > 0 then
                    out[#out + 1] = {item = item, now = n, before = o, rise = n / o - 1, perDay = per, place = places[1],
                        value = (n - o) * per}
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.item < b.item
    end)
    return out
end
-- FARM-44 (11-20: "can you have like a reminder for find minerals if i don't have it on"; dying had turned it off):
-- a character that mines (or picks herbs) and has the finder, out in the world with it off, gets "Turn on Find
-- Minerals": one press turns it on (UI/GatherPick.lua).
NS.Store.KINDS.finders = 'char'     -- {mine = {has}, herb = {has}, on}: the game's own tracking (UI/GatherPick.lua, FARM-44b)
F.FINDERS = {{kind = 'mine', skill = 'Mining', spell = 'Find Minerals', what = 'ore'},
    {kind = 'herb', skill = 'Herbalism', spell = 'Find Herbs', what = 'herbs'}}
NS.Rules.add{id = 'FARM-44', title = 'Find Minerals on',
    wants = function(ctx)
        local f = ctx:mine('finders')
        if type(f) ~= 'table' then return end
        -- FARM-44a (11-21, Idlewood with Mining and Herbalism and his own tracking switcher flipping between them: "stuck in
        -- a cycle. as long as one is active it should stop. and it shouldn't ask me to turn anything back on"): one finder
        -- on is enough; only with none on is one row asked, the first it has (Find Minerals before Find Herbs)
        if f.on then return end                                       -- FARM-44b: any finder on
        local first, also
        for _, x in ipairs(F.FINDERS) do
            local s = f[x.kind]
            if type(s) == 'table' and s.has and (ctx:skill(x.skill) or 0) > 0 then
                if s.on then return end                               -- a copy saved before FARM-44b
                if first then also = x else first = x end
            end
        end
        if first then
            ctx:remind{id = 'finder-' .. first.kind, kind = 'finder', finder = first.spell, text = 'Turn on ' .. first.spell,
                tier = 'fight', where = 'field',
                why = string.format('No finder is on: no %s on the minimap or the HUD%s', first.what,
                    also and string.format(' (%s does as well: either one stops this)', also.spell) or '')}
        end
    end}

NS.Rules.add{id = 'FARM-38', title = 'A material you gather is rising',
    wants = function(ctx)
        if not ctx.current then return end
        for i, r in ipairs(F.rising(ctx, ctx.char)) do
            if i > F.RISE_SHOWN then break end
            local verb = ({herb = 'picking', mine = 'mining', skin = 'skinning'})[r.place.kind] or 'gathering'
            ctx:remind{id = 'rising:' .. r.item, kind = 'remind', tier = 'money', where = 'any', item = r.item,
                text = string.format('%s up %d%% this week: worth %s', ctx:name(r.item), math.floor(r.rise * 100 + 0.5), verb),
                why = string.format('%s at the house now, %s a week ago; about %d sell a day. %s in %s.', U.money(math.floor(r.now)),
                    U.money(math.floor(r.before)), math.floor(r.perDay), tostring(r.place.name), tostring(r.place.zone))}
        end
    end}

NS.Rules.add{id = 'FARM-06', title = 'The farming you picked',
    wants = function(ctx)
        if not ctx.current or ctx:inTown() then return end
        local pick = F.pickOf(ctx)
        local session = ctx:mine('farmSession')
        if not pick and not session then return end
        local place = pick and pick.place and pick.place.map and pick.place.x and
            {map = pick.place.map, x = pick.place.x, y = pick.place.y, zone = pick.zone, name = pick.zone or pick.label} or nil
        local why
        if pick and pick.kind == 'run' then
            why = string.format('Your run: %s%s', tostring(pick.label), pick.item and string.format(', counting %s (%s needed)',
                tostring(pick.name or ctx:name(pick.item)), tostring(pick.count)) or '')
        elseif pick and pick.kind == 'item' then
            why = string.format('You picked %s to farm (%s): %s', tostring(pick.name or ctx:name(pick.item)),
                pick.count and (pick.count .. ' needed') or 'for your plans', tostring(pick.label))
        elseif pick then
            why = string.format('You picked this spot to farm for gold%s', pick.perHour and
                (': about ' .. money(pick.perHour) .. ' an hour') or '')
        else
            why = 'Your farm session is running: the Make Money tab stops it'
        end
        ctx:remind{id = 'farm', kind = 'farm-spot', where = 'field', tier = pick and pick.tier or 'money',
            text = pick and pick.label or 'Farming', item = pick and pick.item, count = pick and pick.count,
            place = place, why = why}
    end}
