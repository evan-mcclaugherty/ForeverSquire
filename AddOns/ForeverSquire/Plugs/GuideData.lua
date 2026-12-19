-- ForeverSquire data plug: World (squire/spec/data-plugs.md).
-- Vendors, trainers and places, best first (DATA-09): what his characters met live (ArthasForever2's World bucket,
-- carried into this module's saved data, and every vendor, trainer, flight master, stable master, mailbox, bank and
-- auction house opened since, recorded where he stood: DATA-06), then QuestieDB's NPCs (DATA-19: where an NPC stands,
-- its services, Forever's own bankers and auctioneers), then the guide (Data/GuideData.lua, pfQuest and VMaNGOS 1.12:
-- npcs [id] = {name, side, zone n, x, y}; vendors [id] = {item, ...} (negative: limited); zones = {{name, uiMap}};
-- places = {mailbox = {{zone n, x, y, side}}, bank, house, flight, repair, inn, stable = {npc id, ...}}; prices [item] =
-- {copper, lot, faction, rank}). One's own visit wins (DATA-14); this faction's only, and the neutral towns' (DATA-09,
-- DATA-10). Placed vendors and stations are never recorded (DATA-07); an NPC's mail window is never a mailbox, and
-- /fsnothere forgets what was recorded where he stands (DATA-08); a trade camp's bank or mailbox counts only on the
-- day it was last seen (DATA-08b). A guide vendor's price counts only on his continent (DATA-12), at his own vendor
-- rate, measured at the vendors he reads (the user's 11-29 decision: his legacy discount, never assumed). DATA-11's
-- per-zone correction of the guide's spots is dropped (11-29): QuestieDB's spots win (DATA-19).
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
-- Records are kept as ArthasForever2 kept them: a place {map, x, y (0-1), continent, wx, wy (world yards), zone, sub,
-- at, side, npc, name}; the asks answer in percent, as QuestieDB and the guide do.
local _, FS = ...
local P = FS.module('World', {
    job = 'Vendors, trainers and places: what was met live first, then QuestieDB, then the guide.',
    saved = {version = 1, limit = 3000000},
})
P.SAME_SPOT = 25            -- Q-MAP-10: yards that are one spot (he stands within a few yards of what he opens)
P.NOT_HERE = 25             -- DATA-08: /fsnothere forgets what was recorded within this many yards (ours)
P.NOT_HERE_KEEP = 50        -- the spots he said had none, newest kept (ours)
P.CAMPS = {['Three Corners'] = true, ['Durotar Supply and Logistics'] = true}    -- DATA-08b, Q-OTHER-13a
P.CAMP_SEEN_MAX = 60        -- DATA-08b: sightings kept a camp place
P.CAMP_SEEN_GAP = 1800      -- a new sighting once half an hour has passed since the last
P.PLACED = {['Reagent Bot'] = true, ['Repair Bot'] = true, ['Field Repair Bot 74A'] = true, ['Mana Well'] = true}  -- DATA-07
P.PLACE_FLAG = {bank = 'BANKER', house = 'AUCTIONEER', repair = 'REPAIR', flight = 'FLIGHT_MASTER', inn = 'INNKEEPER',
    stable = 'STABLEMASTER'}                       -- DATA-19: QuestieDB's service of each kind of place
P.MAIL_SAME = 1.5           -- QUEST-05b: two of QuestieDB's mailboxes within 1.5% of a map are one box
P.READ_AFTER = 0.5          -- Q-EVT-13: a window's data a beat after its SHOW
-- His vendor rate (11-29: "a 5% discount at vendors from Forever's legacy points, soon 10%. Never assume the number:
-- measure it"): at each vendor read, his price over the guide's list price, the median of its items; his rate is the
-- median of his last reads (one a vendor). A base price under 1s is left out (a copper's rounding is 5% of 20c); a
-- vendor that sells anything at a reputation is a faction's and is left out of his rate (its prices may carry that
-- reputation's discount too).
P.RATE_MIN = 100
P.RATE_READS = 20           -- reads his rate is the median of
P.RATE_KEEP = 40            -- reads kept a character
P.RATE_SHIFT = 0.01         -- a vendor read at a rate this far from his rate today is scaled to today's

-------------------------------------------------------------------------------------------------------- the data
local function guide() return type(FS.GuideData) == 'table' and FS.GuideData or nil end
local function met() local s = P:saved(); return s and s.met or {} end
local function metW() local s = P:saved(); if not s then return nil end; s.met = s.met or {}; return s.met end
local function fact(kind, key)
    local k = met()[kind]
    local f = k and k[key] ~= nil and k[key] or (k and k[tostring(key)])
    return type(f) == 'table' and f.v or nil
end
-- A fact is written under the key it already has (a carried string key stays one, Q-SV-09), else as given.
local function setFact(kind, key, v)
    local m = metW()
    if not m then return end
    m[kind] = m[kind] or {}
    local k = m[kind]
    if k[key] == nil and k[tostring(key)] ~= nil then key = tostring(key) end
    k[key] = {at = FS.game.time(), src = 'live', v = v}
end
local function metList(kind)
    local f = met().place and met().place[kind]
    return type(f) == 'table' and type(f.v) == 'table' and f.v or {}
end

local function guideZone(n)
    local z = guide() and guide().zones and guide().zones[tonumber(n)]
    return z and {name = z[1], map = z[2]} or nil
end

-- DATA-09: this faction's, and the neutral towns' ("AH", DATA-10); a record of no side counts (DATA-14b).
local function sideOk(side) local me = FS.game.side(); return not side or side == 'AH' or tostring(side):find(me, 1, true) ~= nil end
local function guideSide(npc)
    local g = guide() and guide().npcs and guide().npcs[tonumber(npc)]
    if g then return sideOk(g[2]) end
    local q = FS.ask('Quest data', 'npc', npc)
    return sideOk(q and q.side)
end

-- Where he stands, as a record (Q-MAP-10: the NPC he talks to is within a few yards); nothing inside an instance.
local function here()
    local p = FS.game.position(true)                -- read again: a window opens once, not every frame
    if not (p and p.map and p.x and p.y) then return nil end
    return {map = p.map, x = p.x / 100, y = p.y / 100, continent = p.continent, wx = p.wx, wy = p.wy, zone = p.zone, sub = p.sub}
end
local function yardsBetween(a, b)
    if not (a and b and a.wx and b.wx) then return nil end
    if a.continent and b.continent and a.continent ~= b.continent then return nil end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end
local function worldOf(map, x, y)                  -- a percent spot's world yards (the adapter caches them)
    local c, wx, wy = FS.game.toWorld(map, x, y)
    if wx then return {continent = c, wx = wx, wy = wy} end
end
local function outOf(p, extra)                     -- a record as an answer: percent
    local o = {map = p.map, x = p.x and p.x * 100, y = p.y and p.y * 100, continent = p.continent, wx = p.wx, wy = p.wy,
               zone = p.zone, sub = p.sub, side = p.side, name = p.name, npc = tonumber(p.npc), id = tonumber(p.npc), at = p.at,
               from = 'met'}
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end

-------------------------------------------------------------------------------------------- DATA-08b: the camps
local function today() return FS.game.day(FS.game.time()) end
local function campPlace(p) return type(p) == 'table' and P.CAMPS[p.sub or ''] == true end
local function lastSeen(p)
    local a, b = tonumber(p.at), tonumber(p.othersAt)
    if a and b then return math.max(a, b) end
    return a or b or 0
end
-- A camp's bank or mailbox only on the day it was last seen, by him or by the others sharing (his clock's day).
local function placeToday(p)
    if not campPlace(p) then return true end
    return FS.game.day(lastSeen(p)) == today()
end
local function sighting(seen, now)
    local out = {}
    for i, t in ipairs(type(seen) == 'table' and seen or {}) do out[i] = t end
    local last = out[#out]
    if not last or now - last >= P.CAMP_SEEN_GAP then out[#out + 1] = now end
    while #out > P.CAMP_SEEN_MAX do table.remove(out, 1) end
    return out
end

----------------------------------------------------------------------------------------- DATA-07: placed vendors
-- Q-VEND-14: a placed vendor or station carries the name of the item that made it: the fixed names, and any name the
-- item list holds that a recipe makes.
function P.placed(name)
    if type(name) ~= 'string' or name == '' then return false end
    if P.PLACED[name] then return true end
    local id = FS.ask('Item data', 'idByName', name)
    local made = id and FS.ask('Recipe data', 'madeBy', id)
    return made ~= nil and (type(made) ~= 'table' or next(made) ~= nil)
end

--------------------------------------------------------------------------- DATA-08: the spots he said had none
local function falseSpots() local s = P:saved(); return s and s.notHere or {} end
local function falseAt(kind, w)
    if not w then return false end
    for _, f in ipairs(falseSpots()) do
        if type(f.kinds) ~= 'table' or f.kinds[kind] then
            local d = yardsBetween(f, w)
            if d and d <= P.NOT_HERE then return true end
        end
    end
    return false
end
-- One he opens there is there again (a camp's spot changes, DATA-08b).
local function clearFalse(kind, h)
    local s = P:saved()
    if not (s and s.notHere) then return end
    for i = #s.notHere, 1, -1 do
        local f = s.notHere[i]
        local d = yardsBetween(f, h)
        if d and d <= P.NOT_HERE then
            if type(f.kinds) == 'table' then f.kinds[kind] = nil end
            if type(f.kinds) ~= 'table' or next(f.kinds) == nil then table.remove(s.notHere, i) end
        end
    end
end

------------------------------------------------------------------------------------------------- what is cached
-- Built when first asked and kept until something is recorded (or his day changes, for the camps): no reads repeat.
local cache, soldHere, foodSold, foodSeen, npcIdx, guideSellers, mailData = {}, {}, nil, nil, nil, nil, nil
local servingCache = {}
local rev = 0
local function changed(kind)
    rev = rev + 1
    cache, soldHere, npcIdx = {}, {}, nil
    if kind == 'vendor' or kind == 'trainer' then P:announce(kind) else P:announce('places', kind) end
end

-- DATA-19: QuestieDB's NPCs serving a kind of place, of his side (once a session).
local function serving(flag)
    if not flag then return {} end
    local k = flag .. ':' .. FS.game.side()
    if servingCache[k] == nil then servingCache[k] = FS.ask('Quest data', 'serving', flag, FS.game.side()) or false end
    return servingCache[k] or {}
end

-- The guide's sellers of each item: {[item] = {npc, ...}}, built once.
local function sellersInGuide(id)
    if not guideSellers then
        guideSellers = {}
        for npc, list in pairs(guide() and guide().vendors or {}) do
            for _, it in ipairs(list) do
                local k = math.abs(it)
                local t = guideSellers[k]
                if not t then t = {}; guideSellers[k] = t end
                t[#t + 1] = npc
            end
        end
        for _, t in pairs(guideSellers) do table.sort(t) end
    end
    return id and guideSellers[id] or nil
end

-- DATA-09a: a vendor he read (its own list as he saw it), and the item's line in that list.
local function readOf(npc)
    local v = fact('vendor', npc)
    if type(v) == 'table' and type(v.items) == 'table' and next(v.items) ~= nil then return v end
    return nil
end
local function readHas(v, key, id) return v.items[key] or (id and v.items[tostring(id)]) or nil end

-- NPCs he met at a place (a flight master, a banker ...): the newest record of each, by id.
local function metNpc(id)
    if not npcIdx then
        npcIdx = {}
        for kind, f in pairs(met().place or {}) do
            for _, p in ipairs(type(f) == 'table' and type(f.v) == 'table' and f.v or {}) do
                local k = type(p) == 'table' and tonumber(p.npc)
                if k and p.map and (not npcIdx[k] or (p.at or 0) > (npcIdx[k].at or 0)) then npcIdx[k] = p end
            end
        end
    end
    return npcIdx[tonumber(id)]
end

------------------------------------------------------------------------------------------------- his vendor rate
local function median(list)
    if #list == 0 then return nil end
    local t = {}
    for i, v in ipairs(list) do t[i] = v end
    table.sort(t)
    local n = #t
    if n % 2 == 1 then return t[(n + 1) / 2] end
    return (t[n / 2] + t[n / 2 + 1]) / 2
end
local function round3(r) return r and math.floor(r * 1000 + 0.5) / 1000 end

-- A vendor read's rate (his price over the guide's list price, the median of its items), whether it is a faction's
-- vendor (one item sold at a reputation), and how many items measured it.
function P.measure(goods)
    local prices = guide() and guide().prices or {}
    local ratios, rep = {}, false
    for _, it in ipairs(goods or {}) do
        local base = it.id and prices[tonumber(it.id)]
        if base and base[3] then rep = true end
        if base and (base[1] or 0) >= P.RATE_MIN and not it.currency and (tonumber(it.price) or 0) > 0 then
            ratios[#ratios + 1] = (it.price / math.max(1, it.lot or 1)) / (base[1] / math.max(1, base[2] or 1))
        end
    end
    return round3(median(ratios)), rep, #ratios
end

-- His rate (a character's: the median of its last reads at vendors not of a faction), nil until measured.
function P.rate(key)
    if not key and cache.rate ~= nil then return cache.rate or nil end
    local s = key and (P:charsSaved() or {})[key] or (not key and P:charSaved()) or nil
    local reads = s and s.rates
    local list = {}
    for i = #(type(reads) == 'table' and reads or {}), 1, -1 do
        local r = reads[i]
        if type(r) == 'table' and r.rate and not r.rep then list[#list + 1] = r.rate end
        if #list >= P.RATE_READS then break end
    end
    local rate = round3(median(list))
    if not key then cache.rate = rate or false end                 -- kept until the next read (changed)
    return rate
end

-- A price he read at a vendor, for him today: as read, unless it was read at a rate 1% or more from his rate today
-- (another character's read, or before the discount changed): then scaled to his. A faction vendor's never is.
local function scaled(price, v)
    if not price or price <= 0 or type(v) ~= 'table' or v.rep then return price end
    local mine, was = P.rate(), tonumber(v.rate)
    if mine and was and was > 0 and math.abs(mine - was) >= P.RATE_SHIFT then return math.floor(price * mine / was + 0.5) end
    return price
end
-- The guide's list price of an item for him: {unit (his: the list price at his rate), lot, faction, rank, base (the
-- list price a unit), rate (nil: not measured yet, the list price as it is)}.
local function basePrice(id)
    local g = guide() and guide().prices and guide().prices[tonumber(id)]
    if not g or not g[1] then return nil end
    local lot = math.max(1, g[2] or 1)
    local base = g[1] / lot
    local rate = P.rate()
    return {unit = math.floor(base * (rate or 1) + 0.5), lot = lot, faction = g[3], rank = g[4], base = math.floor(base + 0.5),
            rate = rate}
end

----------------------------------------------------------------------------------------------- DATA-06: recording
-- A place opened: one record a spot (25 yd, Q-MAP-10) or an NPC; at a trade camp every sighting counts (DATA-08b).
-- opts = {npc, name (kept), check (a name tested for DATA-07), h (where he stood, when read a beat later)}.
function P.record(kind, opts)
    opts = opts or {}
    if P.placed(opts.check or opts.name) then return false end              -- DATA-07
    local h = opts.h or here()
    local m = metW()
    if not (h and h.wx and m) then return false end
    local now = FS.game.time()
    m.place = m.place or {}
    local f = m.place[kind]
    if type(f) ~= 'table' or type(f.v) ~= 'table' then f = {v = {}}; m.place[kind] = f end
    local list = f.v
    h.at, h.side, h.npc, h.name = now, FS.game.side(), tonumber(opts.npc), opts.name
    local camp = campPlace(h)
    local before = #falseSpots()
    clearFalse(kind, h)
    local cleared = #falseSpots() ~= before
    for i, p in ipairs(list) do
        local d = yardsBetween(p, h)
        local near = d ~= nil and d < P.SAME_SPOT
        local sameNpc = h.npc ~= nil and tonumber(p.npc) == h.npc
        if near or sameNpc then
            local wrote = cleared
            if not near then                                                -- it stands elsewhere now
                h.first, h.seen = p.first, p.seen
                if camp or campPlace(p) then h.first = h.first or p.at; h.seen = sighting(p.seen, now) end
                list[i] = h
                wrote = true
            else
                if h.npc and not p.npc then p.npc, p.name, wrote = h.npc, h.name, true end
                if not p.side then p.side, wrote = h.side, true end
                if camp or campPlace(p) then                                -- DATA-08b: every sighting
                    p.first = p.first or p.at
                    p.at, p.shared = now, nil
                    p.seen = sighting(p.seen, now)
                    wrote = true
                end
            end
            if wrote then f.at, f.src = now, 'live'; changed(kind) end
            return wrote
        end
    end
    if camp then h.first, h.seen = now, {now} end
    list[#list + 1] = h
    f.at, f.src = now, 'live'
    changed(kind)
    return true
end

-- OTHER-11y (12-03, "why is ironforge so bad?": his game loaded 2,160 items in 135 s after a /reload in Ironforge, a
-- thousand of them two to five times as the client let them go again, the stutters on those frames): every item a vendor
-- of his side sells was asked of the game (1,419 of them) to find the food: the item list's class says it, never loading
-- one; an item the list lacks (Forever's own) is asked of the game once ever, its answer kept (foodOf).
local foodPending = {}
local function foodOf()
    local s = P:saved()
    if not s then return nil end
    s.foodOf = s.foodOf or {}
    return s.foodOf
end
local function considerFood(id)
    id = tonumber(id)
    if not id or foodSeen[id] then return end
    foodSeen[id] = true
    local it = FS.ask('Item data', 'listed', id)
    local food
    if it then
        food = it.classId == 0 and it.subclassId == 5
    else
        local kept = foodOf()
        local k = kept and kept[tostring(id)]
        if k == nil then
            it = FS.ask('Item data', 'item', id)
            if it and it.classId ~= nil then
                k = (it.classId == 0 and it.subclassId == 5) and 1 or 0
                if kept then kept[tostring(id)] = k end
            else
                foodPending[id] = true                              -- asked: kept when it comes
            end
        end
        food = k == 1
    end
    if food then foodSold[#foodSold + 1] = id end
end
P:listen('Item data.loaded', function(id)
    id = tonumber(id)
    if not (id and foodPending[id]) then return end
    foodPending[id] = nil
    local it = FS.ask('Item data', 'item', id)
    if not (it and it.classId ~= nil) then return end
    local k = (it.classId == 0 and it.subclassId == 5) and 1 or 0
    local kept = foodOf()
    if kept then kept[tostring(id)] = k end
    if k == 1 and foodSold then
        foodSold[#foodSold + 1] = id
        table.sort(foodSold)
    end
end)

-- A vendor read (Vendor.read, Q-VEND-01..05): unit prices (DATA-06: a lot's price counted per unit), lots, limited
-- stock, Favor-only items and repair, where he stood, and the rate it shows (his discount).
function P.recordVendor(npc, goods)
    npc = tonumber(npc)
    if not npc or not P:saved() then return false end
    local id, kind, name = FS.game.npc()
    if kind == 'Player' then return false end
    if id ~= npc then name = nil end
    local old = fact('vendor', npc)
    name = name or (old and old.name)
    if P.placed(name) then return false end                                -- DATA-07: never recorded
    local items = {}
    for _, g in ipairs(goods or {}) do
        if g.id then
            local lot = math.max(1, tonumber(g.lot) or 1)
            local price = tonumber(g.price) or 0
            items[tostring(g.id)] = {price = math.floor(price / lot + 0.5), lotPrice = price, lot = lot,
                limited = (tonumber(g.available) or -1) >= 0 or nil, favor = g.currency and true or nil, index = g.index}
        end
    end
    if next(items) == nil and old and type(old.items) == 'table' and next(old.items) ~= nil then items = old.items end
    local rate, rep, n = P.measure(goods)
    local place = here() or (old and old.place)
    setFact('vendor', npc, {name = name, place = place, side = FS.game.side(), repair = FS.game.repairCost() ~= nil or nil,
                            items = items, by = FS.game.me(), rate = rate, rep = rep or nil})
    local m, now = metW(), FS.game.time()
    m.sells = m.sells or {}
    for k in pairs(items) do
        local f = m.sells[k]
        if type(f) ~= 'table' or type(f.v) ~= 'table' then f = {v = {}}; m.sells[k] = f end
        local has = false
        for _, x in ipairs(f.v) do if tonumber(x) == npc then has = true; break end end
        if not has then
            f.v[#f.v + 1] = npc
            table.sort(f.v, function(a, b) return (tonumber(a) or 0) < (tonumber(b) or 0) end)
        end
        f.at, f.src = now, 'live'
    end
    local zone = place and place.zone
    if zone then
        m.vendorsIn = m.vendorsIn or {}
        local f = m.vendorsIn[zone]
        if type(f) ~= 'table' or type(f.v) ~= 'table' then f = {v = {}}; m.vendorsIn[zone] = f end
        local has = false
        for _, x in ipairs(f.v) do if tonumber(x) == npc then has = true; break end end
        if not has then f.v[#f.v + 1] = npc; f.at, f.src = now, 'live' end
    end
    if rate then                                                            -- his rate: one read a vendor, the newest
        local s = P:charSaved()
        if s then
            s.rates = type(s.rates) == 'table' and s.rates or {}
            for i = #s.rates, 1, -1 do if type(s.rates[i]) ~= 'table' or s.rates[i].npc == npc then table.remove(s.rates, i) end end
            s.rates[#s.rates + 1] = {at = now, npc = npc, rate = rate, n = n, rep = rep or nil}
            while #s.rates > P.RATE_KEEP do table.remove(s.rates, 1) end
        end
    end
    if foodSold then
        for k, e in pairs(items) do if not (e.limited or e.favor) then considerFood(k) end end
        table.sort(foodSold)
    end
    changed('vendor')
    return true
end

-- A trainer opened: where it stands (its list is Training's and Professions' to keep, DATA-13).
function P.recordTrainer()
    local npc, kind, name = FS.game.npc()
    if not (npc and kind == 'Creature') or P.placed(name) or not P:saved() then return false end
    local h = here()
    if not h then return false end
    local old = fact('trainer', npc)
    if old and old.name == name and old.side and old.place and (yardsBetween(old.place, h) or 1e9) < P.SAME_SPOT then return false end
    local v = {}
    for k, x in pairs(type(old) == 'table' and old or {}) do v[k] = x end
    v.name, v.place, v.side = name, h, FS.game.side()
    setFact('trainer', npc, v)
    changed('trainer')
    return true
end

-- The flight master's own point (OTHER-08: where it stands on the flight map, CURRENT).
function P.flightNode(npc)
    local cur
    for _, n in ipairs(FS.game.taxiNodes() or {}) do if n.type == 'CURRENT' then cur = n.name end end
    if not cur then return end
    for _, p in ipairs(metList('flight')) do
        if tonumber(p.npc) == tonumber(npc) and p.node ~= cur then p.node = cur end
    end
end

-- DATA-08 (/fsnothere): every mailbox, bank and house recorded within 25 yd of him is forgotten, and the spot is kept as
-- one that has none (Q-MAP-16's false spots), so QuestieDB's or the guide's there are passed too, until he opens one
-- there again.
function P.notHere()
    local h = here()
    if not (h and h.wx and P:saved()) then
        FS.game.say('Where you stand is not known (inside an instance?): nothing was forgotten.')
        return 0
    end
    local forgot = {}
    for _, kind in ipairs({'mailbox', 'bank', 'house'}) do
        local f = met().place and met().place[kind]
        if type(f) == 'table' and type(f.v) == 'table' then
            local keep, n = {}, 0
            for _, p in ipairs(f.v) do
                local d = yardsBetween(p, h)
                if d and d <= P.NOT_HERE then n = n + 1 else keep[#keep + 1] = p end
            end
            if n > 0 then f.v = keep; forgot[#forgot + 1] = (n > 1 and (n .. ' ') or '') .. kind .. (n > 1 and 'es' or '') end
        end
    end
    local s = P:saved()
    s.notHere = s.notHere or {}
    s.notHere[#s.notHere + 1] = {map = h.map, x = h.x, y = h.y, continent = h.continent, wx = h.wx, wy = h.wy, sub = h.sub,
                                 at = FS.game.time(), kinds = {mailbox = true, bank = true, house = true}}
    while #s.notHere > P.NOT_HERE_KEEP do table.remove(s.notHere, 1) end
    for _, kind in ipairs({'mailbox', 'bank', 'house'}) do changed(kind) end
    FS.game.say((#forgot > 0 and ('Forgot the ' .. table.concat(forgot, ', ') .. ' recorded here') or 'Nothing was recorded here')
        .. '; no mailbox, bank or auction house is counted within ' .. P.NOT_HERE .. ' yards until you open one here again.')
    return #forgot
end

----------------------------------------------------------------------------------------------- the carried data
-- What ArthasForever2 recorded comes once; anything met since stays (one's own newest visit wins).
function P.merge(into, bucket)
    for kind, list in pairs(bucket) do
        if type(list) == 'table' then
            into[kind] = into[kind] or {}
            local mine = into[kind]
            if kind == 'place' then
                for pk, f in pairs(list) do
                    local have = mine[pk]
                    if type(have) ~= 'table' or type(have.v) ~= 'table' then mine[pk] = f
                    elseif type(f) == 'table' and type(f.v) == 'table' then
                        for _, p in ipairs(f.v) do
                            local dup = false
                            for _, q in ipairs(have.v) do
                                local d = yardsBetween(p, q)
                                if (d and d < P.SAME_SPOT) or (p.npc and tonumber(p.npc) == tonumber(q.npc)) then dup = true; break end
                            end
                            if not dup then have.v[#have.v + 1] = p end
                        end
                    end
                end
            else
                for key, f in pairs(list) do
                    local k = mine[key] ~= nil and key or (mine[tostring(key)] ~= nil and tostring(key))
                        or (tonumber(key) and mine[tonumber(key)] ~= nil and tonumber(key)) or nil
                    local have = k ~= nil and mine[k] or nil
                    if not have then mine[key] = f
                    elseif kind == 'sells' and type(have.v) == 'table' and type(f) == 'table' and type(f.v) == 'table' then
                        local set = {}
                        for _, x in ipairs(have.v) do set[tonumber(x) or x] = true end
                        for _, x in ipairs(f.v) do if not set[tonumber(x) or x] then have.v[#have.v + 1] = x end end
                    elseif type(f) == 'table' and (tonumber(f.at) or 0) > (tonumber(have.at) or 0) then
                        mine[k] = f
                    end
                end
            end
        end
    end
end

-- DATA-07, Q-VEND-14: placed vendors and stations recorded before are forgotten at login (the fixed names).
function P.purgePlaced()
    local m = met()
    for _, kind in ipairs({'vendor', 'trainer'}) do
        for key, f in pairs(m[kind] or {}) do
            if type(f) == 'table' and type(f.v) == 'table' and P.PLACED[f.v.name or ''] then m[kind][key] = nil end
        end
    end
    for _, f in pairs(m.place or {}) do
        if type(f) == 'table' and type(f.v) == 'table' then
            for i = #f.v, 1, -1 do
                if type(f.v[i]) == 'table' and P.PLACED[f.v[i].name or ''] then table.remove(f.v, i) end
            end
        end
    end
end

P.def.init = function(m)
    local bucket = m:imported()                      -- ArthasForever2's vendors, trainers and places, once
    local s = m:saved()
    if bucket then
        if type(s.met) ~= 'table' or next(s.met) == nil then s.met = bucket else P.merge(s.met, bucket) end
    end
    P.purgePlaced()
end

---------------------------------------------------------------------------------------------------------- the asks
P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['GuideData.lua'] end)

-- An NPC: {id, name, side, map, x, y (percent), continent, wx, wy, from}: where he met it (a vendor, a trainer, a place
-- he opened), else QuestieDB's spot (DATA-19), else the guide's.
P:answer('npc', function(id)
    id = tonumber(id)
    if not id then return nil end
    local v = fact('vendor', id) or fact('trainer', id)
    local p = v and type(v.place) == 'table' and v.place.map and v.place or nil
    local name = v and v.name
    if not p then
        local r = metNpc(id)
        if r then p, name = r, name or r.name end
    end
    if p then
        return {id = id, name = name, side = (v and v.side) or p.side, map = p.map, x = p.x and p.x * 100,
                y = p.y and p.y * 100, continent = p.continent, wx = p.wx, wy = p.wy, from = 'met'}
    end
    local q = FS.ask('Quest data', 'npc', id)
    if q then return {id = id, name = q.name, side = q.side, map = q.map, x = q.x, y = q.y, from = 'QuestieDB'} end
    local g = guide() and guide().npcs and guide().npcs[id]
    if g then
        local z = guideZone(g[3])
        return {id = id, name = g[1], side = g[2], map = z and z.map, x = g[4], y = g[5], from = 'guide'}
    end
    return nil
end)

-- A vendor's list for him: the read's lines at his rate (scaled when read at another), else the guide's items at the
-- list price and his rate (`estimated`).
local function itemsFor(npc, v)
    local mine, was = P.rate(), tonumber(v.rate)
    if v.rep or not (mine and was and was > 0 and math.abs(mine - was) >= P.RATE_SHIFT) then return v.items end
    local k = 'items:' .. tostring(npc)
    if cache[k] then return cache[k] end
    local out = {}
    for key, e in pairs(v.items) do
        local c = {}
        for f, x in pairs(type(e) == 'table' and e or {}) do c[f] = x end
        c.price = scaled(c.price, v)
        out[key] = c
    end
    cache[k] = out
    return out
end
-- What a vendor sells: {[item key] = {price (a unit, his), lot, limited, favor}} from a visit, else the guide's.
P:answer('sells', function(npc)
    local v = fact('vendor', npc)
    if v and type(v.items) == 'table' then return itemsFor(npc, v), 'met' end
    local g = guide() and guide().vendors and guide().vendors[tonumber(npc)]
    if not g then return nil end
    local out = {}
    for _, it in ipairs(g) do
        local b = basePrice(math.abs(it))
        out[tostring(math.abs(it))] = {limited = it < 0 or nil, price = b and b.unit, estimated = b and true or nil}
    end
    return out, 'guide'
end)

-- The vendors that sell an item: the ones he read whose own list has it, then the guide's of his side he never read
-- (DATA-09a: once read, a vendor's own list is all it sells; DATA-09: this faction's only).
P:answer('vendorsOf', function(item)
    local id = tonumber(item)
    local key = tostring(item)
    local out, seen = {}, {}
    local function add(n) n = tonumber(n); if n and not seen[n] then seen[n] = true; out[#out + 1] = n end end
    local s = fact('sells', key) or (id and fact('sells', tostring(id)))
    for _, npc in ipairs(type(s) == 'table' and s or {}) do
        local v = readOf(npc)
        if v and readHas(v, key, id) and sideOk(v.side) then add(npc) end
    end
    for _, npc in ipairs(sellersInGuide(id) or {}) do
        if not seen[npc] then
            local v = readOf(npc)
            if v then
                if readHas(v, key, id) and sideOk(v.side) then add(npc) end
            elseif guideSide(npc) then
                add(npc)
            end
        end
    end
    if #out == 0 then return nil end
    return out
end)

-- UI-28c (Browse): every item some vendor of his side sells: a vendor he read by its own list (DATA-09a; not what it
-- sells for Favor), the guide's he never read. {[item id] = true}; once until a vendor is read.
P:answer('soldItems', function()
    if cache.soldItems then return cache.soldItems end
    local out = {}
    for npc, list in pairs(guide() and guide().vendors or {}) do
        if not readOf(npc) and guideSide(npc) then
            for _, it in ipairs(list) do out[math.abs(it)] = true end
        end
    end
    for _, f in pairs(met().vendor or {}) do
        local v = type(f) == 'table' and f.v
        if type(v) == 'table' and sideOk(v.side) and type(v.items) == 'table' then
            for k, e in pairs(v.items) do
                local id = tonumber(tostring(k):match('^(%d+)'))
                if id and not (type(e) == 'table' and e.favor) then out[id] = true end
            end
        end
    end
    cache.soldItems = out
    return out
end)

-- What each food is to a pet: {[item] = {kind (1 meat, 2 fish, 3 cheese, 4 bread, 5 fungus, 6 fruit), its level}}.
P:answer('petFood', function() return guide() and guide().petfood end)
-- The guide's bags: {[item] = slots} (Forever made some bigger: a bag seen worn says its own).
P:answer('bags', function() return guide() and guide().bags end)
-- The guide's vendors of a kind (food, ammo, poison, reagent, trade, fishing, weapon, armor, bag): {npc id, ...}.
P:answer('kind', function(kind) return guide() and guide().kinds and guide().kinds[kind] end)

-- Every food and drink some vendor of his side sells dependably (not limited, not for Favor), met or in the guide: the
-- item list's Consumable, Food & Drink, by id. A vendor he read counts by its own list (DATA-09a).
P:answer('foodSold', function()
    if foodSold then return foodSold end
    foodSold, foodSeen = {}, {}
    for npc, list in pairs(guide() and guide().vendors or {}) do
        if not readOf(npc) and guideSide(npc) then
            for _, it in ipairs(list) do if it > 0 then considerFood(it) end end     -- a limited row is no dependable seller
        end
    end
    for _, f in pairs(met().vendor or {}) do
        local v = type(f) == 'table' and f.v
        if type(v) == 'table' and sideOk(v.side) and type(v.items) == 'table' then
            for k, e in pairs(v.items) do
                if not (type(e) == 'table' and (e.limited or e.favor)) then considerFood(k) end
            end
        end
    end
    table.sort(foodSold)
    return foodSold
end)

-------------------------------------------------------------------------------------------------------- the places
-- A record he made of a kind that counts now: his side, today at a camp (DATA-08b), his faction's house (AH-63).
local function usable(kind, p)
    if type(p) ~= 'table' or P.PLACED[p.name or ''] or not sideOk(p.side) then return false end
    if kind == 'house' and (p.neutral or (p.side and p.side ~= FS.game.side()) or (p.name and FS.ask('Auction', 'neutral', p.name))) then
        return false
    end
    return placeToday(p)
end

-- QUEST-05b: QuestieDB's mailboxes on the maps it has them for (two within 1.5% of a map are one; a capital's are its
-- side's, else the side of the guide's nearest box on that map), the guide's on the others. Once a session.
local function dataMailboxes()
    if mailData then return mailData end
    mailData = {}
    local byMap = {}
    for _, m in ipairs(guide() and guide().places and guide().places.mailbox or {}) do
        local z = guideZone(m[1])
        if z and z.map then
            byMap[z.map] = byMap[z.map] or {}
            table.insert(byMap[z.map], {x = m[2], y = m[3], side = m[4]})
        end
    end
    local qMaps = {}
    for _, b in ipairs(FS.ask('Quest data', 'mailboxes') or {}) do
        local map, x, y = b[1], b[2], b[3]
        if map and x and y then
            qMaps[map] = true
            local dup = false
            for _, o in ipairs(mailData) do
                if o.map == map and math.sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2) < P.MAIL_SAME then dup = true; break end
            end
            if not dup then
                local side = FS.game.CAPITALS[map]
                if not side then
                    local bd
                    for _, m in ipairs(byMap[map] or {}) do
                        local d = math.sqrt((m.x - x) ^ 2 + (m.y - y) ^ 2)
                        if not bd or d < bd then side, bd = m.side, d end
                    end
                end
                mailData[#mailData + 1] = {map = map, x = x, y = y, side = side or 'AH', from = 'QuestieDB'}
            end
        end
    end
    for map, list in pairs(byMap) do
        if not qMaps[map] then
            for _, m in ipairs(list) do mailData[#mailData + 1] = {map = map, x = m.x, y = m.y, side = m.side, from = 'guide'} end
        end
    end
    return mailData
end

-- The mailboxes of his side: the ones he opened first (today's at a camp), then QuestieDB's and the guide's, none
-- within 25 yd of his or of a spot he said had none.
local function mailboxes()
    local key = 'mailbox:' .. today()
    if cache[key] then return cache[key] end
    local out, mine = {}, {}
    for _, p in ipairs(metList('mailbox')) do
        if usable('mailbox', p) and p.map and p.x then
            out[#out + 1] = outOf(p, {name = 'Mailbox'})
            mine[#mine + 1] = p
        end
    end
    local anyFalse = #falseSpots() > 0
    for _, b in ipairs(dataMailboxes()) do
        if sideOk(b.side) then
            local keep, w = true, nil
            for _, p in ipairs(mine) do
                if p.map == b.map then
                    w = w or worldOf(b.map, b.x, b.y)
                    local d = yardsBetween(p, w)
                    if d and d <= P.SAME_SPOT then keep = false; break end
                end
            end
            if keep and anyFalse then keep = not falseAt('mailbox', w or worldOf(b.map, b.x, b.y)) end
            if keep then out[#out + 1] = {map = b.map, x = b.x, y = b.y, side = b.side, name = 'Mailbox', from = b.from} end
        end
    end
    cache[key] = out
    return out
end

-- The NPCs of a kind of place, by id: the ones he met first, then QuestieDB's (DATA-19), then the guide's; his side
-- only (his own faction's house, never a neutral one: AH-63); a repairer he read that does not repair is passed
-- (DATA-09a); one he met at a camp only on its day (DATA-08b); none where he said there is none (DATA-08).
local function idsOf(kind)
    local key = kind .. ':' .. today()
    if cache[key] then return cache[key] end
    local out, seen, blocked = {}, {}, {}
    local function add(id) id = tonumber(id); if id and not seen[id] and not blocked[id] then seen[id] = true; out[#out + 1] = id end end
    for _, p in ipairs(metList(kind)) do
        if type(p) == 'table' and p.npc then
            if usable(kind, p) then add(p.npc) else blocked[tonumber(p.npc)] = true end
        end
    end
    if kind == 'house' then                                  -- ArthasForever2's auctioneers, by id
        for _, p in ipairs(metList('auctioneer')) do
            if type(p) == 'table' and p.npc then
                if usable('house', p) then add(p.npc) else blocked[tonumber(p.npc)] = true end
            end
        end
    elseif kind == 'repair' or kind == 'inn' then            -- the vendors he saw repair; the innkeepers he bought from
        local ids = {}
        for npc, f in pairs(met().vendor or {}) do
            local v = type(f) == 'table' and f.v
            if type(v) == 'table' and sideOk(v.side) and not P.PLACED[v.name or ''] then
                if (kind == 'repair' and v.repair) or (kind == 'inn' and tostring(v.name or ''):find('^Innkeeper')) then
                    ids[#ids + 1] = tonumber(npc)
                end
            end
        end
        table.sort(ids)
        for _, n in ipairs(ids) do add(n) end
    end
    local checkFalse = #falseSpots() > 0 and (kind == 'bank' or kind == 'house')
    local mine = FS.game.side()
    local function dataOk(id, side, name)
        if kind == 'house' then
            if side ~= mine or FS.ask('Auction', 'neutral', name) then return false end       -- AH-63
        elseif not sideOk(side) then
            return false
        end
        if kind == 'repair' then
            local v = fact('vendor', id)
            if v and not v.repair then return false end                                    -- DATA-09a
        end
        if checkFalse then
            local n = P.answers.npc(id)
            local w = n and (n.wx and n or (n.map and n.x and worldOf(n.map, n.x, n.y)))
            if w and falseAt(kind, w) then return false end
        end
        return true
    end
    for _, n in ipairs(serving(P.PLACE_FLAG[kind])) do
        if not seen[n.id] and dataOk(n.id, n.side, n.name) then add(n.id) end
    end
    local g = guide()
    for _, id in ipairs(g and g.places and g.places[kind] or {}) do
        local row = g.npcs and g.npcs[id]
        if row and not seen[id] and dataOk(id, row[2], row[1]) then add(id) end
    end
    cache[key] = out
    return out
end

-- Places of a kind: mailbox (spots {map, x, y, side, name, from}), or bank, house, flight, repair, inn, stable (NPC
-- ids, for `npc`). Nothing for a kind it does not know.
P:answer('places', function(kind)
    if kind == 'mailbox' then return mailboxes() end
    if not P.PLACE_FLAG[kind] then return nil end
    return idsOf(kind)
end)

-- Every spot of a kind as a place {map, x, y (percent), name, npc, id, side, from}: the mailboxes, else the NPCs of
-- `places` with the spots he recorded without one (ArthasForever2's banks and houses): what makes a town (CITY-05).
P:answer('spots', function(kind)
    if kind == 'mailbox' then return mailboxes() end
    if not P.PLACE_FLAG[kind] then return nil end
    local key = 'spots:' .. kind .. ':' .. today()
    if cache[key] then return cache[key] end
    local out = {}
    for _, p in ipairs(metList(kind)) do
        if type(p) == 'table' and not p.npc and p.map and p.x and usable(kind, p) then
            out[#out + 1] = outOf(p, {name = p.name or P.SERVICE_NAMES[kind]})
        end
    end
    for _, id in ipairs(idsOf(kind)) do
        local n = P.answers.npc(id)
        if n and n.map and n.x then
            out[#out + 1] = {map = n.map, x = n.x, y = n.y, continent = n.continent, wx = n.wx, wy = n.wy, name = n.name,
                             npc = id, id = id, side = n.side, from = n.from}
        end
    end
    cache[key] = out
    return out
end)

-- What he met of a kind ('vendor', 'trainer', or a kind of place): {{npc, name, map, x, y (percent), side, at}}.
P:answer('met', function(kind)
    local out = {}
    if kind == 'vendor' or kind == 'trainer' then
        for npc, f in pairs(met()[kind] or {}) do
            local v = type(f) == 'table' and f.v
            local p = type(v) == 'table' and type(v.place) == 'table' and v.place
            if p and p.map and p.x and sideOk(v.side) and not P.PLACED[v.name or ''] then
                out[#out + 1] = outOf(p, {npc = tonumber(npc), id = tonumber(npc), name = v.name, side = v.side, at = f.at})
            end
        end
    else
        for _, p in ipairs(metList(kind)) do
            if type(p) == 'table' and p.map and p.x and usable(kind, p) then out[#out + 1] = outOf(p) end
        end
    end
    table.sort(out, function(a, b) return (a.npc or 0) < (b.npc or 0) end)
    return out
end)

-- DATA-08b, CRATE-16: whether a trade camp's bank (or mailbox) was seen today, by him or the others sharing.
P:answer('campToday', function(kind)
    for _, p in ipairs(metList(kind or 'bank')) do
        if campPlace(p) and placeToday(p) then return true end
    end
    return false
end)

-------------------------------------------------------------------------------------------------- vendor prices
local function myContinent()
    local h = FS.ask('Travel', 'here')
    if h and h.continent then return h.continent end
    local p = FS.game.position()
    return p and p.continent or nil
end
local function continentOf(npc)
    local n = P.answers.npc(npc)
    if not n then return nil end
    if n.continent then return n.continent end
    if n.map and n.x then return (FS.game.toWorld(n.map, n.x, n.y)) end
    return nil
end
-- DATA-12: the guide's price counts only when a guide seller of his side stands on his continent (one he read counts
-- only if its own list has it, DATA-09a); a seller whose continent is not known counts, and anywhere does in an instance.
local function guideSoldHere(id, key)
    local c = myContinent()
    local k = id .. ':' .. tostring(c)
    if soldHere[k] ~= nil then return soldHere[k] end
    local ok = false
    for _, npc in ipairs(sellersInGuide(id) or {}) do
        local v = readOf(npc)
        if (not v or readHas(v, key, id)) and guideSide(npc) then
            if c == nil then ok = true; break end
            local nc = continentOf(npc)
            if nc == nil or nc == c then ok = true; break end
        end
    end
    soldHere[k] = ok
    return ok
end

-- vendorPrice(item): his price for a unit at the cheapest unlimited seller: a vendor he read (its price as read, at his
-- rate today), else the guide's list price at his measured rate (VMaNGOS 1.12, DATA-12: on his continent), with the
-- reputation it is sold at: {unit, lot, faction, rank, npc, from ('met' | 'guide'), base, rate}. Nothing when no
-- unlimited seller is known.
P:answer('vendorPrice', function(item)
    local id = tonumber(item)
    if not id then return nil end
    local key = tostring(item)
    local best
    local s = fact('sells', key) or fact('sells', tostring(id))
    for _, npc in ipairs(type(s) == 'table' and s or {}) do
        local v = readOf(npc)
        local e = v and readHas(v, key, id)
        if e and not e.limited and not e.favor and (e.price or 0) > 0 and sideOk(v.side) then
            local unit = scaled(e.price, v)
            if not best or unit < best.unit then best = {unit = unit, lot = e.lot or 1, npc = tonumber(npc), from = 'met'} end
        end
    end
    if best then return best end
    if not guideSoldHere(id, key) then return nil end
    local b = basePrice(id)
    if not b then return nil end
    b.from = 'guide'
    return b
end)
-- priceAt(npc, item): his unit price at one vendor: its read (at his rate today), else the guide's list price at his
-- rate when the guide says it sells it; nothing for one he read that does not (DATA-09a).
P:answer('priceAt', function(npc, item)
    local id = tonumber(item)
    local key = tostring(item)
    local v = readOf(npc)
    if v then
        local e = readHas(v, key, id)
        return e and not e.favor and scaled(e.price, v) or nil
    end
    local list = guide() and guide().vendors and guide().vendors[tonumber(npc)]
    for _, it in ipairs(list or {}) do
        if math.abs(it) == id then local b = basePrice(id); return b and b.unit end
    end
    return nil
end)
-- His vendor rate (a character's, by key): his price over the list price, measured; nil until he has read a vendor.
P:answer('rate', function(key) return P.rate(key) end)

-- Step 11 (Crafting): what the profession trainers teach.
-- trainersOf(prof): the guide's trainers of a profession: {{npc, side, spec (a specialization's spell, PROF-60a)}}.
P:answer('trainersOf', function(prof)
    local out = {}
    for npc, t in pairs(guide() and guide().trainers or {}) do
        if type(t) == 'table' and t[1] == prof then
            local n = guide().npcs and guide().npcs[npc]
            out[#out + 1] = {npc = npc, side = n and n[2], spec = type(t[3]) == 'number' and t[3] or nil}
        end
    end
    table.sort(out, function(a, b) return a.npc < b.npc end)
    return out
end)
-- GEAR-07a, 07b: the weapon skills the guide's weapon master teaches, {skill, ...}; nil when the guide has no list.
P:answer('weaponSkills', function(npc)
    local t = guide() and guide().trainers and guide().trainers[tonumber(npc) or -1]
    if type(t) ~= 'table' or t[1] ~= 'weapon' then return nil end
    local out = {}
    for i = 2, #t do out[#out + 1] = t[i] end
    return out
end)
-- lessons(npc): what a profession trainer teaches: {{name, cost, skill, level, item, category, live}}, the lessons a
-- visit read (met) laid over the guide's (DATA-13: a live read wins; Q-TRAIN-09: the guide's stay).
P:answer('lessons', function(npc)
    npc = tonumber(npc)
    local out, byName = {}, {}
    local t = guide() and guide().trainers and guide().trainers[npc]
    for _, e in ipairs(type(t) == 'table' and t[2] and guide().lessons and guide().lessons[t[2]] or {}) do
        local L = {name = e[1], cost = e[2], skill = e[3], level = e[4], item = (e[5] or 0) > 0 and e[5] or nil}
        out[#out + 1] = L
        byName[tostring(e[1]):lower()] = L
    end
    local f = fact('trainer', npc)
    for _, s in ipairs(f and f.services or {}) do
        if s.name then
            local L = byName[s.name:lower()]
            if not L then L = {name = s.name}; out[#out + 1] = L; byName[s.name:lower()] = L end
            L.cost, L.category, L.live = s.cost or L.cost, s.category, true
            if (s.level or 0) > 0 then L.level = s.level end
            if (s.skill or 0) > 0 then L.skill = s.skill end                              -- DATA-13b
        end
    end
    return out
end)

-------------------------------------------------------------------------------------------------------------- Find
-- Find: services by their everyday words (the places of his side, DATA-19's among them), and the vendors and trainers
-- met or in the guide by name. A result: {kind, name, words, place = {map, x, y, name, npc}, from}.
P.SERVICE_WORDS = {mailbox = 'mailbox', mail = 'mailbox', bank = 'bank', banker = 'bank', auction = 'house',
    ['auction house'] = 'house', auctioneer = 'house', ah = 'house', flight = 'flight', ['flight master'] = 'flight',
    repair = 'repair', inn = 'inn', innkeeper = 'inn', stable = 'stable', ['stable master'] = 'stable'}
P.SERVICE_NAMES = {mailbox = 'Mailbox', bank = 'Banker', house = 'Auctioneer', flight = 'Flight master', repair = 'Repairer',
    inn = 'Innkeeper', stable = 'Stable master'}
P.FIND_MAX = 40

P:answer('find', function(words)
    local out = {}
    local kind = P.SERVICE_WORDS[words]
    if kind then
        for _, p in ipairs(P.answers.spots(kind) or {}) do
            local service = P.SERVICE_NAMES[kind]
            local name = kind == 'mailbox' and 'Mailbox' or (p.name or service)
            out[#out + 1] = {kind = kind, name = name, from = p.from,
                             words = (kind == 'mailbox' or not p.npc) and service or (name .. ' (' .. service .. ')'),
                             place = {map = p.map, x = p.x, y = p.y, name = name, npc = p.npc}}
        end
        return out
    end
    for _, kindName in ipairs({'vendor', 'trainer'}) do
        for key, f in pairs(met()[kindName] or {}) do
            local v = type(f) == 'table' and f.v
            if v and v.name and v.name:lower():find(words, 1, true) and type(v.place) == 'table' and v.place.map then
                out[#out + 1] = {kind = kindName, name = v.name, words = v.name, from = 'met',
                                 place = {map = v.place.map, x = (v.place.x or 0) * 100, y = (v.place.y or 0) * 100,
                                          name = v.name, npc = tonumber(key)}}
            end
        end
    end
    for id, g in pairs(guide() and guide().npcs or {}) do
        if #out >= P.FIND_MAX then break end
        if g[1] and g[1]:lower():find(words, 1, true) and sideOk(g[2]) then
            local z = guideZone(g[3])
            if z then
                out[#out + 1] = {kind = 'npc', name = g[1], words = g[1], from = 'guide',
                                 place = {map = z.map, x = g[4], y = g[5], name = g[1], npc = id}}
            end
        end
    end
    return out
end)

P:answer('debug', function()
    local n = {}
    for kind, list in pairs(met()) do
        local k = 0
        for _ in pairs(type(list) == 'table' and list or {}) do k = k + 1 end
        n[kind] = k
    end
    local places, camps = {}, {}
    for kind, f in pairs(met().place or {}) do
        local list = type(f) == 'table' and type(f.v) == 'table' and f.v or {}
        places[kind] = #list
        for _, p in ipairs(list) do
            if campPlace(p) then
                camps[#camps + 1] = string.format('%s at %s: last seen %s (%s), %d sightings', kind, tostring(p.sub),
                    tostring(lastSeen(p)), placeToday(p) and 'today' or 'not today', #(type(p.seen) == 'table' and p.seen or {}))
            end
        end
    end
    local rate, reads = P.rate(), {}
    for _, r in ipairs((P:charSaved() or {}).rates or {}) do
        if type(r) == 'table' then
            reads[#reads + 1] = string.format('%s %.3f (%d items%s)', tostring(r.npc), r.rate or 0, r.n or 0, r.rep and ', a faction vendor: left out' or '')
        end
    end
    return {stamp = FS.dataStamps and FS.dataStamps['GuideData.lua'], met = n, places = places, camps = camps,
            notHere = #falseSpots(), rate = rate,
            discount = rate and string.format('%.1f%% (his price %.3f of the list price, the median of %d reads)',
                (1 - rate) * 100, rate, math.min(#reads, P.RATE_READS)) or 'not measured yet: no vendor read with list prices',
            rateReads = reads}
end)

----------------------------------------------------------------------------------------------------------- events
P:listen('Vendor.read', function(npc, goods) P.recordVendor(npc, goods) end)          -- DATA-06: what each vendor sells
P:listen('MAIL_SHOW', function()
    local _, kind, name = FS.game.npc()
    if kind == 'Creature' or kind == 'Vehicle' then return end          -- Q-MAIL-16, DATA-08: an NPC's mail window
    P.record('mailbox', {check = name})
end)
P:listen('BANKFRAME_OPENED', function()
    local npc, kind, name = FS.game.npc()
    local creature = kind == 'Creature'
    P.record('bank', {npc = creature and npc or nil, name = creature and name or nil, check = name})
end)
-- AH-63: a neutral house is never his: recorded a beat later, once Auction has said whose house it is.
P:listen('AUCTION_HOUSE_SHOW', function()
    local npc, kind, name = FS.game.npc()
    local h = here()
    P:after(P.READ_AFTER, function()
        local mine = FS.ask('Auction', 'houseOpen')
        if mine == false then return end
        if mine == nil then
            local q = npc and FS.ask('Quest data', 'npc', npc)
            if (name and FS.ask('Auction', 'neutral', name)) or (q and q.side ~= FS.game.side()) then return end
        end
        local creature = kind == 'Creature'
        P.record('house', {npc = creature and npc or nil, name = creature and name or nil, check = name, h = h})
    end, 'house place')
end)
P:listen('TRAINER_SHOW', function() P.recordTrainer() end)
P:listen('TAXIMAP_OPENED', function()
    local npc, kind, name = FS.game.npc()
    if not (npc and kind == 'Creature') then return end
    P.record('flight', {npc = npc, name = name})
    P.flightNode(npc)
    P:after(P.READ_AFTER, function() P.flightNode(npc) end, 'flight node')            -- Q-EVT-13: a beat later too
end)
P:listen('PET_STABLE_SHOW', function()
    local npc, kind, name = FS.game.npc()
    if npc and kind == 'Creature' then P.record('stable', {npc = npc, name = name}) end
end)
P:slash('fsnothere', function() P.notHere() end)
