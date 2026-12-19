-- ExecTrainer: at the trainer one press learns every lesson the purse covers (TRAIN-05), from the last
-- index to the first: a lesson bought leaves its row and moves the rows under it up (Q-SPELL-06).
local _, NS = ...
local G, U, A = NS.Game, NS.U, NS.Act
local T = {recent = {}}
NS.ExecTrainer = T

T.FLOOR = 20            -- MONEY-19: copper a level that always stays in the purse (ours, adjustable)

local CATEGORIES = {available = true, unavailable = true, used = true, header = true}
-- Q-SPELL-01: the category is found by its value among the 2nd and 3rd answers.
local function service(i)
    local name, a2, a3 = G.call('GetTrainerServiceInfo', i)
    return name, (CATEGORIES[a2 or ''] and a2) or (CATEGORIES[a3 or ''] and a3) or nil
end

local function purse()
    local id = NS.store and NS.store:get('identity', A.me())
    local level = (id and id.level) or G.call('UnitLevel', 'player') or 1
    return math.max(0, A.money() - T.FLOOR * level)
end

-- The lessons a row names, or nil for "every lesson here".
local function named(row)
    local names
    for _, s in ipairs(row.steps or {}) do
        local list = s.lessons or (s.lesson and {s.lesson}) or (s.skill and {s.skill}) or {}
        for _, n in ipairs(list) do names = names or {}; names[tostring(n):lower()] = true end
    end
    return names
end
local function rowNpc(row)
    for _, s in ipairs(row.steps or {}) do
        local npc = (s.place and s.place.npc) or s.npc
        if npc then return npc end
    end
end
-- QUEST-19a: a row that lists his class's trainers is done at any of them
local function rowNpcs(row)
    for _, s in ipairs(row.steps or {}) do
        if s.place and type(s.place.npcs) == 'table' then return s.place.npcs end
    end
end

-- TRAIN-06: only the trainer the row points at (his own class trainer, the pet trainer, riding).
function T.here(row)
    if not A.up('trainer') then return false end
    local at = A.npcId('trainer')
    local list = rowNpcs(row)
    if list then
        for _, n in ipairs(list) do if n == at then return true end end
        return false
    end
    local npc = rowNpc(row)
    return npc == nil or npc == at
end

A.define{name = 'train', window = 'trainer', events = {'TRAINER_UPDATE', 'PLAYER_MONEY'}, poll = 'PLAYER_MONEY',
    timeout = 3, retries = 0,
    check = function(s)
        if not A.up('trainer') then return false, A.CLOSED.trainer end
        local n = G.call('GetNumTrainerServices')
        if type(n) ~= 'number' or n == 0 then return false, 'nothing to learn here' end
        local money, plan, short = purse(), {}, {}
        for i = n, 1, -1 do
            local name, cat = service(i)
            if name and cat == 'available' and (not s.names or s.names[name:lower()]) then
                -- one value only: Forever answers (cost, flag), and a second argument is tonumber's base
                -- (11-16: "bad argument #2 to 'tonumber' (number expected, got boolean)")
                local cost = tonumber((G.call('GetTrainerServiceCost', i))) or 0
                if cost <= money then
                    plan[#plan + 1] = {i = i, name = name, cost = cost}
                    money = money - cost
                else
                    short[#short + 1] = name
                end
            end
        end
        s.short = short
        if #plan == 0 then return false, #short > 0 and 'not enough gold' or 'nothing to learn here' end
        s.plan, s.before = plan, A.money()
        return true
    end,
    act = function(s) for _, l in ipairs(s.plan) do G.call('BuyTrainerService', l.i) end end,
    confirm = function(s, event)
        if event == 'TRAINER_UPDATE' or A.money() < s.before then return true end
    end,
    after = function(s, result) if result == 'done' then T.learned(s) end end,
    say = function(_, why) return 'Nothing was learned (' .. why .. ').' end,
}

-- TRAIN-07, Q-SPELL-04: a lesson learned marks the record at once; the trainer is read again 0.5 s later
-- (Q-SPELL-06), and the chat says what is left (TRAIN-11).
function T.learned(s)
    local names, cost = {}, 0
    for _, l in ipairs(s.plan) do
        names[#names + 1] = l.name
        cost = cost + l.cost
        T.recent[l.name] = G.now()          -- Q-SPELL-04: for 60 s this beats a trainer list that lags
    end
    A.say('Learned ' .. table.concat(names, ', ') .. (cost > 0 and (' for ' .. U.money(cost)) or '') .. '.')
    if #s.short > 0 then A.say('Still to learn, when the gold is there: ' .. table.concat(s.short, ', ') .. '.') end
    local store, me = NS.store, A.me()
    if store then
        local spells = U.copy(store:get('spells', me) or {})
        spells.known = spells.known or {}
        for _, n in ipairs(names) do spells.known[n] = true end
        store:set('spells', me, spells)
        local tr = store:get('training', me)
        if tr and tr.npc == A.npcId('trainer') then
            local learned, left = {}, {}
            for _, l in ipairs(s.plan) do learned[l.name] = true end
            tr = U.copy(tr)
            for _, sv in ipairs(tr.services or {}) do
                if not (learned[sv.name] and sv.category == 'available') then left[#left + 1] = sv end
            end
            tr.services = left
            store:set('training', me, tr)
        end
    end
    if NS.Readers and NS.Readers.soon then NS.Readers.soon('trainer', 0.5) end
end

local TRAIN = {defs = {'train'},
    label = function(row) return row.title, 'ready' end,
    press = function(row)
        if not T.here(row) then return 'away', 'Go to ' .. tostring(row.placeName or 'your trainer') end
        local names = named(row)
        -- A profession trainer lists recipes nobody planned: there only the lessons a row names.
        if not names and G.call('IsTradeskillTrainer') then return 'nothing', 'Nothing planned to learn here' end
        local res, why = NS.Exec.press('train', {names = names})
        if res == 'skip' then
            if why == 'not enough gold' then A.say('Not enough gold to learn anything here yet.')
            elseif why == 'nothing to learn here' and (G.call('GetNumTrainerServices') or 0) == 0
                    and NS.Readers and NS.Readers.guideProfession and NS.Readers.guideProfession(A.npcId('trainer')) then
                NS.Readers.trainerShown(A.npcId('trainer'), G.call('UnitName', 'npc'), 0)   -- DATA-13a
            elseif why == 'nothing to learn here' then A.say('Nothing left to learn here.') end
        end
        return res, why
    end,
}
A.kind('train', TRAIN)
A.kind('weapon-skill', TRAIN)        -- SKILL-03: "Learn X" at a weapon master, only the lesson it names
