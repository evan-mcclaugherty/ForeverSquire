-- Train: class training, hunter pet training and riding (RULES.md TRAIN-01..13; MONEY-02, MONEY-20).
--   * The trainer's list as last read (the `training` fact) is judged here: only this character's own
--     class trainer may change its class record (TRAIN-06, Q-SPELL-05); a pet trainer's list is the
--     hunter's pet record (TRAIN-12); weapon masters and riding trainers change neither. The records
--     are kept apart in `trainRecord`, so a weapon master read after the class trainer loses nothing.
--   * What is owed: what the record lists between the level it was read at and the level now
--     (TRAIN-08: what it no longer lists was learned), what the visit left that it could not pay for
--     (TRAIN-09, Q-SPELL-16), and up to 2 levels past the record, guessed (TRAIN-10). Never read: owes
--     nothing (TRAIN-10), except a hunter's pet, whose list then comes from the guide from level 10.
--   * The row: "Train level N spells" at the nearest class trainer, a stop like any other (TRAIN-04);
--     short of gold, a greyed "Save for your level N spells" (TRAIN-02, MONEY-20). Out of town it folds
--     into "Next city" (TRAIN-03). Riding at 40 and 60 (TRAIN-13).
-- At the trainer the press is the actions' (TRAIN-05, TRAIN-11); profession trainers are step D's
-- (TRAIN-14).
-- UI-12 (the reminders: equip, buy for later, save gold): "Put on X" is the gear rules' (GEAR-03, Rules/Gear.lua;
-- the equip row, Core/Errands.lua), "Buy X to wear at N" getting ahead (GEAR-22, GEAR-23, MONEY-17), and saving
-- gold is here: what is due now and short ("Save for your level N spells", TRAIN-02), and what comes within 2
-- levels, held as gold (MONEY-09, below).
-- OTHER-08 (flight paths): "Learn the flight path here" in a town whose flight master's path this character has
-- not learned (below; the taxi map's read is Game/Find.lua's).
local _, NS = ...
local U = NS.U
local T = {}
NS.Train = T

-- The class, pet and riding records of a character, each the last list read at that kind of trainer:
-- {class = rec, pet = rec, riding = rec}, rec = {npc, name, level, money, at, services}. `money` is
-- the purse when the record was taken (TRAIN-09 asks what the visit could pay for).
NS.Store.KINDS.trainRecord = 'character'
-- OTHER-08: the flight paths this character knows, {known = {[node name] = true}}, from the taxi map's reads
-- (Game/Find.lua); never read: nil (unknown, so nothing is said).
NS.Store.KINDS.flights = 'character'

T.GUESS_LEVELS = 2          -- TRAIN-10: guessed up to 2 levels past the record (ours, adjustable)
T.PET_FROM = 10             -- TRAIN-12, Q-SPELL-12: a hunter has a pet from level 10
-- TRAIN-13: apprentice at 40 for 100g, journeyman at 60 for 1000g (Q-SPELL-15: the trainer's price
-- when read, the racial mount comes with it).
T.RIDING = {
    {level = 40, rank = 75, cost = 100 * 10000, name = 'Apprentice Riding'},
    {level = 60, rank = 150, cost = 1000 * 10000, name = 'Journeyman Riding'},
}
-- The racial riding trainers (Classic; the guide has none): race token, npc, name, where.
T.RIDING_TRAINERS = {
    Human = {4732, 'Randal Hunter', 'Eastvale Logging Camp, Elwynn Forest'},
    Dwarf = {4772, 'Ultham Ironhorn', 'Amberstill Ranch, Dun Morogh'},
    Gnome = {7954, 'Binjy Featherwhistle', 'Amberstill Ranch, Dun Morogh'},
    NightElf = {4753, 'Jartsam', 'Darnassus'},
    Orc = {4752, 'Kildar', 'Orgrimmar'},
    Troll = {7953, "Xar'Ti", "Sen'jin Village, Durotar"},
    Tauren = {3690, 'Kar Stormsinger', 'Bloodhoof Village, Mulgore'},
    Scourge = {4773, 'Velma Warnam', 'Brill, Tirisfal Glades'},
}
-- A hunter's pet skills, bought at a pet trainer (Q-SPELL-05).
T.PET_SKILLS = {Growl = true, ['Great Stamina'] = true, ['Natural Armor'] = true, ['Arcane Resistance'] = true,
    ['Fire Resistance'] = true, ['Frost Resistance'] = true, ['Nature Resistance'] = true, ['Shadow Resistance'] = true}

local function isRiding(s) return tostring(s.name or ''):find('Riding', 1, true) ~= nil end
local function isPet(s) return T.PET_SKILLS[tostring(s.name or '')] == true end
local function isClass(s) return not isRiding(s) and not isPet(s) end

---------------------------------------------------------------------------------------------------
-- Which trainer a list came from (Q-SPELL-05): the guide's word for the npc; else a spell of level 2
-- or more that is no pet skill or riding is the class trainer's (another class's refuses,
-- Q-UNSURE-14); only pet skills is a pet trainer; riding is a riding trainer; anything else (a weapon
-- master's skills at level 0) is none of them.
-- TRAIN-06a (11-24: Polearms at Woo Ping, the weapon master, taught at level 20 and read as his druid trainer's list):
-- QuestieDB's title for the NPC decides first: "Weapon Master" or another class's trainer is never his class trainer's.
T.PORTAL_TITLE = 'Portal Trainer'                                               -- TRAIN-06b, TRAIN-16
function T.isPortal(npc) return T.titleOf(npc) == T.PORTAL_TITLE end
function T.titleOf(npc)
    local D = NS.QuestieData
    local q = D and D.npcs and D.npcs[tonumber(npc) or -1]
    return type(q) == 'table' and q[2] or nil
end
function T.titleKind(title, class)
    title = tostring(title or '')
    if title == 'Weapon Master' or title == T.PORTAL_TITLE then return 'other' end          -- TRAIN-06b
    local cls = class and (tostring(class):sub(1, 1) .. tostring(class):sub(2):lower()) or nil
    if title:find(' Trainer$') then
        if cls and title == cls .. ' Trainer' then return 'class' end
        if title == 'Pet Trainer' then return 'pet' end
        local any = title:match('^(%a+) Trainer$')
        local CLASSES = {Warrior = 1, Paladin = 1, Hunter = 1, Rogue = 1, Priest = 1, Shaman = 1, Mage = 1, Warlock = 1, Druid = 1}
        if any and CLASSES[any] then return 'other' end                -- another class's trainer
    end
    return nil
end
function T.kindOf(guide, services, class, title)
    local byTitle = T.titleKind(title, class)
    if byTitle then return byTitle end
    if type(guide) == 'table' and type(guide[1]) == 'string' then
        if guide[1] == 'class:' .. tostring(class) then return 'class' end
        if guide[1] == 'pet' then return 'pet' end
        return 'other'
    end
    local pet, riding = false, false
    for _, s in ipairs(services or {}) do
        if isRiding(s) then riding = true
        elseif isPet(s) then pet = true
        elseif (tonumber(s.level) or 0) >= 2 then return 'class' end
    end
    if pet then return 'pet' end
    if riding then return 'riding' end
    return 'other'
end

-- Keep each kind of trainer's list apart (TRAIN-06). Runs on the store whenever `training` changes,
-- stamping the purse at that read (TRAIN-09). Pure: the store only, no game.
function T.sync(store)
    local refs = store.refs and store.refs['guide.trainers']
    for _, char in ipairs(store:view():keys('training')) do
        local tr, rec = store:get('training', char)
        local id = store:get('identity', char) or {}
        if type(tr) == 'table' then
            local kind = T.kindOf(refs and refs.data[tr.npc], tr.services, id.class, T.titleOf(tr.npc))
            if kind == 'pet' and id.class ~= 'HUNTER' then kind = 'other' end       -- TRAIN-12: hunters only
            local old = store:get('trainRecord', char) or {}
            -- TRAIN-06a: a class record taken from a weapon master's or another class's list is dropped
            -- TRAIN-06b (11-27, Sparkwright's record was Milstaff Stormeye's Teleport: Ironforge): rebuilt from his newest
            -- read at a trainer of his own class
            if old.class and T.titleKind(T.titleOf(old.class.npc), id.class) == 'other' then
                local fixed = U.copy(old)
                fixed.class = T.lastClassRead(store, char, id.class, refs)
                store:set('trainRecord', char, fixed)
                old = fixed
            end
            -- TRAIN-16: every lesson a portal trainer lists is remembered for it
            if T.isPortal(tr.npc) then T.notePortal(store, tr) end
            -- TRAIN-10a (11-19, Ashgrove at 19 at Eldrun Stormbreaker, whose window showed nothing to learn, told to
            -- "Train level 19 spells"): an empty list read at his class trainer is that trainer's: nothing left
            if kind == 'other' and #(tr.services or {}) == 0 and old.class and old.class.npc == tr.npc then kind = 'class' end
            if kind ~= 'other' then
                local was = old[kind]
                if not (was and was.npc == tr.npc and was.level == tr.level and U.deepEqual(was.services, tr.services)) then
                    local new = U.copy(old)
                    new[kind] = {npc = tr.npc, name = tr.name, level = tr.level, money = id.money,
                        at = rec and rec.at, services = U.copy(tr.services), base = T.base(was),
                        ahead = #(tr.services or {}) == 0 and T.ahead(was, tr.level) or nil}
                    store:set('trainRecord', char, new)
                end
            end
        end
    end
end

-- TRAIN-06b: the class record his newest read at a trainer of his own class gives (its trainer's list as it stands).
function T.lastClassRead(store, char, class, refs)
    local reads = store:get('trainerReads', char)
    local best
    for _, r in ipairs(type(reads) == 'table' and reads or {}) do
        local npc = type(r) == 'table' and r.npc
        local f = npc and store:get('trainer', npc)
        if type(f) == 'table' and type(f.services) == 'table' and #f.services > 0
            and (not best or (r.at or 0) > (best.r.at or 0))
            and T.kindOf(refs and refs.data[npc], f.services, class, T.titleOf(npc)) == 'class' then
            best = {r = r, f = f, npc = npc}
        end
    end
    if not best then return nil end
    return {npc = best.npc, name = best.f.name, level = best.r.level, at = best.r.at, services = U.copy(best.f.services)}
end

-- TRAIN-16: what each portal trainer was seen to teach, {name, lessons = {[spell] = {level, cost}}}, kept after he
-- learns it (the trainer's list then leaves it out).
NS.Store.KINDS.portalLessons = 'npc id'
function T.notePortal(store, tr)
    local old = store:get('portalLessons', tr.npc) or {}
    local new = U.copy(old)
    new.name = tr.name or new.name
    new.lessons = new.lessons or {}
    local changed = old.name ~= new.name
    for _, s in ipairs(tr.services or {}) do
        local was = s.name and new.lessons[s.name]
        if s.name and not (was and was.level == tonumber(s.level) and was.cost == tonumber(s.cost)) then
            new.lessons[s.name] = {level = tonumber(s.level), cost = tonumber(s.cost)}
            changed = true
        end
    end
    if changed then store:set('portalLessons', tr.npc, new) end
end

function T.watch(store)
    store:onChange(function(kind) if kind == 'training' then pcall(T.sync, store) end end)
    pcall(T.sync, store)
end
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, T.watch)

-- This character's record of one kind: the kept one, else the last list read when it is of that kind.
function T.record(ctx, kind)
    local r = ctx:mine('trainRecord')
    if r and r[kind] then return r[kind] end
    local tr = ctx:mine('training')
    if type(tr) ~= 'table' then return nil end
    local k = T.kindOf(ctx:ref('guide.trainers', tr.npc), tr.services, ctx:class(), T.titleOf(tr.npc))   -- TRAIN-06a
    if k == kind then return tr end
end

-- TRAIN-10c (11-20, Sparkwright at 12: his mage trainer's list read empty at 11, and the guess for level 12 was priced
-- from the list before's level 60 spells, 36g scaled down to 7g 20s, which held all his gold): an empty read keeps the
-- list before's spells above its level, as listed (their real costs, `ahead`); a guess is priced only from a level at or
-- below the levels it guesses. A record with neither (its list before kept only a level above) owes the trainer a
-- visit at the levels it teaches at, its cost not known: a stop, no gold held.
function T.ahead(was, level)
    if type(was) ~= 'table' then return nil end
    local out, seen = {}, {}
    for _, list in ipairs({was.services or {}, was.ahead or {}}) do
        for _, s in ipairs(list) do
            local lv = tonumber(s.level) or 0
            local k = tostring(s.name) .. '|' .. lv
            if lv > (tonumber(level) or 0) and s.category ~= 'used' and not seen[k] then
                seen[k] = true
                out[#out + 1] = {name = s.name, cost = s.cost, level = lv, category = 'unavailable'}
            end
        end
    end
    return #out > 0 and out or nil
end

-- A record's spells: its list, then what an empty read kept from the list before (TRAIN-10c), above its level.
local function listOf(rec)
    if type(rec.ahead) ~= 'table' or #rec.ahead == 0 then return rec.services or {} end
    local read = tonumber(rec.level) or 0
    local out = U.copy(rec.services or {})
    for _, s in ipairs(rec.ahead) do
        if (tonumber(s.level) or 0) > read then out[#out + 1] = s end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- What a record says is owed at `level` (TRAIN-08..10). `keep` picks the services that count; `purse`
-- stands in for the purse at the read when the record has none. {cost, level, names, guessed, unknown}: `unknown`,
-- the levels owed a visit whose cost is not known (TRAIN-10c).
function T.owed(rec, level, keep, purse, learned, data)
    local read = tonumber(rec.level) or 0
    local top, left, leftList, newList = read, 0, {}, {}
    for _, s in ipairs(listOf(rec)) do
        local lv = tonumber(s.level) or 0
        if lv >= 1 and s.category ~= 'used' and keep(s) then
            if lv > top then top = lv end
            if learned and learned(s) then                                   -- TRAIN-07a: his spellbook has it
            elseif lv <= read then
                -- TRAIN-09: still listed at the read; only an available one could have been bought
                if s.category == 'available' then left = left + (s.cost or 0); leftList[#leftList + 1] = s end
            elseif lv <= level then
                newList[#newList + 1] = s
            end
        end
    end
    local due = {cost = 0, level = 0, names = {}, guessed = 0}
    local function add(s)
        due.cost = due.cost + (s.cost or 0)
        if (s.level or 0) > due.level then due.level = s.level end
        due.names[#due.names + 1] = s.name
    end
    -- TRAIN-09, Q-SPELL-16: the visit cleared its level, unless what it left was more than it had.
    if left > (rec.money or purse or 0) then for _, s in ipairs(leftList) do add(s) end end
    for _, s in ipairs(newList) do add(s) end
    -- TRAIN-10 (11-27: "5. yes"): past what the record lists, Forever's trainer data (TRAIN-17): each lesson of his
    -- class at a level past the record's top, up to this level, that his spell book lacks and can take
    if level > top and top > 0 and data then
        for _, s in ipairs(T.dataLessons(data, top, level)) do add(s) end
    -- Without it, up to 2 levels guessed: the dearest spell at its last
    -- level, rising with the level (old Gold.lua priceAt). TRAIN-10a: priced from the list before when this read listed
    -- nothing, and only on the levels the trainer teaches at (every spell it listed at an even level: even levels only).
    elseif level > top and top > 0 then
        local b = T.base(rec, keep)
        if b then
            for l = top + 1, math.min(level, top + T.GUESS_LEVELS) do
                if not (b.even and l % 2 == 1) then
                    if b.level <= l then
                        local c = math.floor(b.cost * l / b.level + 0.5)
                        due.cost, due.guessed = due.cost + c, due.guessed + c
                    else
                        due.unknown = due.unknown or {}                      -- TRAIN-10c
                        due.unknown[#due.unknown + 1] = l
                    end
                    if l > due.level then due.level = l end
                end
            end
        end
    end
    return due
end

-- TRAIN-10, TRAIN-17 (11-27: "5. yes" to Forever's trainer data instead of guesses): his class's lessons from the data,
-- with what his spell book was read to lack ({[id] = name}) and the spells they need first that it has ({[id] = true});
-- nil without the data or before his spell book was read with it.
function T.data(ctx)
    local cls = ctx:class()
    local rows = NS.TrainingData and cls and NS.TrainingData[cls]
    local sp = ctx:mine('spells')
    if type(rows) ~= 'table' or type(sp) ~= 'table' or type(sp.lessons) ~= 'table' then return nil end
    return {rows = rows, lessons = sp.lessons, have = type(sp.lessonsHave) == 'table' and sp.lessonsHave or {}}
end
-- The lessons taught past level `from` up to `to` that he lacks: each one's earlier rank or the spell it needs known or
-- learned with it (at or under `to`); one that needs a talent only once its earlier rank is known. {name, cost, level}
function T.dataLessons(data, from, to)
    local ok = {}
    local function can(id, depth)
        if ok[id] ~= nil then return ok[id] end
        if depth > 20 then return false end
        local row = data.rows[id]
        local res = type(row) == 'table'
        if res then
            local needs = type(row[4]) == 'table' and row[4] or nil
            if row[5] and not needs then res = false end                        -- a talent's own: never a lesson
            for _, n in ipairs(needs or {}) do
                if not data.have[n] then
                    local nr = data.rows[n]
                    if not (data.lessons[n] and type(nr) == 'table' and nr[1] <= to and can(n, depth + 1)) then
                        res = false
                    end
                end
            end
        end
        ok[id] = res
        return res
    end
    local out = {}
    for id, name in pairs(data.lessons) do
        local row = data.rows[tonumber(id) or id]
        if type(row) == 'table' and not row[3] and row[1] > from and row[1] <= to and can(tonumber(id) or id, 0) then
            out[#out + 1] = {name = name, cost = row[2] or 0, level = row[1]}
        end
    end
    table.sort(out, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

-- TRAIN-07a (11-25, Idlewood: "you missed when i learned those last two spells"): the spellbook decides. The levels each
-- lesson of his class is taught at (its ranks in order), from his record and every class trainer of his read.
function T.rankLevels(ctx, rec)
    local out = {}
    local function addList(list)
        for _, s in ipairs(list or {}) do
            local lv = tonumber(s.level) or 0
            if s.name and lv > 0 then
                out[s.name] = out[s.name] or {}
                out[s.name][lv] = true
            end
        end
    end
    addList(listOf(rec))
    local class = ctx:class()
    for _, npc in ipairs(ctx.view:keys('trainer')) do
        local f = ctx.view:get('trainer', npc)
        if type(f) == 'table' and not f.tradeskill
            and T.kindOf(ctx:ref('guide.trainers', npc), f.services, class, T.titleOf(npc)) == 'class' then
            addList(f.services)
        end
    end
    return out
end
-- The rank a lesson teaches: its place by level among the lessons of its name (nil: not known).
function T.rankAt(levels, name, level)
    local t = levels and levels[name]
    if not t then return nil end
    local n = 0
    for lv in pairs(t) do if lv <= level then n = n + 1 end end
    return n > 0 and n or nil
end
-- Whether the book (the 'spells' read: known, ranks) has the lesson.
function T.inBook(book, levels, s)
    if type(book) ~= 'table' or type(book.known) ~= 'table' or not (s and s.name) or not book.known[s.name] then return false end
    local have = type(book.ranks) == 'table' and tonumber(book.ranks[s.name]) or nil
    if not have then return true end                                    -- shown without ranks: one version only
    local r = T.rankAt(levels, s.name, tonumber(s.level) or 0)
    return r ~= nil and have >= r
end

-- TRAIN-10a: what a guess is priced from: the dearest spell at the record's top listed level, and whether every spell it
-- listed sat at an even level ({level, cost, even}); else the record's own base (carried from the list before an empty
-- read); nil when neither.
function T.base(rec, keep)
    if type(rec) ~= 'table' then return nil end
    local top, cost, even, any = 0, 0, true, false
    for _, s in ipairs(listOf(rec)) do
        local lv = tonumber(s.level) or 0
        if lv >= 2 and s.category ~= 'used' and (not keep or keep(s)) then
            any = true
            if lv % 2 == 1 then even = false end
            if lv > top then top, cost = lv, 0 end
            -- TRAIN-10b (11-19, Ashgrove at 20: level 20 guessed at 13s 33c, one spell, while level 18 had four at 12s):
            -- a level's guess is every spell of the last level listed, not the dearest one
            if lv == top then cost = cost + (s.cost or 0) end
        end
    end
    if any and cost > 0 then return {level = top, cost = cost, even = even} end
    return type(rec.base) == 'table' and rec.base or nil
end

---------------------------------------------------------------------------------------------------
-- Where to go.

-- Every row of a reference table, marked read whole so a snapshot keeps it.
local function refAll(ctx, name) return ctx.view:refAll(name) end

-- A map's zone name, from the guide's zones (DATA-19 adds QuestieDB's maps to them).
local function zoneName(ctx, map)
    for _, z in ipairs(refAll(ctx, 'guide.zones') or {}) do if z[2] == map then return z[1] end end
end
-- A trainer's spot: its live record, else the guide's, else QuestieDB's (QUEST-19a) ({map, x, y (0-1), zone}).
local function spot(ctx, npc)
    local f = ctx:fact('trainer', npc)
    if f and f.place then return f.place, f.name end
    local g = ctx:ref('guide.npcs', npc)
    local z = g and ctx:ref('guide.zones', g[3])
    if z then return {map = z[2], x = g[4] / 100, y = g[5] / 100, zone = z[1]}, g[1] end
    local D = NS.QuestieData
    local q = D and D.npcs and D.npcs[npc]
    if q and q[4] and q[5] and q[6] then return {map = q[4], x = q[5] / 100, y = q[6] / 100, zone = zoneName(ctx, q[4])}, q[1] end
end
T.spot = spot

-- QUEST-19a (11-24, a druid at 22 sent to Darnassus with three druid trainers in Stormwind, only Darnassus' lessons ever
-- read): every trainer of his class on his side that the quest data knows: QuestieDB's NPCs with the trainer service
-- titled "<Class> Trainer" ("Druid Trainer"), friendly to his side. One not read yet is read when he gets there.
local questieTrainers = {}
function T.questieClassTrainers(cls, side)
    local D = NS.QuestieData
    if not (cls and D and type(D.npcs) == 'table') then return {} end
    local key = tostring(cls) .. '|' .. tostring(side)
    if questieTrainers[key] then return questieTrainers[key] end
    local title = cls:sub(1, 1) .. cls:sub(2):lower() .. ' Trainer'
    local bit = D.flags and D.flags.TRAINER
    local out = {}
    for npc, q in pairs(D.npcs) do
        if type(q) == 'table' and q[2] == title and (not bit or (q[7] and math.floor(q[7] / bit) % 2 == 1))
            and (not side or tostring(q[3]):find(side, 1, true)) then
            out[#out + 1] = npc
        end
    end
    table.sort(out)
    questieTrainers[key] = out
    return out
end

-- Where the town he is in stands: a mailbox, bank or house recorded under the town's name, on his map.
local function townAnchor(ctx, w)
    if not w.town or not w.map then return nil end
    for _, kind in ipairs({'mailbox', 'bank', 'house'}) do
        for _, p in ipairs(ctx:fact('place', kind) or {}) do
            if p.map == w.map and p.x and (p.sub == w.town or ((p.sub == nil or p.sub == '') and p.zone == w.town)) then return p end
        end
    end
end

-- TRAIN-04a (11-19, Ashgrove, a dwarf shaman: "i have about 14 spells to learn at a trainer and it hasn't brought me to
-- a trainer in a long time"; "when i put in find class trainer it didn't know where to find one"): the guide lists only
-- the Horde's shaman trainers, and Forever added its own (Ingrid Dunwald in Kharanos). A trainer he met whose lessons
-- share 3 or more of his class's spells (no profession trainer) is his class trainer too. `services`: his class record's.
T.CLASS_MATCH = 3
function T.classTrainerIds(view, services)
    local mine = {}
    for _, s in ipairs(services or {}) do
        if isClass(s) and (tonumber(s.level) or 0) >= 2 and s.name then mine[s.name] = true end
    end
    if not next(mine) then return {} end
    local out = {}
    for _, npc in ipairs(view:keys('trainer')) do
        local f = view:get('trainer', npc)
        if type(f) == 'table' and not f.tradeskill then
            local n = 0
            for _, s in ipairs(f.services or {}) do if mine[s.name] then n = n + 1 end end
            if n >= T.CLASS_MATCH then out[#out + 1] = npc end
        end
    end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

-- The trainer to go to, of those this faction can use whose guide entry says `tag` ('class:MAGE',
-- 'pet'), plus `last` (the one read last), plus for class training those he met who teach his spells (TRAIN-04a):
-- the nearest to the town he is in, else one on his map, else in his zone, else the one he used last (TRAIN-04; the
-- errands then number it among the stops).
function T.trainer(ctx, tag, last, services)
    local side = ({Alliance = 'A', Horde = 'H'})[ctx:me().faction or '']
    local cands, seen = {}, {}
    if last then cands[1] = last; seen[last] = true end
    local classTag = tostring(tag):find('^class:') ~= nil
    for npc, g in U.spairs(refAll(ctx, 'guide.trainers')) do
        if not seen[npc] and type(g) == 'table' and g[1] == tag
            and not (classTag and T.titleKind(T.titleOf(npc), ctx:class()) == 'other') then           -- TRAIN-06b
            local n = ctx:ref('guide.npcs', npc)
            if n and (not side or tostring(n[2]):find(side, 1, true)) then cands[#cands + 1] = npc; seen[npc] = true end
        end
    end
    if tostring(tag):find('^class:') and services then
        for _, npc in ipairs(T.classTrainerIds(ctx.view, services)) do
            if not seen[npc] then cands[#cands + 1] = npc; seen[npc] = true end
        end
    end
    if tostring(tag):find('^class:') then                                            -- QUEST-19a
        for _, npc in ipairs(T.questieClassTrainers(tostring(tag):match('^class:(.*)$'), side)) do
            if not seen[npc] then cands[#cands + 1] = npc; seen[npc] = true end
        end
    end
    local w = ctx:where()
    local anchor = townAnchor(ctx, w)
    local best, bestScore, bestName
    for _, npc in ipairs(cands) do
        local p, name = spot(ctx, npc)
        local score = 50
        if p then
            if anchor and p.map == anchor.map and p.x then score = (p.x - anchor.x) ^ 2 + (p.y - anchor.y) ^ 2
            elseif w.map and p.map == w.map then score = 10
            elseif w.zone and p.zone == w.zone then score = 20
            elseif npc == last then score = 30
            else score = 40 end
        end
        if npc == last then score = score - 0.001 end
        if not bestScore or score < bestScore then best, bestScore, bestName = npc, score, name end
    end
    -- QUEST-19: every one of them, the pick first: the errands take the one whose trip is shortest (Shortest Path's
    -- walking time; one on another continent has none from here and loses to any on his own)
    local all = {best}
    for _, npc in ipairs(cands) do if npc ~= best and spot(ctx, npc) then all[#all + 1] = npc end end
    return best, bestName, all
end

-- The reminder: train now, or a greyed save row (TRAIN-02, MONEY-20: a lesson is offered only once
-- its gold is there, the mailbox's counted and the floor kept, MONEY-19, MONEY-21).
local function remind(ctx, o)
    local spare = NS.Money.spare(ctx)
    local can = spare >= o.cost
    local at = o.trainer and (' at ' .. o.trainer) or ''
    -- TRAIN-03 (11-26: "if i'm out questing i don't wanna see something go train for spells"): a stop only in a town
    -- where the trainer is (Core/Errands.lua E.trainHere); elsewhere the companion's spell book says it (UI-60)
    local several = o.npcs and #o.npcs > 1
    if several then at = '' end                                           -- the row names the one the trip picks
    ctx:remind{id = o.id, kind = 'train', tier = 'training', cost = o.cost, waiting = (not can) or nil,
        lessons = o.lessons, short = (not can) and (o.cost - math.max(0, spare)) or nil, book = true, -- UI-60
        level = o.level,                                                                   -- QUEST-26d: the spells' level
        text = can and o.train or o.save, place = {kind = 'trainer', npc = (not several) and o.npc or nil,
            npcs = several and o.npcs or nil},
        why = can and (o.what .. ': ' .. U.money(o.cost) .. at)
            or (o.what .. ' cost ' .. U.money(o.cost) .. at .. '; you have ' .. U.money(math.max(0, spare)) .. ' to spend')}
end

local function names(list)
    local seen, out = {}, {}
    for _, n in ipairs(list) do if not seen[n] then seen[n] = true; out[#out + 1] = n end end
    table.sort(out)
    if #out > 6 then out = {out[1], out[2], out[3], out[4], out[5], out[6], 'more'} end
    return table.concat(out, ', ')
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- TRAIN-01 (with TRAIN-02..04, 06, 08..10): class spells due on time for every character.
NS.Rules.add{id = 'TRAIN-01', title = 'Class training due',
    wants = function(ctx)
        local rec = T.record(ctx, 'class')
        if not rec or not ctx:class() then return end             -- TRAIN-10: never read owes nothing
        -- TRAIN-07a: what his spellbook knows is learned, whatever the record's read says
        local book, levels = ctx:mine('spells'), T.rankLevels(ctx, rec)
        local due = T.owed(rec, ctx:level(), isClass, NS.Money.purse(ctx), function(s) return T.inBook(book, levels, s) end,
            T.data(ctx))                                                                          -- TRAIN-10, TRAIN-17
        if due.cost <= 0 and not due.unknown then return end
        local npc, name, all = T.trainer(ctx, 'class:' .. ctx:class(), rec.npc, rec.services)
        local what = 'Your level ' .. due.level .. ' spells (' .. names(due.names) .. (due.guessed > 0 and ', guessed' or '') .. ')'
        if #due.names == 0 then what = 'Your level ' .. due.level .. ' spells (about ' .. U.money(due.guessed) .. ', guessed)' end
        -- TRAIN-10c: nothing to price it from: the visit reads the list and learns what the purse covers
        if due.unknown and due.cost <= 0 then
            what = 'Your level ' .. due.level .. " spells (the trainer's list read empty, so their cost is not known: "
                .. 'the visit reads it)'
        end
        remind(ctx, {id = 'train-class', cost = due.cost, npc = npc, npcs = all, trainer = name, what = what, level = due.level,
            lessons = due.names,                                                                      -- UI-60
            train = 'Train level ' .. due.level .. ' spells', save = 'Save for your level ' .. due.level .. ' spells'})
    end}

-- TRAIN-16 (11-27: "so are we aware when mages learn these abilities and where and how to get them?"; "2. trip of its
-- own"; "teleport: darnassus is available at level 30"): a mage's teleports and portals, at the levels and costs of
-- Forever's trainer data (TRAIN-17), each at the portal trainer of its city: one due and not in his spell book is a trip
-- of its own, from anywhere. A portal trainer's read wins over the data (its level, its cost after the discount).
local portalIds = {}
function T.portalTrainers(side)
    local D = NS.QuestieData
    if not (D and type(D.npcs) == 'table') then return {} end
    local key = tostring(side)
    if portalIds[key] then return portalIds[key] end
    local out = {}
    for npc, q in pairs(D.npcs) do
        if type(q) == 'table' and q[2] == T.PORTAL_TITLE and (not side or tostring(q[3]):find(side, 1, true)) then
            out[#out + 1] = npc
        end
    end
    table.sort(out)
    portalIds[key] = out
    return out
end
-- The town to name for a portal trainer: QuestieDB's map for it (Darnassus, not Teldrassil), else its spot's zone.
local function portalTown(ctx, npc, p)
    local D = NS.QuestieData
    local q = D and D.npcs and D.npcs[npc]
    return (q and q[4] and zoneName(ctx, q[4])) or (p and p.zone) or nil
end
-- The portal trainer of his side in a city ("Darnassus" for Teleport: Darnassus): its town's name holds the city's.
function T.portalTrainerIn(ctx, city, side)
    for _, npc in ipairs(T.portalTrainers(side)) do
        local p = spot(ctx, npc)
        local town = portalTown(ctx, npc, p)
        if town and tostring(town):find(city, 1, true) then return npc end
    end
end
-- What a portal trainer's read said of a lesson ({level, cost}), else nil.
local function portalRead(ctx, npc, name)
    local pl = npc and ctx:fact('portalLessons', npc)
    return type(pl) == 'table' and type(pl.lessons) == 'table' and pl.lessons[name] or nil
end
NS.Rules.add{id = 'TRAIN-16', title = 'Teleports and portals at the portal trainers',
    wants = function(ctx)
        local sp = ctx:mine('spells')
        local lessons = type(sp) == 'table' and sp.sideLessons
        local data = NS.TrainingData and ctx:class() and NS.TrainingData[ctx:class()]
        if type(lessons) ~= 'table' or type(data) ~= 'table' then return end
        local level = ctx:level() or 0
        local side = ({Alliance = 'A', Horde = 'H'})[ctx:me().faction or '']
        local spare = NS.Money.spare(ctx)
        for id, l in U.spairs(lessons) do
            local row = data[tonumber(id)]
            local name = type(l) == 'table' and l.name
            local city = name and tostring(name):match('^%a+: (.+)$')
            if row and name and city and row[3] == side and not l.known and not ctx:knows(name) then
                local npc = T.portalTrainerIn(ctx, city, side)
                local read = portalRead(ctx, npc, name)
                local at = tonumber(read and read.level) or row[1]
                local cost = tonumber(read and read.cost) or row[2]
                if npc and at <= level then
                    local p, who = spot(ctx, npc)
                    local tn = portalTown(ctx, npc, p)
                    local town = tn and (' (' .. tn .. ')') or ''
                    local can = spare >= cost
                    ctx:remind{id = 'train-portal:' .. tostring(npc) .. ':' .. name, kind = 'train', tier = 'training',
                        where = 'field', anywhere = true, cost = cost, waiting = (not can) or nil, lessons = {name},
                        short = (not can) and (cost - math.max(0, spare)) or nil,                       -- a trip of its own
                        text = can and ('Learn ' .. name .. ' · ' .. tostring(who or 'the portal trainer'))
                            or ('Save for ' .. name),
                        place = {kind = 'trainer', npc = npc},
                        why = can and (name .. ' (level ' .. at .. '): ' .. U.money(cost) .. ' at ' .. tostring(who) .. town
                                .. ', a portal trainer')
                            or (name .. ' costs ' .. U.money(cost) .. ' at ' .. tostring(who) .. town .. '; you have '
                                .. U.money(math.max(0, spare)) .. ' to spend')}
                end
            end
        end
    end}

-- TRAIN-12: a hunter's pet skills, like class training, from level 10. A pet trainer never read: the
-- guide's list (vanilla's) from level 10, so the first visit is asked for; the visit's read wins (DATA-13).
function T.petRecord(ctx)
    local rec = T.record(ctx, 'pet')
    if rec then return rec end
    for _, g in U.spairs(refAll(ctx, 'guide.trainers')) do
        if type(g) == 'table' and g[1] == 'pet' and g[2] then
            local services = {}
            for _, l in ipairs(ctx:ref('guide.lessons', g[2]) or {}) do
                services[#services + 1] = {name = l[1], cost = l[2], level = l[4], category = 'unavailable'}
            end
            return {level = T.PET_FROM - 1, services = services}
        end
    end
end
NS.Rules.add{id = 'TRAIN-12', title = "Your pet's training due",
    wants = function(ctx)
        if ctx:class() ~= 'HUNTER' or ctx:level() < T.PET_FROM then return end
        local rec = T.petRecord(ctx)
        if not rec then return end
        local due = T.owed(rec, ctx:level(), isPet, NS.Money.purse(ctx))
        if due.cost <= 0 then return end
        local npc, name = T.trainer(ctx, 'pet', rec.npc)
        remind(ctx, {id = 'train-pet', cost = due.cost, npc = npc, trainer = name, lessons = due.names,
            what = "Your pet's skills (" .. names(due.names) .. ')',
            train = "Train your pet's skills", save = "Save for your pet's skills"})
    end}

-- TRAIN-13: riding, apprentice at 40 for 100g, journeyman at 60 for 1000g. Known from the skill line
-- (FACTS: skills) or the spellbook; neither read yet: nothing said.
NS.Rules.add{id = 'TRAIN-13', title = 'Riding',
    wants = function(ctx)
        local level = ctx:level()
        if level < T.RIDING[1].level then return end
        local skills, spells = ctx:mine('skills'), ctx:mine('spells')
        if not skills and not spells then return end
        local r = skills and skills.Riding and skills.Riding.rank or 0
        local step
        for _, s in ipairs(T.RIDING) do
            if level >= s.level and r < s.rank and not ctx:knows(s.name) then step = s; break end
        end
        if not step then return end
        local rec = T.record(ctx, 'riding')
        local cost = step.cost
        for _, s in ipairs(rec and rec.services or {}) do
            if s.name == step.name and (s.cost or 0) > 0 then cost = s.cost end
        end
        local race = T.RIDING_TRAINERS[ctx:me().race or '']
        local npc = rec and rec.npc or (race and race[1])
        local name = rec and rec.name or (race and race[2])
        local where = (not rec and race) and (name .. ', ' .. race[3]) or name
        remind(ctx, {id = 'train-riding', cost = cost, npc = npc, trainer = where,
            what = step.name .. ' (the mount comes with it)', train = 'Train riding', save = 'Save for riding'})
    end}

---------------------------------------------------------------------------------------------------
-- MONEY-09 (UI-12's "save gold", 11-15): savings (the next spells, the pet's skills, riding) stay in flips until
-- due within 2 levels, then are held as gold. A greyed "Save for ..." row, never a trip (nothing to learn yet);
-- its cost is held from everything below training on the money list (the planner's hold, MONEY-02). What is due
-- now is TRAIN-01's, TRAIN-12's and TRAIN-13's.
T.SAVE_LEVELS = 2           -- MONEY-09: within 2 levels

-- TRAIN-12a (11-26: "4. add them to the training costs"): the pet's skills are in it, as her spells are.
-- MONEY-02, MONEY-09: the gold training holds ahead of everything below it on the money list: the class spells due
-- now and within 2 levels, and a hunter's pet skills, as the planner holds them (11-17: the crafts plan counted that
-- gold as spare, planned 14 Dark Leather Cloaks, and 14 Fine Thread were bought while the leather waited for gold).
function T.trainingHold(ctx)
    local level, class = ctx:level(), ctx:class()
    if not (level and class) then return 0 end
    local purse = NS.Money.purse(ctx)
    local hold = 0
    local rec = T.record(ctx, 'class')
    if rec then hold = hold + (T.owed(rec, level + T.SAVE_LEVELS, isClass, purse, nil, T.data(ctx)).cost or 0) end
    if class == 'HUNTER' and level + T.SAVE_LEVELS >= T.PET_FROM then
        local prec = T.petRecord(ctx)
        if prec then hold = hold + (T.owed(prec, level + T.SAVE_LEVELS, isPet, purse).cost or 0) end
    end
    return hold
end

-- MONEY-02c (11-21, the 150 push: "2. at 25 there isn't any training i believe but yes, get the training done first if
-- there is"): the gold the training due now holds (class spells and a hunter's pet skills at this level, not the savings
-- for the levels after): what comes before the push.
function T.dueHold(ctx)
    local level, class = ctx:level(), ctx:class()
    if not (level and class) then return 0 end
    local purse = NS.Money.purse(ctx)
    local hold = 0
    local rec = T.record(ctx, 'class')
    if rec then hold = hold + (T.owed(rec, level, isClass, purse, nil, T.data(ctx)).cost or 0) end
    if class == 'HUNTER' and level >= T.PET_FROM then
        local prec = T.petRecord(ctx)
        if prec then hold = hold + (T.owed(prec, level, isPet, purse).cost or 0) end
    end
    return hold
end

-- MONEY-09a (11-18, asked: "Yes, from later levels"): a big gear upgrade (+50% or more, ours, adjustable) may use the
-- gold saved for spells 2 or more levels away; the next level's spells always stay saved. The Brawler's Leather Boots
-- (+70% on Bumblewit's feet) waited while all his gold was held for his level 26 spells at 24.
T.BIG_UPGRADE = 0.5

-- Whether a gear gain (a share; math.huge for an empty slot) is big enough to borrow.
function T.bigUpgrade(gain)
    return gain ~= nil and gain >= T.BIG_UPGRADE
end

-- The part of the savings that may be lent: what is owed by level + 2 less what is owed by the next level.
local function lendOf(rec, level, keep, purse, data)
    local next = T.owed(rec, level + 1, keep, purse, nil, data).cost or 0
    local later = T.owed(rec, level + T.SAVE_LEVELS, keep, purse, nil, data).cost or 0
    return math.max(0, later - next)
end

function T.lendable(ctx)
    local level, class = ctx:level(), ctx:class()
    if not (level and class) then return 0 end
    local purse = NS.Money.purse(ctx)
    local lend = 0
    local rec = T.record(ctx, 'class')
    if rec then lend = lend + lendOf(rec, level, isClass, purse, T.data(ctx)) end
    if class == 'HUNTER' and level + T.SAVE_LEVELS >= T.PET_FROM then
        local prec = T.petRecord(ctx)
        if prec then lend = lend + lendOf(prec, level, isPet, purse) end
    end
    return lend
end

local function saveRow(ctx, o)
    ctx:remind{id = o.id, kind = 'save', tier = 'training', cost = o.cost, text = o.text, lend = o.lend, level = o.level,
        grey = 'Held for level ' .. o.level,
        why = string.format('%s at level %d: %s%s, held as gold from 2 levels before (flips and gear spend around it)',
            o.what, o.level, U.money(o.cost), o.at and (' at ' .. o.at) or '')}
end

-- What a record asks between this level and 2 levels on: {cost, level, names}.
local function between(rec, level, keep, purse, from, data)
    local now = (from == nil or level >= from) and T.owed(rec, level, keep, purse, nil, data) or {cost = 0, names = {}}
    local later = T.owed(rec, level + T.SAVE_LEVELS, keep, purse, nil, data)
    local had = {}
    for _, n in ipairs(now.names) do had[n] = (had[n] or 0) + 1 end
    local list = {}
    for _, n in ipairs(later.names) do
        if (had[n] or 0) > 0 then had[n] = had[n] - 1 else list[#list + 1] = n end
    end
    return {cost = later.cost - now.cost, level = later.level, names = list}
end

NS.Rules.add{id = 'MONEY-09', title = 'Savings due within 2 levels are held as gold',
    wants = function(ctx)
        local level, class = ctx:level(), ctx:class()
        if not class then return end
        local purse = NS.Money.purse(ctx)
        local rec = T.record(ctx, 'class')                    -- TRAIN-10: never read, nothing owed
        if rec then
            local data = T.data(ctx)                                                       -- TRAIN-10, TRAIN-17
            local s = between(rec, level, isClass, purse, nil, data)
            if s.cost > 0 and s.level > level then
                local _, name = T.trainer(ctx, 'class:' .. class, rec.npc)
                saveRow(ctx, {id = 'save-class', cost = s.cost, level = s.level, at = name,
                    lend = math.min(s.cost, lendOf(rec, level, isClass, purse, data)),         -- MONEY-09a
                    text = 'Save for your level ' .. s.level .. ' spells',
                    what = 'Your level ' .. s.level .. ' spells' .. (#s.names > 0 and (' (' .. names(s.names) .. ')') or '')})
            end
        end
        if class == 'HUNTER' and level + T.SAVE_LEVELS >= T.PET_FROM then
            local prec = T.petRecord(ctx)
            if prec then
                local s = between(prec, level, isPet, purse, T.PET_FROM)
                if s.cost > 0 and s.level > level then
                    local _, name = T.trainer(ctx, 'pet', prec.npc)
                    saveRow(ctx, {id = 'save-pet', cost = s.cost, level = s.level, at = name,
                        lend = math.min(s.cost, lendOf(prec, level, isPet, purse)),            -- MONEY-09a
                        text = "Save for your pet's skills", what = "Your pet's skills (" .. names(s.names) .. ')'})
                end
            end
        end
        -- riding (TRAIN-13): from 2 levels before 40 and 60, while it is not known (skills or spells read)
        local skills, spells = ctx:mine('skills'), ctx:mine('spells')
        if skills or spells then
            local r = skills and skills.Riding and skills.Riding.rank or 0
            for _, step in ipairs(T.RIDING) do
                if level < step.level and level + T.SAVE_LEVELS >= step.level and r < step.rank and not ctx:knows(step.name) then
                    local rrec = T.record(ctx, 'riding')
                    local cost = step.cost
                    for _, sv in ipairs(rrec and rrec.services or {}) do
                        if sv.name == step.name and (sv.cost or 0) > 0 then cost = sv.cost end
                    end
                    saveRow(ctx, {id = 'save-riding', cost = cost, level = step.level, text = 'Save for riding',
                        what = step.name .. ' (the mount comes with it)'})
                    break
                end
            end
        end
    end}

---------------------------------------------------------------------------------------------------
-- OTHER-08 (flight paths, 11-15: the best version of the level has its "flight paths"): in a town whose flight
-- master's path this character has not learned, "Learn the flight path here", pointing at the flight master; out
-- of a town only beside one (its subzone, and within T.FLIGHT_NEAR: never a trip of its own). What it knows comes
-- only from its taxi map's reads (Game/Find.lua): a character whose map was never read says nothing (unknown, not
-- empty). A flight master's path is the node its own read named (shared by every character), else Classic's name
-- for it below; with neither, nothing is said (never a guess). Talking to the flight master learns it, free.
T.FLIGHT_NEAR = 60          -- yd: beside a flight master, out of a town (ours, adjustable)
T.FLIGHT_TRIP = 500         -- yd: ROUTE-16, a flight master this near is a short trip of its own (ours)
-- Classic's node names by flight master (VMaNGOS TaxiNodes); a read of the taxi map there wins.
T.NODES = {
    [352] = 'Stormwind, Elwynn', [523] = 'Sentinel Hill, Westfall', [931] = 'Lakeshire, Redridge',
    [1571] = 'Menethil Harbor, Wetlands', [1572] = 'Thelsamar, Loch Modan', [1573] = 'Ironforge, Dun Morogh',
    [2409] = 'Darkshire, Duskwood', [2432] = 'Southshore, Hillsbrad', [2835] = 'Refuge Pointe, Arathi',
    [2859] = 'Booty Bay, Stranglethorn', [2941] = 'Thorium Point, Searing Gorge', [3838] = "Rut'theran Village, Teldrassil",
    [3841] = 'Auberdine, Darkshore', [4267] = 'Astranaar, Ashenvale', [4319] = 'Thalanaar, Feralas',
    [4321] = 'Theramore, Dustwallow Marsh', [4407] = 'Stonetalon Peak, Stonetalon Mountains',
    [6706] = "Nijel's Point, Desolace", [7823] = 'Gadgetzan, Tanaris', [8018] = 'Aerie Peak, The Hinterlands',
    [8019] = 'Feathermoon, Feralas', [8609] = 'Nethergarde Keep, Blasted Lands', [10583] = "Marshal's Refuge, Un'Goro Crater",
    [12577] = 'Talrendis Point, Azshara', [12596] = 'Chillwind Camp, Western Plaguelands', [16227] = 'Ratchet, The Barrens',
    [2226] = 'The Sepulcher, Silverpine Forest', [2389] = 'Tarren Mill, Hillsbrad', [2851] = 'Hammerfall, Arathi',
    [2858] = 'Booty Bay, Stranglethorn', [2861] = 'Kargath, Badlands', [2995] = 'Thunder Bluff, Mulgore',
    [3305] = 'Thorium Point, Searing Gorge', [3310] = 'Orgrimmar, Durotar', [3615] = 'Crossroads, The Barrens',
    [4312] = 'Sun Rock Retreat, Stonetalon Mountains', [4317] = 'Freewind Post, Thousand Needles',
    [4551] = 'Undercity, Tirisfal', [6726] = 'Shadowprey Village, Desolace', [7824] = 'Gadgetzan, Tanaris',
    [8020] = 'Camp Mojache, Feralas', [8610] = 'Stonard, Swamp of Sorrows', [10378] = 'Camp Taurajo, The Barrens',
    [11899] = 'Splintertree Post, Ashenvale', [11900] = "Zoram'gar Outpost, Ashenvale", [11901] = 'Valormok, Azshara',
    [13177] = 'Flame Crest, Burning Steppes', [14242] = 'Revantusk Village, The Hinterlands',
}

-- The flight masters of the zone he is in, with their node: those he met (where he met them), then the guide's of
-- his side and the neutral towns'. {{npc, name, node, sub, live = the place record}}.
function T.flightMasters(ctx)
    local w = ctx:where()
    local out, seen = {}, {}
    for _, p in ipairs(ctx:fact('place', 'flight') or {}) do
        if p.npc then seen[p.npc] = true end
        local node = p.node or (p.npc and T.NODES[p.npc])
        if node and ((w.zone and p.zone == w.zone) or (w.map and p.map == w.map)) then
            out[#out + 1] = {npc = p.npc, name = p.name, node = node, sub = p.sub, live = p}
        end
    end
    local side = ({Alliance = 'A', Horde = 'H'})[ctx:me().faction or '']
    for _, npc in ipairs(ctx:ref('guide.places', 'flight') or {}) do
        local g = not seen[npc] and T.NODES[npc] and ctx:ref('guide.npcs', npc)
        local z = g and ctx:ref('guide.zones', g[3])
        if z and (not side or tostring(g[2]):find(side, 1, true)) and ((w.zone and z[1] == w.zone) or (w.map and z[2] == w.map)) then
            out[#out + 1] = {npc = npc, name = g[1], node = T.NODES[npc]}
        end
    end
    return out
end

NS.Rules.add{id = 'OTHER-08-flight', title = 'Learn the flight path here',
    wants = function(ctx)
        if not ctx.current then return end
        local f = ctx:mine('flights')
        local w = ctx:where()
        if w.instance then return end                          -- FIELD-03: never a town inside
        local town = ctx:inTown()
        -- ROUTE-16: his flight map never read: in a town, the flight master's map opened once tells his paths
        if not (f and type(f.known) == 'table' and f.v == 2) then           -- ROUTE-16a: read the old way, not trusted
            if not town then return end
            local fm = T.flightMasters(ctx)[1]
            if not fm then return end
            local p = fm.live
            local place = p and {kind = 'flight', name = fm.name, map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy,
                continent = p.continent, zone = p.zone, sub = p.sub} or {kind = 'flight', npc = fm.npc}
            ctx:remind{kind = 'flight', id = 'flight-read', text = 'Open the flight map at ' .. tostring(fm.name or 'the flight master')
                .. ' once', tier = 'training', where = 'town', place = place, npc = fm.npc, flightMaster = fm.name,
                why = 'Your flight paths are read from a flight master\'s map: once open, the addon knows which you have '
                    .. 'learned (ROUTE-16)'}
            return
        end
        -- JOURNEY-16 (11-27: "if there is a flight path nearby we don't know that we go and get it?"): the level plan's
        -- flight path steps are rows wherever he stands, and lead in the plan's order
        local planNodes = {}
        local QR = NS.QuestRows
        local lp = QR and QR.planOf and QR.planOf(ctx)
        local crossed = lp and type(lp.crossed) == 'table' and lp.crossed or {}
        for _, st in ipairs(lp and lp.steps or {}) do
            if st.kind == 'learn' and st.node and st.map and not f.known[st.node] and not crossed[st.k] then
                planNodes[st.node] = true
                ctx:remind{kind = 'flight', id = 'flight-plan:' .. tostring(st.node),
                    text = 'Learn the flight path \194\183 ' .. tostring(st.node), tier = 'must', where = 'field', anywhere = true,
                    place = {kind = 'flight', name = st.giver or st.node, map = st.map, x = st.x, y = st.y},
                    node = st.node, npc = st.npc, giverNpc = st.npc, flightMaster = st.giver,
                    why = 'A step of your level plan: on your way, or it saves more of the plan\'s travel than the trip there '
                        .. 'costs. Talk to ' .. tostring(st.giver or 'the flight master') .. ' to learn it, free.'}
            end
        end
        for _, fm in ipairs(T.flightMasters(ctx)) do
            -- ROUTE-16 (11-24: "why not just go get whatever flight path its talking about?"): out of a town too, a
            -- short trip while he is within T.FLIGHT_TRIP of it (was: beside it only)
            local here = true
            if here and not f.known[fm.node] and not planNodes[fm.node] then
                local p = fm.live
                -- where he met it (no npc: the spot itself is the stop), else the guide's npc
                local place = p and {kind = 'flight', name = fm.name, map = p.map, x = p.x, y = p.y, wx = p.wx, wy = p.wy,
                    continent = p.continent, zone = p.zone, sub = p.sub} or {kind = 'flight', npc = fm.npc}
                ctx:remind{kind = 'flight', id = 'flight:' .. tostring(fm.npc or fm.name),
                    text = town and 'Learn the flight path here' or ('Learn the flight path · ' .. tostring(fm.name or fm.node)),
                    tier = 'training', where = 'town', near = (not town) and T.FLIGHT_TRIP or nil, place = place,
                    node = fm.node, npc = fm.npc, flightMaster = fm.name,
                    why = string.format("You have not learned the flight path at %s. Talk to %s to learn it, free: then "
                        .. "you can fly here from any flight master.", fm.node, tostring(fm.name or 'the flight master'))}
            end
        end
    end}
