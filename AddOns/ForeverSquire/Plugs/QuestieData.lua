-- ForeverSquire data plug: Quest data (squire/spec/data-plugs.md).
-- QuestieDB's Forever build (GPL-3) as Data/QuestieData.lua holds it: NPCs, quests, mobs, objects, items, zones, dungeons,
-- stories and mailboxes. Each quest, mob, object and item is a string there, unpacked into its table the first time it
-- is asked for and kept, so the game holds only what has been used. Ported from ArthasForever2's Core/QuestData.lua.
-- Fields of a quest: n name, l level, r required level, ra races, c classes, z zone or sort, x experience, rp repeatable,
-- sn/so/si started by npcs/objects/items, fn/fo finished by npcs/objects, k kill mobs, o objects, i items, kc kill credits,
-- p1 one of these first, pg all of these first, nx next, ex exclusive to, bc breadcrumbs, bf breadcrumb for, src item
-- given, rs items needed to be offered, sk {skill, value}, tr trigger spot, rep/xrep {faction, value}, ml max level,
-- db closed by, uc offered until, sw offered once, spl spell needed, rw reputation given. A mob: n, l1/l2, rk rank, sp
-- {[map] = {{x, y, spawns}}}. An item: n, c class, nd dropped by, od objects, cd containers, v vendors, sq quest it starts.
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Quest data', {
    job = "QuestieDB's Forever build: quests, NPCs, mobs, objects, items, and when a quest is offered.",
})

P.NEW_FROM = 90000                                    -- Forever's own quests have ids from 90000
P.ELITE = {[1] = true, [2] = true, [3] = true}       -- mob ranks: elite, rare elite, boss
P.RARE = {[2] = true, [3] = true, [4] = true}

local function data() return type(FS.QuestieData) == 'table' and FS.QuestieData or nil end
-- DATA-22 (11-30 later, his "can we research these quests online ... as many as i can without it leading to dead ends"):
-- what QuestieDB's Forever build lacks, read from outof.games' WoW Forever database (the game's own data, 1.60.1) into
-- Data/QuestFixes.lua: a giver's or turn-in NPC's place, a quest's giver or turn-in, a quest a chain needs. QuestieDB's
-- own facts always win; the fixes only fill what it lacks.
local function fixes() return type(FS.QuestFixes) == 'table' and FS.QuestFixes or nil end
local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

local cache = {}
local function unpackOne(kind, id)
    id = tonumber(id)
    local D = data()
    local src = id and D and D[kind] and D[kind][id]
    local F = fixes()
    if src == nil and kind == 'quests' and F and F.quests and F.quests[id] then src = copy(F.quests[id]) end   -- DATA-22
    if src == nil then return nil end
    local c = cache[kind]
    if not c then
        c = {}
        cache[kind] = c
    end
    local v = c[id]
    if v == nil then
        if type(src) == 'string' then
            local fn = loadstring('return ' .. src)
            local ok, t = false, nil
            if fn then ok, t = pcall(fn) end
            v = (ok and type(t) == 'table') and t or false
        else
            v = type(src) == 'table' and src or false
        end
        if v then v.id = id end
        -- DATA-22: a quest QuestieDB gives no giver or turn-in takes the game data's
        if v and kind == 'quests' and F then
            local s, e = F.starts and F.starts[id], F.ends and F.ends[id]
            if s and not (v.sn and #v.sn > 0) and not (v.so and #v.so > 0) and not (v.si and #v.si > 0) then v.sn = s end
            if e and not (v.fn and #v.fn > 0) and not (v.fo and #v.fo > 0) then v.fn = e end
        end
        c[id] = v
    end
    return v or nil
end

local function quest(id) if type(id) == 'table' then return id end return unpackOne('quests', id) end
local function mob(id) return unpackOne('mobs', id) end
local function object(id) return unpackOne('objects', id) end
local function item(id) return unpackOne('items', id) end

local npcCache = {}
local function npc(id)
    id = tonumber(id)
    local D = data()
    local n = id and D and D.npcs and D.npcs[id]
    local F = fixes()
    local f = id and F and F.npcs and F.npcs[id]                      -- DATA-22: {name, map, x, y, starts, ends}
    if not n and not f then return nil end
    local v = npcCache[id]
    if not v then
        if n then
            v = {id = id, name = n[1], title = n[2], side = n[3], map = n[4], x = n[5], y = n[6], services = n[7],
                 starts = n[8], ends = n[9]}
        else
            v = {id = id, name = f[1], side = 'AH', starts = f[5], ends = f[6]}
        end
        if f and (not v.map or not v.x or v.x < 0) and f[2] then v.map, v.x, v.y, v.fixed = f[2], f[3], f[4], true end
        npcCache[id] = v
    end
    return v
end

-- Open to this race and class (the client's race and class ids: a class's bit is 2^(id-1), a race's P.raceBit).
local function hasBit(mask, bit) return math.floor(mask / bit) % 2 == 1 end
-- DATA-32 (12-14, Grimsby sent to Highlord Bolvar for Exploring the Alliance, a Skyborne quest: "not here, the quest is
-- not here"): Forever's Skyborne (race 95 Alliance, 96 Horde) are bits 32 and 33 in QuestieDB's race lists (its
-- raceMaskById, from Forever's ChrRaces), not 2^(race - 1); every other race is 2^(race - 1)
P.RACE_BITS = {[95] = 2 ^ 32, [96] = 2 ^ 33}
function P.raceBit(raceId)
    raceId = tonumber(raceId)
    return raceId and (P.RACE_BITS[raceId] or 2 ^ (raceId - 1)) or nil
end
local function fits(qid, raceId, classId)
    local q = quest(qid)
    if not q then return false end
    if (q.ra or 0) ~= 0 and raceId and not hasBit(q.ra, P.raceBit(raceId)) then return false end
    if (q.c or 0) ~= 0 and classId and not hasBit(q.c, 2 ^ (classId - 1)) then return false end
    return true
end

P.SKILL_NAMES = {[171] = 'Alchemy', [164] = 'Blacksmithing', [333] = 'Enchanting', [202] = 'Engineering', [182] = 'Herbalism',
    [165] = 'Leatherworking', [186] = 'Mining', [393] = 'Skinning', [197] = 'Tailoring', [185] = 'Cooking', [129] = 'First Aid',
    [356] = 'Fishing', [40] = 'Poisons', [633] = 'Lockpicking'}
-- QUEST-41 (12-05: "i wish i had NEVER taken a secondary skill on my primary profession crafters ... in leveling mode,
-- never have a character do a quest or accept any secondary professions": Dedicated Study's point goes to the lowest
-- tradeskill, secondaries too): the quests that teach a secondary profession, by title (a Camping 101 that asks no skill
-- of its own; the Cooking one in each starting zone), and the skill each teaches.
P.TEACHES_SECONDARY = {['Camping 101: Cooking'] = 185, ['Camping 101: First Aid'] = 129, ['Camping 101: Fishing'] = 356}
P.REP_AT = {{42000, 8}, {21000, 7}, {9000, 6}, {3000, 5}, {0, 4}, {-3000, 3}, {-6000, 2}}
local function standingOf(value)
    value = tonumber(value) or 0
    for _, r in ipairs(P.REP_AT) do if value >= r[1] then return r[2] end end
    return 1
end
local function anyIn(list, set) for _, e in ipairs(list or {}) do if set[e] then return e end end end

-- QUEST-42 (12-08, Refuge Pointe: the plan for two had Corwin pick up The Battle for Arathi Basin! at Field Marshal
-- Oslight and Lenna sent to Samuel Hawke for Arathor Basic Care Package: "and no PVP quests you just had us pick a couple
-- up"): a battleground's quest is never his: its zone is a battleground (QuestieDB's sort: Alterac Valley, Warsong Gulch,
-- Arathi Basin), or it asks or pays a battleground faction's reputation (Ironforge's Concerted Efforts).
P.PVP_ZONES = {[2597] = true, [3277] = true, [3358] = true}
P.PVP_FACTIONS = {[509] = true, [510] = true, [729] = true, [730] = true, [889] = true, [890] = true}
local pvpMemo = {}
function P.isPvp(q)
    if type(q) ~= 'table' then return false end
    local v = pvpMemo[q.id or q]
    if v ~= nil then return v end
    v = P.PVP_ZONES[q.z or 0] == true or (type(q.rep) == 'table' and P.PVP_FACTIONS[q.rep[1]] == true)
    for _, r in ipairs(type(q.rw) == 'table' and q.rw or {}) do
        if type(r) == 'table' and P.PVP_FACTIONS[r[1]] then v = true end
    end
    pvpMemo[q.id or q] = v
    return v
end
-- QUEST-07e2: the factions a quest in the data asks a standing of (QuestieDB's rep and xrep; the battleground's are
-- QUEST-42's, never asked), read from the game for each character (Characters) so the check knows his standing.
P.REP_FACTIONS = {21, 59, 72, 87, 92, 93, 270, 349, 369, 470, 529, 576, 577, 589, 609, 909, 910, 2586, 2799}

-- Whether a quest is offered to a character now, by every rule QuestieDB keeps of when a quest appears.
-- who = {level, raceId, classId, done = set, inLog = set, skill = fn(skill id) -> rank or nil, rep = fn(faction) ->
-- standing 1..8 or nil, knows = fn(spell id) -> true, false or nil, crumb = fn(quest id) -> the quest a breadcrumb the
-- game showed leads to}. Returns true, or false and why.
-- DATA-24 (12-02, the Duskwood Missions: "get rid of these comletely please they keep popping up"; "they are never there"):
-- Field Captain Palandar's eighteen (Season of Discovery's incursion quests) are not on Forever's map: a quest whose every
-- giver is gone is never offered, planned or shown
P.GONE_NPCS = {[221471] = true}
local goneMemo = {}
local function gone(id)
    id = tonumber(id)
    if not id then return false end
    local g = goneMemo[id]
    if g ~= nil then return g end
    local q = unpackOne('quests', id)
    g = false
    if q and type(q.sn) == 'table' and #q.sn > 0 and not (q.so and #q.so > 0) and not (q.si and #q.si > 0) then
        g = true
        for _, n in ipairs(q.sn) do if not P.GONE_NPCS[tonumber(n)] then g = false end end
    end
    goneMemo[id] = g
    return g
end
P.gone = gone
-- QUEST-07e1 (12-08, Thumpwell at Elaine Carevin, Darkshire: "Deliveries to Sven is not available only The Hermit quest":
-- the plan, made before he took Sven's Revenge straight from Sven, led to its breadcrumb): the reasons a quest is closed
-- to him for good, his own choices made (a breadcrumb to a quest done or taken, one of a choice taken, closed by a quest
-- done, offered only until one done); nothing while none holds. QUEST-07e's check says the same.
local function closedTo(q, who)
    q = quest(q)
    if not q then return nil end
    who = who or {}
    local done, inLog = who.done or {}, who.inLog or {}
    local bf = q.bf or (who.crumb and who.crumb(q.id)) or nil
    if bf and (done[bf] or inLog[bf]) then return 'a breadcrumb to a quest done or taken' end
    local e = anyIn(q.ex, done) or anyIn(q.ex, inLog)
    if e then return 'one of a choice: ' .. e .. ' taken' end
    e = anyIn(q.db, done)
    if e then return 'closed by quest ' .. e end
    e = anyIn(q.uc, done)
    if e then return 'offered only until quest ' .. e end
    return nil
end
P.closedTo = closedTo
local function offeredTo(q, who)
    q = quest(q)
    if not q then return false, 'not in the quest data' end
    if gone(q.id) then return false, 'its giver is not on Forever (DATA-24)' end
    who = who or {}
    local id, done, inLog, level = q.id, who.done or {}, who.inLog or {}, who.level or 1
    if done[id] then return false, 'done' end
    if inLog[id] then return false, 'in the log' end
    if q.rp then return false, 'repeatable' end
    if P.isPvp(q) then return false, 'a PvP quest (QUEST-42)' end
    if (q.r or 0) > level then return false, 'from level ' .. q.r end
    if (q.ml or 0) > 0 and level > q.ml then return false, 'only up to level ' .. q.ml end
    if not fits(id, who.raceId, who.classId) then
        -- JOURNEY-17d: a race list he finished or holds a quest of (who.ras) is his after all; the class still counts
        if not (who.ras and q.ra and who.ras[q.ra] and fits(id, nil, who.classId)) then
            return false, 'not for this race or class'
        end
    end
    if q.p1 and #q.p1 > 0 and not anyIn(q.p1, done) then return false, 'an earlier step first' end
    for _, p in ipairs(q.pg or {}) do if not done[p] then return false, 'earlier steps first' end end
    local shut = closedTo(q, who)                                                           -- QUEST-07e1
    if shut then return false, shut end
    if q.sw and #q.sw > 0 and not anyIn(q.sw, done) then return false, 'offered once quest ' .. q.sw[1] .. ' is done' end
    if q.sk and who.skill then
        local rank = who.skill(q.sk[1])
        if rank ~= nil and rank < (q.sk[2] or 0) then
            return false, 'needs ' .. tostring(P.SKILL_NAMES[q.sk[1]] or 'a skill') .. ' ' .. tostring(q.sk[2] or 0)
        end
    end
    local teaches = not q.sk and P.TEACHES_SECONDARY[q.n or '']                                   -- QUEST-41
    if teaches and not (who.skill and (who.skill(teaches) or 0) > 0) then
        return false, 'teaches ' .. P.SKILL_NAMES[teaches] .. ', a secondary profession (QUEST-41)'
    end
    if who.rep then
        local st = q.rep and who.rep(q.rep[1])
        if st and st < standingOf(q.rep[2]) then return false, 'needs more reputation' end
        st = q.xrep and who.rep(q.xrep[1])
        if st and st > standingOf(q.xrep[2]) then return false, 'the reputation is past it' end
    end
    if (q.spl or 0) ~= 0 and who.knows then
        local k = who.knows(math.abs(q.spl))
        if k == false and q.spl > 0 then return false, 'needs a spell not known' end
        if k == true and q.spl < 0 then return false, 'a spell known closes it' end
    end
    return true
end

-- Holiday and world-event categories (QuestieDB's sort keys).
P.EVENT_SORTS = {[-404] = true, [-402] = true, [-378] = true, [-376] = true, [-375] = true, [-374] = true, [-370] = true,
    [-369] = true, [-366] = true, [-364] = true, [-41] = true, [-22] = true, [-21] = true, [-368] = true, [-365] = true}

-- 'ELWYNN_FOREST' -> 'Elwynn Forest'
local SMALL = {of = true, the = true, ['and'] = true}
local function prettyName(enum)
    if type(enum) ~= 'string' or enum == '' then return nil end
    local words = {}
    for w in enum:lower():gmatch('[^_]+') do
        words[#words + 1] = (#words > 0 and SMALL[w]) and w or (w:sub(1, 1):upper() .. w:sub(2))
    end
    return table.concat(words, ' ')
end

-- Where a mob or object stands: {{map, x, y, n spawns}, ...}, the most spawns first.
local function spots(kind, id)
    local r = kind == 'object' and object(id) or mob(id)
    local out = {}
    for map, list in pairs(r and r.sp or {}) do
        for _, s in ipairs(list) do out[#out + 1] = {map = map, x = s[1], y = s[2], n = s[3]} end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.map < b.map end)
    return out
end

-- An item's droppers (a rare or a boss passed over while ordinary mobs drop it), the highest level among them, and the
-- best of their lowest levels.
local function droppers(itemId)
    local it = item(itemId)
    local ids, top, low = {}, nil, nil
    if not it then return nil end
    local common = false
    for _, m in ipairs(it.nd or {}) do
        local mb = mob(m)
        if mb and not P.RARE[mb.rk] then common = true; break end
    end
    for _, m in ipairs(it.nd or {}) do
        local mb = mob(m)
        if not (common and mb and P.RARE[mb.rk]) then
            ids[#ids + 1] = m
            local l = mb and (mb.l2 or mb.l1)
            if l and (not top or l > top) then top = l end
            local l1 = mb and (mb.l1 or mb.l2)
            if l1 and (not low or l1 > low) then low = l1 end
        end
    end
    return ids, top, low
end

local classList, storyIndex, dungeonIndex

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['QuestieData.lua'] end)
P:answer('quest', quest)
-- Every quest id the data holds (the finished-quest fallback asks the game one at a time over these, QUEST-05b).
P:answer('allIds', function()
    local D = data()
    local out = {}
    for id in pairs(D and D.quests or {}) do if not gone(id) then out[#out + 1] = id end end      -- DATA-24
    local F = fixes()                                                   -- DATA-22: the quests a chain needs
    for id in pairs(F and F.quests or {}) do if not (D and D.quests and D.quests[id]) then out[#out + 1] = id end end
    table.sort(out)
    return out
end)
P:answer('gone', function(id) return gone(id) end)                                                    -- DATA-24
P:answer('mob', mob)
P:answer('object', object)
P:answer('item', item)

-- JOURNEY-17f (12-03, Lenna in Party mode: "not sure why you are having her pick up crate return? she doesn't have one
-- either"): a quest that takes a Merchant's Favor item (Forever's Crate Return: a Notarized Shipping Container, item
-- 262917) is Merchant's Favor's to turn in (CRATE-16), never a step of a journey. The names are Merchant's Favor's own
-- (F.PATTERNS, CRATE-03), so the desktop planner, which loads this plug and not Favor, knows them too.
P.FAVOR_ITEMS = {'^Waylaid Crate', '^Notarized Shipping Container', "^Craftsman's Writ", '^Sealed .*Writ$', '^Shipping Label',
                 '^Forged Delivery Receipt'}
function P.favorQuest(id)
    local q = quest(id)
    for _, it in ipairs(q and q.i or {}) do
        local d = item(it)
        local n = d and d.n
        if type(n) == 'string' then
            for _, pat in ipairs(P.FAVOR_ITEMS) do if n:find(pat) then return true end end
        end
    end
    return false
end
P:answer('favorQuest', P.favorQuest)
P:answer('npc', npc)
P:answer('spots', spots)

-- QUEST-10d: QuestieDB's "inside an instance" (-1, -1 on the instance's map) is no place.
local function places(list, name)
    local out = {}
    for _, s in ipairs(list) do
        if s.map and s.map > 0 and (s.x or -1) >= 0 and (s.y or -1) >= 0 then
            out[#out + 1] = {map = s.map, x = s.x, y = s.y, n = s.n, name = s.name or name}
        end
    end
    return out
end
local function midLevel(m) return m and m.l1 and math.floor(((m.l1 or 0) + (m.l2 or m.l1 or 0)) / 2 + 0.5) or nil end

-- A quest's objectives with where to do them (ArthasForever2's QD.candidates, QUEST-07h, 27, 28): {{kind = 'monster' |
-- 'object' | 'item' | 'event', name, spots = {{map, x, y, n, name}}, lvl (a mob's middle level), lvlMin, lvlMax, elite,
-- ids, count (an item's needed count), objects (an item some objects give)}}. Spots are percent, the most spawns first.
-- An item's spots are its droppers' (a rare or a boss passed over while ordinary mobs drop it) and its objects'.
local function objectives(qid)
    local q = quest(qid)
    if not q then return nil end
    local out = {}
    for _, m in ipairs(q.k or {}) do
        local mb = mob(m)
        out[#out + 1] = {kind = 'monster', name = mb and mb.n, spots = places(spots('mob', m), mb and mb.n), lvl = midLevel(mb),
                         elite = mb and P.ELITE[mb.rk] and true or nil, ids = {m},
                         lvlMax = mb and (mb.l2 or mb.l1) or nil, lvlMin = mb and (mb.l1 or mb.l2) or nil}
    end
    for _, o in ipairs(q.o or {}) do
        local ob = object(o)
        out[#out + 1] = {kind = 'object', name = ob and ob.n, spots = places(spots('object', o), ob and ob.n), ids = {o}}
    end
    for _, itId in ipairs(q.i or {}) do
        local it = item(itId)
        local ids, top, low = droppers(itId)
        local list = {}
        for _, m in ipairs(ids or {}) do
            local mb = mob(m)
            for _, sp in ipairs(spots('mob', m)) do sp.name = mb and mb.n; list[#list + 1] = sp end
        end
        for _, o in ipairs(it and it.od or {}) do
            local ob = object(o)
            for _, sp in ipairs(spots('object', o)) do sp.name = ob and ob.n; list[#list + 1] = sp end
        end
        table.sort(list, function(a, b) return (a.n or 1) > (b.n or 1) end)
        local first = ids and ids[1] and mob(ids[1])
        out[#out + 1] = {kind = 'item', item = itId, name = it and it.n, spots = places(list), ids = ids, lvlMax = top,
                         lvlMin = low, lvl = midLevel(first), count = q.ic and q.ic[itId] or nil,      -- item: JOURNEY-38
                         objects = it and it.od and #it.od > 0 or nil}
    end
    for _, kc in ipairs(q.kc or {}) do
        local credit = mob(kc[1])
        local list, top, low = {}, nil, nil
        local first = kc[2] and kc[2][1] and mob(kc[2][1])
        for _, m in ipairs(kc[2] or {}) do
            local mb = mob(m)
            for _, sp in ipairs(spots('mob', m)) do sp.name = mb and mb.n; list[#list + 1] = sp end
            local l = mb and (mb.l2 or mb.l1)
            if l and (not top or l > top) then top = l end
            local l1 = mb and (mb.l1 or mb.l2)
            if l1 and (not low or l1 > low) then low = l1 end
        end
        table.sort(list, function(a, b) return (a.n or 1) > (b.n or 1) end)
        out[#out + 1] = {kind = 'monster', name = credit and credit.n, spots = places(list), lvl = midLevel(first),
                         elite = first and P.ELITE[first.rk] and true or nil, ids = kc[2], lvlMax = top, lvlMin = low}
    end
    if q.tr then
        out[#out + 1] = {kind = 'event', name = q.tr[1], spots = places({{map = q.tr[2], x = q.tr[3], y = q.tr[4], n = 1}})}
    end
    return out
end
-- OTHER-11ak (12-11, Stormwind: each change of his quest log built 57 quests' objectives anew, 1.3 MB and ~40 ms in his
-- game): the data never changes in a session, so a quest's objectives are kept once built (at most P.OBJ_KEEP quests;
-- every asker only reads them)
P.OBJ_KEEP = 200
local objKept, objN = {}, 0
P:answer('objectives', function(qid)
    local k = tonumber(qid)
    if not k then return objectives(qid) end
    local v = objKept[k]
    if v then return v end
    v = objectives(k)
    if v then
        if objN >= P.OBJ_KEEP then objKept, objN = {}, 0 end
        objKept[k], objN = v, objN + 1
    end
    return v
end)
-- QUEST-36 (12-02, Duskwood: "WE JUST KILled killed a lost soldier ghost at a location and it dropped a quest, why are
-- you not having me go to these locations to see if they are there?"): a quest that starts from an item (Ira's Dagger,
-- from the Lost Stalker): the item, as an objective is read (who drops it and where they spawn), or nil.
-- QUEST-36a (12-16, Brightwell in Duskwood led 433 yd to "Loot An Old History Book from Nightbane Dark Runner": "we've
-- been in duskwood with so many characters how is this still wrong?"; the book drops from 35 kinds of mob, every sort in
-- Duskwood): an item more than P.RANDOM_DROP kinds of mob drop is a random drop, no place to go for it: `random`, and no
-- spots, so no plan has a step for it and no To do leads to it; looted, BAG-06b's Start quest starts it.
P.RANDOM_DROP = 5
local function startItem(qid)
    local q = quest(qid)
    local itId = q and type(q.si) == 'table' and q.si[1] or (q and tonumber(q.src))
    itId = tonumber(itId)
    if not itId then return nil end
    local it = item(itId)
    if not it then return nil end
    local ids, top, low = droppers(itId)
    if ids and #ids > P.RANDOM_DROP then
        return {kind = 'item', item = itId, name = it.n, ids = ids, lvlMax = top, lvlMin = low, count = 1, start = true,
                random = true}
    end
    local list = {}
    for _, m in ipairs(ids or {}) do
        local mb = mob(m)
        for _, sp in ipairs(spots('mob', m)) do sp.name = mb and mb.n; list[#list + 1] = sp end
    end
    for _, o in ipairs(it.od or {}) do
        local ob = object(o)
        for _, sp in ipairs(spots('object', o)) do sp.name = ob and ob.n; list[#list + 1] = sp end
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b) return (a.n or 1) > (b.n or 1) end)
    local first = ids and ids[1] and mob(ids[1])
    return {kind = 'item', item = itId, name = it.n, spots = places(list), ids = ids, lvlMax = top, lvlMin = low,
            lvl = midLevel(first), count = 1, objects = it.od and #it.od > 0 or nil, start = true}
end
P:answer('startItem', startItem)
P:answer('randomDrop', function(qid) local si = startItem(qid); return si ~= nil and si.random == true end)   -- QUEST-36a
P:answer('droppers', droppers)
P:answer('offeredTo', offeredTo)
P:answer('closedTo', closedTo)                                                                    -- QUEST-07e1
P:answer('fits', fits)
P:answer('skillName', function(id) return P.SKILL_NAMES[tonumber(id) or -1] end)   -- QUEST-14a: 186 -> 'Mining'
-- QUEST-41a: the secondary profession a quest teaches (Camping 101: Cooking -> 185), or nil
P:answer('teachesSecondary', function(id)
    local q = quest(id)
    return q and not q.sk and P.TEACHES_SECONDARY[q.n or ''] or nil
end)
P:answer('isNew', function(id) id = tonumber(id); return id ~= nil and id >= P.NEW_FROM end)
-- QUEST-07o (12-10, Bumblewit sent south of Goldshire to Gelvas Grimegate for The Darkmoon Faire: "darkmoon fair is here just
-- not in gold shire"): the Darkmoon Faire's quests and people. QuestieDB places the Faire's people in two zones (Goldshire
-- in Elwynn and Mulgore) and it moves between them; the data here keeps one spot an NPC. A Faire quest: QuestieDB's
-- Darkmoon Faire sort, or one that pays Darkmoon Faire reputation (The Darkmoon Faire's voucher is filed under Ironforge);
-- one of the Faire's people: an NPC who ends a Faire quest (Gelvas Grimegate, Professor Thaddeus Paleo: they stand at the
-- Faire; its barkers, who start them, stand in the capitals all month).
P.FAIRE_SORT, P.FAIRE_FACTION = -364, 909
function P.isFaire(q)
    if type(q) ~= 'table' then return false end
    if q.z == P.FAIRE_SORT then return true end
    for _, r in ipairs(q.rw or {}) do if type(r) == 'table' and tonumber(r[1]) == P.FAIRE_FACTION then return true end end
    return false
end
local faireMemo = {}
function P.faireNpc(id)
    id = tonumber(id)
    if not id then return false end
    if faireMemo[id] == nil then
        local n, yes = npc(id), false
        for _, qid in ipairs(n and n.ends or {}) do if P.isFaire(quest(qid)) then yes = true; break end end
        faireMemo[id] = yes
    end
    return faireMemo[id]
end
P:answer('isFaire', function(id) return P.isFaire(quest(id)) end)
P:answer('faireNpc', function(id) return P.faireNpc(id) end)
P:answer('isEvent', function(id)
    local q = quest(id)
    return q ~= nil and (P.EVENT_SORTS[q.z or 0] == true or P.isFaire(q))                  -- QUEST-07o: the Faire's too
end)
P:answer('isPvp', function(id) return P.isPvp(quest(id)) end)                                          -- QUEST-42
P:answer('repFactions', function() return P.REP_FACTIONS end)                                    -- QUEST-07e2
P:answer('repStanding', function(value) return standingOf(value) end)                            -- QUEST-07e2

-- A zone (QuestieDB's area id): {map = the client's uiMapID or nil, name}.
P:answer('zone', function(area)
    local D = data()
    local z = D and D.zones and D.zones[tonumber(area)]
    if not z then return nil end
    return {map = (z[1] or 0) ~= 0 and z[1] or nil, name = prettyName(z[2])}
end)

-- JOURNEY-33b (12-16, Brightwell at 26 in Duskwood: "give me an option for the level of the quests on average i have to
-- comple for the REST of the zone, not just the quests i have"): the quests QuestieDB files under a map's zones (the
-- quest log's zone header), from an index made once for the data loaded (each quest's zone read from its text, no quest
-- unpacked).
local zoneIdx, zoneIdxOf
local function zoneQuests(map)
    map = tonumber(map)
    local D = data()
    if not (map and D and D.quests and D.zones) then return {} end
    if zoneIdxOf ~= D then
        local areaMap, idx = {}, {}
        for area, z in pairs(D.zones) do if (z[1] or 0) ~= 0 then areaMap[area] = z[1] end end
        for id, src in pairs(D.quests) do
            local area
            if type(src) == 'string' then area = tonumber(src:match('[,{]z=(%-?%d+)'))
            elseif type(src) == 'table' then area = tonumber(src.z) end
            local m = area and areaMap[area]
            if m then
                idx[m] = idx[m] or {}
                idx[m][#idx[m] + 1] = id
            end
        end
        for _, t in pairs(idx) do table.sort(t) end
        zoneIdx, zoneIdxOf = idx, D
    end
    return zoneIdx[map] or {}
end
P.zoneQuests = zoneQuests
P:answer('zoneQuests', zoneQuests)
-- JOURNEY-33b: the rest of a zone for him: its quests (zoneQuests) he has still to do, in his log or not yet taken, the
-- chains' later quests too: not done, not dropped (who.dropped), for his race and class, not another race's copy, not
-- closed to him for good (QUEST-07e1), not past its last level, no PvP (QUEST-42), event or repeatable quest, no
-- profession he has not got (QUEST-14a, 41); only quests with work to do (a kill, a loot, an object: a talk or a delivery
-- is never too hard, and Forever's own talk quests carry level 60 in the data). {n = how many, avg = their level on
-- average (the quest's own level, as its rows show it), lo, hi}, or nil when none is left.
function P.zoneLeft(map, who)
    who = who or {}
    local done, dropped, level = who.done or {}, who.dropped or {}, tonumber(who.level) or 1
    local n, sum, lo, hi = 0, 0, nil, nil
    for _, id in ipairs(zoneQuests(map)) do
        local q = quest(id)
        local l = q and tonumber(q.l)
        local work = q and ((q.k and #q.k > 0) or (q.o and #q.o > 0) or (q.i and #q.i > 0))
        local mine = q and (fits(id, who.raceId, who.classId)
            or (who.ras and q.ra and who.ras[q.ra] and fits(id, nil, who.classId)))              -- JOURNEY-17d
        local skill = q and q.sk and who.skill and who.skill(q.sk[1])
        local teaches = q and not q.sk and P.TEACHES_SECONDARY[q.n or '']
        if l and l > 0 and work and mine and not done[id] and not dropped[id] and not q.rp and not gone(id)
                and not P.isPvp(q) and not P.EVENT_SORTS[q.z or 0] and not P.isFaire(q)
                and not ((q.ml or 0) > 0 and level > q.ml) and not P.otherRaceCopy(id, who.raceId)
                and not closedTo(q, who) and not (q.sk and not (skill and skill > 0))
                and not (teaches and not (who.skill and (who.skill(teaches) or 0) > 0)) then
            n, sum = n + 1, sum + l
            lo, hi = math.min(lo or l, l), math.max(hi or l, l)
        end
    end
    if n == 0 then return nil end
    return {n = n, avg = math.floor(sum / n + 0.5), lo = lo, hi = hi}
end
P:answer('zoneLeft', function(map, who) return P.zoneLeft(map, who) end)

-- Each map's name: the shortest zone name QuestieDB keeps for it (a capital before its districts).
local mapNamesOf, mapNamesOut                 -- OTHER-11n: worked out once for the data loaded (26 KB a time)
P:answer('mapNames', function()
    local D = data()
    if mapNamesOut and mapNamesOf == D then return mapNamesOut end
    local out = {}
    for _, z in pairs(D and D.zones or {}) do
        local map, name = (z[1] or 0) ~= 0 and z[1] or nil, prettyName(z[2])
        if map and name and (not out[map] or #name < #out[map]) then out[map] = name end
    end
    mapNamesOf, mapNamesOut = D, out
    return out
end)

-- The NPCs offering a service (QuestieDB's flags: 'FLIGHT_MASTER', 'INNKEEPER', ...) on a side ('A' or 'H').
P:answer('serving', function(service, side)
    local D = data()
    local bit = D and D.flags and D.flags[service]
    if not bit then return nil end
    local out = {}
    for id, n in pairs(D.npcs or {}) do
        if n[7] and hasBit(n[7], bit) and (not side or tostring(n[3] or ''):find(side, 1, true)) and n[4] then
            out[#out + 1] = npc(id)
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end)

-- The quest an item starts (11-28: item-started quests were never planned in ArthasForever2).
P:answer('startsFrom', function(itemId) local it = item(itemId); return it and it.sq end)

-- Whether a quest needs an elite: a mob to kill is one, or every mob that drops an item it needs is.
P:answer('elite', function(qid)
    local q = quest(qid)
    if not q then return nil end
    for _, m in ipairs(q.k or {}) do
        local mb = mob(m)
        if mb and P.ELITE[mb.rk] then return true end
    end
    for _, it in ipairs(q.i or {}) do
        local i2 = item(it)
        local nd = i2 and i2.nd
        if nd and #nd > 0 then
            local all = true
            for _, m in ipairs(nd) do
                local mb = mob(m)
                if not (mb and P.ELITE[mb.rk]) then all = false; break end
            end
            if all then return true end
        end
    end
    return false
end)

-- The class quests (QuestieDB's class mask set), found once in the packed data. QUEST-29b (11-29: "you had me go all
-- the way to darnassus for a camping 101 leatherworking but idlewood is not a leatherworker, those quests only apply to
-- your professions"): one that asks a profession is that profession's quest, never a class quest (Forever gives each
-- "Camping 101: <profession>" to a group of classes: Lyreena Duskblade's Leatherworking one to hunters, rogues and
-- druids). A rogue's Lockpicking or Poisons quest stays a class quest.
P.PROFESSION_SKILLS = {[171] = true, [164] = true, [333] = true, [202] = true, [182] = true, [165] = true, [186] = true,
    [393] = true, [197] = true, [185] = true, [129] = true, [356] = true}
P:answer('classQuests', function()
    if classList then return classList end
    local out, D = {}, data()
    for id, src in pairs(D and D.quests or {}) do
        local c, sk
        if type(src) == 'string' then
            c, sk = tonumber(src:match('[{,]c=(%d+)')), tonumber(src:match('[{,]sk={(%d+)'))
        elseif type(src) == 'table' then
            c, sk = tonumber(src.c), type(src.sk) == 'table' and tonumber(src.sk[1]) or nil
        end
        if c and c ~= 0 and not (sk and P.PROFESSION_SKILLS[sk]) then out[#out + 1] = tonumber(id) or id end
    end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    classList = out
    return out
end)

-- QUEST-29i (12-07, Corwin Brightwell, a human priest, sent to Laurna Morninglight in Darnassus for Confounding Flash,
-- and she had no quest for him: "we need to figure something out with these dumb ass class quests. i'm HUMAN. class quests that START outside of Stormwind at the priest trainers are PROBABLY NOT FOR ME."): Forever gives some class quests one copy for each race, at that
-- race's own trainer (Divine Grace, Confounding Flash), and the quest data lists every copy for every race of the side.
-- A class quest sharing its title with another class quest, whose every giver stands in another race's home (its
-- starting zone or capital) and none in his, is that race's copy, never his. A race list naming his race and at most one
-- more is believed; a quest given out in the world, or one of a kind (the Whirlwind Axe's The Islander), stays.
P.HOMES = {[1] = {1429, 1453}, [3] = {1426, 1455}, [7] = {1426, 1455}, [4] = {1438, 1457}, [2] = {1411, 1454},
           [8] = {1411, 1454}, [5] = {1420, 1458}, [6] = {1412, 1456}}
local homeOf, titleCount
local function raceBits(ra)
    local n = 0
    for r = 1, 8 do if hasBit(ra, 2 ^ (r - 1)) then n = n + 1 end end
    for _, b in pairs(P.RACE_BITS) do if hasBit(ra, b) then n = n + 1 end end                  -- DATA-32: Skyborne
    return n
end
function P.otherRaceCopy(qid, raceId)
    raceId = tonumber(raceId)
    local mine = raceId and P.HOMES[raceId]
    if not mine then return false end                                   -- a race with no home here (Forever's own)
    local q = quest(qid)
    if not (q and (q.c or 0) ~= 0) then return false end
    if (q.ra or 0) ~= 0 and hasBit(q.ra, P.raceBit(raceId)) and raceBits(q.ra) <= 2 then return false end
    if not titleCount then
        titleCount = {}
        for _, id in ipairs(FS.ask('Quest data', 'classQuests') or {}) do
            local x = quest(id)
            if x and x.n then titleCount[x.n] = (titleCount[x.n] or 0) + 1 end
        end
    end
    if (titleCount[q.n or ''] or 0) < 2 then return false end
    if not homeOf then
        homeOf = {}
        for _, maps in pairs(P.HOMES) do for _, m in ipairs(maps) do homeOf[m] = true end end
    end
    local his = {}
    for _, m in ipairs(mine) do his[m] = true end
    local any = false
    for _, n in ipairs(q.sn or {}) do
        local g = npc(n)
        local m = g and tonumber(g.map)
        if m then
            if his[m] or not homeOf[m] then return false end            -- a giver at his home, or out in the world
            any = true
        end
    end
    return any
end
P:answer('otherRaceCopy', P.otherRaceCopy)

-- QUEST-11a (the quest pantry, Services/Quests.lua): the quests with items to bring whose level is lo..hi, found once in
-- the packed data (no quest unpacked to find them).
local itemLevels
P:answer('withItemsAt', function(lo, hi)
    lo, hi = tonumber(lo), tonumber(hi)
    if not (lo and hi) then return {} end
    if not itemLevels then
        itemLevels = {}
        local D = data()
        for id, src in pairs(D and D.quests or {}) do
            local l, has
            if type(src) == 'string' then l, has = tonumber(src:match('[{,]l=(%d+)')), src:find('[{,]i={') ~= nil
            elseif type(src) == 'table' then l, has = tonumber(src.l), type(src.i) == 'table' and #src.i > 0 end
            if l and has then
                itemLevels[l] = itemLevels[l] or {}
                table.insert(itemLevels[l], tonumber(id) or id)
            end
        end
    end
    local out = {}
    for l = lo, hi do for _, id in ipairs(itemLevels[l] or {}) do out[#out + 1] = id end end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end)

-- The quest givers that stand on a map, with the quests each starts.
P:answer('giversOn', function(map)
    map = tonumber(map)
    local D = data()
    if not (map and D and D.npcs) then return nil end
    local out = {}
    for id, n in pairs(D.npcs) do
        if n[4] == map and n[8] and #n[8] > 0 then out[#out + 1] = id end
    end
    if #out == 0 then return nil end                   -- the contract: what the data lacks is nothing
    table.sort(out)
    return out
end)

-- JOURNEY-17e (11-30: Farstride's The Missing Scholar, 92850, done in his log, is in no quest list: Fillion Flamebreeze's
-- own record ends it, and the whole Zephras chain after it waited on that turn-in): the NPCs whose lists end a quest.
local endIndex
P:answer('endersOf', function(qid)
    qid = tonumber(qid)
    local D = data()
    if not (qid and D and D.npcs) then return nil end
    if not endIndex then
        endIndex = {}
        for id, n in pairs(D.npcs) do
            for _, q in ipairs(n[9] or {}) do
                endIndex[q] = endIndex[q] or {}
                table.insert(endIndex[q], id)
            end
        end
    end
    if endIndex[qid] then return endIndex[qid] end
    local F = fixes()                                  -- DATA-22: the game data's turn-in, when QuestieDB has none
    return F and F.ends and F.ends[qid] or nil         -- the contract: what the data lacks is nothing
end)

-- The dungeon a quest belongs to (its zone is the dungeon's): name, area.
P:answer('dungeonOf', function(qid)
    local D = data()
    if not (D and D.dungeons) then return nil end
    if not dungeonIndex then
        dungeonIndex = {}
        for a, d in pairs(D.dungeons) do
            dungeonIndex[a] = a
            for _, b in ipairs(d[3] or {}) do dungeonIndex[b] = a end
        end
    end
    local q = quest(qid)
    local a = q and (q.z or 0) > 0 and dungeonIndex[q.z]
    if a then return D.dungeons[a][1], a end
end)

-- The stories: {zone, finale, xp, steps}, by zone and by quest.
local function stories()
    if storyIndex then return storyIndex end
    local byZone, byQuest = {}, {}
    local D = data()
    for i, s in ipairs(D and D.stories or {}) do
        local st = {zone = s[1], finale = s[2], xp = s[3], steps = s[4], i = i}
        byZone[st.zone] = byZone[st.zone] or {}
        table.insert(byZone[st.zone], st)
        for _, q in ipairs(st.steps) do
            byQuest[q] = byQuest[q] or {}
            table.insert(byQuest[q], st)
        end
    end
    storyIndex = {byZone = byZone, byQuest = byQuest}
    return storyIndex
end
P:answer('stories', function(zone) return stories().byZone[tonumber(zone)] end)
P:answer('storiesOf', function(qid) return stories().byQuest[tonumber(qid)] end)
P:answer('mailboxes', function() local D = data(); return D and D.mailboxes end)

-- Find: QuestieDB's NPCs of his side by name or by title (DATA-19: "Shaman Trainer", "Banker", Forever's own), at most 40.
P:answer('find', function(words)
    local D = data()
    if not (D and D.npcs) then return nil end
    local me, out = FS.game.side(), {}
    for id, n in pairs(D.npcs) do
        if #out >= 40 then break end
        local hit = n[1] and (n[1]:lower():find(words, 1, true) or (type(n[2]) == 'string' and n[2]:lower():find(words, 1, true)))
        if hit and n[4] and (not n[3] or n[3]:find(me, 1, true)) then
            out[#out + 1] = {kind = 'npc', name = n[1], words = n[1] .. ((n[2] and n[2] ~= '') and (' <' .. n[2] .. '>') or ''),
                             place = {map = n[4], x = n[5], y = n[6], name = n[1], npc = id}, from = 'QuestieDB'}
        end
    end
    return out
end)

P:answer('debug', function()
    local n = {}
    for kind, c in pairs(cache) do
        local k = 0
        for _ in pairs(c) do k = k + 1 end
        n[kind] = k
    end
    return {stamp = FS.dataStamps and FS.dataStamps['QuestieData.lua'], unpacked = n}
end)
