-- QuestData: the quest data built from QuestieDB's Forever build (RULES.md QUEST-05, QUEST-17a; Data/QuestieData.lua,
-- written by build_questiedata.py). Each quest, mob, object and item is a string there, unpacked into its table the first
-- time it is asked for and kept, so the game holds only what has been used ("YES, USE IT FOR EVERYTHING", 11-23).
-- Pure data: no client calls here (the races and classes are passed in).
local _, NS = ...
local QD = {}
NS.QData = QD

QD.NEW_FROM = 90000                      -- QUEST-17a: Forever's own quests have ids from 90000
QD.ELITE = {[1] = true, [2] = true, [3] = true}   -- mob ranks: elite, rare elite, boss
QD.QUEST_ITEM = 12                       -- item class of a "Quest Item"

local function data() return NS.QuestieData end
local cache = {}
local function unpackOne(kind, id)
    id = tonumber(id)
    local D = data()
    local src = id and D and D[kind] and D[kind][id]
    if src == nil then return nil end
    local c = cache[kind]
    if not c then c = {}; cache[kind] = c end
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
        c[id] = v
    end
    return v or nil
end

function QD.loaded() local D = data(); return D ~= nil and D.quests ~= nil end
function QD.quest(id) return unpackOne('quests', id) end
function QD.mob(id) return unpackOne('mobs', id) end
function QD.object(id) return unpackOne('objects', id) end
function QD.item(id) return unpackOne('items', id) end
function QD.isNew(id) id = tonumber(id); return id ~= nil and id >= QD.NEW_FROM end
-- QUEST-07e (11-24, Borgus Steelhand: "doesn't have a quest": his "Business in Auberdine" is a breadcrumb to Darkshore's
-- 982, done long ago): whether a quest is offered to him now, by every rule QuestieDB keeps of when a quest appears.
-- who = {level, raceId, classId, done = set, inLog = set, skill = fn(skill id) -> rank or nil (nil: cannot tell),
-- rep = fn(faction) -> standing 1..8 or nil, knows = fn(spell id) -> true, false or nil}. Returns true, or false and why.
QD.SKILL_NAMES = {[171] = 'Alchemy', [164] = 'Blacksmithing', [333] = 'Enchanting', [202] = 'Engineering', [182] = 'Herbalism',
    [165] = 'Leatherworking', [186] = 'Mining', [393] = 'Skinning', [197] = 'Tailoring', [185] = 'Cooking', [129] = 'First Aid',
    [356] = 'Fishing', [40] = 'Poisons', [633] = 'Lockpicking'}
QD.REP_AT = {{42000, 8}, {21000, 7}, {9000, 6}, {3000, 5}, {0, 4}, {-3000, 3}, {-6000, 2}}
function QD.standingOf(value)
    value = tonumber(value) or 0
    for _, r in ipairs(QD.REP_AT) do if value >= r[1] then return r[2] end end
    return 1
end
local function anyIn(list, set) for _, e in ipairs(list or {}) do if set[e] then return e end end end
function QD.available(q, who)
    if type(q) ~= 'table' then q = QD.quest(q) end
    if not q then return false, 'not in the quest data' end
    who = who or {}
    local id, done, inLog, level = q.id, who.done or {}, who.inLog or {}, who.level or 1
    if done[id] then return false, 'done' end
    if inLog[id] then return false, 'in the log' end
    if q.rp then return false, 'repeatable' end
    if (q.r or 0) > level then return false, 'from level ' .. q.r end
    if (q.ml or 0) > 0 and level > q.ml then return false, 'only up to level ' .. q.ml end
    if not QD.fits(id, who.raceId, who.classId) then return false, 'not for his race or class' end
    if q.p1 and #q.p1 > 0 and not anyIn(q.p1, done) then return false, 'an earlier step first' end
    for _, p in ipairs(q.pg or {}) do if not done[p] then return false, 'earlier steps first' end end
    -- QUEST-21c: a breadcrumb the game showed (learned, Game/QuestNotes.lua) counts as QuestieDB's own
    local bf = q.bf or (QD.learnedCrumb and QD.learnedCrumb(id)) or nil
    if bf and (done[bf] or inLog[bf]) then return false, 'a breadcrumb to a quest done or taken' end
    local e = anyIn(q.ex, done) or anyIn(q.ex, inLog)
    if e then return false, 'one of a choice: ' .. e .. ' taken' end
    e = anyIn(q.db, done)
    if e then return false, 'closed by quest ' .. e end
    e = anyIn(q.uc, done)
    if e then return false, 'offered only until quest ' .. e end
    if q.sw and #q.sw > 0 and not anyIn(q.sw, done) then return false, 'offered once quest ' .. q.sw[1] .. ' is done' end
    if q.sk and who.skill then
        local rank = who.skill(q.sk[1])
        if rank ~= nil and rank < (q.sk[2] or 0) then
            return false, 'needs ' .. tostring(QD.SKILL_NAMES[q.sk[1]] or 'a skill') .. ' ' .. tostring(q.sk[2] or 0)
        end
    end
    if who.rep then
        local st = q.rep and who.rep(q.rep[1])
        if st and st < QD.standingOf(q.rep[2]) then return false, 'needs more reputation' end
        st = q.xrep and who.rep(q.xrep[1])
        if st and st > QD.standingOf(q.xrep[2]) then return false, 'his reputation is past it' end
    end
    if (q.spl or 0) ~= 0 and who.knows then
        local k = who.knows(math.abs(q.spl))
        if k == false and q.spl > 0 then return false, 'needs a spell he has not' end
        if k == true and q.spl < 0 then return false, 'a spell he has closes it' end
    end
    return true
end

-- QUEST-07d: QuestieDB's holiday and world-event categories (its sort keys): Winter Veil, the Harvest Festival, Children's
-- Week, Love is in the Air, Pilgrim's Bounty, Noblegarden, Brewfest, Midsummer, the Lunar Festival, the Darkmoon Faire,
-- the Day of the Dead, Seasonal, Hallow's End, the Scourge Invasion, the Ahn'Qiraj war effort.
QD.EVENT_SORTS = {[-404] = true, [-402] = true, [-378] = true, [-376] = true, [-375] = true, [-374] = true, [-370] = true,
    [-369] = true, [-366] = true, [-364] = true, [-41] = true, [-22] = true, [-21] = true, [-368] = true, [-365] = true}
function QD.isEvent(q)
    if type(q) ~= 'table' then q = QD.quest(q) end
    return q ~= nil and QD.EVENT_SORTS[q.z or 0] == true
end
function QD.unpacked(kind) local n = 0; for _ in pairs(cache[kind] or {}) do n = n + 1 end; return n end

-- 'ELWYNN_FOREST' -> 'Elwynn Forest'; the client's own map name wins where the game side reads one.
local SMALL = {of = true, the = true, ['and'] = true}
function QD.prettyName(enum)
    if type(enum) ~= 'string' or enum == '' then return nil end
    local words = {}
    for w in enum:lower():gmatch('[^_]+') do
        words[#words + 1] = (#words > 0 and SMALL[w]) and w or (w:sub(1, 1):upper() .. w:sub(2))
    end
    return table.concat(words, ' ')
end
-- A zone (QuestieDB's area id): {map = the client's uiMapID or nil, name}.
function QD.zone(area)
    local D = data()
    local z = D and D.zones and D.zones[tonumber(area)]
    if not z then return nil end
    return {map = (z[1] or 0) ~= 0 and z[1] or nil, name = QD.prettyName(z[2])}
end

-- Where a mob or object stands: {{map, x, y, spawns}, ...}, the most spawns first within each map.
function QD.spots(kind, id)
    local r = kind == 'object' and QD.object(id) or QD.mob(id)
    local out = {}
    for map, list in pairs(r and r.sp or {}) do
        for _, s in ipairs(list) do out[#out + 1] = {map = map, x = s[1], y = s[2], n = s[3]} end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.map < b.map end)
    return out
end

-- QUEST-29: the class quests (QuestieDB's class mask set), found once a session in the packed data.
function QD.classQuests()
    if QD._class then return QD._class end
    local out, D = {}, data()
    for id, src in pairs(D and D.quests or {}) do
        local c
        if type(src) == 'string' then c = tonumber(src:match('[{,]c=(%d+)'))
        elseif type(src) == 'table' then c = tonumber(src.c) end
        if c and c ~= 0 then out[#out + 1] = tonumber(id) or id end
    end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    QD._class = out
    return out
end
function QD.isClass(qid)
    local q = QD.quest(qid)
    return q ~= nil and (q.c or 0) ~= 0
end

-- Open to this race and class (the client's race and class ids: their bit is 2^(id-1)).
local function hasBit(mask, bit) return math.floor(mask / bit) % 2 == 1 end
function QD.fits(qid, raceId, classId)
    local q = QD.quest(qid)
    if not q then return false end
    if (q.ra or 0) ~= 0 and raceId and not hasBit(q.ra, 2 ^ (raceId - 1)) then return false end
    if (q.c or 0) ~= 0 and classId and not hasBit(q.c, 2 ^ (classId - 1)) then return false end
    return true
end

-- Elite (for the router's Elite tag): when a mob to kill is, or every mob that drops an item it needs is.
function QD.elite(qid)
    local q = QD.quest(qid)
    if not q then return false end
    for _, m in ipairs(q.k or {}) do
        local mob = QD.mob(m)
        if mob and QD.ELITE[mob.rk] then return true end
    end
    for _, it in ipairs(q.i or {}) do
        local item = QD.item(it)
        local nd = item and item.nd
        if nd and #nd > 0 then
            local all = true
            for _, m in ipairs(nd) do
                local mob = QD.mob(m)
                if not (mob and QD.ELITE[mob.rk]) then all = false; break end
            end
            if all then return true end
        end
    end
    return false
end

-- Dungeons: area (and each of its other areas) -> the dungeon's area.
function QD.dungeonIndex()
    if QD._dun then return QD._dun end
    local t = {}
    local D = data()
    for a, d in pairs(D and D.dungeons or {}) do
        t[a] = a
        for _, b in ipairs(d[3] or {}) do t[b] = a end
    end
    QD._dun = t
    return t
end
-- The dungeon a quest belongs to (its zone is the dungeon's), for the router's dungeon quests: name, area.
function QD.dungeonOf(qid)
    local q = QD.quest(qid)
    local a = q and (q.z or 0) > 0 and QD.dungeonIndex()[q.z]
    if a then return data().dungeons[a][1], a end
end

-- QUEST-17a: the stories. Each {zone, finale, xp, steps = {...}, i}; by zone and by quest.
function QD.storyIndex()
    if QD._stories then return QD._stories end
    local byZone, byQuest, all = {}, {}, {}
    local D = data()
    for i, s in ipairs(D and D.stories or {}) do
        local st = {zone = s[1], finale = s[2], xp = s[3], steps = s[4], i = i}
        all[#all + 1] = st
        byZone[st.zone] = byZone[st.zone] or {}
        table.insert(byZone[st.zone], st)
        for _, q in ipairs(st.steps) do
            byQuest[q] = byQuest[q] or {}
            table.insert(byQuest[q], st)
        end
    end
    QD._stories = {all = all, byZone = byZone, byQuest = byQuest}
    return QD._stories
end
function QD.stories(zone) return QD.storyIndex().byZone[tonumber(zone)] or {} end
function QD.storiesOf(qid) return QD.storyIndex().byQuest[tonumber(qid)] or {} end
function QD.allStories() return QD.storyIndex().all end

---------------------------------------------------------------------------------------------------
-- QUEST-06a: a quest in his log, located. lq = the log's entry (Game/Readers.lua R.quests: id, title, objs, complete);
-- npcPlace(npcId) -> place {map, x, y (0-1)}, name: where an NPC stands (his own sightings first; the game side passes
-- it in). Returns {id, title, known, complete, objectives = {{kind, name, have, need, done, target, many, spots}},
-- turnIn = {spots}, turnInName}; every spot {map, x, y (0-1), n spawns}.
local function norm(s)
    s = tostring(s or ''):lower():gsub('%s+slain$', ''):gsub('[^%w%s]', ''):gsub('%s+', ' ')
    return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end
local function asPlaces(list)
    local out = {}
    for _, s in ipairs(list) do
        -- QUEST-10d: QuestieDB's "inside an instance" (-1, -1 on the instance's map) is no place
        if s.map and s.map > 0 and (s.x or -1) >= 0 and (s.y or -1) >= 0 then
            out[#out + 1] = {map = s.map, x = s.x / 100, y = s.y / 100, n = s.n, name = s.name}
        end
    end
    return out
end
-- An item's spots are its droppers' (11-24, his screenshot: "Collect Spotted Sunfish 4/10 · Spotted Sunfish" named the
-- item, not the murlocs to kill): each spot carries the mob's or the object's name.
-- A rare or a boss that drops it too is passed over while ordinary mobs drop it (Westfall's Murloc Eye: Gobbler, a rare,
-- came first).
QD.RARE = {[2] = true, [3] = true, [4] = true}
local function itemSpots(item)
    local out = {}
    if not item then return out end
    local common = false
    for _, m in ipairs(item.nd or {}) do
        local mob = QD.mob(m)
        if mob and not QD.RARE[mob.rk] then common = true; break end
    end
    for _, m in ipairs(item.nd or {}) do
        local mob = QD.mob(m)
        if not (common and mob and QD.RARE[mob.rk]) then
            for _, s in ipairs(QD.spots('mob', m)) do s.name = mob and mob.n; out[#out + 1] = s end
        end
    end
    for _, o in ipairs(item.od or {}) do
        local ob = QD.object(o)
        for _, s in ipairs(QD.spots('object', o)) do s.name = ob and ob.n; out[#out + 1] = s end
    end
    return out
end
-- QUEST-27, QUEST-28: an item's droppers (a rare or a boss passed over while ordinary mobs drop it, as its spots), the
-- highest level among them, and the best of their lowest levels (one whose every kill may pay).
function QD.droppers(item)
    local ids, top, low = {}, nil, nil
    if not item then return ids, nil, nil end
    local common = false
    for _, m in ipairs(item.nd or {}) do
        local mob = QD.mob(m)
        if mob and not QD.RARE[mob.rk] then common = true; break end
    end
    for _, m in ipairs(item.nd or {}) do
        local mob = QD.mob(m)
        if not (common and mob and QD.RARE[mob.rk]) then
            ids[#ids + 1] = m
            local l = mob and (mob.l2 or mob.l1)
            if l and (not top or l > top) then top = l end
            local l1 = mob and (mob.l1 or mob.l2)
            if l1 and (not low or l1 > low) then low = l1 end
        end
    end
    return ids, top, low
end

-- QUEST-27 (11-25: "can we identify 'background quests'?"): how wide a set of spawn spots lies, in yards: 80% of its
-- spawns (each spot's count) within this of their middle, on the map most of them are on; nil when it cannot be told.
-- QD.toWorld(map, x, y) -> world x, y (yards) is the game's (Game/QuestTour.lua).
QD.WIDE = 400               -- yards: wider is a background objective (ours, from Dun Morogh: 814 and 520 wide, camps 92-208)
QD.WIDE_SHARE = 0.8
local spreadMemo = {}
function QD.spread(spots)
    if not (QD.toWorld and type(spots) == 'table' and #spots > 0) then return nil end
    local a, b = spots[1], spots[#spots]
    local key = #spots .. ':' .. tostring(a.map) .. ':' .. tostring(a.x) .. ':' .. tostring(a.y) .. ':' .. tostring(b.x) .. ':' .. tostring(b.y)
    local m = spreadMemo[key]
    if m == nil then
        m = QD.spreadOf(spots) or false
        spreadMemo[key] = m
    end
    return m or nil
end
function QD.spreadOf(spots)
    local byMap = {}
    for _, s in ipairs(spots) do byMap[s.map] = (byMap[s.map] or 0) + (tonumber(s.n) or 1) end
    local map, most
    for m, n in pairs(byMap) do if not most or n > most then map, most = m, n end end
    local pts, total, cx, cy = {}, 0, 0, 0
    for _, s in ipairs(spots) do
        if s.map == map then
            local wx, wy = QD.toWorld(s.map, s.x, s.y)
            if wx and wy then
                local n = tonumber(s.n) or 1
                pts[#pts + 1] = {wx, wy, n}
                total, cx, cy = total + n, cx + wx * n, cy + wy * n
            end
        end
    end
    if total <= 0 then return nil end
    cx, cy = cx / total, cy / total
    for _, p in ipairs(pts) do p[4] = math.sqrt((p[1] - cx) ^ 2 + (p[2] - cy) ^ 2) end
    table.sort(pts, function(a, b) return a[4] < b[4] end)
    local acc = 0
    for _, p in ipairs(pts) do
        acc = acc + p[3]
        if acc >= total * QD.WIDE_SHARE then return p[4] end
    end
    return pts[#pts][4]
end
function QD.background(spots)
    local d = QD.spread(spots)
    return d ~= nil and d > QD.WIDE, d
end
-- QUEST-27b: the spot where the most of them spawn.
function QD.densest(spots)
    local best
    for _, s in ipairs(spots or {}) do if not best or (tonumber(s.n) or 1) > (tonumber(best.n) or 1) then best = s end end
    return best
end

function QD.candidates(q)
    local c = {}
    -- QUEST-07h: a monster's level (the middle of its range) and elite, for its kills' experience
    local function lvlOf(mob) return mob and mob.l1 and math.floor(((mob.l1 or 0) + (mob.l2 or mob.l1 or 0)) / 2 + 0.5) or nil end
    for _, m in ipairs(q.k or {}) do
        local mob = QD.mob(m)
        c[#c + 1] = {kind = 'monster', name = mob and mob.n, spots = asPlaces(QD.spots('mob', m)), lvl = lvlOf(mob),
            elite = mob and QD.ELITE[mob.rk] and true or nil,
            ids = {m}, lvlMax = mob and (mob.l2 or mob.l1) or nil, lvlMin = mob and (mob.l1 or mob.l2) or nil}   -- QUEST-27, 28
    end
    for _, o in ipairs(q.o or {}) do
        local ob = QD.object(o)
        c[#c + 1] = {kind = 'object', name = ob and ob.n, spots = asPlaces(QD.spots('object', o))}
    end
    for _, it in ipairs(q.i or {}) do
        local item = QD.item(it)
        local ids, top, low = QD.droppers(item)                                         -- QUEST-27, QUEST-28
        c[#c + 1] = {kind = 'item', name = item and item.n, spots = asPlaces(itemSpots(item)), many = item and item.many == 1 or nil,
            ids = ids, lvlMax = top, lvlMin = low, objects = item and item.od and #item.od > 0 or nil}
    end
    for _, kc in ipairs(q.kc or {}) do
        local credit = QD.mob(kc[1])
        local spots = {}
        local first = kc[2] and kc[2][1] and QD.mob(kc[2][1])
        for _, m in ipairs(kc[2] or {}) do for _, s in ipairs(QD.spots('mob', m)) do spots[#spots + 1] = s end end
        local top, low
        for _, m in ipairs(kc[2] or {}) do
            local mob = QD.mob(m)
            local l = mob and (mob.l2 or mob.l1)
            if l and (not top or l > top) then top = l end
            local l1 = mob and (mob.l1 or mob.l2)
            if l1 and (not low or l1 > low) then low = l1 end                -- QUEST-28: the best of them, at its lowest
        end
        c[#c + 1] = {kind = 'monster', name = credit and credit.n, spots = asPlaces(spots), lvl = lvlOf(first),
            elite = first and QD.ELITE[first.rk] and true or nil, ids = kc[2], lvlMax = top, lvlMin = low}
    end
    if q.tr then c[#c + 1] = {kind = 'event', name = q.tr[1], spots = asPlaces({{map = q.tr[2], x = q.tr[3], y = q.tr[4], n = 1}})} end
    return c
end
local function matchObjective(o, cands, used)
    local want = norm(o.name)
    local best
    for i, c in ipairs(cands) do
        if not used[i] and c.name then
            local n = norm(c.name)
            if n == want then best = i; break end
            if not best and want ~= '' and (want:find(n, 1, true) or n:find(want, 1, true)) then best = i end
        end
    end
    if not best then                                            -- the only one left of its kind
        local only
        for i, c in ipairs(cands) do
            if not used[i] and (c.kind == o.kind or (o.kind == 'event' and c.kind == 'event')) then
                if only then only = false; break end
                only = i
            end
        end
        best = only or nil
    end
    if best then used[best] = true; return cands[best] end
end
function QD.locate(lq, npcPlace)
    local qid = tonumber(lq and lq.id)
    local q = qid and QD.quest(qid)
    local out = {id = qid or (lq and lq.id), title = lq and lq.title, known = q ~= nil, complete = lq and lq.complete or nil,
        objectives = {}, turnIn = {}}
    if not q then return out end
    local cands, used = QD.candidates(q), {}
    for _, o in ipairs(lq.objs or {}) do
        local c = matchObjective(o, cands, used)
        out.objectives[#out.objectives + 1] = {kind = o.kind, name = o.name, have = o.have, need = o.need, done = o.done,
            target = c and c.name or nil, many = c and c.many or nil, spots = c and c.spots or {},
            ids = c and c.ids or nil, lvlMax = c and c.lvlMax or nil, lvlMin = c and c.lvlMin or nil,
            ckind = c and c.kind or nil}                                                                     -- QUEST-27, 28
    end
    for _, n in ipairs(q.fn or {}) do
        local p, name = nil, nil
        if npcPlace then p, name = npcPlace(n) end
        if p and p.map then
            out.turnIn[#out.turnIn + 1] = {map = p.map, x = p.x, y = p.y, n = 1}
            out.turnInName = out.turnInName or name
        end
    end
    for _, o in ipairs(q.fo or {}) do
        local ob = QD.object(o)
        for _, s in ipairs(asPlaces(QD.spots('object', o))) do out.turnIn[#out.turnIn + 1] = s end
        out.turnInName = out.turnInName or (ob and ob.n)
    end
    return out
end

-- How much there is, for Send debug.
function QD.counts()
    local D = data()
    if not D then return nil end
    local out = {}
    for _, k in ipairs({'npcs', 'quests', 'mobs', 'objects', 'items', 'zones', 'dungeons'}) do
        local n = 0
        for _ in pairs(D[k] or {}) do n = n + 1 end
        out[k] = n
    end
    out.stories = #(D.stories or {})
    out.unpacked = {quests = QD.unpacked('quests'), mobs = QD.unpacked('mobs'), items = QD.unpacked('items')}
    return out
end
