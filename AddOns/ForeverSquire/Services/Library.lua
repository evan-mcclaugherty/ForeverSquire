-- ForeverSquire service: Library (squire/spec/professions.md; ArthasForever2's Rules/Lib.lua, Rules/Bag.lua BAG-35..38c,
-- Game/Readers.lua R.books, R.bookTurnIn, R.study, R.studySpot and Game/ExecItems.lua's comprehend and study presses).
-- Forever's library books (BAG-35, 36, 36a: never in question, kept in the bank, turned in at Garion Wendell only in
-- Stormwind with 5 or more), the mage's scrolls read with Comprehend Scroll on the Quick button (BAG-37, 37a, 37c), and
-- Study cast in a library (BAG-38a, 38b, 38c).
local _, FS = ...
local L = FS.module('Library', {
    job = "Forever's library books, the mage's scrolls and Study.",
    saved = {version = 1, limit = 40000},
    init = function(m)
        local b = m:imported()                          -- ArthasForever2's booksDone, studySpots and scroll refusals, once
        if not b then return end
        local s = m:saved()
        -- BAG-37a: the scrolls the game refused each character ("char|item" = {level, rank, text})
        local chars = m:charsSaved()
        for key, rec in pairs(type(b.comprehendRefused) == 'table' and b.comprehendRefused or {}) do
            local char, item = tostring(key):match('^(.-)|(.+)$')
            local v = type(rec) == 'table' and (type(rec.v) == 'table' and rec.v or rec) or nil
            if char and item and v and chars then
                chars[char] = chars[char] or {}
                chars[char].refused = chars[char].refused or {}
                if not chars[char].refused[item] then chars[char].refused[item] = v end
            end
        end
        if type(b.booksDone) == 'table' then
            s.carriedBooks = {}
            for key, rec in pairs(b.booksDone) do
                local v = type(rec) == 'table' and (type(rec.v) == 'table' and rec.v or rec) or nil
                if type(v) == 'table' then
                    local set = {}
                    for q, on in pairs(v) do if on then set[tonumber(q) or q] = true end end
                    s.carriedBooks[key] = set
                end
            end
        end
        local spots = type(b.studySpots) == 'table' and b.studySpots.account
        spots = type(spots) == 'table' and (spots.v or spots) or nil
        if type(spots) == 'table' then
            s.spots = s.spots or {}
            for _, p in ipairs(spots) do
                if type(p) == 'table' and p.map and p.x and p.y then
                    local x, y = p.x, p.y
                    if x <= 1 and y <= 1 then x, y = x * 100, y * 100 end            -- ArthasForever2 kept 0..1
                    s.spots[#s.spots + 1] = {map = p.map, x = x, y = y, zone = p.zone, sub = p.sub}
                end
            end
        end
    end,
})

-- BAG-35 (11-19: "there is like a bunch of books in the game that require collecting, one of the addons i believe is
-- oneforall has the list"): Forever's library books, {[item id] = its turn-in quest id} (OneForAll's FLT.BOOKS, 40 books).
L.BOOKS = {[203755] = 79092, [203754] = 79091, [209845] = 78142, [208860] = 79093, [209849] = 78147,
    [209850] = 78148, [209848] = 78146, [209844] = 78127, [208185] = 79095, [210177] = 79096, [209843] = 78124,
    [209847] = 78145, [208800] = 79097, [209846] = 78143, [209851] = 78149, [207972] = 79094, [213165] = 79535,
    [215815] = 79948, [215816] = 79949, [215820] = 79951, [215824] = 79953, [215683] = 79947, [215817] = 79950,
    [215822] = 79952, [220345] = 81947, [220349] = 81953, [220350] = 81954, [220352] = 81955, [220353] = 81956,
    [220346] = 81949, [220348] = 81952, [220347] = 81951, [228132] = 84395, [228141] = 84402, [228135] = 84398,
    [228138] = 84400, [228140] = 84401, [228133] = 84396, [228134] = 84397, [228136] = 84399}
-- BAG-36: who takes them (QuestieDB Forever's turn-in spot; the spot he talks to them at wins), map spots in percent.
L.TURN_IN = {
    A = {who = 'Garion Wendell', where = 'at the top of the Mage Tower in Stormwind', zone = 'Stormwind City',
         map = 1453, x = 48.9, y = 86.6},
    H = {who = 'Owen Thadd', where = 'in the Magic Quarter of Undercity', zone = 'Undercity', map = 1458, x = 73.6, y = 33.0},
}
L.BOOK_BATCH = 5             -- BAG-36a (11-25: "once i have 5 books that's when we actually go and turn them in no sooner")
L.BOOKS_AFTER = 4            -- seconds after entering the world before the quest flags are read (ArthasForever2's)
-- BAG-38b (11-25, Sparkwright in Ironforge's Library: "76.0, and 11.0 are where I study in ironforge"): where Study is cast,
-- by side; the spots he casts it in since are learned.
L.STUDY_SPOTS = {
    A = {{name = 'the Ironforge Library', zone = 'Ironforge', map = 1455, x = 76.0, y = 11.0},
         {name = "Stormwind's library (Garion Wendell)", zone = 'Stormwind City', map = 1453, x = 48.9, y = 86.6}},
    H = {{name = "Undercity's library (Owen Thadd)", zone = 'Undercity', map = 1458, x = 73.6, y = 33.0}},
}
L.STUDY_SAME = 2             -- BAG-38b: a cast within 2 map percent of a kept spot is that spot (ArthasForever2's 0.02)
L.STUDY_NEAR = 30            -- BAG-38c: yards from the library's spot that count as in it (the cast's own check, ours)
L.STUDY_HOURS = 1            -- BAG-38a: Study's cast starts an hour (his find)
L.FEATHER, L.FEATHER_STOCK = 17056, 10     -- BAG-38a: 10 Light Feathers in the bags (ours)
L.SCROLL_BATCH = 3           -- BAG-37: a letter is 30c a scroll; mailed once 3 wait (ours)
L.LIMINAL, L.LIMINAL_STACKS = 'Scroll of Liminal Passage', 2       -- BAG-37c
L.READ_SPAN = 1.5            -- BAG-37: the game's refusal comes within 1.5 s of the press

local readTarget             -- the scroll the last press aimed at: {item, at}

local function me() return FS.game.me() end
local function now() return FS.game.now() end
local function charOf(key) return FS.ask('Characters', 'char', key) or {} end
local function sideOf(key) return charOf(key).side == 'H' and 'H' or 'A' end
local function itemOf(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function short(key) return charOf(key).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function isMage(key) return tostring(charOf(key).class or ''):upper() == 'MAGE' end
local function knows(spell, key) return FS.ask('Characters', 'knows', spell, key) == true end

-- A character's stacks, bags and bank (as last seen): {{place, bag, slot, item, count, bound}}.
local function stacks(key)
    local out = {}
    for _, place in ipairs({'bags', 'bank'}) do
        for bag, c in pairs(FS.ask('Characters', place, key) or {}) do
            for slot, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                out[#out + 1] = {place = place, bag = bag, slot = slot, item = e.item, count = e.count or 1, bound = e.bound}
            end
        end
    end
    table.sort(out, function(a, b)
        if a.place ~= b.place then return a.place == 'bags' end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    return out
end

------------------------------------------------------------------------------------------------------------ books
-- BAG-35: the books a character has turned in, {[quest id] = true}: read from the game's quest flags, else carried.
function L.done(key)
    key = key or me()
    local all = L:charsSaved() or {}
    local c = (key == me()) and L:charSaved() or all[key]
    if c and type(c.booksDone) == 'table' then return c.booksDone end
    local carried = L:saved().carriedBooks
    return carried and carried[key] or {}
end
function L.readBooks()
    local done = {}
    local any = false
    for _, q in pairs(L.BOOKS) do
        local v = FS.game.questFlagged(q)
        if v ~= nil then any = true end
        if v then done[q] = true end
    end
    if not any then return false end
    L:charSaved().booksDone = done
    L.update()
    return true
end
function L.spot(key)
    local side = sideOf(key)
    local s = L.TURN_IN[side]
    local met = (L:saved().bookSpots or {})[side]
    if met and met.map and met.x then
        return {name = s.who, map = met.map, x = met.x, y = met.y, zone = s.zone}
    end
    return {name = s.who, map = s.map, x = s.x, y = s.y, zone = s.zone}
end
local function here() return FS.ask('Travel', 'here') or {} end
function L.inBookCity(key)
    local h = here()
    if h.instance then return false end
    local s = L.TURN_IN[sideOf(key)]
    return (h.zone ~= nil and h.zone == s.zone) or (h.map ~= nil and h.map == s.map)
end
-- BAG-36a: the books this character has not turned in, held anywhere (bags and bank): one a quest.
function L.toTurnIn(key)
    local done = L.done(key)
    local n, seen = 0, {}
    for _, st in ipairs(stacks(key)) do
        local q = L.BOOKS[FS.game.itemId(st.item) or 0]
        if q and not done[q] and not seen[q] then seen[q] = true; n = n + 1 end
    end
    return n
end

------------------------------------------------------------------------------------------------------- scrolls
-- BAG-37: a scroll a mage reads (Forever, 11-20: "Scroll: TOPAZ YORAK"), by its name.
function L.isScroll(item)
    local it = itemOf(item)
    return it ~= nil and type(it.name) == 'string' and it.name:find('^Scroll: ') ~= nil
end
-- The mage the scrolls go to: one that reads them, the highest level first; else the highest mage. Never a Resting one.
function L.mageFor()
    local best, bestCan, bestLevel
    local side = charOf(me()).side
    for key, c in pairs(FS.ask('Characters', 'all') or {}) do
        if tostring(c.class or ''):upper() == 'MAGE' and not c.resting and (not side or not c.side or c.side == side) then
            local can, level = knows('Comprehend Scroll', key), c.level or 0
            if not best or (can and not bestCan) or (can == bestCan and (level > bestLevel or (level == bestLevel and key < best))) then
                best, bestCan, bestLevel = key, can, level
            end
        end
    end
    return best
end
local function refusals()
    local c = L:charSaved()
    c.refused = c.refused or {}
    return c.refused
end
local function ilvlOf(item) local it = itemOf(item); return it and tonumber(it.ilvl) or nil end
-- BAG-37a (11-25: "Trying to comprehend scrolls that are too high in skill level for me, they should probably be put in
-- the bank for later"): whether a scroll waits, and why: 'refused' (the game said no to it at this level and
-- Comprehension), 'level' (it said no to one of this item level or lower), 'after' (the lowest of them is tried first).
function L.waits(item, held)
    local lvl = charOf(me()).level or 0
    local comp = FS.ask('Professions', 'skill', 'Comprehension') or 0
    local function freshRefusal(rf) return (rf.level or 0) >= lvl and (rf.rank or 0) >= comp end
    local all = refusals()
    local own = all[tostring(item)]
    if own and freshRefusal(own) then return true, 'refused' end
    local il = ilvlOf(item)
    if not il then return false end
    local staleLow
    for k, rf in pairs(all) do
        local l2 = ilvlOf(k)
        if type(rf) == 'table' and l2 and l2 <= il then
            if freshRefusal(rf) then return true, 'level', l2 end
            if not staleLow or l2 < staleLow then staleLow = l2 end
        end
    end
    if staleLow and held then
        local probe, pl
        for _, it in ipairs(held) do
            local l2 = ilvlOf(it)
            if l2 and l2 >= staleLow and (not probe or l2 < pl or (l2 == pl and tostring(it) < tostring(probe))) then probe, pl = it, l2 end
        end
        if probe and tostring(probe) ~= tostring(item) then return true, 'after', probe end
    end
    return false
end
local function scrollsHeld(key)
    local held, total, banked = {}, 0, {}
    for _, st in ipairs(stacks(key)) do
        if not st.bound and L.isScroll(st.item) then
            held[tostring(st.item)] = (held[tostring(st.item)] or 0) + st.count
            total = total + st.count
            if st.place == 'bank' then banked[tostring(st.item)] = (banked[tostring(st.item)] or 0) + st.count end
        end
    end
    local ids = {}
    for k in pairs(held) do ids[#ids + 1] = k end
    table.sort(ids)
    return held, ids, total, banked
end

-------------------------------------------------------------------------------------------------- the contract
L:answer('claims', function(key)
    key = key or me()
    local out = {}
    -- BAG-35, 36a: every book kept, never sold, mailed or destroyed; in the bank but in the turn-in's city with 5 to go
    local done = L.done(key)
    local here5 = key == me() and L.inBookCity(key) and L.toTurnIn(key) >= L.BOOK_BATCH
    local s = L.TURN_IN[sideOf(key)]
    local books = {}
    for _, st in ipairs(stacks(key)) do
        local q = L.BOOKS[FS.game.itemId(st.item) or 0]
        if q then
            local k = tostring(st.item)
            books[k] = books[k] or {n = 0, q = q}
            books[k].n = books[k].n + st.count
        end
    end
    for k, b in pairs(books) do
        local why
        if done[b.q] then why = 'A library book you have turned in already: kept in the bank, never sold (BAG-35)'
        elseif here5 then why = 'A library book: ' .. s.who .. ' takes it, ' .. s.where .. ' (BAG-36)'
        else why = string.format('A library book: in the bank until you are in %s with %d to turn in (BAG-36a)', s.zone, L.BOOK_BATCH) end
        out[#out + 1] = {item = k, count = b.n, where = (here5 and not done[b.q]) and 'bags' or 'bank',
                         never = {'sell', 'mail', 'destroy'}, why = why}
    end
    -- BAG-37, 37a: the mage's scrolls: in the bags to read, in the bank while too hard; another's go to the mage once 3 wait
    local held, ids, total, banked = scrollsHeld(key)
    if isMage(key) then
        local can = knows('Comprehend Scroll', key)
        for _, item in ipairs(ids) do
            local waits, how, other = false, nil, nil
            if key == me() then waits, how, other = L.waits(item, ids) end
            local why = 'A scroll to read: Comprehend Scroll (BAG-37)'
            if not can then why = 'A scroll to read once you learn Comprehend Scroll (BAG-37)'
            elseif how == 'refused' then why = 'A scroll to read: too hard for now, in the bank until your next level (BAG-37a)'
            elseif how == 'level' then
                why = 'A scroll to read: one of item level ' .. tostring(other) .. ' was too hard, so this one waits in the bank too (BAG-37a)'
            elseif how == 'after' then why = 'A scroll to read: waits in the bank while ' .. nameOf(other) .. ' is tried first (BAG-37a)' end
            out[#out + 1] = {item = item, count = held[item], where = (can and not waits) and 'bags' or (can and 'bank') or 'any',
                             never = {'sell', 'mail', 'destroy'}, why = why}
        end
        -- BAG-37c (11-27): a mage keeps his Scroll of Liminal Passage, up to two of the game's stacks
        local liminal = {}
        for _, st in ipairs(stacks(key)) do
            local it = itemOf(st.item)
            if it and it.name == L.LIMINAL then
                local k = tostring(st.item)
                liminal[k] = liminal[k] or {n = 0, stack = it.stack}
                liminal[k].n = liminal[k].n + st.count
            end
        end
        for k, x in pairs(liminal) do
            local cap = (tonumber(x.stack) and x.stack > 0) and x.stack * L.LIMINAL_STACKS or x.n
            out[#out + 1] = {item = k, count = math.min(x.n, cap), where = 'any', never = {'sell', 'destroy'},
                             why = 'Scroll of Liminal Passage: kept, up to two full stacks (BAG-37c)'}
        end
    else
        local to = L.mageFor()
        for _, item in ipairs(ids) do
            if to and to ~= key and total >= L.SCROLL_BATCH and (banked[item] or 0) > 0 then
                -- BAG-37e (12-09, "why is he not sending his gear and scrolls to the characters that need them": Brightwell
                -- held 7, 6 of them in the bank, none ever mailed): those in the bank come out for the letter, as
                -- BANK-22's gear does; once all are in the bags they go
                out[#out + 1] = {item = item, count = held[item], where = 'bags', never = {'sell', 'bank', 'destroy'},
                                 why = 'A scroll to read: out of the bank for the mail to ' .. short(to) .. ' (BAG-37e)'}
            elseif to and to ~= key and total >= L.SCROLL_BATCH then
                out[#out + 1] = {item = item, count = 0, where = 'bags', never = {'sell', 'bank', 'destroy'},
                                 why = 'A scroll to read: ' .. short(to) .. ' comprehends it (BAG-37)'}
            else
                out[#out + 1] = {item = item, count = held[item], where = 'any', never = {'sell', 'destroy'},
                                 why = to and string.format('A scroll for %s: mailed once %d wait (BAG-37)', short(to), L.SCROLL_BATCH)
                                     or 'A scroll only a mage reads (BAG-37)'}
            end
        end
    end
    return out
end)

-- BAG-37: the mage wants the scrolls this character holds (asked by this character's Mail); BAG-38a: the mage who knows
-- Study keeps 10 Light Feathers in the bags, bought where a vendor sells them.
L:answer('stock', function(key)
    key = key or me()
    local out = {}
    if key ~= me() and not isMage(me()) and L.mageFor() == key then
        local held, ids, total = scrollsHeld(me())
        if total >= L.SCROLL_BATCH then
            for _, item in ipairs(ids) do
                local inBags = FS.ask('Characters', 'count', item, 'bags') or 0
                if inBags > 0 then
                    local has = FS.ask('Characters', 'count', item, nil, key) or 0
                    -- BAG-37f (12-09, Brightwell's second Sthenic Lunate stayed home): Mail counts what is on its way
                    -- as the mage's, so the want counts it too, or a scroll already sent cancels the next one
                    for _, t in ipairs(FS.ask('Mail', 'transit', key) or {}) do
                        if tostring(t.item) == tostring(item) then has = has + (tonumber(t.count) or 0) end
                    end
                    out[#out + 1] = {item = item, bags = has + held[item], bank = 0, get = {'mail'}, urgency = 'soon',
                                     why = 'A scroll for ' .. short(key) .. ' to read (BAG-37)'}
                end
            end
        end
    end
    if isMage(key) and knows('Study', key) then
        out[#out + 1] = {item = L.FEATHER, bags = L.FEATHER_STOCK, get = {'bank', 'vendor'}, urgency = 'soon',
                         why = 'Light Feathers for Study: one a cast in the library, an hour apart (BAG-38a)'}
    end
    return out
end)

----------------------------------------------------------------------------------------------------- study
local function spotsOf(side)
    local out = {}
    for _, s in ipairs(L.STUDY_SPOTS[side] or L.STUDY_SPOTS.A) do out[#out + 1] = s end
    for _, s in ipairs(L:saved().spots or {}) do
        if type(s) == 'table' and s.map and s.x and s.zone then
            out[#out + 1] = {name = 'the library' .. ((s.sub and s.sub ~= '') and (' (' .. s.sub .. ')') or ''), zone = s.zone,
                             map = s.map, x = s.x, y = s.y}
        end
    end
    return out
end
-- BAG-38b: the library in the town he is in, the nearest; nothing elsewhere (never a trip of its own).
function L.library()
    local h = here()
    if h.instance or not (h.zone or h.map) then return nil end
    local best, bd
    for _, s in ipairs(spotsOf(sideOf(me()))) do
        if (h.zone and s.zone == h.zone) or (s.map == h.map) then
            local d = FS.ask('Travel', 'yards', s) or 1e9
            if not bd or d < bd then best, bd = s, d end
        end
    end
    return best and {name = best.name, zone = best.zone, map = best.map, x = best.x, y = best.y} or nil, bd
end
function L.studyReady()
    local st = L:charSaved().study
    return not (type(st) == 'table' and (st.readyAt or 0) > FS.game.time())
end
-- BAG-38a: when Study is ready again, from its cast and the game's own cooldown (written only when it moves 30 s or more).
function L.readStudy(castNow)
    if not knows('Study') then return end
    local t = FS.game.time()
    local readyAt = castNow and (t + L.STUDY_HOURS * 3600) or nil
    local start, dur = FS.game.spellCooldown(FS.game.STUDY_NAME)
    if start and dur and start > 0 and dur > 2 then
        readyAt = t + math.max(0, math.floor(start + dur - now()))
    elseif start ~= nil and not castNow then
        readyAt = t
    end
    if not readyAt then return end
    local c = L:charSaved()
    local old = c.study
    if type(old) == 'table' and math.abs((old.readyAt or 0) - readyAt) <= 30 then return end
    if type(old) == 'table' and readyAt <= t and (old.readyAt or 0) <= t then return end
    c.study = {readyAt = readyAt}
    L.update()
end
-- BAG-38b: each spot Study is cast in is kept for the account (one within 2 map percent of a kept one is that one).
function L.noteSpot()
    local h = here()
    if not (h.map and h.x and h.y and h.zone) then return end
    local s = L:saved()
    s.spots = s.spots or {}
    for _, p in ipairs(spotsOf(sideOf(me()))) do
        if p.map == h.map and math.abs((p.x or 0) - h.x) <= L.STUDY_SAME and math.abs((p.y or 0) - h.y) <= L.STUDY_SAME then return end
    end
    s.spots[#s.spots + 1] = {map = h.map, x = math.floor(h.x * 10 + 0.5) / 10, y = math.floor(h.y * 10 + 0.5) / 10,
                             zone = h.zone, sub = h.sub}
end

---------------------------------------------------------------------------------------------------- the rows
function L.update()
    local key = me()
    -- BAG-36: in the turn-in's city with 5 or more to turn in, the books in the bags are one stop at the turn-in
    if L.inBookCity(key) and L.toTurnIn(key) >= L.BOOK_BATCH then
        local done = L.done(key)
        local n, seen = 0, {}
        for _, st in ipairs(stacks(key)) do
            local q = st.place == 'bags' and L.BOOKS[FS.game.itemId(st.item) or 0]
            if q and not done[q] and not seen[q] then seen[q] = true; n = n + 1 end
        end
        local s = L.TURN_IN[sideOf(key)]
        if n > 0 then
            L:need('books', {words = string.format('Turn in %d library book%s to %s', n, n > 1 and 's' or '', s.who),
                             urgency = 'soon', place = L.spot(key),
                             why = 'Library books for the collection: ' .. s.who .. ' takes each one once a character, ' .. s.where .. ' (BAG-36)'})
        else
            L:drop('books')
        end
    else
        L:drop('books')
    end
    -- BAG-37: the mage reads each scroll where he stands, one press a scroll (the Quick button)
    local row
    if isMage(key) and knows('Comprehend Scroll', key) then
        local _, ids = scrollsHeld(key)
        for _, st in ipairs(stacks(key)) do
            if st.place == 'bags' and not st.bound and L.isScroll(st.item) and not L.waits(st.item, ids) then
                local s = FS.game.slotItem(st.bag, st.slot)
                if s and s.item == st.item and not s.locked then row = st; break end
            end
        end
    end
    if row then
        local busy = FS.game.casting()
        L.aimed = {item = row.item}
        L:need('comprehend', {words = 'Comprehend ' .. nameOf(row.item), urgency = 'now', quick = true, makesRoom = true,
                              why = 'Comprehend Scroll reads it: +1 Comprehension, and a spell, familiar or imbue. A misread turns you '
                                  .. 'into a sheep for a few seconds; the scroll stays, press again (BAG-37)',
                              wait = busy and 'Casting: the next scroll after this cast' or nil,
                              act = (not busy) and {type = 'spell', spell = FS.game.comprehendName(), bag = row.bag, slot = row.slot} or nil})
    else
        L:drop('comprehend')
    end
    -- BAG-38a, 38b, 38c: Study ready, a feather in the bags, a library in this town: a stop there; in it, the Quick button
    local place, yards
    if isMage(key) and knows('Study', key) and L.studyReady() and (FS.ask('Characters', 'count', L.FEATHER, 'bags') or 0) > 0 then
        place, yards = L.library()
    end
    if place then
        local why = 'Study uses 1 Light Feather inside ' .. tostring(place.name) .. ': a Bundle of Scrolls; ready again in an hour (BAG-38a)'
        if yards and yards <= L.STUDY_NEAR then
            L:need('study', {words = 'Cast Study in the library', urgency = 'now', quick = true, why = why,
                             wait = FS.game.casting() and 'Casting' or nil, act = {type = 'spell', spell = FS.game.STUDY_NAME}})
        else
            L:need('study', {words = 'Cast Study in the library', urgency = 'soon', place = place, why = why})
        end
    else
        L:drop('study')
    end
end
local queued = false
local function soon()
    if queued then return end
    queued = true
    L:task(function() queued = false; L.update() end, {label = 'library rows'})
end

------------------------------------------------------------------------------------------------------ events
L:listen('Director.pressed', function(owner, key)
    if owner == L.name and key == 'comprehend' and L.aimed then
        readTarget = {item = L.aimed.item, at = now(), had = FS.ask('Characters', 'count', L.aimed.item, 'bags') or 0}
    end
end)
-- BAG-37g (12-14, Sparkwright at 25 with Comprehension 72: his refusals from level 14, at a Comprehension then unread,
-- were never let go, so every scroll of item level 20 or higher still waited behind the lowest of them, BAG-37a's
-- "tried first", one a bank visit when that one was in the bank): a scroll his press read (it left the bags within
-- L.READ_DONE seconds, with no refusal) lets go of the refusals of its item level and lower; the rest follow at once.
L.READ_DONE = 15
function L.readDone()
    local t = readTarget
    if not t or t.had == nil then return end
    if now() - t.at > L.READ_DONE then readTarget = nil; return end
    if (FS.ask('Characters', 'count', t.item, 'bags') or 0) >= t.had then return end
    readTarget = nil
    local all, il = refusals(), ilvlOf(t.item)
    for k in pairs(all) do
        local l2 = ilvlOf(k)
        if k == tostring(t.item) or (il and l2 and l2 <= il) then all[k] = nil end
    end
end
L:listen('Characters.bags', function() L.readDone() end)
-- BAG-37, 37a: the game refused to read it (a red error naming his skill or level, just after the press): kept at this level
-- and Comprehension, so it (and any scroll of its item level or higher) waits in the bank until either rises.
L:listen('UI_ERROR_MESSAGE', function(a, b)
    local t = readTarget
    if not (t and now() - t.at <= L.READ_SPAN) then return end
    local text = type(b) == 'string' and b or a
    local low = tostring(text or ''):lower()
    if not (low:find('skill', 1, true) or low:find('level', 1, true) or low:find('not high enough', 1, true)
            or low:find('comprehension', 1, true)) then return end
    refusals()[tostring(t.item)] = {level = charOf(me()).level or 0, rank = FS.ask('Professions', 'skill', 'Comprehension') or 0,
                                    at = FS.game.time(), text = text}
    readTarget = nil
    FS.game.say('Comprehend Scroll: ' .. (tostring(text):gsub('%.$', '')) .. '. It waits in the bank, with any scroll of its '
        .. 'item level or higher, until your next level.')
    soon()
end)
-- BAG-36: talking to the books' turn-in records where he stands.
for _, ev in ipairs({'GOSSIP_SHOW', 'QUEST_GREETING', 'QUEST_DETAIL', 'QUEST_PROGRESS', 'QUEST_COMPLETE'}) do
    L:listen(ev, function()
        local _, _, name = FS.game.npc()
        local side = sideOf(me())
        local s = L.TURN_IN[side]
        local h = here()
        if name and name == s.who and h.map and h.x then
            local sv = L:saved()
            sv.bookSpots = sv.bookSpots or {}
            sv.bookSpots[side] = {map = h.map, x = h.x, y = h.y}
        end
    end)
end
local entered = false
L:listen('PLAYER_ENTERING_WORLD', function()
    if not entered then
        entered = true
        L:after(L.BOOKS_AFTER, L.readBooks, 'books')
    end
    L:after(5, function() L.readStudy(false) end, 'study')
end)
L:listen('QUEST_TURNED_IN', function() L:after(1, L.readBooks, 'books') end)
-- OTHER-11r (12-02, "continue": every cooldown in a fight, ten a second, copied his record to see whether he is a mage):
-- his class is read once
local mageAs
L:listen('SPELL_UPDATE_COOLDOWN', function()
    local key = me()
    if not mageAs or mageAs.key ~= key then
        local cls = charOf(key).class
        if not cls then return end                                       -- not read yet: asked again next time
        mageAs = {key = key, mage = tostring(cls):upper() == 'MAGE'}
    end
    if mageAs.mage and knows('Study') then L:after(1, function() L.readStudy(false) end, 'study') end
end)
L:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spell)
    if unit ~= 'player' or not spell then return end
    if FS.game.spellName(spell) == FS.game.STUDY_NAME then L.readStudy(true); L.noteSpot() end
end)
for _, ev in ipairs({'Characters.bags', 'Characters.bank', 'Characters.spells', 'Characters.levelUp', 'Travel.town',
                     'Professions.skillUp', 'Core.ready', 'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_STOP',
                     'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED'}) do
    L:listen(ev, soon)
end
-- BAG-38c: the library's quick row as he walks in (Travel's step, a few yards a time).
L:listen('Travel.moved', function()
    if isMage(me()) and knows('Study') then soon() end
end)

L:answer('done', function(key) return L.done(key) end)
L:answer('toTurnIn', function(key) return L.toTurnIn(key or me()) end)
-- BAG-35: whether an item is one of the library books (Quests leaves their quests to this module).
L:answer('isBook', function(item) return L.BOOKS[FS.game.itemId(item) or 0] ~= nil end)
L:answer('library', function() return (L.library()) end)
L:answer('mageFor', L.mageFor)
-- BAG-37d (11-29: "3. yes"): a letter to the mage going anyway carries this character's scrolls too, whatever their count
-- (the stamp is paid already): the bag stacks of scrolls this character would send to `to`.
L:answer('rideAlong', function(to)
    local key = me()
    if not to or to == key or isMage(key) or L.mageFor() ~= to then return {} end
    local out = {}
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if e.item and not e.bound and L.isScroll(e.item) then
                out[#out + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1,
                                 why = 'Rides along: a scroll for ' .. short(to) .. ' to read (BAG-37d)'}
            end
        end
    end
    return out
end)
L:answer('debug', function()
    local st = L:charSaved().study
    return {toTurnIn = L.toTurnIn(me()), inBookCity = L.inBookCity(me()), studyReadyAt = st and st.readyAt,
            refused = refusals(), spots = #(L:saved().spots or {})}
end)
