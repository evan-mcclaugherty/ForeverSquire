-- ForeverSquire data plug: Drops (squire/spec/data-plugs.md).
-- Who drops an item and how often: pfQuest's Classic drop chances (Data/FarmData.lua: sources [item] = {{kind "m" mob,
-- "h" herb, "n" ore, "o" object, name, min level, max level, zone n, x, y, chance %, spawns, elite 1/0}}; units [npc]
-- = {name, min, max, zone n, spawns, x, y, respawn, {item, chance, ...}}; zones = {{name, uiMap}}), else QuestieDB's
-- droppers, which carry no chance. Classic data, not Forever's: a chance is a starting guess the farm measurements
-- replace (FARM-03).
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Drops', {
    job = "Who drops an item and how often: pfQuest's Classic chances, else QuestieDB's droppers.",
})

local function data() return type(FS.FarmData) == 'table' and FS.FarmData or nil end

-- FarmData's zones are area ids with {name, lowest mob level, top mob level}; the uiMap comes from QuestieDB's area
-- (step 12: z[2] was read as the map, but it is a level).
local function zone(n)
    local z = data() and data().zones and data().zones[tonumber(n)]
    if not z then return nil end
    local q = FS.ask('Quest data', 'zone', tonumber(n))
    return {name = z[1], map = q and q.map or nil, l1 = z[2], l2 = z[3]}
end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['FarmData.lua'] end)
P:answer('zone', zone)

P:answer('droppers', function(item)
    local d = data()
    local src = d and d.sources and d.sources[tonumber(item)]
    if src then
        local out = {}
        for _, s in ipairs(src) do
            local z = zone(s[5])
            out[#out + 1] = {kind = s[1], name = s[2], l1 = s[3], l2 = s[4], map = z and z.map, zone = z and z.name,
                             x = s[6], y = s[7], chance = s[8], spawns = s[9], elite = s[10] == 1, from = 'pfQuest'}
        end
        return out
    end
    local ids = FS.ask('Quest data', 'droppers', item)
    if not ids or #ids == 0 then return nil end
    local out = {}
    for _, m in ipairs(ids) do
        local mob = FS.ask('Quest data', 'mob', m)
        out[#out + 1] = {kind = 'm', npc = m, name = mob and mob.n, l1 = mob and mob.l1, l2 = mob and mob.l2, from = 'QuestieDB'}
    end
    return out
end)

P:answer('unit', function(npc)
    local u = data() and data().units and data().units[tonumber(npc)]
    if not u then return nil end
    local z = zone(u[4])
    return {name = u[1], l1 = u[2], l2 = u[3], map = z and z.map, zone = z and z.name, spawns = u[5], x = u[6], y = u[7],
            respawn = u[8], drops = u[9]}
end)

-- Step 12 (Farming, Mob drops, Gathering): the mobs of a level band, and the herb and ore nodes by name.
-- units(lo, hi): every mob whose levels lie within lo..hi: {npc, name, l1, l2, area, zone, map, spawns, x, y, respawn,
-- drops = {item, chance %, ...}}.
P:answer('units', function(lo, hi)
    local d = data()
    if not (d and d.units) then return nil end
    lo, hi = tonumber(lo) or 0, tonumber(hi) or 999
    local ids = {}
    for npc, u in pairs(d.units) do if (u[2] or 0) >= lo and (u[3] or 0) <= hi then ids[#ids + 1] = npc end end
    table.sort(ids)
    local out = {}
    for _, npc in ipairs(ids) do
        local u = d.units[npc]
        local z = zone(u[4])
        out[#out + 1] = {npc = npc, name = u[1], l1 = u[2], l2 = u[3], area = u[4], zone = z and z.name, map = z and z.map,
                         spawns = u[5], x = u[6], y = u[7], respawn = u[8], drops = u[9]}
    end
    return out
end)

-- A herb or ore node by its name (the object ids of one name merged): {name, kind 'herb'|'mine', skill, spots =
-- {{area, count, x, y}}, drops = {item, chance %, ...}}.
local nodesByName
local function nodes()
    if nodesByName then return nodesByName end
    local d = data()
    if not (d and d.nodes) then return nil end
    nodesByName = {}
    local ids = {}
    for id in pairs(d.nodes) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local n = d.nodes[id]
        local e = nodesByName[n[1]]
        if not e then
            e = {name = n[1], kind = n[2], skill = n[3], spots = {}, drops = n[5] or {}}
            nodesByName[n[1]] = e
        end
        local s = n[4] or {}
        for i = 1, #s - 3, 4 do e.spots[#e.spots + 1] = {area = s[i], count = s[i + 1], x = s[i + 2], y = s[i + 3]} end
    end
    return nodesByName
end
P:answer('node', function(name) local all = nodes(); return all and all[name] or nil end)
P:answer('nodes', function()
    local all = nodes()
    if not all then return nil end
    local out = {}
    for _, e in pairs(all) do out[#out + 1] = e end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end)

-- FARM-26 (the Farming chain's): the fishing pools pfQuest's objects hold, by the names the game gives them ("Oily
-- Blackmouth School", "Stonescale Eel Swarm", "Floating Wreckage" ...): {{name, area, zone, map, x, y, spawns, items =
-- {item, chance %, ...}}}, one a pool name and zone. Read once.
P.POOL_NAMES = {'School$', '^School of ', 'Swarm$', '^Floating Wreckage$', '^Floating Debris$', '^Oil Spill$',
                '^Patch of Elemental Water$'}
local pools
P:answer('pools', function()
    if pools then return pools end
    local d = data()
    if not (d and d.sources) then return nil end
    local by, list = {}, {}
    local items = {}
    for item in pairs(d.sources) do items[#items + 1] = item end
    table.sort(items)
    for _, item in ipairs(items) do
        for _, s in ipairs(d.sources[item]) do
            local isPool = false
            if s[1] == 'o' then for _, pat in ipairs(P.POOL_NAMES) do if tostring(s[2]):find(pat) then isPool = true end end end
            if isPool then
                local k = s[2] .. '|' .. tostring(s[5])
                local e = by[k]
                if not e then
                    local z = zone(s[5])
                    e = {name = s[2], area = s[5], zone = z and z.name, map = z and z.map, x = s[6], y = s[7], spawns = s[9],
                         items = {}}
                    by[k] = e
                    list[#list + 1] = e
                end
                e.items[#e.items + 1] = item
                e.items[#e.items + 1] = s[8]
            end
        end
    end
    pools = list
    return pools
end)

P:answer('debug', function()
    local n = 0
    for _ in pairs(data() and data().sources or {}) do n = n + 1 end
    return {stamp = FS.dataStamps and FS.dataStamps['FarmData.lua'], items = n}
end)
