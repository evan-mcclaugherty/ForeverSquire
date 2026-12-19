-- ForeverSquire data plug: Trainer data (squire/spec/data-plugs.md).
-- Forever's class trainers' lessons, from WhatsTraining's Forever class files (Data/TrainingData.lua):
-- [CLASS][spell id] = {level, cost (copper, before the reputation discount), side ('A'/'H', else every side),
-- needs (spell ids learned first), talent (the talent it needs)}.
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Trainer data', {
    job = "Every class trainer's lessons on Forever: the level, the cost, the side and what comes first.",
})

local function data() return type(FS.TrainingData) == 'table' and FS.TrainingData or nil end

local function lesson(spell, row)
    return {spell = spell, level = row[1], cost = row[2], side = row[3] or nil, needs = row[4], talent = row[5]}
end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['TrainingData.lua'] end)

P:answer('classes', function()
    local out = {}
    for class in pairs(data() or {}) do out[#out + 1] = class end
    table.sort(out)
    return out
end)

P:answer('lesson', function(class, spell)
    local d = data()
    local row = d and d[class] and d[class][tonumber(spell)]
    return row and lesson(tonumber(spell), row)
end)

-- Every lesson of a class up to a level (and a side), lowest level first.
P:answer('upTo', function(class, level, side)
    local d = data()
    local list = d and d[class]
    if not list then return nil end
    local out = {}
    for spell, row in pairs(list) do
        if (row[1] or 0) <= (tonumber(level) or 0) and (not row[3] or not side or row[3] == side) then
            out[#out + 1] = lesson(spell, row)
        end
    end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.spell < b.spell end)
    return out
end)

P:answer('debug', function()
    local n = 0
    for _, list in pairs(data() or {}) do for _ in pairs(list) do n = n + 1 end end
    return {stamp = FS.dataStamps and FS.dataStamps['TrainingData.lua'], lessons = n}
end)
