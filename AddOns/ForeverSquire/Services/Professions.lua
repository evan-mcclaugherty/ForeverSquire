-- ForeverSquire service: Professions (squire/spec/crafting.md; ArthasForever2's Game/Professions.lua and
-- Game/ExecCraft.lua, PROF-28, 31..39, PROF-61, Q-CRAFT-*).
-- Reads every profession window into each character's book (what it knows and makes, the window's own colours, the
-- tools and the place to stand), records each craft and each skill message (PROF-61), and makes a recipe on his press:
-- the one executor every module uses (a module answering `crafts (key)` gets its crafts made here, as rows of their own;
-- a mode's step announces '<mode>.make' with the request inside his press, Q-SEC-05).
local _, FS = ...
local P = FS.module('Professions', {
    job = 'The profession windows: what each character knows and makes, its skill-ups, and making a recipe on his press.',
    saved = {version = 1, limit = 1500000},
})
P.READ_AFTER = 1            -- Q-EVT-13: a trade skill window is read 1 s after it shows
P.LIST_QUIET = 0.5          -- Q-EVT-06: list updates come in bursts; read 0.5 s after the last
P.NAME_SETTLE = 3           -- Q-CRAFT-05: a list sharing nothing with its named book waits 3 s
P.LEARNED_EVERY = 5         -- Q-CRAFT-10: the learned count is asked at most once in 5 s
P.RELEARN_AFTER = 1         -- Q-EVT-09: the client reports a new spell a moment after the learn
P.LOGIN_RELEARN = 5         -- Q-EVT-09: and 5 s after entering the world
P.BEGIN = 2                 -- Q-CRAFT-12: seconds for a cast to begin before a recipe counts as one a press
P.IDLE = 15                 -- Q-CRAFT-12: a chain is over 15 s after its last result
P.STOP_REFUSED = 2          -- Q-SEC-06: a refusal this soon after asking to stop keeps stopping to a press
P.PENDING = 120             -- Q-CRAFT-15: a recipe selection waits this long for its window
P.GREY_LOOK = 0.5           -- Q-CRAFT-04: seconds between looks at the colour during a chain
P.SAME_CRAFT = 1.5          -- Q-CRAFT-22: a craft result this soon after its cast's success is the same craft
P.TRAINER_READ = 0.5        -- Q-EVT-13: a trainer's list is read half a second after it opens
-- PROF-37: the professions with a window of their own (Q-CRAFT-15: Skinning too; Q-CRAFT-20: Poisons). Herbalism and
-- Fishing have none (Q-CRAFT-16): a row for them could never be done.
P.WINDOWS = {Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Leatherworking = true,
             Mining = true, Skinning = true, Tailoring = true, Cooking = true, ['First Aid'] = true, Poisons = true}
P.READING = 'Reading the window...'
P.BY_HAND = 'By hand: cast '                    -- PROF-01i
P.GREEN_WAIT = 'Green now: the plan picks again'  -- PROF-14a

local up, profession, stale, suspect, said = false, nil, {}, nil, {}
local learnedAt
local run, pending, stopAskedAt, sawResult = nil, nil, nil, false
local single, done = {}, {}                     -- Q-CRAFT-12: recipes one a press this session; UI-11: made a row
local lastCraft = 0

local function me() return FS.game.me() end
local function now() return FS.game.now() end
local function say(t) FS.game.say(t) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function count(item, where) return FS.ask('Characters', 'count', tostring(item), where) or 0 end

local function charOf(key)
    if not key or key == me() then return P:charSaved() end
    local all = P:charsSaved()
    return all and all[key]
end
function P.books(key)
    local c = charOf(key)
    return c and c.books
end
function P.book(prof, key)
    local b = P.books(key)
    return b and type(b[prof]) == 'table' and b[prof] or nil
end
-- A book's recipes, the bookkeeping keys (_at, _skill, _max) left out, in spell order.
function P.each(book)
    local keys = {}
    for k, r in pairs(book or {}) do if type(k) == 'number' and type(r) == 'table' then keys[#keys + 1] = k end end
    table.sort(keys)
    local i = 0
    return function()
        i = i + 1
        local k = keys[i]
        if k then return k, book[k] end
    end
end

----------------------------------------------------------------------------------------------- which window
function P.isUp()
    if not up then return false end
    return FS.game.craftShown() ~= false
end
function P.current() return P.isUp() and profession or nil end

-- Q-CRAFT-05: a saved book holding the window's first recipes names it.
local nameByRecipes
-- The window's name: a saved book holding its first recipes, else the window's own. 11-29 (Idlewood's Smelting window kept
-- going back into a mislabelled "Alchemy" book): the window's own name wins over a book of a profession he does not have.
local function windowName(ids, info)
    local byBook = nameByRecipes(ids)
    local own = info and info.name
    if byBook and own and byBook ~= own and (P.skill(byBook) or 0) <= 0 and (P.skill(own) or 0) > 0 then return own end
    return byBook or own
end
function nameByRecipes(ids)
    local want = math.min(#ids, 3)
    if want == 0 then return nil end
    for prof, book in pairs(P.books() or {}) do
        if type(book) == 'table' then
            local hits = 0
            for i = 1, want do if type(book[ids[i]]) == 'table' then hits = hits + 1 end end
            if hits == want then return prof end
        end
    end
end

-- Q-CRAFT-10: whether the window differs from its saved book: skill, cap, how many recipes, and (at most once in 5 s)
-- how many are learned.
local function changed(prof, ids, info, old)
    if type(old) ~= 'table' or stale[prof] then return true end
    if info and info.name == prof and info.skill > 0 and (old._skill ~= info.skill or old._max ~= info.max) then return true end
    local n, learned, guessed = 0, 0, false
    for _, r in P.each(old) do
        n = n + 1
        if r.learned then
            learned = learned + 1
            if r.reagents == nil or r.guessed then guessed = true end        -- Q-CRAFT-11a: the window's own reagents
        end
    end
    if guessed or n ~= #ids then return true end
    if learnedAt and now() - learnedAt < P.LEARNED_EVERY then return false end
    learnedAt = now()
    local nowN = 0
    for _, id in ipairs(ids) do
        local c = FS.game.craftColour(id)
        local r = old[id]
        if type(r) == 'table' and r.learned then nowN = nowN + 1 end
        if c and type(r) == 'table' and r.diff ~= c then return true end
    end
    return nowN ~= learned
end

-- Chat says only a recipe learned, by name, and a first look once (PROF-39); Q-CRAFT-06: news is an increase only.
local function sayOnce(line)
    if said[line] then return end
    said[line] = true
    say(line)
end
local function news(prof, old, new)
    local learned = 0
    for _, r in P.each(new) do if r.learned then learned = learned + 1 end end
    if type(old) ~= 'table' then
        sayOnce(string.format('%s: %d learned recipes read, skill %d/%d.', prof, learned, new._skill or 0, new._max or 0))
        return
    end
    local names = {}
    for spell, r in P.each(new) do
        local o = old[spell]
        if r.learned and type(o) == 'table' and not o.learned then names[#names + 1] = r.name end
    end
    table.sort(names)
    if #names > 0 then sayOnce(prof .. ': learned ' .. table.concat(names, ', ') .. '.') end
end

-- A recipe as the book keeps it: everything for what is learned; for the rest only what the routes read of it (its
-- name, product and the window's colour), so the saved file stays small (Q-SV: the section's limit).
local function slim(r)
    local e = {name = r.name, item = r.item, learned = r.learned, diff = r.diff}
    if (r.qty or 1) > 1 then e.qty = r.qty end
    if (r.skillUps or 1) > 1 then e.skillUps = r.skillUps end
    if r.header and r.header:lower() == 'camping' then e.header = r.header end          -- CAMP-02
    if r.learned or #(r.tools or {}) > 0 or r.station then
        e.reagents, e.tools, e.station, e.cooldown = r.reagents, (#(r.tools or {}) > 0) and r.tools or nil, r.station, r.cooldown
    end
    if r.recipe then e.recipe = r.recipe end
    return e
end

-- The products' votes (Q-CRAFT-05): Forever's recipe list says which profession makes each product.
local function vote(item)
    local list = item and FS.ask('Recipe data', 'madeBy', item)
    return list and list[1] and list[1].prof or nil
end

-- The window's recipes as the client gives them (the long part of a read): {n, first, list, votes, total}. `tick` lets a
-- background read pause between recipes.
local function gather(ids, old, tick)
    local list, memo, votes, total = {}, {}, {}, 0
    for _, id in ipairs(ids) do
        local r = FS.game.craftRecipe(id, memo)
        if r then
            if type(old) == 'table' and type(old[id]) == 'table' then r.recipe = old[id].recipe end
            list[id] = r
            local v = vote(r.item)
            if v then votes[v] = (votes[v] or 0) + 1; total = total + 1 end
        end
        if tick then tick() end
    end
    return {n = #ids, first = ids[1], list = list, votes = votes, total = total}
end

-- Read the open window into the book. Without `force`, a window that matches its book is left alone. `got`: the recipes
-- a background read gathered (used when the window still lists the same).
function P.read(force, got)
    if not P.isUp() then return nil end
    local ids = FS.game.craftRecipeIds()
    if #ids == 0 then return nil end                                         -- Q-CRAFT-19: an empty read never replaces
    local info = FS.game.craftInfo()
    local name = windowName(ids, info)
    local s = P:charSaved()
    s.books = s.books or {}
    local old = name and s.books[name]
    if name and not force and type(old) == 'table' and not changed(name, ids, info, old) then
        profession = name
        P.applyPending(name)
        P.windowIs(name)                                                     -- PROF-36
        return old
    end
    local g = (got and got.n == #ids and got.first == ids[1]) and got or gather(ids, old)
    local list, votes, total = g.list, g.votes, g.total
    if next(list) == nil then return nil end
    -- Q-CRAFT-05: when most known products belong to another profession, the list is that one's
    local voted, most = nil, 0
    for prof, n in pairs(votes) do if n > most or (n == most and voted and prof < voted) then voted, most = prof, n end end
    -- 11-29 (Sparkwright's and Idlewood's smelting read as "Alchemy": Forever's list carries no Mining, and Gold Bar's one
    -- maker there is Alchemy's transmute, so one vote of one renamed the window): the window's own name gives way only to
    -- a vote of most of its recipes
    if voted and voted ~= name and most * 2 > total and most * 2 > #ids then name = voted end
    if not name then return nil end
    old = s.books[name]
    -- Q-CRAFT-05: a list sharing no recipe with the book of its name waits until that name has stood 3 s; Q-CRAFT-06: so
    -- does a shorter list (a window still loading: a window never drops a recipe)
    if type(old) == 'table' then
        local disjoint, n, m = true, 0, 0
        for id in pairs(list) do if type(old[id]) == 'table' then disjoint = false end; m = m + 1 end
        for _ in P.each(old) do n = n + 1 end
        if n == 0 then disjoint = false end
        if disjoint or m < n then
            local sig = name .. '|' .. #ids .. '|' .. tostring(ids[1])
            if not (suspect and suspect.sig == sig) then
                suspect = {sig = sig, at = now()}
                P:after(P.NAME_SETTLE + 0.25, function() P.readSoon(true, 0) end, 'name settle')
                return nil
            end
            if now() - suspect.at < P.NAME_SETTLE then return nil end
        end
    end
    suspect = nil
    local book = {}
    for id, r in pairs(list) do book[id] = slim(r) end
    local skill = info and info.name == name and info.skill or 0
    local max = info and info.name == name and info.max or 0
    if skill <= 0 then skill, max = FS.ask('Characters', 'skill', name) or 0, select(2, FS.ask('Characters', 'skill', name)) or 0 end
    book._skill, book._max, book._at = skill, max, FS.game.time()                -- Q-CRAFT-18
    profession = name
    stale[name] = nil
    s.books[name] = book
    news(name, old, book)
    P.preload(book)
    P.applyPending(name)
    P.booksChanged(); P:announce('read', name)
    P.windowIs(name)                                                         -- PROF-36
    return book
end

-- The products, reagents and tools get their item info asked (Q-ITEM-02), twenty a frame (Q-CRAFT-10).
local preloadQueue = {}
function P.preload(book)
    local seen = {}
    for _, r in P.each(book) do
        for _, id in ipairs({r.item}) do if id and not seen[id] then seen[id] = true; preloadQueue[#preloadQueue + 1] = id end end
        for _, g in ipairs(r.reagents or {}) do
            if not seen[g.item] then seen[g.item] = true; preloadQueue[#preloadQueue + 1] = g.item end
        end
    end
    P:task(function()
        for _ = 1, 20 do
            local id = table.remove(preloadQueue)
            if not id then return nil end
            FS.ask('Item data', 'item', FS.game.itemId(id))
        end
        return #preloadQueue > 0 or nil
    end, {label = 'preload'})
end

-- 11-29 (Tidwell's Tailoring, 471 recipes on Forever's window: 56-63 ms frames, the row stuck on "Reading the window"):
-- a full read gathers the recipes in the background, P.READ_MS a frame; a window shut meanwhile keeps nothing half read.
P.READ_MS = 3
local gatherCo, gatherMore
function P.readAsync(force)
    if not P.isUp() then return nil end
    local ids = FS.game.craftRecipeIds()
    if #ids == 0 then return nil end
    local info = FS.game.craftInfo()
    local name = windowName(ids, info)
    local s = P:charSaved()
    local old = name and s.books and s.books[name]
    if not force and type(old) == 'table' and not changed(name, ids, info, old) then return P.read(false) end
    if gatherCo then gatherMore = true; return nil end
    local slice = FS.game.ms()
    local co = coroutine.create(function()
        return gather(ids, old, function() if FS.game.ms() - slice >= P.READ_MS then coroutine.yield() end end)
    end)
    gatherCo = co
    P:task(function()
        if gatherCo ~= co then return nil end
        if not P.isUp() then gatherCo = nil; return nil end              -- shut meanwhile: nothing half read is kept
        slice = FS.game.ms()
        local ok, got = coroutine.resume(co)
        if not ok then gatherCo = nil; error(got, 0) end
        if coroutine.status(co) ~= 'dead' then return true end
        gatherCo = nil
        if run then P.readSoon(true); return nil end
        P.read(true, got)
        if gatherMore then gatherMore = nil; P.readSoon(false) end
        return nil
    end, {label = 'read window'})
    return nil
end

-- A read soon: once a burst of list updates has settled (Q-EVT-06), never while the press's crafts cast (Q-EVT-07).
local wantForce, lastAsk, waiting, quietFor = false, 0, false, 0
function P.readSoon(force, delay)
    delay = delay or P.LIST_QUIET
    wantForce = wantForce or force or false
    lastAsk = now()
    quietFor = waiting and math.max(quietFor, delay) or delay
    if waiting then return end
    waiting = true
    local function try()
        local quiet = quietFor - (now() - lastAsk)
        if quiet > 0.001 then return P:after(quiet, try, 'read quiet') end
        if run then return P:after(P.LIST_QUIET, try, 'read after craft') end
        waiting = false
        local f = wantForce
        wantForce = false
        P.readAsync(f)
    end
    P:after(delay, try, 'read window')
end

----------------------------------------------------------------------------------- learned away from the window
-- Q-CRAFT-11a (12-04, Idlewood's Heavy Linen Bandage learned at the trainer: no reagents in its book, so every craft
-- check read it as made from nothing and the Quick button opened First Aid again and again with no Linen Cloth): a recipe
-- marked learned away from its window takes its reagents from Forever's recipe list at once, marked `guessed`; the next
-- open of its window reads it from the game.
function P.fillReagents(spell, r)
    if type(r) ~= 'table' or not r.learned or r.reagents ~= nil then return false end
    local d = FS.ask('Recipe data', 'recipe', spell)
    if type(d) ~= 'table' or type(d.r) ~= 'table' then return false end
    local list = {}
    for _, g in ipairs(d.r) do
        if type(g) == 'table' and g[1] then list[#list + 1] = {item = tostring(g[1]), count = tonumber(g[2]) or 1} end
    end
    r.reagents, r.guessed = list, true
    return true
end
-- Q-CRAFT-11a: the books saved before it (every character's), mended once a login.
function P.mendBooks()
    local n = 0
    for _, c in pairs(P:charsSaved() or {}) do
        for _, book in pairs(type(c) == 'table' and type(c.books) == 'table' and c.books or {}) do
            for spell, r in pairs(type(book) == 'table' and book or {}) do
                if type(spell) == 'number' and P.fillReagents(spell, r) then n = n + 1 end
            end
        end
    end
    if n > 0 then P.booksChanged(); P:announce('read', nil) end
    return n
end
-- Q-CRAFT-11, Q-EVT-08, Q-EVT-09: NEW_RECIPE_LEARNED's id is marked at once, the rest by asking the client; where the
-- client cannot say, the next open reads the window again.
function P.relearn(learnedId)
    learnedId = tonumber(learnedId)
    local books = P.books()
    if not books then return 0 end
    local names, found = {}, false
    for prof, book in pairs(books) do
        for spell, r in P.each(book) do
            if spell == learnedId then found = true end
            local known = FS.game.knowsSpell(spell)
            if not r.learned and ((learnedId and spell == learnedId) or known == true) then
                r.learned = true
                P.fillReagents(spell, r)                                      -- Q-CRAFT-11a
                names[#names + 1] = prof .. ': learned ' .. tostring(r.name) .. '.'
            end
            if known == nil and not learnedId then stale[prof] = true end
        end
    end
    if learnedId and not found then for prof in pairs(books) do stale[prof] = true end end
    table.sort(names)
    for _, line in ipairs(names) do sayOnce(line) end
    if #names > 0 then P.booksChanged(); P:announce('read', nil) end
    return #names
end

------------------------------------------------------------------------------------------------- the skill
-- A character's skill in a profession: Characters' read, the window's read and the game's skill message, the highest
-- (Q-OTHER-23: Forever lists no skill lines, the message names the rank; skills only rise).
function P.skill(prof, key)
    local rank, max = FS.ask('Characters', 'skill', prof, key)
    local book = P.book(prof, key)
    local c = charOf(key)
    local seen = c and c.rankSeen and c.rankSeen[prof]
    local s = math.max(rank or 0, book and book._skill or 0, seen or 0)
    local m = math.max(max or 0, book and book._max or 0)
    if s <= 0 then return nil, nil end
    return s, (m > 0 and m or nil)
end

-- PROF-61: every craft of a learned recipe is told (its colour in the window, the skill then); each skill message too,
-- with the rank it names (PROF-61a: two or more points a message are counted by Craft routes).
P:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spellId)
    if unit ~= 'player' or not spellId then return end
    for prof, book in pairs(P.books() or {}) do
        local r = type(book) == 'table' and book[tonumber(spellId)]
        if type(r) == 'table' and r.learned then
            P:announce('crafted', prof, tonumber(spellId), r.diff, (P.skill(prof)), r.skillUps, r.item)
            return
        end
    end
end)
P:listen('CHAT_MSG_SKILL', function(text)
    if FS.game.secretValue(text) or type(text) ~= 'string' then return end   -- OTHER-14n: a secret is never read
    local prof = text:match('[Yy]our skill in (.-) has increased')
    if not prof then return end
    local rank = tonumber(text:match('increased to (%d+)'))
    local c = P:charSaved()
    local before = c.rankSeen and c.rankSeen[prof]
    if rank then
        c.rankSeen = c.rankSeen or {}
        if not before or rank > before then c.rankSeen[prof] = rank end
    end
    P:announce('skillUp', prof, rank, before)
end)

---------------------------------------------------------------------------------------------- the recipe of a craft
-- From the book: by the request's spell, else by the product, a learned recipe first. Returns spell, entry, profession.
function P.recipe(item, spell, prof)
    spell = tonumber(spell)
    local books = P.books() or {}
    if spell then
        for p, book in pairs(books) do
            if type(book) == 'table' and type(book[spell]) == 'table' and (not prof or p == prof) then return spell, book[spell], p end
        end
    end
    if item then
        local best
        for p, book in pairs(books) do
            if type(book) == 'table' and (prof == nil or p == prof) then
                for id, r in P.each(book) do
                    if r.item and tostring(r.item) == tostring(item) and (not best or (r.learned and not best.r.learned)) then
                        best = {id = id, r = r, p = p}
                    end
                end
            end
        end
        if best then return best.id, best.r, best.p end
    end
    return spell, nil, prof
end

-- Whether a character's book (read) has a learned recipe that makes an item: true/false once that window was read, nil
-- before (Rogue asks it for poisons, through Craft routes' knowsRecipeFor).
-- OTHER-11y (12-03, his Ironforge crafting: Potions' answers 45 ms each, a character's whole book copied and sorted for
-- each question): each book's learned recipes by the item they make, made once a book and dropped whenever a book is
-- written (P.booksChanged, before each 'read').
local learnedIdx = setmetatable({}, {__mode = 'k'})
function P.booksChanged() learnedIdx = setmetatable({}, {__mode = 'k'}) end
local function learnedIn(book)
    local idx = learnedIdx[book]
    if idx then return idx end
    idx = {}
    for k, r in pairs(book) do
        if type(k) == 'number' and type(r) == 'table' and r.learned and r.item then idx[tostring(r.item)] = true end
    end
    learnedIdx[book] = idx
    return idx
end
function P.knowsRecipeFor(item, key, prof)
    local books = P.books(key)
    if not books then return nil end
    local read = false
    local want = tostring(item)
    for p, book in pairs(books) do
        if type(book) == 'table' and (not prof or p == prof) then
            read = true
            if learnedIn(book)[want] then return true end
        end
    end
    if prof and not read then return nil end
    if read then return false end                -- 11-29: `read and false or nil` was always nil (Lua's and/or with false)
    return nil
end

------------------------------------------------------------------------------------------------- what the bags allow
-- BAG-30, Q-CRAFT-14: a slot for the product: a free ordinary slot, or a held stack it lands on.
local function room(item)
    if not item or (FS.ask('Characters', 'free') or 0) > 0 then return true end
    local it = FS.ask('Item data', 'item', FS.game.itemId(item))
    local stack = it and it.stack or 1
    local held = count(item, 'bags')
    return held > 0 and stack > 1 and held % stack ~= 0
end
-- PROF-52, Q-CRAFT-08: a tool must be in the bags (never used up); the window's own word when it is open. With the
-- window shut a worn tool is left for the window to judge (PROF-51: a worn tool counts). Returns its name and item.
local function toolMissing(r, live)
    if live then
        for _, q in ipairs(live.tools) do
            if q.met == false then return q.name, q.item end
            if q.met == nil and q.item and count(q.item, 'bags') < 1 then return q.name, q.item end
        end
        if #live.tools > 0 then return nil end
    end
    for _, t in ipairs(r and r.tools or {}) do
        if count(t, 'bags') < 1 and count(t, 'worn') < 1 then return nameOf(t), t end
    end
    return nil
end

-- PROF-51 (11-15: "it still is trying to get her to buy an arclight spanner. this has to stop now"): where a tool is on
-- the account: 'bags', 'worn', 'bank', 'mail' (on its way to him), 'other' (and who holds it), or nil (nobody of his).
function P.toolWhere(item, key)
    key = key or me()
    item = tostring(item)
    local function n(where, k) return FS.ask('Characters', 'count', item, where, k) or 0 end
    if n('bags', key) > 0 then return 'bags' end
    if n('worn', key) > 0 then return 'worn' end
    if n('bank', key) > 0 then return 'bank' end
    if FS.ask('Craft routes', 'toolOnWay', key, item) then return 'mail' end
    local chars = FS.ask('Craft routes', 'playing') or {}
    table.sort(chars)
    for _, c in ipairs(chars) do
        if c ~= key and n(nil, c) > 0 then return 'other', c end
    end
    return nil
end
local function short(char) return tostring(char or ''):match('^(.-)%-') or tostring(char) end
-- The words of a craft's wait for its tool: where it is (PROF-51), and what brings it.
function P.toolWords(name, item)
    name = tostring(name or (item and nameOf(item)) or 'Its tool')
    if not item then return name .. ' is not in your bags' end
    local where, who = P.toolWhere(item)
    if where == 'bank' then return name .. ' is in your bank: the Bank row takes it out (PROF-52)' end
    if where == 'worn' then return name .. ' is worn: put it in your bags' end
    if where == 'mail' then return name .. ' is on its way by mail: collect it at a mailbox' end
    if where == 'other' then return name .. ' is on ' .. short(who) .. ': it comes to you by mail (PROF-54)' end
    if where == 'bags' then return name .. ' is not ready in your bags' end
    return 'Nobody of yours holds ' .. name .. ': it is bought (PROF-51)'
end
-- Q-CRAFT-13: how many crafts the bags' reagents allow (the bank's do not count).
local function craftable(spell, r, live)
    local list = r and r.reagents
    if live then
        local l = FS.game.craftReagents(spell)
        if #l > 0 then list = l end
    end
    if type(list) ~= 'table' or #list == 0 then return math.huge end
    local n
    for _, g in ipairs(list) do
        local can = math.floor(count(g.item, 'bags') / math.max(1, g.count or 1))
        if not n or can < n then n = can end
    end
    return n or 0
end

-- 11-29 ("its literally in craft mode and not telling me to craft"): a craft whose reagents wait in the bank says so,
-- and that the Bank row brings them out; else it is not in the bags at all.
P.NO_REAGENTS = 'Its reagents are not in your bags'
local function reagentsWait(r)
    local banked = {}
    for _, g in ipairs(r and r.reagents or {}) do
        local need = math.max(1, g.count or 1)
        if count(g.item, 'bags') < need and count(g.item, 'bank') > 0 then
            banked[#banked + 1] = tostring(FS.ask('Item data', 'name', FS.game.itemId(g.item)) or g.item)
        end
    end
    if #banked == 0 then return P.NO_REAGENTS end
    return 'In your bank: ' .. table.concat(banked, ', ') .. ' (the Bank row takes them out)'
end

-- PROF-14a: a skill craft picked orange or yellow and now green ends; the plan picks again.
local function wentGreen(planned, colour) return colour == 'green' and planned ~= nil and planned ~= 'green' end
function P.openOn(prof) return prof ~= nil and P.current() == prof end
-- A craft request's profession: its own word, else the book that holds its recipe.
function P.profOf(req)
    if req.prof then return req.prof end
    local _, _, prof = P.recipe(req.item, req.spell, nil)
    return prof
end
-- PROF-36: the open window's profession is told when it is known (read) and when the window shuts, so the lists that
-- hold its crafts put them first.
local windowSaid = nil
function P.windowIs(name)
    if windowSaid == name then return end
    windowSaid = name
    P:announce('window', name)
    P.show()
end

-- What a craft request's press would do now. A request: {key, owner, spell, item, prof, count (crafts), skillOnly,
-- colour (the plan's pick), name, place, why}. Returns info, and 'make' | 'open' | 'wait' | 'away', with words.
function P.stateOf(req)
    local spell, r, prof = P.recipe(req.item, req.spell, req.prof)
    local info = {spell = spell, rec = r, prof = prof or req.prof, item = req.item or (r and r.item)}
    info.name = req.name or (info.item and nameOf(info.item)) or (r and r.name) or ('spell ' .. tostring(spell))
    if not info.item then
        -- PROF-01i: an enchant makes no item; the press opens its window at it and he casts it onto his own gear by hand
        if not (spell and info.prof and r) then return info, 'wait', 'Nothing to make' end
        info.byHand, info.name = true, r.name or info.name
        if r.learned == false then return info, 'wait', tostring(r.name) .. ' is not learned yet' end
        if not P.openOn(info.prof) then return info, 'open' end
        return info, 'wait', P.BY_HAND .. tostring(info.name) .. ' from your ' .. tostring(info.prof) .. ' window onto your own gear'
    end
    if not spell then
        if info.prof then return info, 'open' end
        return info, 'wait', 'Open the window that makes it'
    end
    if r and r.learned == false then return info, 'wait', tostring(r.name) .. ' is not learned yet' end   -- PROF-32, Q-CRAFT-03
    local open = P.openOn(info.prof)
    local colour = (open and FS.game.craftColour(spell)) or (r and r.diff)
    info.grey = colour == 'grey'
    info.green = req.skillOnly and wentGreen(req.colour, colour) or false
    if req.skillOnly and (info.grey or info.green) then                          -- PROF-31
        return info, 'wait', info.green and P.GREEN_WAIT or 'No skill from it now: the plan moves on'
    end
    local n = (req.count or 1) - (done[req.key or ''] or 0)                     -- UI-11: what was made comes off
    if n <= 0 then return info, 'wait', 'Made: the list catches up in a moment' end
    info.single = single[spell] or false
    -- 11-29 (Tidwell sent to the anvil with no Bronze Bar): what it is made of comes before where it is made
    if r and r.station and not open and req.place and FS.ask('Travel', 'near', req.place) == false then   -- PROF-33
        if craftable(spell, r, false) <= 0 then return info, 'wait', reagentsWait(r) end
        return info, 'away', 'Go to ' .. tostring(req.place.name or ('the ' .. tostring(r.station):lower()))
    end
    if open and not FS.game.craftInList(spell) then return info, 'wait', 'Not in your ' .. tostring(info.prof) .. ' window' end
    local live = open and FS.game.craftRequirements(spell) or nil
    local tool, toolItem = toolMissing(r, live)
    if tool then return info, 'wait', P.toolWords(tool, toolItem) end
    for _, q in ipairs(live and live.stations or {}) do
        if q.met == false then
            -- PROF-33c (11-29, Idlewood's smelting at the open Mining window: "it didn't know i had to be near a forge"):
            -- with the station's place known, the row is the trip there, never a reminder no press can do
            if req.place and FS.ask('Travel', 'near', req.place) == false then
                return info, 'away', 'Go to ' .. tostring(req.place.name or ('the ' .. q.name:lower()))
            end
            return info, 'wait', 'Make it at the ' .. q.name:lower()                                  -- PROF-33 (a fire: camping's)
        end
    end
    local can = craftable(spell, r, open)
    if can <= 0 then return info, 'wait', reagentsWait(r) end
    if not room(info.item) then return info, 'wait', 'Bags full: make room first' end   -- BAG-30
    info.n = math.min(n, can)
    if open then return info, 'make' end
    if P.isUp() and P.current() == nil then return info, 'wait', P.READING end
    return info, 'open'
end

local function words(info, what)
    local name = tostring(info.name)
    if what == 'make' then
        if info.single and info.n > 1 then return 'Make 1 of ' .. info.n .. ' ' .. name end
        return 'Make ' .. info.n .. ' ' .. name
    elseif what == 'open' then
        if info.byHand then return 'Open ' .. tostring(info.prof) .. ': ' .. name .. ' (cast by hand)' end
        return 'Open ' .. tostring(info.prof) .. ': make ' .. name
    end
    return name
end

-- A request as a row: {words, wait, act, place}. PROF-35: the window shut, the button opens it by its spell (PROF-35a:
-- cast by name for a profession he has; Q-SEC-18: the Poisons window only so).
function P.row(req)
    local info, what, why = P.stateOf(req)
    local out = {words = words(info, what), place = req.place}
    if what == 'wait' then
        out.wait = why
        if why == P.READING then out.wait = nil; out.words = why end            -- PROF-35b: the button stays on it
    elseif what == 'away' then
        out.words = why
    elseif what == 'open' then
        local spell = FS.game.craftOpenSpell(info.prof)
        if spell and (info.prof == 'Poisons' or (P.skill(info.prof) or 0) > 0) then out.act = {type = 'spell', spell = spell} end
    end
    out.state = what
    return out
end

------------------------------------------------------------------------------------------------------- the craft
-- PROF-35, Q-CRAFT-15: a selection kept until its window shows (up to 120 s).
function P.applyPending(prof)
    local p = pending
    if not p then return end
    if now() - p.at > P.PENDING then pending = nil; return end
    if p.prof ~= prof then return end
    pending = nil
    FS.game.craftSelect(p.spell, p.name)
end

local function tick(r)
    done[r.key or ''] = (done[r.key or ''] or 0) + 1
    r.made = r.made + 1
    r.idleAt, lastCraft = now(), now()
    r.lookedAt = nil
    P:announce('made', r.owner, r.key, r.made, r.asked)
end
local function finish(result)
    local r = run
    if not r then return end
    run = nil
    lastCraft = now()
    if r.onePress then
        sayOnce(tostring(r.product) .. ': the window makes one a press; press again for each.')
    elseif r.grey then
        sayOnce(tostring(r.name) .. ' gives no more skill: the plan moves on.')
    elseif r.green then
        sayOnce(string.format('%s turned green after %d: stopped; the plan picks an orange or yellow one (green only if none gives the point).',
            tostring(r.name), r.made))
    elseif result == 'stopped' and r.made < r.asked then
        say(string.format('Stopped making %s: %d of %d made. Press again for the rest.', tostring(r.product), r.made, r.asked))
    elseif result and result ~= 'done' and result ~= 'stopped' then
        say('Could not make ' .. tostring(r.product) .. ' (' .. tostring(result) .. ').')
    end
    P:announce('runEnded', r.owner, r.key, r.made, result)
    P.readSoon(r.grey or r.green or false)                    -- the colours after the skill-ups
    P.show()
end

-- Q-SEC-06: a chain gone grey is asked to stop once; a game that keeps stopping to a press is told so.
local function stop()
    local s = P:saved()
    if s.noStop then say('Stop crafting: press Esc or move.'); return end
    stopAskedAt = now()
    FS.game.craftStop()
end
local function refused(addon)
    if addon == FS.game.craftAddonName() and stopAskedAt and now() - stopAskedAt <= P.STOP_REFUSED then
        stopAskedAt = nil
        P:saved().noStop = true
        say('Stop crafting: press Esc or move.')
    end
end
P:listen('ADDON_ACTION_BLOCKED', refused)
P:listen('ADDON_ACTION_FORBIDDEN', refused)

-- A press on a craft request, inside his click (Q-SEC-05): open its window, or make all that is left of it (PROF-34).
-- Returns the words said.
function P.press(req)
    if run then return 'Wait: still making ' .. tostring(run.product) end
    local info, what, why = P.stateOf(req)
    if what == 'wait' then
        if info.byHand and P.openOn(info.prof) then FS.game.craftSelect(info.spell, info.name) end   -- PROF-01i
        return why
    end
    if what == 'away' then return why end
    local name = info.rec and info.rec.name or info.name
    if what == 'open' then
        pending = {spell = info.spell, name = name, prof = info.prof, at = now()}
        if FS.game.craftOpenSpell(info.prof) and (P.skill(info.prof) or 0) > 0 then
            return 'Opening your ' .. tostring(info.prof) .. ' window: press again to make it'        -- the secure cast
        end
        if FS.game.mayOpenWindows() and FS.game.craftOpenLine(info.prof) then
            return 'Opening your ' .. tostring(info.prof) .. ' window: press again to make it'
        end
        return 'Open your ' .. tostring(info.prof) .. ' window, then press again'
    end
    if FS.game.craftSelect(info.spell, name) == nil and not P.isUp() then FS.game.craftOpenRecipe(info.spell) end   -- Q-CRAFT-02
    local asked = info.single and 1 or info.n
    run = {owner = req.owner, key = req.key, spell = info.spell, name = name, product = info.name, asked = asked, made = 0,
           at = now(), began = false, skillOnly = req.skillOnly, planned = req.colour}
    sawResult = false
    local ok, err = FS.game.craftMake(info.spell, asked)
    if not ok then finish('the game refused: ' .. tostring(err)); return 'The game refused the craft' end
    lastCraft = now()
    local r = run
    P:after(P.BEGIN + 0.05, function()                                         -- Q-CRAFT-12: no cast began
        if run ~= r or r.began or r.made > 0 then return end
        if r.asked > 1 then single[r.spell] = true; r.onePress = true; finish('done') else finish('nothing happened') end
    end, 'craft begin')
    return words(info, 'make')
end

local function idleCheck(r)
    P:after(P.IDLE + 0.05, function()
        if run == r and now() - (r.idleAt or r.at) >= P.IDLE then finish('stopped') end
    end, 'craft idle')
end
P:listen('TRADE_SKILL_CRAFT_BEGIN', function()
    if run then run.began, run.idleAt = true, now(); idleCheck(run) end
    if P.isUp() then lastCraft = now() end
end)
P:listen('UNIT_SPELLCAST_START', function(unit)
    if unit ~= 'player' then return end
    if run then run.began, run.idleAt = true, now(); idleCheck(run) end
end)
-- Q-CRAFT-22: the result's own recipe first; one with no id is the press's.
P:listen('TRADE_SKILL_ITEM_CRAFTED_RESULT', function(result)
    local r = run
    if not r then return end
    local id = type(result) == 'table' and tonumber(result.recipeID) or nil
    if id == nil or id == r.spell then
        local same = not sawResult and r.viaCast and now() - r.viaCast < P.SAME_CRAFT
        sawResult = true
        if not same then tick(r) end
        if r.made >= r.asked then finish('done') else idleCheck(r) end
    end
end)
-- Q-SPELL-14: (unit, castGUID, spellID); counted only until the craft results are seen to come.
P:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spellId)
    local r = run
    if not r or unit ~= 'player' or tonumber(spellId) ~= r.spell or sawResult then return end
    r.viaCast = now()
    tick(r)
    if r.made >= r.asked then finish('done') else idleCheck(r) end
end)
for _, e in ipairs({'UNIT_SPELLCAST_INTERRUPTED', 'UNIT_SPELLCAST_FAILED'}) do
    P:listen(e, function(unit, _, spellId)
        if run and unit == 'player' and (spellId == nil or tonumber(spellId) == run.spell) then finish('stopped') end
    end)
end
P:listen('UI_ERROR_MESSAGE', function(a, b)
    local r = run
    if r and not r.began and r.made == 0 then
        local text = b or a                                                    -- Q-EVT-14: (type, text)
        if type(text) == 'string' and text ~= '' then finish(text) end
    end
end)
-- PROF-31, Q-CRAFT-04: the colour during the chain; grey ends a chain made for skill, and green one picked orange or
-- yellow (PROF-14a).
P:listen('TRADE_SKILL_LIST_UPDATE', function()
    if P.isUp() and not run then P.readSoon(false) end
    local r = run
    if not (r and r.skillOnly) then return end
    if r.lookedAt and now() - r.lookedAt < P.GREY_LOOK then return end
    r.lookedAt = now()
    local colour = FS.game.craftColour(r.spell)
    if colour == 'grey' then r.grey = true; stop(); finish('done')
    elseif wentGreen(r.planned, colour) then r.green = true; stop(); finish('done') end
end)

---------------------------------------------------------------------------------------------- crafts other modules ask
-- The executor every module may use: a module answering `crafts (key)` ({{key, item or spell, prof, count (crafts),
-- why, urgency, skillOnly, colour, place, anywhere}}) gets a row a craft, "Make N X", made on his press. PROF-01a: a
-- profession craft only in a city (a town with a bank) unless the request says `anywhere`.
local rows = {}
function P.inCity()
    local here = FS.ask('Travel', 'here')
    if here and here.map and FS.game.CAPITALS[here.map] then return true end
    if FS.ask('Travel', 'inTown') ~= true then return false end
    for _, id in ipairs(FS.ask('World', 'places', 'bank') or {}) do
        local n = FS.ask('World', 'npc', id)
        local yd = n and n.map and FS.ask('Travel', 'yards', n)
        if yd and yd <= 300 then return true end
    end
    return false
end
function P.requests(pre)
    local out = {}
    for _, name in ipairs(pre and pre.names or FS.answering('crafts')) do
        local list
        if pre then list = pre.got[name] else list = FS.ask(name, 'crafts', me()) end
        for _, req in ipairs(list or {}) do
            if type(req) == 'table' and (req.item or req.spell) then
                local r = {}
                for k, v in pairs(req) do r[k] = v end
                r.owner = name
                r.key = name .. ':' .. tostring(req.key or req.item or req.spell)
                out[#out + 1] = r
            end
        end
    end
    return out
end
function P.show(pre)
    if run then return end                       -- UI-11, Q-EVT-07: the rows hold still while it crafts
    local seen = {}
    local city = P.inCity()
    local open = P.current()
    for _, req in ipairs(P.requests(pre)) do
        local key = 'craft:' .. req.key
        if req.anywhere or city then
            seen[key] = true
            local row = P.row(req)
            rows[key] = req
            -- PROF-36 (11-11): with a profession window open, its crafts lead the list
            local urgency = req.urgency or 'soon'
            if open and not row.wait and P.profOf(req) == open then urgency = 'now' end
            P:need(key, {words = row.words, why = req.why, urgency = urgency, place = row.place,
                         act = row.act, wait = row.wait, asked = req.asked})
        end
    end
    -- PROF-37: every profession window is read once; an unread one gets "Open your X window", where he stands
    local skills = FS.ask('Characters', 'skills') or {}
    local books = P.books() or {}
    for prof, sk in pairs(skills) do
        if P.WINDOWS[prof] and type(sk) == 'table' and (sk.rank or 0) > 0 and books[prof] == nil then   -- Q-CRAFT-17
            local key = 'open:' .. prof
            seen[key] = true
            local spell = FS.game.craftOpenSpell(prof)
            P:need(key, {words = 'Open your ' .. prof .. ' window', urgency = 'soon', quick = true,
                         act = spell and {type = 'spell', spell = spell} or nil,
                         why = 'What ' .. prof .. ' makes is read from its window (camp items among it): once is enough (PROF-37)'})
            rows[key] = {open = prof}
        end
    end
    for key in pairs(rows) do if not seen[key] then rows[key] = nil; P:drop(key) end end
end

P:listen('Director.pressed', function(owner, key)
    if owner ~= 'Professions' then return end
    local req = rows[key]
    if not req then return end
    if req.open then
        if not FS.game.craftOpenSpell(req.open) and FS.game.mayOpenWindows() then FS.game.craftOpenLine(req.open) end
        return
    end
    say(P.press(req))
    P.show()
end)
-- A mode's or the job board's step, made inside his press.
for _, who in ipairs({'Crafting', 'Job board'}) do
    P:listen(who .. '.make', function(req)
        if type(req) ~= 'table' then return end
        local r = {}
        for k, v in pairs(req) do r[k] = v end
        r.owner = who
        local words = P.press(r)
        if words then say(words) end
    end)
end

---------------------------------------------------------------------------------------- a profession trainer's list
-- DATA-13: the lessons a tradeskill trainer shows are kept, so their fees and categories win over the guide's.
-- DATA-13a (11-17, and 12-09 Lenna Mendwell: "Georgio Bolero you want her to talk to him and she cant' talk to him yet
-- either. why does this keep happening?"): a profession trainer whose window shows a character nothing, every filter on
-- ("You'll need more training before I can share my knowledge with you"), will not teach that character at its cap: kept
-- with the cap, so the routes pass it until the cap rises; a list shown again clears it.
function P.refusal(npc, name, n)
    local prof
    for p in pairs(P.books() or {}) do
        for _, t in ipairs(FS.ask('World', 'trainersOf', p) or {}) do if t.npc == npc then prof = p end end
    end
    if not prof then return end
    local s = P:saved()
    s.refused = s.refused or {}
    local was = s.refused[npc] and s.refused[npc][me()]
    if (n or 0) > 0 then
        if was then
            s.refused[npc][me()] = nil
            if next(s.refused[npc]) == nil then s.refused[npc] = nil end
            P:announce('trainer', npc)
        end
        return
    end
    local _, max = P.skill(prof)
    s.refused[npc] = s.refused[npc] or {}
    s.refused[npc][me()] = {prof = prof, max = max or 0, at = FS.game.time()}
    if not was then
        say(string.format('%s will not teach you %s yet (nothing in the list at your %s cap of %d): the steps use the '
            .. 'other trainers until your cap rises.', tostring(name or 'This trainer'), prof, prof, max or 0))
    end
    P:announce('trainer', npc)
end
P:listen('TRAINER_SHOW', function()
    P:after(P.TRAINER_READ, function()
        local npc, name = FS.game.craftNpc()
        if not npc then return end
        if not FS.game.craftTrainerShown() then
            -- DATA-13a: an empty window says nothing of its kind; a guide's trainer of his profession showing nothing
            -- with every filter on is a refusal
            local n = FS.game.craftTrainerWithAll(function() return FS.game.craftTrainerCount() end)
            if (n or 0) == 0 then P.refusal(npc, name, 0) end
            return
        end
        local s = P:saved()
        s.trainers = s.trainers or {}
        -- DATA-13b: who read it, at what level and skills, so a lesson it shows that one "unavailable" though the
        -- skill and level it asks are there is known as refused to that character (DATA-13a)
        local services, had = FS.game.craftTrainerServices(), {}
        for prof in pairs(P.books() or {}) do had[prof] = (P.skill(prof)) end
        for _, sv in ipairs(services) do
            if sv.prof and had[sv.prof] == nil then had[sv.prof] = (P.skill(sv.prof)) or false end
        end
        s.trainers[npc] = {name = name, services = services, at = FS.game.time(), by = me(), level = FS.game.level(),
                           had = had}
        P.refusal(npc, name, #services)                                       -- DATA-13a: a list again clears it
        P:announce('trainer', npc)
    end, 'trainer read')
end)
P:listen('TRAINER_CLOSED', function() P:after(P.RELEARN_AFTER, function() P.relearn() end, 'relearn') end)

-- 11-29 (he learned Rough Copper Bomb at the trainer and To do kept saying "Learn Rough Copper Bomb" until he opened his
-- Engineering window): a profession trainer's own list says what he just learned. Q-SPELL-06: a lesson bought leaves
-- the list (or shows as used), so what was offered when the window opened and is gone or used now is learned, marked in
-- every book that has it by name, at once.
local offered, offeredFilters = nil, nil
local function baseline()
    offered, offeredFilters = {}, FS.game.trainerFilters()
    for _, sv in ipairs(FS.game.craftTrainerServices()) do
        if sv.category == 'available' or sv.category == 'unavailable' then offered[sv.name] = true end
    end
end
P:listen('TRAINER_SHOW', function()
    offered = nil
    if not FS.game.craftTrainerShown() then return end
    baseline()
end)
P:listen('TRAINER_UPDATE', function()
    if not (offered and FS.game.craftTrainerShown()) then return end
    -- TRAIN-15b (11-30): a lesson hidden by a filter is not learned: with the window's filters changed the list is
    -- compared with nothing (ours, during a read or buy) or taken again as the new start (his)
    if not FS.game.sameFilters(FS.game.trainerFilters(), offeredFilters) then
        if not FS.game.trainerFiltering then baseline() end
        return
    end
    local now, gone = {}, {}
    for _, sv in ipairs(FS.game.craftTrainerServices()) do now[sv.name] = sv.category end
    for name in pairs(offered) do
        if now[name] == nil or now[name] == 'used' then gone[name] = true end
    end
    local books, names = P.books(), {}
    for prof, book in pairs(books or {}) do
        for spell, r in P.each(book) do
            if r.name and gone[r.name] and not r.learned then
                r.learned = true
                P.fillReagents(spell, r)                                      -- Q-CRAFT-11a
                names[#names + 1] = prof .. ': learned ' .. r.name .. '.'
            end
        end
    end
    for name in pairs(gone) do offered[name] = nil end
    if #names > 0 then
        table.sort(names)
        for _, line in ipairs(names) do sayOnce(line) end
        P.booksChanged(); P:announce('read', nil)
    end
end)
P:listen('TRAINER_CLOSED', function() offered = nil end)

------------------------------------------------------------------------------------------------------------ asks
P:answer('books', function(key) return P.books(key) end)
P:answer('book', function(prof, key) return P.book(prof, key) end)
P:answer('skill', function(prof, key) return P.skill(prof, key) end)
P:answer('recipe', function(item, spell, prof) return P.recipe(item, spell, prof) end)
P:answer('knowsRecipeFor', function(item, key, prof) return P.knowsRecipeFor(item, key, prof) end)
P:answer('isUp', P.isUp)
P:answer('current', P.current)
P:answer('running', function() return run and {owner = run.owner, key = run.key, made = run.made, asked = run.asked} or nil end)
P:answer('row', function(req) return P.row(req) end)
P:answer('toolWhere', function(item, key) return P.toolWhere(item, key) end)
P:answer('toolWords', function(name, item) return P.toolWords(name, item) end)
P:answer('profOf', function(req) return type(req) == 'table' and P.profOf(req) or nil end)
P:answer('inCity', P.inCity)
P:answer('trainers', function() return P:saved().trainers end)
P:answer('refused', function() return P:saved().refused end)                  -- DATA-13a
-- TRAIN-05c: the game blocked the addon buying a profession lesson (when): from then on his own click on Train
P:listen('Game.lessonBlocked', function()
    local s = P:saved()
    if not s.lessonBuyBlocked then s.lessonBuyBlocked = FS.game.time() end
end)
P:answer('lessonBuyBlocked', function() return P:saved().lessonBuyBlocked end)
P:answer('done', function(key) return done[key] or 0 end)
P:answer('debug', function()
    local out = {up = up, profession = profession, running = run and (run.product .. ' ' .. run.made .. '/' .. run.asked),
                 books = {}, select = FS.game.craftSelectProbe and FS.game.craftSelectProbe() or nil}   -- Q-CRAFT-02
    for prof, b in pairs(P.books() or {}) do
        local n, l = 0, 0
        for _, r in P.each(b) do n = n + 1; if r.learned then l = l + 1 end end
        out.books[prof] = string.format('%d recipes, %d learned, read at %s', n, l, tostring(b._skill))
    end
    -- DATA-13b: each profession trainer's last read: who read it, its counts, and what it showed unavailable (the skill
    -- and level it asks)
    out.trainers = {}
    for npc, t in pairs(P:saved().trainers or {}) do
        if type(t) == 'table' then
            local n, un = {}, {}
            for _, sv in ipairs(t.services or {}) do
                local c = tostring(sv.category)
                n[c] = (n[c] or 0) + 1
                if c == 'unavailable' and #un < 12 then
                    un[#un + 1] = string.format('%s %s/%s', tostring(sv.name), tostring(sv.skill or '?'), tostring(sv.level or '-'))
                end
            end
            local had = {}
            for prof, v in pairs(t.had or {}) do had[#had + 1] = prof .. ' ' .. tostring(v) end
            table.sort(had)
            out.trainers[tostring(npc)] = string.format('%s, read %s by %s (level %s; %s): %d available, %d unavailable, '
                .. '%d used; unavailable (skill/level asked): %s', tostring(t.name), tostring(t.at), tostring(t.by or '?'),
                tostring(t.level or '?'), table.concat(had, ', '), n.available or 0, n.unavailable or 0, n.used or 0,
                table.concat(un, ', '))
        end
    end
    return out
end)

----------------------------------------------------------------------------------------------------------- events
P:listen('TRADE_SKILL_SHOW', function() up, profession = true, nil; P.readSoon(false, P.READ_AFTER) end)
P:listen('TRADE_SKILL_CLOSE', function() up, profession = false, nil; P.windowIs(nil) end)   -- Q-EVT-13: CLOSE, not CLOSED
P:listen('NEW_RECIPE_LEARNED', function(id)
    P.relearn(id)
    P:after(P.RELEARN_AFTER, function() P.relearn() end, 'relearn')
    if up then P.readSoon(true) end
end)
local loginChecked = false
P:listen('PLAYER_ENTERING_WORLD', function()
    if loginChecked then return end
    loginChecked = true
    P:after(P.LOGIN_RELEARN, function() P.mendBooks(); P.relearn() end, 'login relearn')
end)
-- 11-29 (the stutter: one loot made every craft row again four times, as Camping, First Aid and Potions each said their
-- crafts): the rows are made again once a frame at most, in the frame-budgeted queue
-- OTHER-11af (12-06, his Stormwind visit: the craft rows 40-80 ms a time, every module's crafts asked in one frame, Stones
-- and kits 20 ms, Tailoring 41): the task asks the modules in turn, P.ROWS_MS of them a frame, then makes the rows; a
-- module's news while it asks starts the asking again (P.ROWS_RESTARTS times at most)
P.ROWS_MS, P.ROWS_RESTARTS = 4, 3
local showQueued, showGather = false, nil
function P.showSoon()
    if showQueued then
        local g = showGather
        if g and g.i > 0 and g.restarts < P.ROWS_RESTARTS then g.restarts, g.i, g.got = g.restarts + 1, 0, {} end
        return
    end
    showQueued, showGather = true, nil
    P:task(function()
        local g = showGather
        if not g then g = {names = FS.answering('crafts'), i = 0, got = {}, restarts = 0}; showGather = g end
        local t0 = FS.game.ms()
        while g.i < #g.names do
            g.i = g.i + 1
            local name = g.names[g.i]
            g.got[name] = FS.ask(name, 'crafts', me()) or {}
            if g.i < #g.names and FS.game.ms() - t0 >= P.ROWS_MS then return true end
        end
        showQueued, showGather = false, nil
        P.show(g)
        return nil
    end, {label = 'craft rows'})
end
-- (Craft routes.built: who makes what for the others, the most skilled, can move with a build, 11-29)
for _, e in ipairs({'Core.ready', 'Characters.bags', 'Characters.profSkills', 'Professions.read', 'Travel.town',
                    'Craft routes.built'}) do
    P:listen(e, function()                 -- 11-29: a bags read that moved no crafting item changes no craft row
        if e == 'Characters.bags' then
            if FS.bagsTouched(FS.bagsIs.crafting) then
                -- OTHER-11q (12-02): in a town away from a profession window, a burst of bag changes once, a second after
                if FS.inField() or FS.game.framesShown(FS.game.TRADE_FRAMES) then FS.calm(P, 'rows', P.showSoon)   -- 11-30
                else FS.settle(P, 'rows', 1, P.showSoon) end
            end
            return
        end
        P.showSoon()
    end)
end
-- 11-29: a smelting window filed as "Alchemy" by the old vote (skill 0, every learned recipe a Smelt) goes back to Mining.
function P.repairBooks()
    local fixed = 0
    for key, c in pairs(P:charsSaved() or {}) do
        local books = type(c) == 'table' and type(c.books) == 'table' and c.books or nil
        local b = books and books.Alchemy
        -- (Forever's Smelting window teaches Lodestone too, so not every learned recipe is a Smelt)
        local noAlchemy = (FS.ask('Characters', 'skill', 'Alchemy', key) or 0) <= 0
        if type(b) == 'table' and (tonumber(b._skill) or 0) == 0 and noAlchemy then
            local smelts = 0
            for _, r in P.each(b) do
                if r.learned and tostring(r.name or ''):find('^Smelt ') then smelts = smelts + 1 end
            end
            if smelts > 0 then
                local m = type(books.Mining) == 'table' and books.Mining or {}
                for k, r in pairs(b) do if m[k] == nil then m[k] = r end end
                m._skill = (FS.ask('Characters', 'skill', 'Mining', key)) or m._skill
                books.Mining, books.Alchemy = m, nil
                fixed = fixed + 1
            end
        end
    end
    return fixed
end
P:listen('Core.ready', function()
    if P.repairBooks() > 0 then P.booksChanged(); P:announce('read', 'Mining') end
    for _, name in ipairs(FS.answering('crafts')) do P:listen(name .. '.crafts', function() FS.calm(P, 'rows', P.showSoon) end) end
end)
