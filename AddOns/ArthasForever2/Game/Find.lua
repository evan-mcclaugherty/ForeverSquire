-- Find: places, trainers and vendors by kind, nearest first (docs/history/REDESIGN.md step E, "the companion's Find
-- menu: one click points the arrow at the nearest one"). Live captures first, then the guide (DATA-09):
-- an NPC he has met stands where he met it; the guide fills the rest, this faction's and the neutral
-- towns' (DATA-10), its positions corrected per map from the NPCs he has met (DATA-11, Q-MAP-07).
-- The Find menu (UI/Find.lua) and Browse's Places (UI/Browse.lua) both read these lists.
local _, NS = ...
local G, U = NS.Game, NS.U
local F = {}
NS.Find = F

F.SAME_SPOT = 30              -- yd: a guide place this close to one he recorded is that one (ours)
F.FIX_MIN, F.FIX_EPS, F.FIX_SPREAD, F.FIX_STRETCH = 4, 0.004, 0.30, 0.05   -- DATA-11 (Q-MAP-07's numbers)

-- What can be found. `class`: only for that class; `guide`: the guide's word for it.
F.PLACES = {
    {key = 'mailbox', title = 'Mailbox'}, {key = 'bank', title = 'Bank'}, {key = 'house', title = 'Auction house'},
    {key = 'repair', title = 'Repair'}, {key = 'flight', title = 'Flight master'}, {key = 'inn', title = 'Innkeeper'},
}
F.TRAINERS = {
    {key = 'class', title = 'Class trainer'}, {key = 'profession', title = 'Profession trainer', pick = true},
    {key = 'weaponmaster', title = 'Weapon master'}, {key = 'pet', title = 'Pet trainer', class = 'HUNTER'},
    {key = 'stable', title = 'Stable master', class = 'HUNTER'},
}
F.VENDORS = {
    {key = 'anyvendor', title = 'Closest vendor'},                                        -- UI-44b: room in the bags
    {key = 'food', title = 'Food and drink', guide = 'food'}, {key = 'ammo', title = 'Ammo', guide = 'ammo', class = 'HUNTER'},
    {key = 'poison', title = 'Poison supplies', guide = 'poison', class = 'ROGUE'},
    {key = 'reagent', title = 'Class reagents', guide = 'reagent', notClass = {WARRIOR = true, HUNTER = true, ROGUE = true}},
    {key = 'trade', title = 'Trade supplies', guide = 'trade'}, {key = 'fishing', title = 'Fishing supplies', guide = 'fishing'},
    {key = 'weapons', title = 'Weapons', guide = 'weapon'}, {key = 'armor', title = 'Armor', guide = 'armor'},
    {key = 'bags', title = 'Bags', guide = 'bag'}, {key = 'favor', title = "Merchant's Favor"},
}
F.PROFESSIONS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Herbalism',
    'Mining', 'Skinning', 'Cooking', 'First Aid', 'Fishing'}

-- The same lists as build_guidedata.py's, for the vendors he has met (their stock as he saw it).
local function set(list) local t = {}; for _, v in ipairs(list) do t[v] = true end; return t end
F.POISON_SUPPLIES = set{2928, 2930, 5173, 8923, 8924, 5140}
F.CLASS_REAGENTS = set{17020, 17021, 17026, 17028, 17029, 17030, 17031, 17032, 17033, 17034, 17035, 17036, 17037,
    17038, 17056, 17057, 17058, 5565, 16583}
F.TRADE_SUPPLIES = set{2320, 2321, 4291, 8343, 14341, 3371, 3372, 8925, 18256, 2880, 3466}
F.FISHING_SUPPLIES = set{6256, 6365, 6529, 6530, 6532, 6533}
F.GEAR_MIN = 3

-- The boats and zeppelins (UI-27: a boat leg first): {name, side, from = {uiMapID, x, y}, to = where it
-- lands}. Classic's routes and docks (ours, adjustable: Forever may have more).
local MENETHIL, AUBERDINE, THERAMORE = {1437, 0.046, 0.571}, {1439, 0.324, 0.438}, {1445, 0.715, 0.563}
local TIRISFAL, GROMGOL, DUROTAR = {1420, 0.607, 0.587}, {1434, 0.314, 0.291}, {1411, 0.507, 0.130}
local BOOTY, RATCHET = {1434, 0.259, 0.731}, {1413, 0.637, 0.386}
F.ROUTES = {
    {name = 'the boat at Menethil Harbor', side = 'A', from = MENETHIL, to = AUBERDINE},
    {name = 'the boat at Menethil Harbor', side = 'A', from = MENETHIL, to = THERAMORE},
    {name = 'the boat at Auberdine', side = 'A', from = AUBERDINE, to = MENETHIL},
    {name = 'the boat at Theramore', side = 'A', from = THERAMORE, to = MENETHIL},
    {name = 'the zeppelin at Tirisfal Glades', side = 'H', from = TIRISFAL, to = DUROTAR},
    {name = "the zeppelin at Grom'gol", side = 'H', from = GROMGOL, to = DUROTAR},
    {name = 'the zeppelin outside Orgrimmar', side = 'H', from = DUROTAR, to = TIRISFAL},
    {name = 'the zeppelin outside Orgrimmar', side = 'H', from = DUROTAR, to = GROMGOL},
    {name = 'the boat at Booty Bay', side = 'AH', from = BOOTY, to = RATCHET},
    {name = 'the boat at Ratchet', side = 'AH', from = RATCHET, to = BOOTY},
}

local function store() return NS.store end
local function fact(kind, key) local s = store(); return s and (s:get(kind, key)) end
local function guide() return type(NS.GuideData) == 'table' and NS.GuideData or {} end

---------------------------------------------------------------------------------------------------
-- Who he is.

function F.side()
    local f = G.call('UnitFactionGroup', 'player')
    if f == 'Horde' then return 'H' elseif f == 'Alliance' then return 'A' end
    return nil
end
function F.class() return select(2, G.call('UnitClass', 'player')) end

-- A guide NPC this faction may use: its side, or the neutral towns' (DATA-10: "AH").
local function friendly(side, mine)
    if not mine then return true end
    return tostring(side or ''):find(mine, 1, true) ~= nil
end
F.friendly = friendly

-- Whether a kind of the menus is for this class.
function F.forClass(entry, class)
    class = class or F.class()
    if entry.class and entry.class ~= class then return false end
    if entry.notClass and entry.notClass[class or ''] then return false end
    return true
end

---------------------------------------------------------------------------------------------------
-- Guide positions, corrected per map from the NPCs he has met (DATA-11, Q-MAP-07: Redridge's guide
-- stood 5.1% across, Stormwind's map is drawn larger). Each axis on its own: a stretch (Theil-Sen,
-- so one NPC that moved does not pull it) only when the NPCs met spread over 30% of the map and it
-- stretches 5% or more; else a shift (the median difference); none within 0.4% at the map's middle.

local function median(t)
    table.sort(t)
    local n = #t
    if n == 0 then return nil end
    if n % 2 == 1 then return t[(n + 1) / 2] end
    return (t[n / 2] + t[n / 2 + 1]) / 2
end

function F.fitAxis(pairs, i, j)
    local slopes = {}
    for a = 1, #pairs do
        for b = a + 1, #pairs do
            local dx = pairs[b][i] - pairs[a][i]
            if math.abs(dx) > 0.01 then slopes[#slopes + 1] = (pairs[b][j] - pairs[a][j]) / dx end
        end
    end
    local slope = median(slopes) or 1
    local shifts = {}
    for _, p in ipairs(pairs) do shifts[#shifts + 1] = p[j] - slope * p[i] end
    return slope, median(shifts) or 0
end

local function axis(list, i, j)
    local lo, hi, diffs = math.huge, -math.huge, {}
    for _, p in ipairs(list) do
        lo, hi = math.min(lo, p[i]), math.max(hi, p[i])
        diffs[#diffs + 1] = p[j] - p[i]
    end
    local slope, shift = F.fitAxis(list, i, j)
    if hi - lo >= F.FIX_SPREAD and math.abs(slope - 1) >= F.FIX_STRETCH then return slope, shift end
    return 1, median(diffs) or 0
end

-- {[map] = {ax, bx, ay, by, n}} from every vendor and trainer he has met that the guide also has.
function F.learnFixes()
    local g = guide()
    local byMap = {}
    local facts = store() and store().db.facts or {}
    for _, kind in ipairs({'vendor', 'trainer'}) do
        for npc, rec in pairs(facts[kind] or {}) do
            local v = rec.v
            local p = type(v) == 'table' and v.place
            local n = g.npcs and g.npcs[tonumber(npc) or -1]
            local z = n and g.zones and g.zones[n[3]]
            if p and p.map and p.x and p.y and z and z[2] == p.map and rec.src ~= 'guide' then
                byMap[p.map] = byMap[p.map] or {}
                table.insert(byMap[p.map], {n[4] / 100, n[5] / 100, p.x, p.y})
            end
        end
    end
    local fixes = {}
    for map, list in pairs(byMap) do
        if #list >= F.FIX_MIN then
            local ax, bx = axis(list, 1, 3)
            local ay, by = axis(list, 2, 4)
            local off = math.max(math.abs((ax - 1) * 0.5 + bx), math.abs((ay - 1) * 0.5 + by))
            if off > F.FIX_EPS then fixes[map] = {ax = ax, bx = bx, ay = ay, by = by, n = #list} end
        end
    end
    return fixes
end

local fixCache, fixRev
function F.fix(map)
    local s = store()
    local rev = s and (s:kindRev('vendor') .. ':' .. s:kindRev('trainer')) or ''
    if not fixCache or fixRev ~= rev then fixCache, fixRev = F.learnFixes(), rev end
    return fixCache[map]
end
function F.forgetFixes() fixCache = nil end

-- A guide spot (zone n, x, y in percent) as a place record, corrected (DATA-11).
-- QUEST-05a (QuestieDB's Forever build where it is better, compared first, compare_questie.py; QUEST-05c, the farm list's
-- mobs, is in Data/FarmData.lua itself). QUEST-05b (compared 11-24: QuestieDB 189 mailboxes to the guide's 60, the 52 both have at one spot, Forever's new
-- zones and remade capitals only in QuestieDB): the mailboxes known from data, {{place = {map, x, y (0-1)}, side, key}}:
-- QuestieDB's on each map it has them for (the guide's nearest box on the map gives its side; a capital's are its side's),
-- the guide's on the maps it has none for. His own (the place facts) still come first where they are used.
F.MAIL_SAME = 1.5           -- percent: a guide box this near one of QuestieDB's is the same box
F.CAPITAL_SIDE = {[1453] = 'A', [1455] = 'A', [1457] = 'A', [1454] = 'H', [1458] = 'H', [1456] = 'H'}
function F.mailboxSpots()
    if F._mail then return F._mail end
    local g = guide()
    local q = type(NS.QuestieData) == 'table' and NS.QuestieData or {}
    local guideBy, mapName = {}, {}
    for _, z in pairs(g.zones or {}) do if type(z) == 'table' and z[2] then mapName[z[2]] = mapName[z[2]] or z[1] end end
    local function nameOf(map)
        if mapName[map] == nil then
            local info = G.call('C_Map.GetMapInfo', map)
            mapName[map] = type(info) == 'table' and info.name or false
        end
        return mapName[map] or nil
    end
    for _, m in ipairs(g.places and g.places.mailbox or {}) do
        local z = g.zones and g.zones[m[1]]
        if type(m) == 'table' and z and z[2] then
            guideBy[z[2]] = guideBy[z[2]] or {}
            table.insert(guideBy[z[2]], m)
        end
    end
    local out, qMaps = {}, {}
    for _, b in ipairs(q.mailboxes or {}) do
        local map, x, y = b[1], b[2], b[3]
        qMaps[map] = true
        local side = F.CAPITAL_SIDE[map]
        if not side then                                    -- the guide's box there gives its side, else its nearest on the map
            local bd
            for _, m in ipairs(guideBy[map] or {}) do
                local d = math.sqrt((m[2] - x) ^ 2 + (m[3] - y) ^ 2)
                if not bd or d < bd then side, bd = m[4], d end
            end
        end
        out[#out + 1] = {place = {map = map, x = x / 100, y = y / 100, zone = nameOf(map)}, side = side or 'AH',
            key = map .. ':' .. string.format('%.1f:%.1f', x, y), src = 'questie'}
    end
    for map, list in pairs(guideBy) do
        if not qMaps[map] then
            for _, m in ipairs(list) do
                local p = F.guideSpot(m[1], m[2], m[3])
                if p then
                    out[#out + 1] = {place = p, side = m[4], key = map .. ':' .. string.format('%.1f:%.1f', m[2], m[3]), src = 'guide'}
                end
            end
        end
    end
    F._mail = out
    return out
end

function F.guideSpot(zi, x, y)
    local g = guide()
    local z = g.zones and g.zones[zi]
    if not (z and z[2] and x and y) then return nil end
    local p = {map = z[2], x = x / 100, y = y / 100, zone = z[1]}
    local fix = F.fix(p.map)
    if fix then p.x, p.y = fix.ax * p.x + fix.bx, fix.ay * p.y + fix.by end
    return p
end

-- DATA-19 (11-23: QuestieDB's Forever build found installed: "YES, USE IT FOR EVERYTHING, take FULL ADVANTAGE OF
-- EVERYTHING YOU CAN"; "if what we are using is old or questionable replace it with Queste"): Forever's own NPCs
-- (Data/QuestieData.lua, build_questiedata.py) come before the classic guide's for where an NPC stands, its name, side,
-- title and services, and add the NPCs the guide never had (Forever's own trainers, its quest givers). The guide stays
-- for what QuestieDB does not hold: what a vendor sells, what a trainer teaches, the mailboxes. What he met wins over both.
local function questie() return type(NS.QuestieData) == 'table' and NS.QuestieData or {} end
F.questie = questie
local zoneNames
local function zoneOf(map)
    if not zoneNames then
        zoneNames = {}
        for _, z in ipairs(guide().zones or {}) do zoneNames[z[2]] = z[1] end
    end
    if zoneNames[map] == nil then
        local info = G.call('C_Map.GetMapInfo', map)
        zoneNames[map] = type(info) == 'table' and info.name or false
    end
    return zoneNames[map] or nil
end
-- An NPC's spot in QuestieDB's data, its name and its row; nil when it has none.
function F.questieSpot(npc)
    local q = questie().npcs and questie().npcs[npc]
    if not (q and q[4] and q[5] and q[6]) then return nil end
    return {map = q[4], x = q[5] / 100, y = q[6] / 100, zone = zoneOf(q[4])}, q[1], q
end
-- Whether a QuestieDB NPC has a service (its bits: NS.QuestieData.flags).
function F.questieHas(q, flag)
    local bit = (questie().flags or {})[flag]
    return bit ~= nil and q and q[7] and math.floor(q[7] / bit) % 2 == 1 or false
end

-- Where an NPC stands: where he met it (a vendor or a trainer read), else QuestieDB's spot (DATA-19), else the guide's.
function F.npcPlace(npc)
    local v = fact('vendor', npc) or fact('trainer', npc)
    if v and v.place and (v.place.wx or v.place.map) then return v.place, v.name, 'live' end
    local qp, qname = F.questieSpot(npc)
    if qp then return qp, qname, 'guide' end
    local n = guide().npcs and guide().npcs[npc]
    if not n then return nil end
    return F.guideSpot(n[3], n[4], n[5]), n[1], 'guide'
end

---------------------------------------------------------------------------------------------------
-- World positions (Q-MAP-04), asked once per spot.

local located = {}
function F.locate(p)
    if not p or p.wx or not (p.map and p.x and p.y) then return p end
    local key = p.map .. ':' .. p.x .. ':' .. p.y
    local hit = located[key]
    if hit == nil then
        local loc = NS.Arrow and NS.Arrow.locate(p) or p
        hit = loc.wx and {continent = loc.continent, wx = loc.wx, wy = loc.wy} or false
        located[key] = hit
    end
    if not hit then return p end
    local out = {}
    for k, v in pairs(p) do out[k] = v end
    out.continent, out.wx, out.wy = hit.continent, hit.wx, hit.wy
    return out
end

---------------------------------------------------------------------------------------------------
-- A live vendor's kinds, from its stock as he saw it (the same tests as build_guidedata.py's).

local function infoOf(id)
    local i = fact('iteminfo', tostring(id))
    if i then return i.class, i.sub, i end
    local B = NS.Browse
    if B and B.itemKind then return B.itemKind(id) end
    return nil
end

local kindsCache, kindsRev = {}, nil
function F.vendorKinds(npc, v)
    local s = store()
    local rev = s and (s:kindRev('vendor') .. ':' .. s:kindRev('iteminfo')) or ''
    if kindsRev ~= rev then kindsCache, kindsRev = {}, rev end
    if kindsCache[npc] then return kindsCache[npc] end
    local out, weapons, armor = {}, 0, 0
    for key, it in pairs(v and v.items or {}) do
        local id = U.itemId(key)
        if it.favor then out.favor = true
        elseif id then
            local cls, sub = infoOf(id)
            if cls == 0 and sub == 5 then out.food = true end
            if cls == 6 and (sub == 2 or sub == 3) then out.ammo = true end
            if cls == 1 and (sub or 0) == 0 then out.bags = true end
            if cls == 2 and sub ~= 14 and sub ~= 20 then weapons = weapons + 1 end
            if cls == 4 and (sub == 1 or sub == 2 or sub == 3 or sub == 4 or sub == 6) then armor = armor + 1 end
            if F.POISON_SUPPLIES[id] then out.poison = true end
            if F.CLASS_REAGENTS[id] then out.reagent = true end
            if F.TRADE_SUPPLIES[id] then out.trade = true end
            if F.FISHING_SUPPLIES[id] then out.fishing = true end
        end
    end
    if weapons >= F.GEAR_MIN then out.weapons = true end
    if armor >= F.GEAR_MIN then out.armor = true end
    kindsCache[npc] = out
    return out
end

---------------------------------------------------------------------------------------------------
-- The candidates of a kind: {name, place, npc, src ('live'|'guide'), sub (a detail line)}.

local function guideTag(npc) local t = guide().trainers and guide().trainers[npc]; return t and t[1] end

-- Live and guide NPCs by a test on the guide npc (its side) and a list of guide ids; live NPCs met
-- that the guide also names win their place.
local function fromGuideNpcs(out, seen, ids, mine, title)
    local g = guide()
    for _, npc in ipairs(ids or {}) do
        local n = g.npcs and g.npcs[npc]
        if not seen[npc] and n and friendly(n[2], mine) then
            local place, name, src = F.npcPlace(npc)
            if place then
                seen[npc] = true
                out[#out + 1] = {name = name or n[1], place = place, npc = npc, src = src, sub = title}
            end
        end
    end
end

-- DATA-19: QuestieDB's NPCs of his side that pass a test on their row, each a candidate (one met wins its place).
local function fromQuestie(out, seen, test, mine, title, dedupe)
    local qs = questie().npcs or {}
    for _, npc in ipairs(U.keys(qs)) do
        local q = qs[npc]
        if not seen[npc] and friendly(q[3], mine) and test(q) then
            local place, name, src = F.npcPlace(npc)
            if place then
                seen[npc] = true
                out[#out + 1] = {name = name or q[1], place = place, npc = npc, src = src,
                    sub = title or (q[2] ~= '' and q[2]) or nil, dedupe = dedupe}
            end
        end
    end
end
-- QUEST-06f: the quest givers on the map he is on, each with the quests it has for this character now: open to his race
-- and class, his level at least the quest's, not done and not in his log, not a repeatable one, its earlier steps done
-- (any one of p1, all of pg). Only this map's givers are looked at (a zone's quests are unpacked, never the whole book).
F.QUEST_ABOVE = 10           -- QUEST-06f: a quest this many levels above him or more waits (ours)
-- QUEST-07d (11-24, his report: "Lieutenant Orrin only spawns when the Scourge Invasion world event is actively running";
-- the router sent him to Orrin for 25 minutes): an event's quest counts only while one of its givers has been seen
-- within F.EVENT_SEEN (Find's own sightings, UI-44b): then the event is on.
F.EVENT_SEEN = 3600          -- seconds (ours)
function F.seenLately(npcs)
    local seen = F.seenNpcs()
    for _, npc in ipairs(npcs or {}) do
        local r = seen[npc]
        if type(r) == 'table' and r.at and G.now() - r.at <= F.EVENT_SEEN then return true end
    end
    return false
end
-- QUEST-07e: who he is, for the quest data's one check (Core/QuestData.lua QD.available).
function F.who()
    local D = NS.QuestsDone
    local _, _, raceId = G.call('UnitRace', 'player')
    local _, _, classId = G.call('UnitClass', 'player')
    local me = G.charKey()
    local inLog = {}
    local log = NS.store and NS.store:get('quests', me)
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do if tonumber(e.id) then inLog[tonumber(e.id)] = true end end
    local skills = NS.store and NS.store:get('skills', me) or {}
    local reps = NS.store and NS.store:get('reps', me) or {}
    return {level = tonumber(G.call('UnitLevel', 'player')) or 1, raceId = raceId, classId = classId,
        done = D and D.set() or {}, inLog = inLog,
        skill = function(sid)
            local name = NS.QData.SKILL_NAMES[sid]
            if not name then return nil end
            local s = skills[name]
            if type(s) == 'table' then return tonumber(s.rank or s[1]) or 0 end
            return 0                                              -- the profession is not his
        end,
        rep = function(f) local v = type(reps) == 'table' and reps[f]; return tonumber(v) end,
        knows = function(spell)
            local k = G.call('IsPlayerSpell', spell)
            if k == nil then k = G.call('IsSpellKnown', spell) end
            if k == nil then return nil end
            return k and true or false
        end}
end
-- Whether a quest is open to him now: fn(id) -> its record or nil (Find's list, the router and QUEST-07g alike).
function F.questOpener(who)
    local QD, Nt = NS.QData, NS.QuestNotes
    local level = who.level or 1
    return function(id)
        local q = QD.quest(id)
        if not q then return nil end
        if (q.l or 0) > level + F.QUEST_ABOVE then return nil end        -- a festival's level-60 elder at 6
        if QD.isEvent(q) and not F.seenLately(q.sn) then return nil end   -- QUEST-07d: the event is on only if he saw its giver
        if Nt and Nt.isNotOffered(id) then return nil end                  -- QUEST-21: its giver did not offer it
        if not QD.available(q, who) then return nil end                   -- QUEST-07e
        return q
    end
end
-- QUEST-07i (11-24: the next "A Dark Threat Looms" starts at the Suspicious Barrel, and only NPCs were looked at): the
-- objects that start quests, {[object id] = {quest ids}}, from the quest data once.
function F.objectStarts()
    if F._objStarts then return F._objStarts end
    local QD = NS.QData
    local out = {}
    for id in pairs(questie().quests or {}) do
        local q = QD.quest(id)
        for _, o in ipairs(type(q) == 'table' and q.so or {}) do
            out[o] = out[o] or {}
            table.insert(out[o], id)
        end
    end
    F._objStarts = out
    return out
end
-- QUEST-07i: the objects that offer him quests now, as givers {map, obj, name, place, quests} (one a map: its spot with the
-- most spawns there); onMap: only that map's. `open` is F.questOpener's.
function F.objectGivers(onMap, open, yield)
    local QD = NS.QData
    local out, n = {}, 0
    for o, ids in pairs(F.objectStarts()) do
        n = n + 1
        if yield and n % F.GIVER_SLICE == 0 then yield() end
        local list = {}
        for _, id in ipairs(ids) do
            local q = open(id)
            if q then list[#list + 1] = q end
        end
        if #list > 0 then
            local ob = QD.object(o)
            local seen = {}
            for _, sp in ipairs(QD.spots('object', o)) do
                if sp.x >= 0 and sp.y >= 0 and not seen[sp.map] and (not onMap or sp.map == onMap) then
                    seen[sp.map] = true
                    out[#out + 1] = {map = sp.map, obj = o, name = ob and ob.n or 'an object', src = 'questie', quests = list,
                        place = {map = sp.map, x = sp.x / 100, y = sp.y / 100}}
                end
            end
        end
    end
    return out
end
-- QUEST-07g: the givers of every map but `skip`, with what each offers him now: {map, npc, name, place, quests}. Called in
-- a coroutine: `yield` is called every F.GIVER_SLICE NPCs.
F.GIVER_SLICE = 200
function F.giversElsewhere(skip, yield)
    local QD = NS.QData
    local qs = questie().npcs or {}
    if not (QD and QD.loaded()) then return {} end
    local mine, who = F.side(), F.who()
    local open, Nt = F.questOpener(who), NS.QuestNotes
    local out, n = {}, 0
    for npc, row in pairs(qs) do
        n = n + 1
        if yield and n % F.GIVER_SLICE == 0 then yield() end
        if row[4] and row[4] ~= skip and type(row[8]) == 'table' and friendly(row[3], mine) and not (Nt and Nt.isNotHere(npc)) then
            local list = {}
            for _, id in ipairs(row[8]) do
                local q = open(id)
                if q then list[#list + 1] = q end
            end
            if #list > 0 then
                local place, name = F.npcPlace(npc)
                if place then out[#out + 1] = {map = row[4], npc = npc, name = name or row[1], place = place, quests = list} end
            end
        end
    end
    for _, g in ipairs(F.objectGivers(nil, open, yield)) do                 -- QUEST-07i
        if g.map ~= skip then out[#out + 1] = g end
    end
    return out, who
end
function F.questGivers()
    local QD = NS.QData
    local qs = questie().npcs or {}
    if not (QD and QD.loaded()) then return {} end
    local here = NS.Pos and NS.Pos.read() or {}
    local map = here.map
    if not map then return {} end
    local mine = F.side()
    local who = F.who()
    local Nt = NS.QuestNotes
    local open = F.questOpener(who)
    local out = {}
    for _, npc in ipairs(U.keys(qs)) do
        local row = qs[npc]
        if row[4] == map and type(row[8]) == 'table' and friendly(row[3], mine) and not (Nt and Nt.isNotHere(npc)) then
            local list = {}
            for _, id in ipairs(row[8]) do
                local q = open(id)
                if q then list[#list + 1] = q end
            end
            if #list > 0 then
                table.sort(list, function(a, b) return (a.l or 0) < (b.l or 0) end)
                local place, name = F.npcPlace(npc)
                if place then
                    out[#out + 1] = {name = name or row[1], place = place, npc = npc, src = 'questie', quests = list,
                        sub = (#list == 1 and '1 quest: ' or (#list .. ' quests: ')) .. tostring(list[1].n)}
                end
            end
        end
    end
    for _, g in ipairs(F.objectGivers(map, open)) do                         -- QUEST-07i: a barrel, a poster, a book
        table.sort(g.quests, function(a, b) return (a.l or 0) < (b.l or 0) end)
        g.sub = (#g.quests == 1 and '1 quest: ' or (#g.quests .. ' quests: ')) .. tostring(g.quests[1].n)
        out[#out + 1] = g
    end
    return out
end
-- QUEST-07a: the same, one entry a quest: {quest, npc, name, place}.
function F.questsHere()
    local out = {}
    for _, g in ipairs(F.questGivers()) do
        for _, q in ipairs(g.quests) do out[#out + 1] = {quest = q, npc = g.npc, obj = g.obj, name = g.name, place = g.place} end
    end
    return out
end
F.PLACE_FLAG = {bank = 'BANKER', house = 'AUCTIONEER', repair = 'REPAIR', flight = 'FLIGHT_MASTER', inn = 'INNKEEPER',
    stable = 'STABLEMASTER'}
-- A trainer's title in QuestieDB for a kind of the menus: "Warrior Trainer", "Mining Trainer", "Expert Miner",
-- "Weapon Master", "Pet Trainer".
function F.trainerTitleFits(kind, arg, title)
    title = tostring(title or '')
    if kind == 'class' then
        local cls = F.class()
        local name = (LOCALIZED_CLASS_NAMES_MALE and cls and LOCALIZED_CLASS_NAMES_MALE[cls])
            or (cls and (cls:sub(1, 1) .. cls:sub(2):lower())) or ''
        return name ~= '' and title == name .. ' Trainer'
    end
    if kind == 'weaponmaster' then return title == 'Weapon Master' end
    if kind == 'pet' then return title == 'Pet Trainer' end
    if kind == 'profession' then
        local noun = NS.Prof and NS.Prof.NOUN and NS.Prof.NOUN[arg]
        return title:find(tostring(arg), 1, true) ~= nil or (noun ~= nil and title:find(noun, 1, true) ~= nil)
    end
    return false
end

-- Places he recorded himself (a list fact without NPCs: mailboxes, banks, houses), each a candidate.
local function fromPlaces(out, kind, title, keep)
    local now = NS.Game and NS.Game.now and NS.Game.now()
    for _, p in ipairs(fact('place', kind) or {}) do
        -- DATA-08b: a trade camp's bank or mailbox only on the day it was last seen (the spot changes)
        if (not keep or keep(p)) and NS.Know.placeToday(p, now) then
            out[#out + 1] = {name = p.name or title, place = p, npc = p.npc, src = 'live', sub = p.sub ~= '' and p.sub or nil}
        end
    end
end

-- A neutral house is never one of his (AH-63): by place, by auctioneer, or a guide NPC of no side.
local function neutralHouse(p, name, side)
    local L = NS.Lib
    if L and L.neutralPlace and L.neutralPlace(p) then return true end
    if L and L.NEUTRAL_AUCTIONEERS and name and L.NEUTRAL_AUCTIONEERS[name] then return true end
    return side ~= nil and side ~= 'A' and side ~= 'H'
end

function F.candidates(kind, arg)
    local g, mine, out, seen = guide(), F.side(), {}, {}
    local gp = g.places or {}
    if kind == 'mailbox' or kind == 'bank' or kind == 'house' then
        local title = ({mailbox = 'Mailbox', bank = 'Bank', house = 'Auction house'})[kind]
        fromPlaces(out, kind, title, kind == 'house' and function(p) return not neutralHouse(p) end or nil)
        local live = #out
        if kind == 'mailbox' then
            for _, m in ipairs(F.mailboxSpots()) do                           -- QUEST-05b
                if friendly(m.side, mine) then
                    out[#out + 1] = {name = 'Mailbox', place = {map = m.place.map, x = m.place.x, y = m.place.y, zone = m.place.zone},
                        src = m.src, dedupe = live}
                end
            end
        else
            for _, npc in ipairs(gp[kind] or {}) do
                local n = g.npcs and g.npcs[npc]
                local ok = false
                if n and kind == 'house' then
                    ok = n[2] == mine and not neutralHouse(nil, n[1], n[2])   -- his faction's only, never neutral (AH-63)
                elseif n then
                    ok = friendly(n[2], mine)
                end
                if ok then
                    local place, name, src = F.npcPlace(npc)
                    if place then
                        seen[npc] = true
                        out[#out + 1] = {name = name or n[1], place = place, npc = npc, src = src, sub = title, dedupe = live}
                    end
                end
            end
            -- DATA-19: QuestieDB's bankers and auctioneers (his faction's house only, never a neutral one: AH-63)
            fromQuestie(out, seen, function(q)
                if not F.questieHas(q, F.PLACE_FLAG[kind]) then return false end
                return kind ~= 'house' or (q[3] == mine and not neutralHouse(nil, q[1], q[3]))
            end, mine, title, live)
        end
    elseif kind == 'repair' then
        for npc, rec in pairs(store() and store().db.facts.vendor or {}) do
            local v = rec.v
            if type(v) == 'table' and v.repair and v.place then
                seen[npc] = true
                out[#out + 1] = {name = v.name, place = v.place, npc = npc, src = 'live', sub = 'Repair'}
            end
        end
        fromGuideNpcs(out, seen, gp.repair, mine, 'Repair')
        fromQuestie(out, seen, function(q) return F.questieHas(q, 'REPAIR') end, mine, 'Repair')          -- DATA-19
    elseif kind == 'flight' then
        for _, p in ipairs(fact('place', 'flight') or {}) do
            if p.npc then seen[p.npc] = true end
            out[#out + 1] = {name = p.name or 'Flight master', place = p, npc = p.npc, src = 'live', sub = 'Flight master'}
        end
        fromGuideNpcs(out, seen, gp.flight, mine, 'Flight master')
        fromQuestie(out, seen, function(q) return F.questieHas(q, 'FLIGHT_MASTER') end, mine, 'Flight master')   -- DATA-19
    elseif kind == 'inn' then
        fromGuideNpcs(out, seen, gp.inn, mine, 'Innkeeper')
        fromQuestie(out, seen, function(q) return F.questieHas(q, 'INNKEEPER') end, mine, 'Innkeeper')        -- DATA-19
        for npc, rec in pairs(store() and store().db.facts.vendor or {}) do
            local v = rec.v
            if not seen[npc] and type(v) == 'table' and v.place and tostring(v.name or ''):find('^Innkeeper') then
                out[#out + 1] = {name = v.name, place = v.place, npc = npc, src = 'live', sub = 'Innkeeper'}
            end
        end
    elseif kind == 'stable' then
        for _, p in ipairs(fact('place', 'stable') or {}) do
            if p.npc then seen[p.npc] = true end
            out[#out + 1] = {name = p.name or 'Stable master', place = p, npc = p.npc, src = 'live', sub = 'Stable master'}
        end
        fromGuideNpcs(out, seen, gp.stable, mine, 'Stable master')
        fromQuestie(out, seen, function(q) return F.questieHas(q, 'STABLEMASTER') end, mine, 'Stable master')   -- DATA-19
    elseif kind == 'questgiver' then
        for _, c in ipairs(F.questGivers()) do out[#out + 1] = c end                  -- QUEST-06f
    elseif kind == 'rank' then
        -- UI-14c: the trainers who teach one rank (seen teaching it first, else the guide's with it in their lessons)
        local prof, word = tostring(arg or ''):match('^(.-)|(%a+)$')
        local e = prof and F.rankEntry(prof, word)
        for _, npc in ipairs(e and e.lesson and e.lesson.npcs or {}) do
            local n = g.npcs and g.npcs[npc]
            if not seen[npc] and (not n or friendly(n[2], mine)) then
                local place, name, src = F.npcPlace(npc)
                if place then
                    seen[npc] = true
                    out[#out + 1] = {name = name, place = place, npc = npc, src = src, sub = word .. ' ' .. prof}
                end
            end
        end
    elseif kind == 'class' or kind == 'profession' or kind == 'weaponmaster' or kind == 'pet' then
        local tag = kind == 'class' and ('class:' .. tostring(F.class())) or (kind == 'weaponmaster' and 'weapon')
            or (kind == 'pet' and 'pet') or arg
        local ids = {}
        local T = NS.Train
        for _, npc in ipairs(U.keys(g.trainers or {})) do
            -- TRAIN-06b: a portal trainer (the guide calls it a mage trainer) is no class trainer
            if guideTag(npc) == tag and not (kind == 'class' and T and T.titleKind
                and T.titleKind(T.titleOf(npc), F.class()) == 'other') then ids[#ids + 1] = npc end
        end
        local sub = kind == 'profession' and (tostring(arg) .. ' trainer') or nil
        fromGuideNpcs(out, seen, ids, mine, sub)
        -- DATA-19: QuestieDB's trainers by their title (Forever's own the guide never had: Ingrid Dunwald, Shaman Trainer)
        fromQuestie(out, seen, function(q)
            return F.questieHas(q, 'TRAINER') and F.trainerTitleFits(kind, arg, q[2])
        end, mine, sub)
        -- TRAIN-04a: the trainers he met who teach his class's spells (Forever's own, the guide does not know them)
        if kind == 'class' and NS.Train and NS.Train.classTrainerIds and store() then
            local view = store():view()
            local me = NS.Game and NS.Game.charKey and NS.Game.charKey()
            local rec = me and view:get('trainRecord', me)
            local services = rec and rec.class and rec.class.services
            if not services then local tr = me and view:get('training', me); services = tr and tr.services end
            for _, npc in ipairs(NS.Train.classTrainerIds(view, services)) do
                local f = view:get('trainer', npc)
                if not seen[npc] and f and f.place then
                    seen[npc] = true
                    out[#out + 1] = {name = f.name, place = f.place, npc = npc, src = 'live', sub = 'Class trainer'}
                end
            end
        end
    else
        local entry
        for _, e in ipairs(F.VENDORS) do if e.key == kind then entry = e end end
        if not entry then return out end
        if kind == 'anyvendor' then                                              -- UI-44b: every vendor of his side
            for npc, rec in pairs(store() and store().db.facts.vendor or {}) do
                local v = rec.v
                if type(v) == 'table' and v.place then
                    seen[npc] = true
                    out[#out + 1] = {name = v.name, place = v.place, npc = npc, src = 'live', sub = entry.title}
                end
            end
            local ids = {}
            for npc in pairs(g.vendors or {}) do ids[#ids + 1] = npc end
            table.sort(ids)
            fromGuideNpcs(out, seen, ids, mine, entry.title)
            local bit = questie().flags and questie().flags.VENDOR
            if bit then fromQuestie(out, seen, function(q) return q[7] and math.floor(q[7] / bit) % 2 == 1 end, mine, entry.title) end
            return out
        end
        for npc, rec in pairs(store() and store().db.facts.vendor or {}) do
            local v = rec.v
            if type(v) == 'table' and v.place and F.vendorKinds(npc, v)[kind] then
                seen[npc] = true
                out[#out + 1] = {name = v.name, place = v.place, npc = npc, src = 'live', sub = entry.title}
            end
        end
        if entry.guide then
            -- a guide vendor he has met counts only by what he saw it sell
            local ids = {}
            for _, npc in ipairs((g.kinds or {})[entry.guide] or {}) do
                if not fact('vendor', npc) then ids[#ids + 1] = npc end
            end
            fromGuideNpcs(out, seen, ids, mine, entry.title)
        end
    end
    return out
end

-- The candidates with distances, nearest first; those on another continent (or of no known spot) after,
-- by name. A guide place within 30 yd of one he recorded is that one.
-- One candidate's place, distance, far and travel time from `here`.
-- ROUTE-07b: ask: Shortest Path is asked for this one (Find's nearest few); else only an answer it already gave.
F.ASK_NEAREST = 4
function F.decorate(c, here, ask)
    local p = F.locate(c.place)
    c.place = p
    c.dist = NS.Pos.distance(here, p)
    c.far = c.dist == nil and p and p.wx ~= nil and here.wx ~= nil and p.continent ~= here.continent or nil
    -- across the sea: by the walk to a boat and from where it lands (UI-27)
    if c.far then local boat = F.boatTo(p, here); c.via = boat and boat.total or nil end
    -- ROUTE-07: Shortest Path Forever's real travel time once it has answered (flights, boats: across the
    -- sea too), as yards at run speed; else the straight line, else the walk to a boat
    local secs = NS.Route and p and NS.Route.seconds(p, true, not ask) or nil     -- ROUTE-07a: from here; 07b
    c.secs = type(secs) == 'number' and secs or nil
    c.group = (c.secs or c.dist) and 1 or (c.via and 2) or 3
    c.key = c.secs and c.secs * ((NS.Arrow and NS.Arrow.YARDS_PER_SEC) or 7) or c.dist or c.via or 0
    return c
end

function F.list(kind, arg, here)
    here = here or (NS.Pos and NS.Pos.read()) or {}
    local raw = F.candidates(kind, arg)
    local out = {}
    for i, c in ipairs(raw) do
        local p = F.locate(c.place)
        local dup = false
        if c.dedupe and p and p.wx then
            for j = 1, c.dedupe do
                local q = F.locate(raw[j].place)
                local d = NS.Pos.distance(p, q)
                if d and d <= F.SAME_SPOT then dup = true; break end
            end
        end
        if not dup then out[#out + 1] = F.decorate(c, here, false) end
    end
    local function order(a, b)
        if a.group ~= b.group then return a.group < b.group end
        if a.key ~= b.key then return a.key < b.key end
        if (a.src == 'live') ~= (b.src == 'live') then return a.src == 'live' end
        if tostring(a.name) ~= tostring(b.name) then return tostring(a.name) < tostring(b.name) end
        return tostring(a.npc) < tostring(b.npc)
    end
    table.sort(out, order)
    -- ROUTE-07b (11-27: "clicking on Find > Mailbox completely froze the game"): Shortest Path is asked for the nearest few
    -- by the straight line on his continent (across the sea only when none is on his)
    local near = {}
    for _, c in ipairs(out) do
        if #near >= F.ASK_NEAREST then break end
        if c.dist then near[#near + 1] = c end
    end
    if #near == 0 then
        for _, c in ipairs(out) do
            if #near >= F.ASK_NEAREST then break end
            if c.far then near[#near + 1] = c end
        end
    end
    for _, c in ipairs(near) do F.decorate(c, here, true) end
    table.sort(out, order)
    return out
end

function F.nearest(kind, arg, here) return F.list(kind, arg, here)[1] end

---------------------------------------------------------------------------------------------------
-- Words (UI-27's text: yards and minutes, "Across the sea", a boat leg first, the place named on a
-- long trip).

function F.title(kind, arg)
    for _, list in ipairs({F.PLACES, F.TRAINERS, F.VENDORS}) do
        for _, e in ipairs(list) do
            if e.key == kind then return kind == 'profession' and (tostring(arg) .. ' trainer') or e.title end
        end
    end
    return tostring(kind)
end

local function whereText(p)
    if not p or not p.zone then return nil end
    local sub = p.sub and p.sub ~= '' and p.sub ~= p.zone and (p.sub .. ', ') or ''
    if p.x and p.y then return string.format('%s%s (%.0f, %.0f)', sub, p.zone, p.x * 100, p.y * 100) end
    return sub .. p.zone
end
F.whereText = whereText

function F.distanceText(c)
    local A = NS.Arrow
    -- ROUTE-06: Shortest Path Forever's real travel time when it has answered, across the sea too
    local secs = NS.Route and c.place and NS.Route.seconds(c.place, true, true) or nil  -- ROUTE-07a; 07b: never asks
    local real = type(secs) == 'number' and secs / 60 or nil
    local function mins(m) return m < 1 and 'under a minute' or ('about ' .. math.floor(m + 0.5) .. ' min') end
    if c.dist then
        local m = real or c.dist / (A and A.YARDS_PER_SEC or 7) / 60
        if c.dist < (A and A.HERE or 6) then return 'here' end
        if A and m > A.FAR_MINUTES then return (whereText(c.place) or '') .. ', ' .. mins(m) end
        return math.floor(c.dist + 0.5) .. ' yd, ' .. mins(m)
    end
    if c.far then return real and ((whereText(c.place) or 'Across the sea') .. ', ' .. mins(real)) or 'Across the sea' end
    return 'Where unknown'
end

-- The dock to sail from to reach `dest` on another continent (UI-27): the route of his side (or a
-- neutral one) with the shortest walk to the dock plus from where it lands.
function F.boatTo(dest, here)
    here = here or NS.Pos.read()
    local mine, best, bestD = F.side(), nil, nil
    for _, r in ipairs(F.ROUTES) do
        if friendly(r.side, mine) then
            local from = F.locate({map = r.from[1], x = r.from[2], y = r.from[3]})
            local to = F.locate({map = r.to[1], x = r.to[2], y = r.to[3]})
            local d1, d2 = NS.Pos.distance(here, from), NS.Pos.distance(to, dest)
            if d1 and d2 and (not bestD or d1 + d2 < bestD) then
                best, bestD = {name = r.name, place = from, dist = d1, total = d1 + d2}, d1 + d2
            end
        end
    end
    return best
end

-- Pin a found place: the arrow and the map pin (UI-22), his own pin so it leads (UI-25). Returns the
-- status line.
function F.pin(c, kindTitle)
    if not c then return nil end
    local label = c.name or kindTitle
    -- ROUTE-02, ROUTE-03: with Shortest Path Forever its route leads there, boats and flights included; our pin
    -- is not set beside it (its own waypoint would be overwritten)
    if c.place and c.place.map and c.place.x and NS.Route and NS.Route.goPlace(c.place, label, c.npc) then
        local where = c.far and whereText(c.place) or nil
        return string.format('%s%s: Shortest Path leads the way.', label, where and (' in ' .. where) or '')
    end
    if c.far then
        local boat = c.place and c.place.wx and F.boatTo(c.place)
        local where = whereText(c.place) or 'another continent'
        if boat and NS.Arrow then
            NS.Arrow.pin(boat.place, boat.name, true, boat.npc)
            return string.format('%s: across the sea in %s. Take %s first.', label, where, boat.name)
        end
        if NS.Arrow then NS.Arrow.pin(c.place, label, true, c.npc) end
        return string.format('%s: across the sea in %s.', label, where)
    end
    if not (c.place and (c.place.wx or c.place.map)) then return label .. ': no position known.' end
    if NS.Arrow then NS.Arrow.pin(c.place, label, true, c.npc) end
    return string.format('%s: %s.', label, F.distanceText(c))
end

-- UI-44a: a dungeon's (or raid's) entrance, led to by ROUTE-12 (Shortest Path when far, else ours), said on the
-- companion's status line. Returns the line.
function F.goDungeon(d)
    if not d then return nil end
    local D = NS.Dungeons
    local place = D and D.place(d)
    local text
    if not place then
        text = d.name .. ': its entrance is not known yet.'
    else
        local here = NS.Pos and NS.Pos.read() or {}
        local dist = NS.Pos and NS.Pos.distance(here, place) or nil
        local c = {name = d.name, place = place, dist = dist, far = dist == nil or nil}
        text = F.pin(c, d.name)
        local where = whereText(place)
        if where and not tostring(text):find(where, 1, true) then text = text:gsub('%.$', '') .. ' (entrance: ' .. where .. ').' end
    end
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
    return text
end

-- UI-14d (11-24: "i'd like to be able to Find > Partner that takes me to the person i'm questing with"): where his partner
-- stands (QUEST-13a's partner in his party, else the first of his party), the arrow on them as they move.
F.PARTNER_EVERY = 1        -- seconds between looks at where they stand (ours)
F.PARTNER_MOVE = 25        -- yards they move before the game's waypoint follows (ours)
F.PARTNER_THERE = 10       -- yards: he is with them (ours)
function F.partnerUnit()
    local P = NS.Partner
    local cur = P and P.current and P.current()
    local first
    for i = 1, 4 do
        local u = 'party' .. i
        if G.call('UnitExists', u) then
            local name = (P and P.unitName and P.unitName(u)) or G.call('UnitName', u)
            first = first or {unit = u, name = name}
            if cur and name and P.sameName and P.sameName(cur.name, name) then return u, name end
        end
    end
    if first then return first.unit, first.name end
    return nil
end
-- Where a party member stands: its world position (UnitPosition: north, west, the instance's map, as Q-MAP-05's world
-- yards; Forever Together reads it so on this client); the map spot the game gives only for the waypoint, and only
-- when it agrees within F.PARTNER_AGREE yd. nil where the game hides it (inside a dungeon).
F.PARTNER_AGREE = 30
function F.partnerPlace(unit)
    local n, w, _, inst = G.call('UnitPosition', unit)
    if not (type(n) == 'number' and type(w) == 'number') then return nil end
    local out = {wx = n, wy = w, continent = inst}
    local map = G.call('C_Map.GetBestMapForUnit', unit)
    local v = map and G.call('C_Map.GetPlayerMapPosition', map, unit)
    local x, y = v and v.x, v and v.y
    if v and not x and v.GetXY then x, y = v:GetXY() end
    if x and y and (x ~= 0 or y ~= 0) and NS.Arrow and NS.Arrow.locate then
        local d = NS.Pos.distance(out, NS.Arrow.locate({map = map, x = x, y = y}))
        if d and d <= F.PARTNER_AGREE then out.map, out.x, out.y = map, x, y end
    end
    return out
end
local function sayFind(text)
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
    return text
end
function F.goPartner()
    local unit, name = F.partnerUnit()
    if not unit then return sayFind('Nobody is in your party.') end
    return F.goUnit(unit, name)
end
-- UI-44c: lead to one party member (followed as he or she moves, as the partner is).
function F.goUnit(unit, name)
    name = tostring(name or 'Your partner')
    local place = F.partnerPlace(unit)
    if not place then return sayFind(name .. ': the game does not say where they are here.') end
    place.partner = name
    NS.Arrow.pin(place, name, true)
    F.follow = {unit = unit, name = name, last = place}
    if not F.followTicker and C_Timer and C_Timer.NewTicker then
        F.followTicker = C_Timer.NewTicker(F.PARTNER_EVERY, function() pcall(F.followPartner) end)
    end
    local d = NS.Pos and NS.Pos.distance(NS.Pos.read(), place)
    return sayFind(string.format('%s: %s.', name, d and (math.floor(d + 0.5) .. ' yd') or 'not on this continent'))
end
function F.stopFollow()
    F.follow = nil
    if F.followTicker then F.followTicker:Cancel(); F.followTicker = nil end
end
function F.followPartner()
    local f, Ar = F.follow, NS.Arrow
    local pin = Ar and Ar.state and Ar.state.pin
    if not (f and pin and pin.partner == f.name) then F.stopFollow(); return end      -- he picked something else
    local place = F.partnerPlace(f.unit)
    if not place then return end
    local d = NS.Pos.distance(NS.Pos.read(), place)
    if d and d <= F.PARTNER_THERE then
        Ar.unpin()
        F.stopFollow()
        sayFind('With ' .. f.name .. '.')
        return
    end
    pin.wx, pin.wy, pin.continent, pin.map, pin.x, pin.y = place.wx, place.wy, place.continent, place.map, place.x, place.y
    Ar.state.dirty = true
    local moved = NS.Pos.distance(f.last, place)
    if place.map and moved and moved >= F.PARTNER_MOVE then
        Ar.mapPin(place, f.name, nil, true)
        f.last = place
    end
end

-- UI-14a (11-20, Sparkwright in Loch Modan: "Find didn't work for class trainer who is really far away"; nothing of it
-- was in the saved file): each Find press is logged (what was asked, the nearest few with their yards, travel time and
-- source, the one pinned, whether Shortest Path took the trip, the line said), and Send debug shows the last of them.
F.LOG_TOP = 4
function F.logPress(kind, arg, list, c, text)
    local s = store()
    if not (s and s.append) then return end
    local top = {}
    for i = 1, math.min(#list, F.LOG_TOP) do
        local e = list[i]
        top[#top + 1] = string.format('%s (%s, %s yd, %s s, %s)', tostring(e.name), tostring(e.place and e.place.zone or e.place and e.place.map),
            e.dist and math.floor(e.dist + 0.5) or '?', e.secs and math.floor(e.secs + 0.5) or '?', tostring(e.src))
    end
    s:append('finds', {char = G.charKey(), kind = tostring(kind), arg = arg ~= nil and tostring(arg) or nil, n = #list,
        top = table.concat(top, '; '), picked = c and tostring(c.name) or nil, text = tostring(text),
        spf = tostring(text):find('Shortest Path leads', 1, true) ~= nil})
end

-- One click: the nearest of a kind, pinned, said on the companion's status line (UI-14: when there is
-- no pin, say why). Returns the line.
function F.go(kind, arg)
    local title = F.title(kind, arg)
    local list = F.list(kind, arg)
    local c = list[1]
    local text
    if not c then
        if kind == 'favor' then text = "No Merchant's Favor vendor known yet: open one once and it is remembered."
        else text = 'No ' .. title:lower() .. ' known yet.' end
    else
        text = F.pin(c, title)
    end
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
    pcall(F.logPress, kind, arg, list, c, text)                                          -- UI-14a
    return text, c
end

---------------------------------------------------------------------------------------------------
-- UI-44 (11-17: "in the find in companion can we have an option to search for names too?"): every NPC known
-- by name: the vendors and trainers he met (where he met them), then the guide's of his side and the neutral
-- towns'. A name that starts with what he typed (or a word of it does) first, then the nearest.
F.NAME_MAX = 12
F.NAME_MIN = 2               -- letters typed before anything is looked for
function F.byName(text, here)
    local q = tostring(text or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if #q < F.NAME_MIN then return {} end
    local s, mine, out, seen = store(), F.side(), {}, {}
    local function add(npc, name, place, src)
        if seen[npc] or not (name and place) then return end
        local n = tostring(name):lower()
        local at = n:find(q, 1, true)
        if not at then return end
        seen[npc] = true
        out[#out + 1] = {npc = npc, name = name, place = place, src = src,
            starts = at == 1 or n:find(' ' .. q, 1, true) ~= nil}
    end
    for _, kind in ipairs({'vendor', 'trainer'}) do
        local facts = s and s.db and s.db.facts and s.db.facts[kind] or {}
        for _, npc in ipairs(U.keys(facts)) do
            local v = facts[npc] and facts[npc].v
            if type(v) == 'table' and v.place and (v.place.wx or v.place.map) then add(npc, v.name, v.place, 'live') end
        end
    end
    -- UI-44b: every NPC talked to, on any character of the account (quest givers too)
    local met = F.seenNpcs()
    for _, npc in ipairs(U.keys(met)) do
        local v = met[npc]
        if type(v) == 'table' and v.name and v.map then add(npc, v.name, v, 'live') end
    end
    -- DATA-19: every NPC of his side QuestieDB knows (quest givers too), then the guide's it does not
    local qs = questie().npcs or {}
    for _, npc in ipairs(U.keys(qs)) do
        local n = qs[npc]
        if not seen[npc] and friendly(n[3], mine) and tostring(n[1]):lower():find(q, 1, true) then
            add(npc, n[1], (F.questieSpot(npc)), 'guide')
            local c = out[#out]
            if c and c.npc == npc then c.sub = (n[2] ~= '' and n[2]) or ((n[8] or n[9]) and 'Quest giver') or nil end
        end
    end
    local npcs = guide().npcs or {}
    for _, npc in ipairs(U.keys(npcs)) do
        local n = npcs[npc]
        if not seen[npc] and type(n) == 'table' and friendly(n[2], mine) and tostring(n[1]):lower():find(q, 1, true) then
            add(npc, n[1], F.guideSpot(n[3], n[4], n[5]), 'guide')
        end
    end
    here = here or (NS.Pos and NS.Pos.read()) or {}
    for _, c in ipairs(out) do
        c.place = F.locate(c.place)
        c.dist = NS.Pos.distance(here, c.place)
        c.far = c.dist == nil and c.place and c.place.wx ~= nil and here.wx ~= nil and c.place.continent ~= here.continent or nil
    end
    table.sort(out, function(a, b)
        if a.starts ~= b.starts then return a.starts end
        if (a.dist ~= nil) ~= (b.dist ~= nil) then return a.dist ~= nil end
        if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
        if tostring(a.name) ~= tostring(b.name) then return tostring(a.name) < tostring(b.name) end
        return tostring(a.npc) < tostring(b.npc)
    end)
    while #out > F.NAME_MAX do table.remove(out) end
    return out
end

-- UI-44b (11-23: "i've been to a lot of quest givers on prior characters for example, and then looking them up on other
-- characters they are not pulling up"; "'A name...' is keeping track of not only our own database but npc's we come
-- across. i can't recall it ever working"): only vendors and trainers whose windows he opened were known by name. Every
-- NPC he talks to (a quest giver, a gossip, a vendor, a trainer, a banker, a flight master, an auctioneer) is kept for
-- the account with its name and where he stood, written again only when it moved, so the name search finds it from any
-- character. Kept in the saved file apart from the plan's facts (talking to someone never rebuilds the plan).
F.SEEN_MOVED = 25           -- yd: a known NPC seen this far from its record is recorded again (ours)
function F.seenNpcs()
    if type(ArthasForever2DB) ~= 'table' then return {} end
    if type(ArthasForever2DB.npcSeen) ~= 'table' then ArthasForever2DB.npcSeen = {} end
    return ArthasForever2DB.npcSeen
end
function F.noteNpc(why)
    if not (NS.Readers and NS.Readers.npc and NS.Pos) then return false end
    local npc, unitKind, name = NS.Readers.npc()
    if not npc or not name or unitKind == 'Player' or unitKind == 'Pet' then return false end
    local here = NS.Pos.here()
    if not (here and here.map and here.x) then return false end
    local all = F.seenNpcs()
    local old = all[npc]
    local quest = why == 'quest' or (type(old) == 'table' and old.quest) or nil
    if type(old) == 'table' and old.name == name and old.map == here.map then
        local d = NS.Pos.distance(old, here)
        if d and d < F.SEEN_MOVED then
            if quest and not old.quest then old.quest = true end
            return false
        end
    end
    all[npc] = {name = name, map = here.map, x = here.x, y = here.y, wx = here.wx, wy = here.wy, continent = here.continent,
        zone = here.zone, sub = here.sub, at = G.now(), quest = quest}
    return true
end
for _, e in ipairs({'GOSSIP_SHOW', 'MERCHANT_SHOW', 'TRAINER_SHOW', 'BANKFRAME_OPENED', 'TAXIMAP_OPENED', 'PET_STABLE_SHOW',
        'AUCTION_HOUSE_SHOW'}) do
    G.on(e, function() pcall(F.noteNpc) end)
end
for _, e in ipairs({'QUEST_GREETING', 'QUEST_DETAIL', 'QUEST_PROGRESS', 'QUEST_COMPLETE'}) do
    G.on(e, function() pcall(F.noteNpc, 'quest') end)
end

-- UI-14c (11-23: "would it be helpful if you put WHICH level of profession trainer by number you can train at? like
-- she's 116 and her mining can train at 125.. so put the NUMBER you can go and train at a mimimum as another expanding
-- window to click on which numberr you want to train... and if its like first aid or cooking, then start the shortest
-- path for the book, like fishing"): a profession's ranks for the character playing, each with the skill (and level) it
-- is trained at: learned, ready now, or the number it waits for. A rank no trainer gives (PROF-09: Fishing's, Cooking's
-- and First Aid's books and quests) leads to whoever gives it, Shortest Path taking the trip.
F.RANK_WORDS = {'Apprentice', 'Journeyman', 'Expert', 'Artisan'}
F.RANK_CAP = {Apprentice = 75, Journeyman = 150, Expert = 225, Artisan = 300}
function F.rankCtx()
    local s = store()
    if not (s and NS.Rules and NS.Rules.context) then return nil end
    local me = G.charKey()
    return NS.Rules.context(s:view(), me, me, {id = 'UI-14c', title = 'Find'}, {holdingsOf = function() return {} end})
end
function F.ranks(prof)
    local ctx = F.rankCtx()
    local sk = ctx and ctx:fact('skills', ctx.char) or {}
    local mine = type(sk[prof]) == 'table' and sk[prof] or nil
    local rank, max = mine and mine.rank or 0, mine and mine.max or 0
    local level = ctx and ctx:level() or 0
    local idx
    if ctx and NS.Recipes and NS.Recipes.lessons then
        local ok, v = pcall(NS.Recipes.lessons, ctx, prof)
        idx = ok and type(v) == 'table' and v or nil
    end
    local specials = NS.Prof and NS.Prof.SPECIAL_RANKS and NS.Prof.SPECIAL_RANKS[prof] or {}
    local out = {}
    for _, w in ipairs(F.RANK_WORDS) do
        local cap = F.RANK_CAP[w]
        local special = specials[cap - 75]
        local L = idx and idx.ranks and idx.ranks[w] or nil
        local gr = NS.Gather and NS.Gather.RANKS and NS.Gather.RANKS[cap - 75]
        local need = (special and special.skill) or (L and (L.skill or 0) > 0 and L.skill) or (gr and gr[2])
            or (w == 'Apprentice' and 0) or nil
        local lv = (special and special.level) or (L and (L.level or 0) > 0 and L.level) or (gr and gr[3]) or nil
        local e = {word = w, cap = cap, skill = need, level = lv, special = special, lesson = L, learned = max >= cap,
            prof = prof}
        e.ready = not e.learned and (need == nil or rank >= need) and (lv == nil or level >= lv)
        e.text = F.rankText(e, rank, level)
        out[#out + 1] = e
    end
    return out, rank, max
end
function F.rankEntry(prof, word)
    for _, e in ipairs((F.ranks(prof))) do if e.word == word then return e end end
end
function F.rankText(e, rank, level)
    local head = string.format('%s (to %d)', e.word, e.cap)
    if e.learned then return head .. ': learned' end
    local where = ''
    if e.special then where = ': ' .. (tostring(e.special.text):gsub('^[^:]*: ', '')) end   -- "a book", "a quest" ...
    if e.ready then return head .. where .. (e.special and ', now' or ': train now') end
    local wants = {}
    if e.skill and rank < e.skill then wants[#wants + 1] = string.format('at %d (you are %d)', e.skill, rank) end
    if e.level and level < e.level then wants[#wants + 1] = string.format('level %d', e.level) end
    return head .. (e.special and where .. ', ' or ': train ') .. table.concat(wants, ' and ')
end
function F.goRank(prof, word)
    local e = F.rankEntry(prof, word)
    if not e then return nil end
    local here = (NS.Pos and NS.Pos.read()) or {}
    local text, c
    if e.special then
        local sp = e.special
        local place, name, npc = sp.place, sp.place and sp.place.name or nil, nil
        if not place and type(sp.npcs) == 'table' then
            local fac = G.call('UnitFactionGroup', 'player')
            npc = sp.npcs[fac] or sp.npcs.Alliance
            place, name = F.npcPlace(npc)
        end
        if place then c = F.decorate({name = name or sp.text, place = place, npc = npc, src = 'guide'}, here) end
        text = c and (F.pin(c, sp.text) .. ' ' .. tostring(sp.text) .. '.') or (tostring(sp.text) .. ': no place known.')
    else
        local list = F.list('rank', prof .. '|' .. word, here)
        local title = word .. ' ' .. prof .. ' trainer'
        local note = ''
        if #list == 0 then                       -- no trainer known to teach that rank: the nearest of the profession
            list = F.list('profession', prof, here)
            note = ' (none known to teach ' .. word .. ' yet: the nearest ' .. prof .. ' trainer)'
        end
        c = list[1]
        text = c and (F.pin(c, title) .. note) or ('No ' .. prof .. ' trainer known.')
        pcall(F.logPress, 'rank', prof .. '|' .. word, list, c, text)                        -- UI-14a
    end
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
    return text, c
end

-- One picked: pinned and said, as the menus' are.
function F.goName(c)
    local text = c and F.pin(c, c.name) or 'Nobody of that name is known.'
    if NS.Companion and NS.Companion.say then pcall(NS.Companion.say, text) end
    return text
end

---------------------------------------------------------------------------------------------------
-- Flight and stable masters opened are recorded with their place (DATA-06): the readers keep the
-- mailbox, bank and house; these two are the Find menu's.

function F.recordNpc(kind)
    local s = store()
    if not (s and NS.Readers and NS.Readers.npc and NS.Pos) then return false end
    local npc, unitKind, name = NS.Readers.npc()
    if not npc or unitKind == 'Player' then return false end
    local here = NS.Pos.here()
    if not here.wx then return false end
    local list = U.copy(s:get('place', kind) or {})
    for _, p in ipairs(list) do
        if p.npc == npc then
            if NS.Pos.distance(p, here) and NS.Pos.distance(p, here) < 25 then return false end
        end
    end
    local keep = {}
    for _, p in ipairs(list) do if p.npc ~= npc then keep[#keep + 1] = p end end
    here.npc, here.name, here.at = npc, name, G.now()
    keep[#keep + 1] = here
    s:set('place', kind, keep)
    return true
end

-- OTHER-08 (flight paths): with the taxi map open, the nodes this character knows (TaxiNodeGetType: CURRENT where
-- it stands, REACHABLE or DISTANT known, NONE not learned; the map lists one continent, so what another read said
-- stays) into its `flights` fact, {known = {[node name] = true}}; and the node where it stands onto the flight
-- master's place record (`node`), shared by every character, so "Learn the flight path here" knows each flight
-- master's node (Rules/Train.lua). Written only when something changed.
F.FLIGHTS_V = 2              -- ROUTE-16a: the flight record read the right way
function F.readTaxi()
    local s = store()
    if not (s and NS.Readers and NS.Readers.npc) then return false end
    local n = tonumber((G.call('NumTaxiNodes'))) or 0
    if n <= 0 then return false end
    -- ROUTE-16a (11-24, his record held Everlook and Cenarion Hold at level 22): learned only CURRENT or REACHABLE;
    -- DISTANT is not learned on Forever (Shortest Path's record, build 70862; QUIRKS Q-EVT-13a)
    local listed, current, prices = {}, nil, {}
    for i = 1, n do
        local name, kind = G.call('TaxiNodeName', i), G.call('TaxiNodeGetType', i)
        if type(name) == 'string' and name ~= '' and type(kind) == 'string' then
            listed[name] = (kind == 'CURRENT' or kind == 'REACHABLE')
            if kind == 'CURRENT' then current = name end
            if kind == 'REACHABLE' then prices[name] = tonumber((G.call('TaxiNodeCost', i))) end      -- JOURNEY-13
        end
    end
    if not next(listed) then return false end
    if current and NS.Travel then pcall(NS.Travel.notePrices, current, prices) end
    local me = G.charKey()
    local old = s:get('flights', me)
    local known = (old and old.v == F.FLIGHTS_V) and U.copy(old.known or {}) or {}   -- a record read the old way: not trusted
    for name, on in pairs(listed) do known[name] = on or nil end
    local changed = s:set('flights', me, {known = known, v = F.FLIGHTS_V})
    if current then
        local npc = NS.Readers.npc()
        local list = s:get('place', 'flight')
        if npc and list then
            for i, p in ipairs(list) do
                if p.npc == npc and p.node ~= current then
                    local copy = U.copy(list)
                    copy[i].node = current
                    s:set('place', 'flight', copy)
                    changed = true
                    break
                end
            end
        end
    end
    return changed
end

G.on('TAXIMAP_OPENED', function()
    pcall(F.recordNpc, 'flight')                                          -- Q-EVT-13
    pcall(F.readTaxi)
    -- Q-EVT-13: a window's data is read a beat after its SHOW as well
    if C_Timer and C_Timer.After then C_Timer.After(0.5, function() pcall(F.readTaxi) end) end
end)
G.on('PET_STABLE_SHOW', function() pcall(F.recordNpc, 'stable') end)    -- Q-EVT-01: left out alone if unknown

-- OTHER-08c (11-23, the whole-process review: a flight master that talks first learns the path without the flight map
-- opening, and the path was read only from the map, so "Learn the flight path here" stayed): the game's "New flight
-- path discovered!" while he talks to a flight master marks its node known (its node from what was seen there, else the
-- guide's).
function F.learnedHere()
    local s = store()
    if not (s and NS.Readers and NS.Readers.npc) then return false end
    local npc = NS.Readers.npc()
    if not npc then return false end
    local node
    for _, p in ipairs(s:get('place', 'flight') or {}) do if p.npc == npc and p.node then node = p.node end end
    node = node or (NS.Train and NS.Train.NODES and NS.Train.NODES[npc]) or nil
    if not node then                                                    -- JOURNEY-16: the plan's step names its point
        local lp = s:get('levelPlan', G.charKey())
        for _, st in ipairs(type(lp) == 'table' and type(lp.steps) == 'table' and lp.steps or {}) do
            if st.kind == 'learn' and tonumber(st.npc) == tonumber(npc) then node = st.node end
        end
    end
    if not node then return false end
    local me = G.charKey()
    local old = s:get('flights', me)
    if not (old and old.v == F.FLIGHTS_V) then return false end          -- ROUTE-16a: a map read comes first
    local known = U.copy(old.known or {})
    if known[node] then return false end
    known[node] = true
    return s:set('flights', me, {known = known, v = F.FLIGHTS_V})
end
local function newPath(msg)
    local want = rawget(_G, 'ERR_NEWTAXIPATH') or 'New flight path discovered!'
    return type(msg) == 'string' and msg == want
end
G.on('UI_INFO_MESSAGE', function(_, a, b) if newPath(b) or newPath(a) then pcall(F.learnedHere) end end)
G.on('CHAT_MSG_SYSTEM', function(_, msg) if newPath(msg) then pcall(F.learnedHere) end end)

-- The row's press (OTHER-08): only he can talk to the flight master; the arrow leads there, the press says so.
F.flightRow = {
    label = function(row) return row.title or 'Learn the flight path here', 'ready' end,
    press = function(row)
        local s = row and row.steps and row.steps[1] or {}
        local who = s.flightMaster or (row and row.placeName) or 'the flight master'
        return 'away', 'Talk to ' .. tostring(who) .. ': speaking with a flight master learns its path, free'
    end,
}
if NS.Act and NS.Act.kind then NS.Act.kind('flight', F.flightRow) end
