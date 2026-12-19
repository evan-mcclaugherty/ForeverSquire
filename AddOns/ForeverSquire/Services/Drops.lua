-- ForeverSquire service: Mob drops (squire/spec/farming.md).
-- Killing for gold and for what the plans need: the mobs of his level band and what they drop (the Drops plug: pfQuest's
-- Classic chances, else QuestieDB's droppers), at his own kill pace once Pace has measured it. For Farming it answers
-- the mob spots for gold (`farmSpots`, FARM-02, 07, 08, 09) and where an item drops (`farmWhere`, FARM-11, 12, 14, 24).
-- Ported from ArthasForever2's Rules/Farm.lua (F.estimates, F.where), with its rule ids.
local _, FS = ...
local D = FS.module('Mob drops', {
    job = 'Which mobs to kill for gold or for what the plans need, and how fast they give it.',
})

D.LEVEL_BELOW, D.LEVEL_ABOVE = 4, 0     -- FARM-08: from 4 under his level to his own
D.TOO_HIGH = 2                          -- a need's mob more than 2 over is listed last (ours)
D.PACE_AT, D.PACE_LOW = 40, 30          -- seconds a kill takes at his level and 4 under, until Pace has measured it (ours)
D.ELITE_PACE = 2.5                      -- an elite takes this many times as long (ours)
D.RESPAWN = 300                         -- seconds a mob takes to come back when the data does not say (ours)
D.MIN_CHANCE = 2                        -- FARM-02: chances of 2% and up

-- His seconds a kill: Pace's measured cycle (kill to kill, out in the field), else ArthasForever2's guess: 40 s at his
-- level, 30 at 4 under; never quicker than the mobs come back.
local function pace(level, lo, hi, spawns, respawn, elite)
    local cycle = FS.ask('Pace', 'cycle')
    local p
    if type(cycle) == 'number' and cycle > 0 then
        p = cycle
    else
        local under = math.max(0, math.min(4, level - (lo + hi) / 2))
        p = D.PACE_AT - (D.PACE_AT - D.PACE_LOW) * under / 4
    end
    if elite then p = p * D.ELITE_PACE end
    return math.max(p, (respawn or D.RESPAWN) / math.max(1, spawns or 1))
end

local function copperAnHour(item, units)
    local v = FS.ask('Farming', 'perHour', tostring(item), units)
    if v then return v end
    local it = FS.ask('Item data', 'item', tonumber(item))
    return units * (it and it.sellPrice or 0)
end

-- `farmSpots (key, who)`: FARM-02, FARM-07, FARM-08, FARM-09: mobs in his range on his side's zones, at his pace, each
-- worth its drops at their chances.
D:answer('farmSpots', function(key, who)
    who = who or {level = FS.game.level() or 1, keepOut = {}}
    local level = who.level or 1
    local out = {}
    for _, u in ipairs(FS.ask('Drops', 'units', level - D.LEVEL_BELOW, level + D.LEVEL_ABOVE) or {}) do
        if u.map and u.zone and not (who.keepOut and who.keepOut[u.area]) then
            local kills = 3600 / pace(level, u.l1, u.l2, u.spawns, u.respawn)
            local total, best, bestV = 0, nil, 0
            local d = u.drops or {}
            for i = 1, #d - 1, 2 do
                if (d[i + 1] or 0) >= D.MIN_CHANCE then
                    local v = copperAnHour(d[i], kills * d[i + 1] / 100)
                    total = total + v
                    if v > bestV then best, bestV = tostring(d[i]), v end
                end
            end
            if total > 0 then
                out[#out + 1] = {key = 'mob:' .. u.npc .. ':' .. u.zone, kind = 'mob', npc = u.npc, name = u.name, zone = u.zone,
                                 level = u.l2, place = {map = u.map, x = u.x, y = u.y}, perHour = total, best = best}
            end
        end
    end
    return out
end)

-- `farmWhere (item, count, key, who)`: the mobs that drop it (an elite said so, a dungeon by its entrance), units an hour
-- at his pace; mobs more than 2 over his level and the other side's lands go last (Farming sorts).
D:answer('farmWhere', function(item, count, key, who)
    who = who or {level = FS.game.level() or 1, keepOut = {}}
    local level = who.level or 1
    local out = {}
    for _, s in ipairs(FS.ask('Drops', 'droppers', tonumber(item)) or {}) do
        if s.kind == 'm' and s.map and s.zone then
            local lo, hi = s.l1 or level, s.l2 or s.l1 or level
            local chance = s.chance
            local perHour = chance and 3600 / pace(level, lo, hi, s.spawns, nil, s.elite) * chance / 100 or nil
            if perHour and perHour > 0 then
                local text = string.format('Kill %s%s (%d%s) in %s', s.elite and 'elite ' or '', tostring(s.name), lo,
                    hi ~= lo and ('-' .. hi) or '', s.zone)
                local area
                for a in pairs(who.keepOut or {}) do
                    local z = FS.ask('Drops', 'zone', a)
                    if z and z.name == s.zone then area = a end
                end
                out[#out + 1] = {text = text, kind = 'mob', name = s.name, zone = s.zone, level = hi, target = s.name,
                                 place = s.x and {map = s.map, x = s.x, y = s.y} or nil, perHour = perHour,
                                 elite = s.elite or nil, far = area ~= nil or nil, tooHigh = lo > level + D.TOO_HIGH or nil}
            end
        end
    end
    return out
end)

D:answer('debug', function()
    local level = FS.game.level() or 1
    local band = FS.ask('Drops', 'units', level - D.LEVEL_BELOW, level + D.LEVEL_ABOVE) or {}
    return {level = level, mobs = #band, cycle = FS.ask('Pace', 'cycle')}
end)
