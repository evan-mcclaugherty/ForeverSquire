-- ForeverSquire class module: Class kit (squire/spec/characters.md).
-- What every class carries: the reagents his known spells ask for (FIGHT-36, 36a, read from each spell's own tooltip, never
-- a list of ours), and his class quests (QUEST-29), wanted as soon as the game offers them.
local _, FS = ...
local K = FS.module('Class kit', {
    job = "What every class carries: its spells' reagents, and its class quests.",
    saved = {version = 1, limit = 20000},                     -- QUEST-29j: the class quests he is not doing
})
K.STACK = 20                  -- a stack when the item's own size is not loaded yet (ours)
-- Reagents another class module keeps by its own rule: Shiny Fish Scales, one stack on the shaman and the others' mailed
-- to him (Shaman, BAG-39).
K.OWNED = {[17057] = 'Shaman'}
-- FIGHT-36 (his list, 11-16): the class items that ride in the bags, all of each, whatever spells he knows yet: never
-- sold, mailed, banked or destroyed. 12-12 ("soul shards on a lock stay in bags"): Grimsby's spell tooltips named no
-- reagent on Forever (his debug's reagents list was empty, Summon Voidwalker and Create Healthstone known), so nothing
-- kept his Soul Shards and one went to the bank. A mage's Light Feathers are the Mage and Library modules' (BAG-38,
-- 38a), the shaman's totems and Shiny Fish Scales the Shaman's, the rogue's kit and poisons the Rogue's, a hunter's ammo
-- and pet food the Hunter's.
K.CLASS_ITEMS = {
    MAGE = {17031, 17032, 17020, 5514, 5513, 8007, 8008},     -- Runes of Teleportation and Portals, Arcane Powder, mana gems
    PRIEST = {17056, 17028, 17029},                           -- Light Feather (Levitate, BAG-38), Holy and Sacred Candles
    PALADIN = {17033, 21177},                                 -- Symbols of Divinity and Kings
    SHAMAN = {17030, 17058},                                  -- Ankh, Fish Oil
    WARLOCK = {6265, 5565, 16583},                            -- Soul Shard, Infernal Stone, Demonic Figurine
    DRUID = {17034, 17035, 17036, 17037, 17038, 17021, 17026},   -- Rebirth seeds, Wild Berries, Wild Thornroot
    ROGUE = {5530},                                           -- Blinding Powder
}
function K.classItems(key)
    local c = key and FS.ask('Characters', 'char', key) or nil
    if type(c) ~= 'table' then c = FS.ask('Characters', 'me') or {} end
    return K.CLASS_ITEMS[tostring(c.class or '')] or {}
end
-- FIGHT-36b (12-12, 'i think you put my healthstone in the bank, created healthstones and anything created by the warlock himself needs to stay in his bags.'): what a class makes
-- with its own spells rides in its bags, all of it: never sold, mailed, banked or destroyed. Grimsby's Minor Healthstone
-- went to the bank as "not field kit" (BANK-05). The warlock's Healthstones (with the two Improved Healthstone ids of
-- each), Soulstones, Spellstones and Firestones (OneForAll's ids for Forever); and by the game's name too (Minor, Lesser,
-- Greater or Major before it), for an id of Forever's this list lacks. The mage's conjured food and water are the Mage
-- module's (FIGHT-07a), its mana gems FIGHT-36's.
K.MADE = {
    WARLOCK = {5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011, 9421, 19012, 19013,
               5232, 16892, 16893, 16895, 16896,                          -- Soulstones
               5522, 13602, 13603, 1254, 13699, 13700, 13701},            -- Spellstones, Firestones
}
K.MADE_NAMES = {WARLOCK = {Healthstone = true, Soulstone = true, Spellstone = true, Firestone = true}}
function K.madeName(name, class)
    local names = K.MADE_NAMES[tostring(class or '')]
    if not names or type(name) ~= 'string' then return false end
    local base = name:match('^Minor (.+)$') or name:match('^Lesser (.+)$') or name:match('^Greater (.+)$')
        or name:match('^Major (.+)$') or name
    return names[base] == true
end
-- His own makings, by id: the list's, and any he holds (bags or bank) that the game names as one.
function K.made(key)
    local c = key and FS.ask('Characters', 'char', key) or nil
    if type(c) ~= 'table' then c = FS.ask('Characters', 'me') or {} end
    local class = tostring(c.class or '')
    local out, seen = {}, {}
    for _, id in ipairs(K.MADE[class] or {}) do seen[id] = true; out[#out + 1] = id end
    if not K.MADE_NAMES[class] then return out end
    for _, part in ipairs({c.bags or {}, c.bank or {}}) do
        for _, b in pairs(part) do
            for _, e in pairs(type(b) == 'table' and type(b.items) == 'table' and b.items or {}) do
                local id = FS.game.itemId(e.item or e.id)
                id = tonumber(id)
                if id and not seen[id] and K.madeName(FS.ask('Item data', 'name', id), class) then
                    seen[id] = true; out[#out + 1] = id
                end
            end
        end
    end
    return out
end

local reagents = {}           -- [spell id] = {names} or false (needs none), this session
local function me() return FS.ask('Characters', 'me') or {} end

-- The reagents of his known spells, by item id: {[id] = name} (but those another module owns, K.OWNED).
function K.reagents(key)
    local out = {}
    local c = key and FS.ask('Characters', 'char', key) or me()
    local book = (c and c.spells) or {}
    for name, id in pairs(book.ids or {}) do
        if book.known and book.known[name] then
            local list = reagents[id]
            if list == nil then
                list = FS.game.spellReagents(id)
                if list then reagents[id] = #list > 0 and list or false end
            end
            for _, rname in ipairs(list or {}) do
                local item = FS.ask('Item data', 'idByName', rname)
                if item and not K.OWNED[tonumber(item) or -1] then out[item] = rname end
            end
        end
    end
    return out
end

-- FIGHT-36c (12-12, 'why are you constantly putting my warlock stuff in the banks?? stop!', his Grimoire of Consume Shadows (Rank 1), Requires
-- Level 18, banked at 17 as "not field kit", BANK-05): an item the game marks for his class ("Classes: Warlock" on its
-- tooltip) rides in his bags, never sold, mailed, banked or destroyed: a grimoire, a class book, anything only his class
-- uses. Read from the game's own tooltip, once an item a session; gear stays the Gear module's (a later level's piece in
-- the bank, GEAR's own rules).
local classesMemo = {}        -- [id] = {[CLASS] = true}, or false: no "Classes:" line
local itemWords
function K.classesOf(id)
    id = tonumber(id)
    if not id then return nil end
    local v = classesMemo[id]
    if v ~= nil then return v or nil end
    local lines = FS.game.itemLines(id)
    if not lines then FS.game.requestItem(id); return nil end      -- still retrieving: read again on a later pass
    itemWords = itemWords or FS.game.itemWords()
    local pre, names = itemWords.classes or '', itemWords.classNames or {}
    local cl = false
    for _, l in ipairs(lines) do
        local t = tostring(l[1] or '')
        if pre ~= '' and t:sub(1, #pre) == pre then
            cl = {}
            for name in t:sub(#pre + 1):gmatch('[^,]+') do
                name = name:gsub('^%s+', ''):gsub('%s+$', '')
                if name ~= '' then cl[names[name] or (name:upper():gsub('%s', ''))] = true end
            end
            if not next(cl) then cl = false end
        end
    end
    classesMemo[id] = cl
    return cl or nil
end
local function isGear(it) return (it.classId == 2 or it.classId == 4) and (it.equipLoc or '') ~= '' end
-- FIGHT-36d (12-15, Sparkwright at 25: "why are we holding onto all the scrolls": the scrolls Comprehend Scroll left him,
-- "Scroll of Cryoblast", "Scroll of Imbue Frost" and the rest, sixteen stacks, all marked "Classes: Mage", rode in his bags
-- by FIGHT-36c): a read scroll is BAG-37c's, never a class item: Liminal Passage kept, the rest go as anything else.
local function readScroll(it) return type(it.name) == 'string' and it.name:find('^Scroll of ') ~= nil end
-- What he holds (bags or bank) that the game marks for his class, gear and read scrolls aside: {id}.
function K.classOwn(key)
    local c = key and FS.ask('Characters', 'char', key) or nil
    if type(c) ~= 'table' then c = FS.ask('Characters', 'me') or {} end
    local class = tostring(c.class or '')
    local out, seen = {}, {}
    if class == '' then return out end
    for _, part in ipairs({c.bags or {}, c.bank or {}}) do
        for _, b in pairs(part) do
            for _, e in pairs(type(b) == 'table' and type(b.items) == 'table' and b.items or {}) do
                local id = tonumber(FS.game.itemId(e.item or e.id))
                if id and not seen[id] then
                    seen[id] = true
                    local it = FS.ask('Item data', 'item', id)
                    if it and not isGear(it) and not readScroll(it) then                -- FIGHT-36d
                        local cl = K.classesOf(id)
                        if cl and cl[class] then out[#out + 1] = id end
                    end
                end
            end
        end
    end
    return out
end

local function stackOf(id)
    local it = FS.ask('Item data', 'item', id)
    return it and it.stack and it.stack > 0 and it.stack or K.STACK
end

K:answer('claims', function(key)
    local out, seen = {}, {}
    for _, id in ipairs(K.classItems(key)) do                                                       -- FIGHT-36
        seen[id] = true
        out[#out + 1] = {item = id, where = 'bags', never = {'sell', 'mail', 'bank', 'destroy'},
                         why = tostring(FS.ask('Item data', 'name', id) or ('item ' .. id))
                               .. ': a class item, all of it rides in your bags (FIGHT-36)'}
    end
    for _, id in ipairs(K.made(key)) do                                                             -- FIGHT-36b
        if not seen[id] then
            seen[id] = true
            out[#out + 1] = {item = id, where = 'bags', never = {'sell', 'mail', 'bank', 'destroy'},
                             why = tostring(FS.ask('Item data', 'name', id) or ('item ' .. id))
                                   .. ': you make it yourself, it stays in your bags (FIGHT-36b)'}
        end
    end
    for _, id in ipairs(K.classOwn(key)) do                                                         -- FIGHT-36c
        if not seen[id] then
            seen[id] = true
            out[#out + 1] = {item = id, where = 'bags', never = {'sell', 'mail', 'bank', 'destroy'},
                             why = tostring(FS.ask('Item data', 'name', id) or ('item ' .. id))
                                   .. ': for your class only, it stays in your bags (FIGHT-36c)'}
        end
    end
    for id, name in pairs(K.reagents(key)) do
        if not seen[tonumber(id) or -1] then
            out[#out + 1] = {item = id, where = 'bags', never = {'sell', 'mail', 'destroy'},
                             why = name .. ': a reagent of your spells (FIGHT-36)'}
        end
    end
    return out
end)
K:answer('stock', function(key)
    local out = {}
    for id, name in pairs(K.reagents(key)) do
        out[#out + 1] = {item = id, bags = stackOf(id), get = {'bank', 'vendor'}, urgency = 'soon',
                         why = 'A stack of ' .. name .. ' for your spells (FIGHT-36, MONEY-02g)'}
    end
    return out
end)

----------------------------------------------------------------------------------------------- class quests
-- QUEST-29: his class quests the game offers him now (QuestieDB's every condition), nearest giver first.
local function who()
    local c = me()
    local log = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do log[e.id] = true end
    -- QUEST-29b: a skill it asks is checked too (a profession or skill he lacks counts as 0)
    return {level = c.level or 1, raceId = c.raceId, classId = c.classId, done = FS.ask('Quests', 'doneSet') or {}, inLog = log,
            skill = function(sid)
                local name = FS.ask('Quest data', 'skillName', sid)
                if not name then return nil end
                return FS.ask('Characters', 'skill', name) or 0
            end}
end
-- 11-29 (his game: asked once a quest in his log, 18 ms a quest-rows pass): worked out once a moment (the frame, until
-- anything is said on the bus)
local cqAt, cqSerial, cqList
function K.classQuests()
    local now, serial = FS.game.now(), FS.bus and FS.bus.serial
    if cqList and cqAt == now and cqSerial == serial then return cqList end
    cqList, cqAt, cqSerial = K.classQuestsNow(), now, serial
    return cqList
end
-- QUEST-29g (12-04, Thumpwell: "we can skip the class quests entirely if they only offer like a green uncommon item. if its
-- for like a class ability then yes stop everything and do it right then and there. if its a rare item and its fits
-- the spec we are in then sure we should probably do it. but i just ran all over the map for a dumb green weapon"):
-- what a class quest gives, from Forever's own data (DATA-25): the spells it teaches and its items green or better (a white
-- one is a quest item), else, a step of a chain, what the quests it leads to give; nil when the data does not have it
local function rewards()
    local R = FS.ClassRewards
    return type(R) == 'table' and type(R.quests) == 'table' and R.quests or nil
end
-- QUEST-29h (12-07, Thumpwell sent from Stormwind by hearth, the docks and the boat to Darnassus for the night elves'
-- Vorlus Vilehoof: "you are having me take a f***ing 30 minute run for a class quest"): a spell he knows already (Taunt, from Bartleby's Mug) is no reason to do it;
-- such a quest is weighed on the rest it gives, and its line says "you know it"
local function knows(s) return FS.ask('Characters', 'knows', s) == true end
function K.worthOf(id, seen)
    id = tonumber(id)
    local R = rewards()
    local r = R and id and R[id]
    if type(r) ~= 'table' then return nil end
    -- its own (a spell it teaches, its pieces), and all its chain leads to (12-04: the druids' Curing the Sick gives a
    -- green bag, and Power over Poison after it teaches Cure Poison); a piece of the chain's is marked [5] = true
    local out = {items = {}, x = r.x, at = id}
    for _, s in ipairs(r.s or {}) do
        if knows(s) then out.known = out.known or {}; out.known[#out.known + 1] = s                      -- QUEST-29h
        else out.spells = out.spells or {}; out.spells[#out.spells + 1] = s; out.ownSpells = true end
    end
    for _, it in ipairs(r.i or {}) do if (tonumber(it[2]) or 0) >= 2 then out.items[#out.items + 1] = it end end
    seen = seen or {}
    seen[id] = true
    for _, n in ipairs(r.nx or {}) do
        if not seen[n] then
            local w = K.worthOf(n, seen)
            if w == nil then
                if not out.spells then return nil end           -- it leads where the data does not reach: not known
            else
                for _, s in ipairs(w.spells or {}) do out.spells = out.spells or {}; out.spells[#out.spells + 1] = s end
                for _, s in ipairs(w.known or {}) do out.known = out.known or {}; out.known[#out.known + 1] = s end
                for _, it in ipairs(w.items) do out.items[#out.items + 1] = {it[1], it[2], it[3], it[4], true} end
            end
        end
    end
    return out
end
-- A rare piece fits the spec he plays (Gear: he can wear it and it beats what he wears there); nil while not known
function K.fits(item) return FS.ask('Gear', 'fitsMe', item) end
-- 'ability' (it teaches a spell: done at once), 'gear' (a rare piece that fits his spec), 'checking' (a rare piece not
-- weighed yet: kept meanwhile), 'skip' (green pieces only, a rare one that does not fit, or nothing) or 'unknown' (not in
-- Forever's data: kept, as before)
-- QUEST-29j: the class quests he said he is not doing (his right-click), this character's
function K.declined(id)
    local s = K:charSaved()
    return type(s) == 'table' and type(s.declined) == 'table' and s.declined[tonumber(id) or -1] ~= nil
end
function K.verdict(id)
    if K.declined(id) then return 'skip' end                                                         -- QUEST-29j
    local w = K.worthOf(id)
    if not w then return 'unknown' end
    if w.spells then return 'ability', w end
    local waiting
    for _, it in ipairs(w.items) do
        if (tonumber(it[2]) or 0) >= 3 then
            local f = K.fits(it[1])
            if f then return 'gear', w, it end
            if f == nil then waiting = waiting or it end
        end
    end
    if waiting then return 'checking', w, waiting end
    return 'skip', w
end
local QUALITY_WORD = {[2] = 'green', [3] = 'rare', [4] = 'epic', [5] = 'legendary'}
-- The line under a class quest's row: what it is done for
function K.rewardWords(id)
    if K.declined(id) then return '• Not doing it: your choice (QUEST-29j)' end
    local v, w, it = K.verdict(id)
    local xp = (w and tonumber(w.x)) and (' · ' .. w.x .. ' xp') or ''
    local function verb(chain, s) return chain and ('Its chain ' .. s) or (s:sub(1, 1):upper() .. s:sub(2)) end
    if v == 'ability' then return '• ' .. verb(not w.ownSpells, 'teaches ') .. table.concat(w.spells, ', ') .. xp end
    if v == 'gear' then return '• ' .. verb(it[5], 'gives ') .. tostring(it[4]) .. ' (rare, fits your spec)' .. xp end
    if v == 'checking' then
        return '• ' .. verb(it[5], 'gives ') .. tostring(it[4]) .. ' (rare; checking it against your spec)' .. xp
    end
    if v == 'skip' then
        local names, chain = {}, true
        for _, x in ipairs(w.items) do
            names[#names + 1] = tostring(x[4]) .. ' (' .. (QUALITY_WORD[tonumber(x[2])] or 'common') .. ')'
            if not x[5] then chain = false end
        end
        local knew = w.known and ('Teaches ' .. table.concat(w.known, ', ') .. ', which you know') or nil    -- QUEST-29h
        local gives = #names > 0 and verb(chain and not knew, 'gives only ') .. table.concat(names, ', ') or nil
        if knew and gives then gives = knew .. '; ' .. gives:sub(1, 1):lower() .. gives:sub(2)
        else gives = gives or knew end
        return '• ' .. (gives or 'Gives no spell and no gear') .. xp .. ': skipped (QUEST-29g)'
    end
    return "• Reward: not in Forever's data"
end
K:answer('worth', function(id) return (K.verdict(id)) end)
K:answer('rewardWords', K.rewardWords)
local skipped = {}
function K.classQuestsNow()
    local c = me()
    if not c.classId then return {} end
    skipped, K.checking = {}, false
    local w = who()
    local out = {}
    for _, id in ipairs(FS.ask('Quest data', 'classQuests') or {}) do
        local q = FS.ask('Quest data', 'quest', id)
        if q and FS.ask('Quest data', 'fits', id, c.raceId, c.classId) and FS.ask('Quest data', 'offeredTo', id, w)
                and not FS.ask('Quests', 'notOffered', id)                        -- QUEST-21: its giver did not offer it
                and not FS.ask('Quest data', 'otherRaceCopy', id, c.raceId) then   -- QUEST-29i: another race's copy
            -- QUEST-22c: a giver marked not here is passed; with every giver marked, the first, its row greyed
            local giver, marked
            for _, npc in ipairs(q.sn or {}) do
                local g = FS.ask('Quest data', 'npc', npc)
                if g and g.map then
                    local off = FS.ask('Quests', 'notHere', npc) == true
                    if not giver or (marked and not off) then giver, marked = g, off end
                end
            end
            local v = giver and K.verdict(id)
            if v == 'checking' then K.checking = true end
            if v == 'skip' then                                                            -- QUEST-29g
                skipped[#skipped + 1] = tostring(id) .. ' ' .. tostring(q.n)
            elseif giver then
                out[#out + 1] = {id = tonumber(id), title = q.n, giver = giver, marked = marked or nil}
            end
        end
    end
    table.sort(out, function(a, b) return (FS.ask('Travel', 'yards', a.giver) or 1e9) < (FS.ask('Travel', 'yards', b.giver) or 1e9) end)
    return out
end
-- OTHER-11u (12-02, "continue": riding his quest path, every weighing of the quests to let go asked this for each quest
-- in his log, and each ask worked every class quest out again, ~13 ms of the ride's 77 in the test game): which quests
-- are his class quests is kept until his log, finished quests, marks, level or skills change, a minute at most
local WANTS_SAID = {'Quests.logChanged', 'Quests.doneChanged', 'Quests.marks', 'Quests.accepted', 'Quests.removed',
                    'Quests.turnedIn', 'Characters.levelUp', 'Characters.profSkills', 'Characters.skills', 'Core.ready',
                    'Characters.spells', 'Class kit.declined'}
local wantsSet, wantsSig, wantsAt
local function classQuestIds()
    local sig, t = FS.busSig(WANTS_SAID), FS.game.now()
    if wantsSet and wantsSig == sig and t - wantsAt < 60 then return wantsSet end
    local set = {}
    for _, q in ipairs(K.classQuests()) do set[q.id] = true end
    wantsSet, wantsSig, wantsAt = set, sig, t
    return set
end
K:answer('wantsQuest', function(id) return classQuestIds()[tonumber(id) or -1] == true end)

-- The nearest class quest offered is a row at its giver (QUEST-29). QUEST-22c: one whose giver is marked not here is
-- passed; with every one marked, the row stays, greyed. QUEST-15c: with his log full it waits.
-- QUEST-29k (12-07, a level 1 character's level 4 class quest leading everything: "from now on just work in class quests as picking them up. i'll do them on my own. give me a special \"Class Quest\" row that when i'm ready or want to i can finish the quest or something? or when i click on it then it takes me on the journey to complete it. these class quests are getting in the way of everything."): it is
-- only picked up as he passes its giver: the row is quiet (it never takes the To do by itself, however far or near the
-- rest) unless its giver stands within K.PASS_NEAR yd of him, or he clicks it (his pick: the To do takes him there). Was
-- (QUEST-29, 29f): done first, a trip of its own, the next one greyed while one was in his log.
K.PASS_NEAR = 150
local shownQuest
local passing = false
local function beside(q)
    if not q or q.marked then return false end
    local d = FS.ask('Travel', 'yards', {map = q.giver.map, x = q.giver.x, y = q.giver.y})
    return d ~= nil and d <= K.PASS_NEAR
end
function K.update()
    local list = K.classQuests()
    local q = list[1]
    for _, e in ipairs(list) do if not e.marked then q = e; break end end
    shownQuest = q
    if not q then passing = false; K:drop('classQuest'); return end
    local leveling = FS.ask('Director', 'mode') == 'Leveling'
    passing = beside(q)
    local words = 'Pick up ' .. tostring(q.title) .. ' · ' .. tostring(q.giver.name)
    local place = {map = q.giver.map, x = q.giver.x, y = q.giver.y, name = q.giver.name, npc = q.giver.id}
    -- ROUTE-25b: the way in he marked leads to its giver first while he is outside
    local w = FS.ask('Way in', 'lead', {q = q.id, kind = 'pick', title = q.title, who = q.giver.name}, place, words) or {}
    K:need('classQuest', {words = w.words or words, way = w.way,
                          pickTag = q.id,                       -- UI-25d: his pick of it is of this quest, not the next
                          tag = 'CLASS QUEST', sub = K.rewardWords(q.id),                          -- QUEST-29g
                          quiet = (not passing) or nil,                                            -- QUEST-29k
                          why = (passing and 'A class quest, its giver beside you: picked up as you pass (QUEST-29k)'
                                 or 'A class quest: picked up as you pass its giver; it never leads the To do by itself. '
                                     .. 'Click it to go there now (QUEST-29k)') .. (w.why or ''),
                          urgency = leveling and 'now' or 'someday',
                          wait = (q.marked and 'Not here: marked (right-click if they come back)') or FS.ask('Quests', 'logFull') or nil,
                          place = w.place or place})
end
-- QUEST-29k: as he walks (Travel.changed: each few yards), the row is said again only when its giver comes within reach
-- or goes out of it
K:listen('Travel.changed', function()
    if shownQuest and beside(shownQuest) ~= passing then K.update() end
end)
K:answer('declined', function(id) return K.declined(id) == true end)                               -- QUEST-29k
-- QUEST-22a, 22b: the quest its row sends him to, for Quests (the absent check, the right-click menu).
K:answer('questOf', function(key)
    local q = key == 'classQuest' and shownQuest
    if not q then return nil end
    return {quest = q.id, kind = 'pick', npc = q.giver.id, title = q.title, who = q.giver.name}
end)

-- QUEST-29j (12-07: "then i want you to give me a right click option to "NOT DO THIS CLASS QUEST""): his right-click on a class quest's row (the pickup's, or the one in his log
-- leading the To do) offers "Not doing this class quest", under its title and what it gives. It and the quests its chain
-- leads to are never a class quest of his again on this character, and are dropped from his plans (JOURNEY-15); one in
-- his log stays there (a chat line says so).
local function classRowQuest(row)
    if type(row) ~= 'table' then return nil end
    if row.owner == K.name and row.key == 'classQuest' then
        if shownQuest then return shownQuest.id, shownQuest.title end
        return nil
    end
    local id = row.owner == 'Leveling' and tonumber(tostring(row.key or ''):match('^class(%d+)$'))
    if not id then return nil end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do if tonumber(e.id) == id then return id, e.title end end
    return id, nil
end
function K.decline(id, title)
    id = tonumber(id)
    local s = K:charSaved()
    if not (id and s) then return false end
    s.declined = type(s.declined) == 'table' and s.declined or {}
    local ids, seen, R = {id}, {[id] = true}, rewards()
    local i = 1
    while ids[i] do
        local r = R and R[ids[i]]
        for _, n in ipairs(type(r) == 'table' and type(r.nx) == 'table' and r.nx or {}) do
            n = tonumber(n)
            if n and not seen[n] then seen[n] = true; ids[#ids + 1] = n end
        end
        i = i + 1
    end
    local t = FS.game.time()
    for _, x in ipairs(ids) do s.declined[x] = t end
    K:announce('declined', ids)
    FS.game.say(string.format('Not doing %s%s: never a class quest of yours again on this character (QUEST-29j).%s',
        tostring(title or ('quest ' .. id)), #ids > 1 and (' or the ' .. (#ids - 1) .. ' after it') or '',
        FS.ask('Quests', 'inLog', id) == true and ' It stays in your quest log: abandon it there if you like.' or ''))
    K.update()
    return true
end
K:answer('rowMenu', function(row)
    local id, title = classRowQuest(row)
    if not id then return nil end
    return {title = {tostring(title or ('Quest ' .. id)), K.rewardWords(id)},
            items = {{words = 'Not doing this class quest', id = 'decline'}}}
end)
K:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by ~= K.name or choice ~= 'decline' then return end
    local id, title = classRowQuest({owner = owner, key = key})
    if id then K.decline(id, title) end
end)

K:answer('debug', function()
    local r = {}
    for id, name in pairs(K.reagents()) do r[#r + 1] = name .. ' ' .. id end
    table.sort(r)
    local q = K.classQuests()[1]
    local s = K:charSaved()
    return {reagents = r, classItems = K.classItems(), classQuest = q and (q.id .. ' ' .. tostring(q.title)), skipped = skipped,
            rewards = q and K.rewardWords(q.id) or nil, declined = type(s) == 'table' and s.declined or nil}
end)

-- QUEST-29g: a rare piece not weighed yet is weighed again once Gear has read more (the piece loaded, his gear or spec)
K:listen('Gear.changed', function() if K.checking then K.update() end end)
for _, e in ipairs({'Characters.spells', 'Characters.levelUp', 'Quests.logChanged', 'Quests.doneChanged', 'Quests.turnedIn',
                    'Director.mode', 'Core.ready', 'Quests.marks', 'Way in.changed', 'Class kit.declined'}) do
    K:listen(e, K.update)
end
