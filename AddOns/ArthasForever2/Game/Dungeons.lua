-- Dungeons: Forever's dungeons and raids for Find's "Dungeons & Raids" (UI-44a; 11-18: "i like this idea of being
-- able to get to dungeons as well"; "add the raids as well"). OneForAll's list when it is loaded (another author's
-- addon: Forever's own level ranges and entrances, its new dungeons and raids, the raids' size and opening day), else
-- the classic entrances (Data/FarmData.lua's dungeons) with the classic level ranges (ours). A click leads to the
-- entrance by ROUTE-12 (Game/Find.lua F.pin).
local _, NS = ...
local G = NS.Game
local D = {}
NS.Dungeons = D

-- Columns of the panel by the dungeon's lowest level (ours).
D.BRACKETS = {{10, 19}, {20, 29}, {30, 39}, {40, 49}, {50, 60}}
-- Level colours for him (UI-44a): within its range green, up to 3 under it yellow, further under red, past it grey.
D.YELLOW_LEVELS = 3
-- Without OneForAll: the classic level ranges of Data/FarmData.lua's entrances (ours, adjustable).
D.CLASSIC_LEVELS = {
    ['Ragefire Chasm'] = {13, 18}, ['Wailing Caverns'] = {17, 24}, ['The Deadmines'] = {17, 26},
    ['Shadowfang Keep'] = {22, 30}, ['Blackfathom Deeps'] = {24, 32}, ['The Stockade'] = {24, 32},
    ['Gnomeregan'] = {29, 38}, ['Razorfen Kraul'] = {29, 38}, ['Scarlet Monastery'] = {34, 45},
    ['Razorfen Downs'] = {37, 46}, ['Uldaman'] = {41, 51}, ["Zul'Farrak"] = {42, 46}, ['Maraudon'] = {46, 55},
    ['Sunken Temple'] = {50, 56}, ['Blackrock Depths'] = {52, 60}, ['Blackrock Spire'] = {55, 60},
    ['Dire Maul'] = {55, 60}, ['Scholomance'] = {58, 60}, ['Stratholme'] = {58, 60},
}
-- An entrance inside the other faction's capital is out of reach (UI-44a).
D.CAPITAL_SIDE = {['Stormwind City'] = 'A', ['Ironforge'] = 'A', ['Darnassus'] = 'A',
    ['Orgrimmar'] = 'H', ['Undercity'] = 'H', ['Thunder Bluff'] = 'H'}

---------------------------------------------------------------------------------------------------
-- Zone names to map ids: the guide's zones, else the client's own maps by name (Forever's new zones too), read once.

local byName
local function clientMaps()
    if byName then return byName end
    byName = {}
    local roots = {947, 1414, 1415}
    for _, root in ipairs(roots) do
        local list = G.call('C_Map.GetMapChildrenInfo', root, nil, true)
        for _, m in ipairs(type(list) == 'table' and list or {}) do
            if m.name and m.mapID and not byName[m.name] then byName[m.name] = m.mapID end
        end
    end
    return byName
end

function D.mapOf(zone)
    if not zone then return nil end
    local F = NS.Farm
    local m = F and F.mapOfZone and F.mapOfZone(zone)
    if m then return m end
    if NS.Pos and NS.Pos.CAPITALS then
        for id, name in pairs(NS.Pos.CAPITALS) do if name == zone then return id end end
    end
    return clientMaps()[zone]
end
function D.forget() byName = nil; D.cache = nil end

---------------------------------------------------------------------------------------------------
-- The list: {name, short, min, max, raid, size, status, new, unverified, zone, map, x, y (0-1)}, by lowest level.

local function ofa()
    local o = rawget(_G, 'OneForAll')
    if type(o) == 'table' and type(o.DUNGEONS) == 'table' and #o.DUNGEONS > 0 then return o end
    return nil
end
function D.source() return ofa() and 'OneForAll' or 'classic' end

local function fromOfa(o)
    local out = {}
    for _, d in ipairs(o.DUNGEONS) do
        if type(d) == 'table' and d.name then
            local lo, hi = tostring(d.level or ''):match('(%d+)%s*%-%s*(%d+)')
            out[#out + 1] = {name = d.name, short = d.short, min = tonumber(lo) or tonumber(d.minLevel),
                max = tonumber(hi) or tonumber(d.maxLevel), raid = d.raid and true or nil, size = tonumber(d.size),
                status = d.raidStatus, new = d.betaNew and true or nil, unverified = d.coordsUnverified and true or nil,
                zone = d.mapZone, x = tonumber(d.mapX) and d.mapX / 100 or nil, y = tonumber(d.mapY) and d.mapY / 100 or nil}
        end
    end
    return out
end

local function fromClassic()
    local out = {}
    local data = NS.FarmData and NS.FarmData.dungeons or {}
    for _, d in pairs(data) do
        if type(d) == 'table' and d[1] then
            local lv = D.CLASSIC_LEVELS[d[1]] or {}
            out[#out + 1] = {name = d[1], min = lv[1], max = lv[2], zone = d[2],
                x = tonumber(d[3]) and d[3] / 100 or nil, y = tonumber(d[4]) and d[4] / 100 or nil}
        end
    end
    return out
end

-- Every dungeon and raid he can reach (his side's), each with its map id; sorted by lowest level, then name.
function D.list(side)
    local o = ofa()
    local sig = (o and 'ofa' or 'classic') .. ':' .. tostring(side)
    if D.cache and D.cache.sig == sig then return D.cache.list end
    local list = o and fromOfa(o) or fromClassic()
    local out = {}
    for _, d in ipairs(list) do
        local owner = D.CAPITAL_SIDE[d.zone or '']
        if not (side and owner and owner ~= side) then
            d.map = D.mapOf(d.zone)
            -- UI-44c (11-24: "make sure the find dungeon takes me to the actual dungeon"): the journal's entrance (DATA-20)
            local J = NS.DData and NS.DData.loaded() and NS.DData.entrance(d.name)
            if J then d.map, d.x, d.y, d.how, d.unverified = J.map, J.x, J.y, J.how, nil end
            if not (d.map and d.x and d.y) then d.map, d.x, d.y = nil, nil, nil end   -- no entrance known: not clickable
            out[#out + 1] = d
        end
    end
    table.sort(out, function(a, b)
        if (a.raid and 1 or 0) ~= (b.raid and 1 or 0) then return not a.raid end
        if (a.min or 99) ~= (b.min or 99) then return (a.min or 99) < (b.min or 99) end
        return a.name < b.name
    end)
    D.cache = {sig = sig, list = out}
    return out
end

-- Sections in the panel's order: a bracket's dungeons, then the raids. {{title, entries}}.
function D.sections(side)
    local list = D.list(side)
    local out, raids = {}, {}
    for _, b in ipairs(D.BRACKETS) do out[#out + 1] = {title = string.format('Levels %d–%d', b[1], b[2]), lo = b[1], hi = b[2], entries = {}} end
    for _, d in ipairs(list) do
        if d.raid then
            raids[#raids + 1] = d
        else
            local placed
            for _, s in ipairs(out) do
                if (d.min or 0) <= s.hi then s.entries[#s.entries + 1] = d; placed = true; break end
            end
            if not placed then out[#out].entries[#out[#out].entries + 1] = d end
        end
    end
    local keep = {}
    for _, s in ipairs(out) do if #s.entries > 0 then keep[#keep + 1] = s end end
    if #raids > 0 then keep[#keep + 1] = {title = 'Raids', raid = true, entries = raids} end
    return keep
end

-- DUNGEON-03: the quest ids OneForAll lists for a dungeon, {[id] = true}; none without OneForAll.
function D.questIds(name)
    local o = ofa()
    local out = {}
    for _, d in ipairs(o and o.DUNGEONS or {}) do
        if type(d) == 'table' and d.name == name then
            for _, q in ipairs(type(d.quests) == 'table' and d.quests or {}) do
                if type(q) == 'table' and tonumber(q.id) then out[tonumber(q.id)] = true end
            end
        end
    end
    return out
end
-- His fit for one (UI-44a): 'fits', 'soon' (a few levels under it), 'above', 'past' (outgrown), or nil (no range).
function D.fit(d, level)
    if not (d.min and level) then return nil end
    if level > (d.max or d.min) then return 'past' end
    if level >= d.min then return 'fits' end
    if d.min - level <= D.YELLOW_LEVELS then return 'soon' end
    return 'above'
end

-- The level range's words: "15–25", a raid's "60 · 40 players".
function D.levelText(d)
    local lv = d.min and (d.max and d.max ~= d.min and (d.min .. '–' .. d.max) or tostring(d.min)) or '?'
    if d.raid and d.size then lv = lv .. ' · ' .. d.size .. ' players' end
    return lv
end

-- The place to lead to: the entrance located, or nil when none is known.
function D.place(d)
    if not (d.map and d.x and d.y) then return nil end
    local p = {map = d.map, x = d.x, y = d.y, zone = d.zone}
    return NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(p) or p
end
