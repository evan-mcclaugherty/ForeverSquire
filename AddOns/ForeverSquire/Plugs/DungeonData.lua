-- ForeverSquire data plug: Dungeon data (squire/spec/data-plugs.md).
-- Exehn's ForeverDungeonJournal, read with the quest data (Data/DungeonData.lua): dungeons [name] = {lo, hi, loc, area,
-- map, ent = {uiMap, x, y, detail}, bosses = {{name, npc, rare, {aliases}}}, quests = {{id, l, r, side, cls, name, pick,
-- turn, item, obj, out}}}; order (the journal's); chains [quest] = {steps first, in order}; starts [quest] = {uiMap, x, y};
-- ids [instance id] = name.
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Dungeon data', {
    job = "Forever's dungeons from its own journal: levels, entrances, bosses, quests and the chains before them.",
})

local function data() return type(FS.DungeonData) == 'table' and FS.DungeonData or nil end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['DungeonData.lua'] end)
P:answer('names', function() local d = data(); return d and d.order end)
P:answer('dungeon', function(name) local d = data(); return d and d.dungeons and d.dungeons[name] end)
P:answer('byInstance', function(id) local d = data(); return d and d.ids and d.ids[tonumber(id)] end)
P:answer('chain', function(quest) local d = data(); return d and d.chains and d.chains[tonumber(quest)] end)
P:answer('start', function(quest) local d = data(); return d and d.starts and d.starts[tonumber(quest)] end)
P:answer('questsOf', function(name)
    local dn = data() and data().dungeons and data().dungeons[name]
    return dn and dn.quests
end)
P:answer('entrance', function(name)
    local dn = data() and data().dungeons and data().dungeons[name]
    return dn and dn.ent
end)
-- Find: a dungeon by name, its entrance as the place (the journal's, DATA-20).
P:answer('find', function(words)
    local d = data()
    local out = {}
    for _, name in ipairs(d and d.order or {}) do
        local dn = d.dungeons[name]
        local ent = dn and dn.ent
        if name:lower():find(words, 1, true) and ent and ent[1] then
            out[#out + 1] = {kind = 'dungeon', name = name, words = name .. ' (' .. dn.lo .. '-' .. dn.hi .. ')', from = 'journal',
                             place = {map = ent[1], x = ent[2], y = ent[3], name = name .. ' entrance'}}
        end
    end
    return out
end)

P:answer('debug', function()
    local d = data()
    return {stamp = FS.dataStamps and FS.dataStamps['DungeonData.lua'], dungeons = d and d.order and #d.order or 0}
end)
