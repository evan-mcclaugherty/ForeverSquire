-- ForeverSquire service: Craft routes (squire/spec/crafting.md; ArthasForever2's Rules/Routes.lua, Rules/Prof.lua and
-- Rules/Push.lua: PROF-01b/f/h, PROF-02..05, PROF-14..19, PROF-60..64, PROF-67, PROF-70, MONEY-02b..f).
-- One route a profession, from the skill now to the profession's end: each point made by the recipe whose expected cost
-- for that point is lowest, at real costs (Forever's own recipe list, the window's own colours, his own measured
-- chances). Who levels each profession is that profession's own switch. The 150 push: the cheapest character to bring its
-- legacy crafts to 150 is the suggested Crafting Mode character (Modes/Crafting.lua). Every material a route uses is
-- claimed where it is held, so Selling never sells it (PROF-64). Pure: the game only through other modules' asks.
local _, FS = ...

-- PROF-05: the six legacy crafts; PROF-67: Cooking and First Aid on the same routes (Fishing levels by fishing).
local CRAFTS = {Alchemy = true, Blacksmithing = true, Engineering = true, Enchanting = true, Leatherworking = true,
                Tailoring = true}
local SECONDARY = {Cooking = true, ['First Aid'] = true}
local GATHERING = {Herbalism = true, Mining = true, Skinning = true}
local LEVELED = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Cooking',
                 'First Aid'}
local settings = {}
for _, prof in ipairs(LEVELED) do
    settings[#settings + 1] = {key = 'level' .. prof:gsub('%s', ''), default = true, scope = 'character',
                               words = 'Level ' .. prof .. ' on this character (every character levels every profession it '
                                   .. 'has; off here keeps this one back, 11-29)'}
end

local R = FS.module('Craft routes', {
    job = 'One route a profession at real costs, who levels what, the 150 push, and what the routes keep.',
    saved = {version = 1, limit = 300000},
    settings = settings,
})
R.CRAFTS, R.SECONDARY, R.GATHERING, R.LEVELED = CRAFTS, SECONDARY, GATHERING, LEVELED
-- Numbers. "Ours" are adjustable (RULES.md).
R.GOAL = 300
R.TO = 150                   -- MONEY-02b: the first legacy point's skill (his)
-- 11-29, his crafting design: the legacy marks and the pace. Every profession on every character is at 150 during
-- level 24 (before 25), 225 during 44 (before 45) and 300 during 59 (before 60), straight between (PROF-04). A push
-- climbs a character's legacy crafts to the next mark; Forever's rank gates still hold (Journeyman at 10, Expert at 20,
-- Artisan at 35: the rank whose cap reaches the mark).
R.MARKS = {{skill = 150, level = 25}, {skill = 225, level = 45}, {skill = 300, level = 60}}
R.MARK_RANK = {[150] = 10, [225] = 20, [300] = 35}
R.CAPS = {{at = 75, skill = 50, level = 10, word = 'Journeyman'}, {at = 150, skill = 125, level = 20, word = 'Expert'},
          {at = 225, skill = 200, level = 35, word = 'Artisan'}}           -- Q-CRAFT-25
R.MEASURED = 20              -- PROF-61: crafts of a colour before his own rate is used (ours)
R.MAX_POINTS = 5             -- PROF-61a: points one craft is ever expected to give (ours)
R.DECAY = 0.98               -- PROF-61a: each record weighs the older ones down 2% (ours)
R.DEPTH = 3                  -- how deep a part may be made from our own recipes (ours)
R.SALE_CUT = 0.05            -- AH-03: the house's cut on what a craft gives back
R.PASSES = 3                 -- passes to settle what the route's own crafts feed its later steps (ours)
R.WITHIN = 0.10              -- PROF-16: within 10% of the cheapest point, the one already paid for wins (ours)
-- PROF-70d (11-30: Bumblewit sent to the Wetlands for a Green Leather Armor pattern worth one point, then to Arathi, and a
-- route of six lessons): a recipe still to learn costs its trip too, his minutes at his gold rate: a trainer or a
-- capital's vendor a short stop, a vendor outside the capitals a long trip (ours)
R.LEARN_MINUTES = 3
R.FAR_MINUTES = 20
R.RATE_FALLBACK = 20000       -- copper an hour while Gold has no rate yet (ours)
-- PROF-70e: a pattern sold only by a vendor outside the capitals is a far trip
function R.far(c)
    return c ~= nil and c.how == 'vendor' and not (c.src and c.src.map and FS.game.CAPITALS[tonumber(c.src.map)])
end
function R.tripCost(c)
    if not c or c.how == 'known' or c.how == 'auto' or c.how == 'held' or c.how == 'house' then return 0 end
    local mins = R.LEARN_MINUTES
    if R.far(c) then mins = R.FAR_MINUTES end
    local rate = FS.ask('Gold', 'rate') or R.RATE_FALLBACK
    return math.floor(rate * mins / 60 + 0.5)
end
R.BATCH = 10                 -- PROF-07: points of a step's first batch (ours)
R.CACHE_SECS = 900           -- PROF-62a: a route is worked out again after 15 minutes, or when what decides it changes
R.UPFRONT_SECS = 300         -- PROF-70: a push route at least every 5 minutes (ours)
R.SALES_MIN, R.SALES_DAYS = 10, 3   -- AH-59c: sales his scans confirmed in 7 days, on 3 days, before a sale counts
R.LIVE = 3600                -- AH-30: the house's own check is live for an hour
R.NEED_OVER = 1.15           -- AH-43: a need pays at most 15% over the normal price
R.PART_OVER = 5              -- AH-43b: a craft's part 5c a unit over (ours)
R.SLICE = 3                  -- milliseconds of route work a frame (ours; 11-21: a plan froze the game, PROF-70a)
R.PUSH_MINUTES = 1e6         -- the push's gold, ranked right after the reserve (11-28: ready to fight, training, then the push)

local function me() return FS.game.me() end
local function now() return FS.game.time() end
local function lower(s) return tostring(s or ''):lower() end
-- an item's key, read once an item (11-28: the build asked it hundreds of thousands of times, a pattern match each)
local keys = {}
local function key(item)
    local k = keys[item]
    if k == nil and item ~= nil then
        k = tostring(FS.game.itemId(item) or item)
        keys[item] = k
    end
    return k or 'nil'
end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end

-------------------------------------------------------------------------------------------------- the routes' pause
-- PROF-70a: a route is worked out in slices a frame; every route a plan reads is worked out first, never under a guard
-- that cannot pause.
local sliceStart
local function tick()
    if not coroutine.running() then return end
    if sliceStart and FS.game.ms() - sliceStart >= R.SLICE then coroutine.yield() end
end

-------------------------------------------------------------------------------------------- who levels what
-- 11-29, his crafting design (PROF-02 retired: "one character a profession" no more): every character levels every
-- profession it has, crafts, gathering and secondaries alike; the switch on the Settings page only keeps one back
-- (off for that character and profession). Two miners both mine; the ore goes where it is needed, the push first.
local function offs() local s = R:saved(); s.offs = s.offs or {}; return s.offs end
local function levelers() local s = R:saved(); s.levelers = s.levelers or {}; return s.levelers end   -- carried, unused
function R.levels(char, prof)
    if not char or not prof then return false end
    local o = offs()[char]
    return not (o and o[prof])
end
-- The one other modules call "the" leveler of a profession (the enchanter, the alchemist, the cook): the playing
-- character leveling it with the most skill, by name on a tie.
-- OTHER-11ab (12-05, "stuttter, its bad in the big city": Enchanting's disenchant row asked it 14 times in one frame, ~6 ms each
-- in his game, the Settings page 12): worked out once a frame (a switch or a setting changed lets it go at once)
local levelerMemo, levelerAt = {}, nil
function R.forgetLeveler() levelerMemo, levelerAt = {}, nil end
function R.leveler(prof)
    local t = FS.game.now()
    if levelerAt ~= t then levelerMemo, levelerAt = {}, t end
    local m = levelerMemo[prof or '']
    if m ~= nil then return m or nil end
    local best, bs
    for _, c in ipairs(R.playing and R.playing() or {}) do
        local sk = FS.ask('Professions', 'skill', prof, c)
        if sk and sk > 0 and R.levels(c, prof) and (not bs or sk > bs or (sk == bs and c < best)) then best, bs = c, sk end
    end
    levelerMemo[prof or ''] = best or false
    return best
end
local function settingKey(prof) return 'level' .. prof:gsub('%s', '') end
local syncing = false
-- The switches on the Settings page say what the account's map says, for the character he plays.
local function syncSettings()
    syncing = true
    for _, prof in ipairs(LEVELED) do
        local v = R.levels(me(), prof)
        if FS.setting(R.name, settingKey(prof)) ~= v then FS.setSetting(R.name, settingKey(prof), v) end
    end
    syncing = false
end
function R.setLeveler(prof, char, on)
    R.forgetLeveler()                                                                   -- OTHER-11ab
    local o = offs()
    o[char] = o[char] or {}
    o[char][prof] = (not on) or nil
    if not next(o[char]) then o[char] = nil end
    R.dirty('levelers')
end

---------------------------------------------------------------------------------------------------- the pace
-- 11-29 (PROF-04): where a profession's skill should be at a level, x the level and the share of it done: straight
-- between the marks, from nothing at level 1.
function R.paceLine(x)
    x = tonumber(x) or 1
    local ps, pl = 0, 1
    for _, m in ipairs(R.MARKS) do
        if x <= m.level then return math.floor(ps + (m.skill - ps) * (math.max(pl, x) - pl) / (m.level - pl)) end
        ps, pl = m.skill, m.level
    end
    return 300
end
-- The highest skill a level can train to (Forever's rank gates): 75, 150 at 10, 225 at 20, 300 at 35.
function R.reachAt(level)
    local top = 75
    for skill, lv in pairs(R.MARK_RANK) do if (level or 0) >= lv and skill > top then top = skill end end
    return top
end
-- A character's place on the pace in a profession: {skill, max, line, target (the line, as far as its level's ranks
-- reach), behind}, or nil when it does not have it.
function R.pace(char, prof)
    local sk, max = FS.ask('Professions', 'skill', prof, char)
    if not sk then return nil end
    local c = FS.ask('Characters', 'char', char) or {}
    local level = tonumber(c.level) or 1
    local x = level + ((tonumber(c.xpMax) or 0) > 0 and math.min(0.999, (tonumber(c.xp) or 0) / c.xpMax) or 0)
    local line = R.paceLine(x)
    local target = math.min(line, R.reachAt(level))
    return {skill = sk, max = max, line = line, target = target, behind = math.max(0, target - sk), level = level, x = x}
end

-- The playing characters: every known one but the Resting (MAIL-30, OTHER-09), of his side.
function R.playing()
    local out = {}
    local side = (FS.ask('Characters', 'me') or {}).side
    for k, c in pairs(FS.ask('Characters', 'all') or {}) do
        if not c.resting and (not side or not c.side or c.side == side) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end
-- Roles from Auto-level (11-15): a character whose professions are only gathering ones gathers for everyone.
function R.onlyGathers(char)
    local skills = FS.ask('Characters', 'skills', char) or {}
    local gathers, crafts = false, false
    for prof, s in pairs(skills) do
        if type(s) == 'table' and (s.rank or 0) > 0 then
            if GATHERING[prof] then gathers = true end
            if CRAFTS[prof] then crafts = true end
        end
    end
    return gathers and not crafts
end
local function skillOf(char, prof) return FS.ask('Professions', 'skill', prof, char) end

------------------------------------------------------------------------------------------------- the recipes
-- PROF-60: Forever's own recipe list (Recipe data, OneForAll's from the client): each recipe's learn skill (orange),
-- yellow, green and grey, its parts and where it is learned. Read once a profession.
local parsed, makers = {}, nil
function R.recipes(prof)
    if parsed[prof] then return parsed[prof] end
    local out = {}
    for _, r in ipairs(FS.ask('Recipe data', 'recipes', prof) or {}) do
        local parts = {}
        for _, g in ipairs(r.r or {}) do parts[#parts + 1] = {item = tostring(g[1]), count = g[2] or 1} end
        local function pos(v) return (tonumber(v) or 0) > 0 and tonumber(v) or nil end
        out[#out + 1] = {prof = prof, kind = r.i and 'item' or 'spell', id = r.i or r.s, spell = r.s, name = r.n,
                         orange = pos(r.req), yellow = pos(r.y), green = pos(r.g), grey = pos(r.gr),
                         source = r.start and 'auto' or (r.ri and 'book' or 'trainer'), book = r.ri, parts = parts,
                         qty = math.max(1, r.c or 1), fav = r.fav, side = r.side, vendors = r.src and r.src.v}
    end
    parsed[prof] = out
    return out
end
local function itemsIndex()
    if makers then return makers end
    makers = {}
    for _, prof in ipairs(LEVELED) do
        for _, r in ipairs(R.recipes(prof)) do
            if r.kind == 'item' then
                local k = tostring(r.id)
                makers[k] = makers[k] or {}
                makers[k][#makers[k] + 1] = r
            end
        end
    end
    for _, prof in ipairs({'Mining'}) do                 -- PROF-01c: smelting makes the bars
        for _, r in ipairs(R.recipes(prof)) do
            if r.kind == 'item' then
                local k = tostring(r.id)
                makers[k] = makers[k] or {}
                makers[k][#makers[k] + 1] = r
            end
        end
    end
    return makers
end

-- The colour a recipe shows at skill s, by Forever's numbers: nil below its learn skill.
function R.colourAt(r, s, learn)
    learn = learn or r.orange
    if not learn or s < learn then return nil end
    if r.yellow and s < r.yellow then return 'orange' end
    if r.green and s < r.green then return 'yellow' end
    if r.grey and s < r.grey then return 'green' end
    return 'grey'
end

-- PROF-61: his own crafts' correction of Classic's rule for a colour, once enough are recorded; 1 before.
local function skillUps() local s = R:saved(); s.skillUps = s.skillUps or {}; return s.skillUps end
function R.correction(prof, colour)
    local all = skillUps()
    local m = all[prof] and all[prof][colour]
    if not (m and (m.n or 0) >= R.MEASURED and (m.expected or 0) > 0) then return 1, m end
    return (m.ups or 0) / m.expected, m
end
-- A candidate's colour at skill t: the window's own at the skill it was read at (a recipe it shows grey is grey from
-- there on), else Forever's numbers; a recipe Forever's list lacks is known only at the window's colour.
function R.colourOf(c, t)
    if c.live and t == c.liveAt then return c.live end
    if c.live == 'grey' and t >= (c.liveAt or t) then return 'grey' end
    if c.bookOnly then return nil end
    return R.colourAt(c.r, t, c.learn)
end
-- Its chance of a point: orange always; else Classic's rule, (grey - t) / (grey - yellow), corrected by his crafts
-- (PROF-61); PROF-61a: as many points as the window's skill-ups and his measured crafts give, up to 5.
function R.chanceOf(c, t)
    local colour = R.colourOf(c, t)
    local ups = math.max(1, tonumber(c.entry and c.entry.skillUps) or 1)
    if colour == 'orange' then return math.min(R.MAX_POINTS, ups * R.correction(c.r.prof, 'orange')) end
    if colour ~= 'yellow' and colour ~= 'green' then return 0 end
    if c.bookOnly then
        local _, m = R.correction(c.r.prof, colour)
        if m and (m.n or 0) >= R.MEASURED then return math.max(0, math.min(R.MAX_POINTS, (m.ups or 0) / m.n)) end
        return 0
    end
    local r, base = c.r, 1
    if r.grey and r.yellow and r.grey > r.yellow then base = math.max(0, math.min(1, (r.grey - t) / (r.grey - r.yellow))) end
    return math.max(0, math.min(R.MAX_POINTS, base * ups * R.correction(r.prof, colour)))
end

------------------------------------------------------------------------------------------------------ prices
-- 11-28 (his first session's stutters: one build made 140 MB of Lua data, about 26,000 price asks each making tables):
-- within a build the prices and checks do not move, so each is asked once an item a build. Outside a build every ask is
-- live. R.beginLookups / R.endLookups bracket a build.
local lookups                -- kind -> item key -> value (NONE for nothing), only while a build runs
local NONE = {}
function R.beginLookups() lookups = {} end
function R.endLookups() lookups = nil end
local function once(kind, fn)
    return function(item)
        if not lookups then return fn(item) end
        local t = lookups[kind]
        if not t then t = {}; lookups[kind] = t end
        local k = key(item)
        local v = t[k]
        if v == nil then
            v = fn(item)
            t[k] = v == nil and NONE or v
            return v
        end
        if v == NONE then return nil end
        return v
    end
end
local usual = once('usual', function(item) return FS.ask('House prices', 'usual', key(item)) end)
local perDay = once('perDay', function(item) return FS.ask('House prices', 'perDay', key(item)) end)
local vendorPays = once('vendorPays', function(item) return FS.ask('House prices', 'vendorPrice', key(item)) or 0 end)
-- PROF-60b: an item a vendor sells only at a reputation is no source (not read is not had).
local vendorBuy = once('vendorBuy', function(item)
    local v = FS.ask('World', 'vendorPrice', key(item))
    if not v or not v.unit or v.unit <= 0 then return nil end
    if v.faction and (v.rank or 0) > 3 then return nil end
    return v.unit
end)
-- PROF-62c: the house is a part's source on the offer a buy would be made on: its own check within the hour at the
-- price a part pays (AH-43, 43b), else the usual price for what sells there every day (DATA-04, CITY-21).
local houseCost = once('houseCost', function(item)
    local u = usual(item)
    local c = FS.ask('House checks', 'check', key(item), R.LIVE)
    if c then
        local limit = u and (u * R.NEED_OVER + R.PART_OVER) or nil
        if c.low and (not limit or c.low <= limit) then return c.low end
        return nil
    end
    if u and (perDay(item) or 0) >= 1 then return u end
    return nil
end)
-- AH-59c: a sale counts only on sales his own scans confirmed: 10 in 7 days, on 3 days; at their median.
local function confirmedNow(item)
    local p = FS.ask('Prices', 'price', key(item))
    if not p then return {false} end
    local n, d = tonumber(p.sales7), tonumber(p.soldDays) or 0
    if not n or n < R.SALES_MIN or d < R.SALES_DAYS then return {false} end
    return {true, tonumber(p.soldP) or usual(item), tonumber(p.sold7) or n}
end
local confirmedOnce = once('confirmed', confirmedNow)
function R.confirmed(item)
    local r = confirmedOnce(item)
    return r[1], r[2], r[3]
end

----------------------------------------------------------------------------------------------- what we hold
-- What the playing characters hold, bags and bank (as last seen) and on its way: once a build.
local function holdingsOf(chars)
    local out = {}
    for _, c in ipairs(chars) do
        for _, where in ipairs({'bags', 'bank'}) do
            for _, cont in pairs(FS.ask('Characters', where, c) or {}) do
                for _, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
                    local k = key(e.item)
                    out[k] = (out[k] or 0) + (e.count or 1)
                end
            end
        end
        for _, src in ipairs({'Mail', 'Job board'}) do
            for _, t in ipairs(FS.ask(src, 'transit', c) or {}) do
                if t.item then out[key(t.item)] = (out[key(t.item)] or 0) + (t.count or 0) end
            end
        end
        if c == me() then                                     -- JOURNEY-06k: bought at the house, waiting in the mail
            for _, t in ipairs(FS.ask('Bought', 'onTheWay') or {}) do
                if t.item then out[key(t.item)] = (out[key(t.item)] or 0) + (t.count or 0) end
            end
        end
        -- CRATE-11b: what Merchant's Favor bought to fill a crate is that crate's: no route counts it as its own
        for k, n in pairs(FS.ask("Merchant's Favor", 'keptAll', c) or {}) do out[k] = math.max(0, (out[k] or 0) - n) end
        -- PROF-11 (the Gear worker's hook): what a character's planned gear takes of its parts is the gear's
        for k, n in pairs(FS.ask('Gear', 'keptAll', c) or {}) do out[k] = math.max(0, (out[k] or 0) - n) end
    end
    return out
end

-- PROF-51: an item on its way to a character by mail (ours: Mail's letters and the Job board's), or bought at the house
-- for the one playing (Bought).
function R.toolOnWay(char, item)
    local k = tostring(item)
    for _, src in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(src, 'transit', char) or {}) do
            if t.item and key(t.item) == k and (t.count or 1) > 0 then return true end
        end
    end
    if char == me() and (FS.ask('Bought', 'transit', k) or 0) > 0 then return true end
    return false
end

-- The books: what any of ours learned (by name and product), how many a craft makes, each one's own learned; the
-- windows' reads first, else ArthasForever2's carried list of learned recipes.
local function booksOf(chars)
    local learnedAny, qty, known, entries = {}, {}, {}, {}
    local carried = R:saved().recipesKnown or {}
    for _, c in ipairs(chars) do
        local books = FS.ask('Professions', 'books', c) or {}
        local mark = function(prof, name, item, q)
            local ks = {prof .. '|' .. lower(name)}
            if item then ks[2] = prof .. '|#' .. tostring(item) end
            for _, k in ipairs(ks) do
                learnedAny[k] = true
                known[c .. '|' .. prof] = known[c .. '|' .. prof] or {}
                known[c .. '|' .. prof][k] = true
                if q and q > 1 then qty[k] = q end
            end
        end
        for prof, book in pairs(books) do
            entries[c .. '|' .. prof] = book
            for spell, r in pairs(book) do
                if type(spell) == 'number' and type(r) == 'table' and r.learned and r.name then
                    mark(prof, r.name, r.item and FS.game.itemId(r.item), tonumber(r.qty))
                end
            end
        end
        local cr = carried[c] and carried[c].v or {}
        for prof, list in pairs(type(cr) == 'table' and cr or {}) do
            if not books[prof] then
                for spell in pairs(type(list) == 'table' and list or {}) do
                    local fr = FS.ask('Recipe data', 'recipe', tonumber(spell))
                    if fr then mark(prof, fr.n, fr.i, fr.c) end
                end
            end
        end
    end
    return {learnedAny = learnedAny, qty = qty, known = known, entries = entries}
end

-- Whether the account can gather or farm an item: an herb or ore node one of ours gathers, or a mob that drops it.
local function canGather(world, item)
    item = key(item)
    local hit = world.gatherable[item]
    if hit ~= nil then return hit end
    local yes = false
    for _, d in ipairs(FS.ask('Drops', 'droppers', item) or {}) do
        if (d.kind == 'h' and world.gatherers.Herbalism) or (d.kind == 'n' and world.gatherers.Mining) or d.kind == 'm' then
            yes = true
            break
        end
    end
    world.gatherable[item] = yes
    return yes
end

-- A part's source that is not a craft: {how, cost[, who]} or nil. Once a build.
local function base(world, item, memo)
    item = key(item)
    if memo.base[item] ~= nil then return memo.base[item] or nil end
    local best
    local function take(how, cost, extra)
        if cost and (not best or cost < best.cost) then
            best = {how = how, cost = cost}
            for k, v in pairs(extra or {}) do best[k] = v end
        end
    end
    take('vendor', vendorBuy(item))
    if not memo.noHouse then take('house', houseCost(item)) end
    -- PROF-63: gathered by one of ours who can, at its auction value
    local herb, ore = false, false
    for _, d in ipairs(FS.ask('Drops', 'droppers', item) or {}) do
        if d.kind == 'h' then herb = true elseif d.kind == 'n' then ore = true end
    end
    if (herb and world.gatherers.Herbalism) or (ore and world.gatherers.Mining) then
        take('gather', usual(item) or 0, {who = herb and world.gatherers.Herbalism or world.gatherers.Mining})
    end
    memo.base[item] = best or false
    return best
end

local function addScaled(into, from, k)
    for x, n in pairs(from or {}) do into[x] = (into[x] or 0) + n * k end
end

-- One unit of a part at skill t: {how, cost, pts, raw = {[item] = n}, made = {[recipe] = crafts}, other = {[recipe] =
-- crafts another of ours makes}, uses}, or nil. pts: the points its making gives the leveler.
local function unitAt(world, item, t, memo, depth)
    item = key(item)
    depth = depth or 0
    local cache = memo.unitT
    if cache.t ~= t or cache.pv ~= memo.pv or cache.sv ~= memo.stockVer or cache.cons ~= memo.consumed then
        cache = {t = t, pv = memo.pv, sv = memo.stockVer, cons = memo.consumed}
        memo.unitT = cache
    end
    local ck = item .. ':' .. depth
    if cache[ck] ~= nil then return cache[ck] or nil end
    cache[ck] = false                                       -- no loops through our own recipes
    local best
    local b = base(world, item, memo)
    if (memo.stock[item] or 0) >= 1 then                     -- made earlier on this route for this
        best = {how = 'stock', cost = b and b.cost or 0, pts = 0, raw = {[item] = 1}, made = {}, other = {}, uses = {[item] = 1}}
        cache[ck] = best
        return best
    end
    if b then best = {how = b.how, cost = b.cost, pts = 0, raw = {[item] = 1}, made = {}, other = {}, uses = {[item] = 1}, who = b.who} end
    local function score(u) return u.cost - (u.pts or 0) * (memo.pv or 0) end
    -- 11-29 ("i have tons of copper in my bags ... make a bunch of copper bars for the bolts"): a part whose materials
    -- are all held, and not yet used by this route, is made from them before one is bought; the recipes are still
    -- ranked by their real cost a point (what the held would sell for counts)
    local function heldAll(raw)
        local any = false
        for x, n in pairs(raw) do
            if (memo.held[x] or 0) - ((memo.consumed or {})[x] or 0) < n then return false end
            any = true
        end
        return any
    end
    local function better(u, cur)
        if not cur then return true end
        if u.heldAll ~= cur.heldAll then return u.heldAll == true end
        return score(u) < score(cur)
    end
    if best then best.heldAll = heldAll(best.raw) end
    if depth < R.DEPTH then
        local makes = itemsIndex()[item] or {}
        if world.bookMakers and world.bookMakers[item] then           -- PROF-01c: what a window of ours makes it from
            local all = {}
            for _, r in ipairs(makes) do all[#all + 1] = r end
            for _, r in ipairs(world.bookMakers[item]) do all[#all + 1] = r end
            makes = all
        end
        for _, r in ipairs(makes) do
            local own = memo.own(r, t)
            if (own or memo.canMake(r)) and not memo.leatherRule(item, r) then
                local q = memo.qtyOf(r)
                local sum, pts, raw, made, other, uses, ok = 0, 0, {}, {}, {}, {}, true
                local pu = {}                                       -- PROF-20a: each part's own source, for the steps
                for _, p in ipairs(r.parts) do
                    local u = unitAt(world, p.item, t, memo, depth + 1)
                    if not u then ok = false; break end
                    pu[#pu + 1] = {item = key(p.item), count = p.count, u = u}
                    sum = sum + u.cost * p.count
                    pts = pts + (u.pts or 0) * p.count
                    addScaled(raw, u.raw, p.count)
                    addScaled(made, u.made, p.count)
                    addScaled(other, u.other, p.count)
                    addScaled(uses, u.uses, p.count)
                end
                if ok then
                    if own then
                        pts = pts + (R.chanceOf(own, t) or 0)
                        made[r.name] = (made[r.name] or 0) + 1
                    else
                        other[r.prof .. '|' .. r.name] = (other[r.prof .. '|' .. r.name] or 0) + 1   -- PROF-23
                    end
                    local u = {how = 'make', cost = sum / q, pts = pts / q, raw = {}, made = {}, other = {}, uses = {[item] = 1},
                               recipe = r.name, prof = r.prof, spell = r.spell, qty = q, partUnits = pu, own = own ~= nil}
                    addScaled(u.raw, raw, 1 / q)
                    addScaled(u.made, made, 1 / q)
                    addScaled(u.other, other, 1 / q)
                    addScaled(u.uses, uses, 1 / q)
                    u.heldAll = heldAll(u.raw)
                    if better(u, best) then best = u end
                end
            end
        end
    end
    local held = memo.held[item] or 0
    if not best and held > 0 then                                -- only what is held
        best = {how = 'held', cost = usual(item) or vendorPays(item), pts = 0, raw = {[item] = 1}, made = {}, other = {},
                uses = {[item] = 1}, limit = held}
    end
    cache[ck] = best or false
    return best
end

-- What one unit of r's product gives back at skill t (one craft makes q), and where it goes: 'stock' (a later step
-- uses it), 'house' (sales his scans confirmed, AH-59c: at most a week of them, less what this route counted), 'vendor'.
local function giveBack(world, r, memo, q)
    if r.kind ~= 'item' then return 0, nil, 0 end
    local item = tostring(r.id)
    local later = (memo.laterNeed[item] or 0) - (memo.stocked[item] or 0)
    if later > 0 then
        local b = base(world, item, memo)
        if b then return b.cost, 'stock', 0 end
    end
    local vendor = vendorPays(item)
    local ok, median, week = R.confirmed(item)
    if ok and median then
        local room = math.max(0, (week or 0) - (memo.sold[item] or 0))
        local net = math.floor(median * (1 - R.SALE_CUT))
        if room > 0 and net > vendor then
            local n = math.min(room, q)
            return (net * n + vendor * (q - n)) / q, 'house', n
        end
    end
    return vendor, 'vendor', 0
end

local function oneRoute(world, prof, char, goal, s, max, cands, memo)
    local out = {prof = prof, char = char, from = s, to = goal, segments = {}, trainings = {}, totals = {}, blockers = {},
                 gold = 0, spend = 0, spendTo150 = 0, back = 0, sources = {}, learns = {}, made = {}, other = {}, sold = {},
                 consumed = {}, uses = {}, perAt = {}, pocketTo150 = 0, gatherTo150 = 0, backTo150 = 0,
                 upfront = memo.upfront or nil,
                 tools = {}}
    memo.consumed = out.consumed                  -- what this route has used of the held (unitAt's held-first choice)
    local cap = (max and max > 0) and max or 75
    local t, seg = s, nil
    local learned = {}
    local function learn(c)
        if learned[c.r.name] or c.how == 'known' or c.how == 'auto' then return end
        learned[c.r.name] = true
        out.learns[#out.learns + 1] = {at = t, name = c.r.name, how = c.how, fee = c.fee or 0, item = c.src and c.src.item,
                                       src = c.src, prof = c.r.prof, spell = c.r.spell}
        out.gold = out.gold + (c.fee or 0)
        out.spend = out.spend + (c.fee or 0)
        if t < goal then
            out.spendTo150 = out.spendTo150 + (c.fee or 0)
            out.pocketTo150 = out.pocketTo150 + (c.fee or 0)                   -- PROF-70: the gold up front
        end
    end
    local byName = {}
    for _, c in ipairs(cands) do byName[c.r.name] = c end
    while t < goal do
        if t >= cap then
            local nextCap
            for _, c in ipairs(R.CAPS) do if c.at == cap then nextCap = c end end
            if not nextCap then break end
            out.trainings[#out.trainings + 1] = {at = t, word = nextCap.word, level = nextCap.level, skill = nextCap.skill}
            cap = cap + 75
        end
        tick()
        local list, greens, far, farGreens = {}, {}, {}, {}
        for _, c in ipairs(cands) do
            local colour = t >= c.learn and R.colourOf(c, t) or nil
            if colour == 'orange' or colour == 'yellow' or colour == 'green' then
                local ch = R.chanceOf(c, t)
                local sum, pts, raw, made, other, uses, ok = 0, 0, {}, {}, {}, {}, true
                local pu = {}
                for _, p in ipairs(c.r.parts) do
                    local u = unitAt(world, p.item, t, memo, 0)
                    if not u then ok = false; break end
                    pu[#pu + 1] = {item = key(p.item), count = p.count, u = u}
                    sum = sum + u.cost * p.count
                    pts = pts + (u.pts or 0) * p.count
                    addScaled(raw, u.raw, p.count)
                    addScaled(made, u.made, p.count)
                    addScaled(other, u.other, p.count)
                    addScaled(uses, u.uses, p.count)
                end
                local ppc = ch + pts
                if ok and ppc > 0 then
                    local back, where, toHouse = giveBack(world, c.r, memo, c.qty)
                    local net = sum - back * c.qty
                    local span = math.max(1, (c.r.grey or t + 1) - math.max(t, c.learn))
                    local fee = (c.how == 'known' or c.how == 'auto') and 0 or (c.fee or 0)
                    fee = fee + (c.trip or 0)                                         -- PROF-70d: its trip
                    -- PROF-51: a tool nobody of ours holds is bought once, its price spread like a lesson's fee
                    for _, tl in ipairs(c.tools or {}) do
                        if tl.cost and not out.tools[tl.item] then fee = fee + tl.cost end
                    end
                    local per = math.max(0, net) / ppc + fee / span                 -- PROF-15, PROF-15a, PROF-18
                    -- PROF-16: what the parts cost beyond what is held (held counts until the route has used it)
                    local pocket, gatherPocket = 0, 0
                    for item, n in pairs(raw) do
                        local avail = (memo.held[item] or 0) - (out.consumed[item] or 0)
                        if avail < n then
                            local b = base(world, item, memo)
                            local add = (n - math.max(0, avail)) * (b and b.cost or 0)
                            pocket = pocket + add
                            if memo.upfront and canGather(world, item) then gatherPocket = gatherPocket + add end
                        end
                    end
                    -- PROF-70: a push route ranks a point by the gold it takes up front (what is held counted free).
                    -- PROF-70b (11-29: "cost to craft gold up front minus at the VERY LEAST the vendor price to calculate
                    -- what we can craft in crafting mode"): less what a vendor surely pays for its product (or, for a
                    -- product a later craft of the route uses, what that craft would otherwise buy); the house's price
                    -- only decides where a product goes (Selling, Enchanting), never the up-front pick: a craft chosen
                    -- for a sale that may not come would tie up gold the push needs
                    local upBack = (where == 'stock') and back or (c.r.kind == 'item' and vendorPays(tostring(c.r.id)) or 0)
                    local upNet = math.max(0, pocket - upBack * c.qty)
                    if memo.upfront then per = upNet / ppc + fee / span end
                    local e = {c = c, per = per, ppc = ppc, colour = colour, net = net, raw = raw, made = made, other = other,
                               uses = uses, where = where, sum = sum, back = back, toHouse = toHouse, pocket = pocket,
                               gatherPocket = gatherPocket, partUnits = pu, upNet = upNet, upBack = upBack}
                    if c.far then
                        if colour == 'green' then farGreens[#farGreens + 1] = e else far[#far + 1] = e end
                    elseif colour == 'green' then greens[#greens + 1] = e else list[#list + 1] = e end
                end
            end
        end
        -- PROF-14: no green while an orange or yellow gives the point; PROF-62b: a green-only stretch is ground anyway
        if #list == 0 then list = greens end
        -- PROF-70e (12-09, Lenna sent from Stormwind to Duskwood for Pattern: Bright Yellow Shirt, and Feralas next for
        -- Azure Silk Cloak: "unless its ABSOLUTELY necessary to get past a skill just use the trainers nearby and the
        -- auction house. no one wants to run 5k yards"): a pattern from a vendor outside the capitals only when nothing
        -- learned, taught, sold in a capital or listed at the house gives the point, a green too
        if #list == 0 then list = far end
        if #list == 0 then list = farGreens end
        local cheapest
        for _, e in ipairs(list) do if not cheapest or e.per < cheapest then cheapest = e.per end end
        local best
        -- JOURNEY-06j: this visit's pick at this point, while it still gives the point with every part sourced
        local pin = memo.stick and memo.stick[t]
        if pin then for _, e in ipairs(list) do if e.c.r.name == pin then best = e end end end
        for _, e in ipairs(pin and best and {} or list) do
            if e.per <= cheapest * (1 + R.WITHIN) + 1e-9 then
                local ep, bp = e.pocket, best and best.pocket
                -- PROF-70d: as cheap and as paid for, the recipe at hand goes on (no lesson after lesson)
                local es, bs = seg ~= nil and e.c.r.name == seg.recipe, best ~= nil and seg ~= nil and best.c.r.name == seg.recipe
                if not best or ep < bp or (ep == bp and es and not bs) or (ep == bp and es == bs and (e.per < best.per
                        or (e.per == best.per and (e.ppc > best.ppc or (e.ppc == best.ppc and e.c.r.name < best.c.r.name))))) then
                    best = e
                end
            end
        end
        if R.trace and memo.upfront then                         -- a replay's read-out: each point's choices
            out.alts = out.alts or {}
            local a = {}
            for _, e in ipairs(list) do
                a[#a + 1] = string.format('%s %s per %.0f pocket %.0f upNet %.0f', e.c.r.name, tostring(e.colour), e.per, e.pocket, e.upNet)
            end
            out.alts[t] = a
        end
        if not best then
            local want = {}
            for _, r in ipairs(R.recipes(prof)) do
                local col = R.colourAt(r, t, r.orange)
                if (col == 'orange' or col == 'yellow') and not byName[r.name] and #want < 3 then
                    want[#want + 1] = r.name .. (r.source == 'book' and ' (pattern: no source)' or '')
                end
            end
            out.blockers[#out.blockers + 1] = {at = t, why = 'no recipe with every part sourced gives skill here'
                .. (#want > 0 and ('; would: ' .. table.concat(want, ', ')) or '')}
            break
        end
        learn(best.c)
        for name in pairs(best.made) do if byName[name] then learn(byName[name]) end end
        -- PROF-51, PROF-54: the tools the route needs, each once: held, mailed from another of ours, or bought
        for _, tl in ipairs(best.c.tools or {}) do
            if not out.tools[tl.item] then
                out.tools[tl.item] = {how = tl.how, cost = tl.cost, who = tl.who, at = t, recipe = best.c.r.name}
                if tl.cost then
                    out.gold, out.spend = out.gold + tl.cost, out.spend + tl.cost
                    if t < goal then
                        out.spendTo150 = out.spendTo150 + tl.cost
                        out.pocketTo150 = out.pocketTo150 + tl.cost
                    end
                end
            end
        end
        if not seg or seg.recipe ~= best.c.r.name then
            seg = {from = t, to = t, recipe = best.c.r.name, how = best.c.how, fee = best.c.fee, crafts = 0, parts = {},
                   colours = {}, gold = 0, made = {}, other = {}, back = {}, c = best.c, colour = best.colour, batch = 0,
                   pocket = 0, partUnits = best.partUnits}
            out.segments[#out.segments + 1] = seg
        end
        local crafts = 1 / best.ppc
        if t - seg.from < R.BATCH then seg.batch = seg.batch + crafts end              -- PROF-07: its first batch
        out.perAt[t] = {per = best.per, recipe = best.c.r.name, colour = best.colour, crafts = crafts,
                        raw = best.raw}                       -- FARM-19: a craft's raw parts, for `farmWants`
        addScaled(out.uses, best.uses, crafts)
        seg.to, seg.crafts = t + 1, seg.crafts + crafts
        seg.colours[best.colour] = true
        seg.gold = seg.gold + math.max(0, best.net) * crafts
        seg.value = (seg.value or 0) + best.back * best.c.qty * crafts      -- what its products give back (sold or used)
        seg.pocket = seg.pocket + best.pocket * crafts
        out.gold = out.gold + best.net * crafts
        out.spend = out.spend + best.sum * crafts
        if t < goal then
            out.spendTo150 = out.spendTo150 + best.sum * crafts
            out.pocketTo150 = out.pocketTo150 + best.pocket * crafts
            out.gatherTo150 = out.gatherTo150 + best.gatherPocket * crafts
            -- PROF-70b: the gold a vendor surely gives back for its products on the way (a product the route uses
            -- again is no gold)
            if best.where ~= 'stock' then out.backTo150 = out.backTo150 + (best.upBack or 0) * best.c.qty * crafts end
        end
        if best.where ~= 'stock' then out.back = out.back + best.back * best.c.qty * crafts end
        for _, p in ipairs(best.c.r.parts) do seg.parts[p.item] = (seg.parts[p.item] or 0) + crafts * p.count end
        addScaled(seg.made, best.made, crafts)
        addScaled(out.made, best.made, crafts)
        addScaled(seg.other, best.other, crafts)
        addScaled(out.other, best.other, crafts)
        for item, n in pairs(best.raw) do                -- what is bought or gathered: the route's own stock first
            local need = n * crafts
            local have = memo.stock[item] or 0
            local use = math.min(have, need)
            if use > 0 then memo.stock[item] = have - use; memo.stockVer = memo.stockVer + 1 end
            out.consumed[item] = (out.consumed[item] or 0) + need
            if need - use > 0 then out.totals[item] = (out.totals[item] or 0) + (need - use) end
        end
        if best.c.r.kind == 'item' then                  -- what it gives back
            local item = tostring(best.c.r.id)
            local n = crafts * best.c.qty
            seg.back[best.where] = true
            if best.where == 'stock' then
                memo.stock[item] = (memo.stock[item] or 0) + n
                memo.stocked[item] = (memo.stocked[item] or 0) + n
                memo.stockVer = memo.stockVer + 1
            elseif best.where == 'house' then
                local h = crafts * best.toHouse
                memo.sold[item] = (memo.sold[item] or 0) + h
                out.sold[item] = (out.sold[item] or 0) + h
            end
        end
        memo.pv = best.per
        t = t + 1
    end
    return out
end

-------------------------------------------------------------------------------------------- the candidates
local function trainerLessons(world, prof, cside, spells, char)
    local k = prof .. '|' .. tostring(cside) .. '|' .. tostring(spells) .. '|' .. tostring(char)
    if world.lessons[k] then return world.lessons[k] end
    local idx = {byName = {}, byItem = {}}
    local live = FS.ask('Professions', 'trainers') or {}
    -- DATA-13a: a trainer that showed this character nothing at its cap is passed until the cap rises
    local refused = FS.ask('Professions', 'refused') or {}
    local _, capNow = skillOf(char, prof)
    for _, t in ipairs(FS.ask('World', 'trainersOf', prof) or {}) do
        local sideOk = not cside or not t.side or tostring(t.side):find(cside, 1, true) ~= nil
        local specOk = not t.spec or (spells and spells[t.spec])                         -- PROF-60a
        local rf = char and (refused[t.npc] or refused[tostring(t.npc)])
        rf = rf and rf[char]
        local turnedAway = rf and rf.prof == prof and (rf.max or 0) >= (capNow or 0)
        if sideOk and specOk and not turnedAway then
            local lessons = FS.ask('World', 'lessons', t.npc) or {}
            local seen = live[t.npc] or live[tostring(t.npc)]
            for _, s in ipairs(seen and seen.services or {}) do                          -- DATA-13: a live read wins
                local found = false
                for _, L in ipairs(lessons) do
                    if lower(L.name) == lower(s.name) then
                        L.cost, L.category, L.live, L.read, found = s.cost, s.category, true, s, true
                    end
                end
                if not found then lessons[#lessons + 1] = {name = s.name, cost = s.cost, category = s.category, live = true,
                                                          read = s} end
            end
            for _, L in ipairs(lessons) do
                local e = idx.byName[lower(L.name)]
                if not e then
                    e = {name = L.name, cost = L.cost, skill = L.skill, level = L.level, item = L.item, npcs = {},
                         category = L.category, reads = {}}
                    idx.byName[lower(L.name)] = e
                    if L.item then idx.byItem[tostring(L.item)] = e end
                elseif L.live then e.cost, e.category = L.cost or e.cost, L.category end
                e.npcs[#e.npcs + 1] = t.npc
                -- DATA-13b: this trainer's own read of the lesson (the skill and level it asks), and whether the
                -- character the lesson is for read it, at what skill and level
                local rd = L.read
                if rd then
                    e.reads[t.npc] = {category = rd.category, skill = rd.skill, level = rd.level,
                                      mine = char ~= nil and seen.by == char, had = seen.had and seen.had[prof],
                                      lvl = seen.level}
                end
            end
        end
    end
    world.lessons[k] = idx
    return idx
end
-- (Kept until a trainer is read or his spells change: the learn steps ask it on every redraw, DATA-13b.)
local lessonsMemo, LESSON_EVENTS = {}, {'Professions.trainer', 'Characters.spells', 'World.trainer',
                                       'Characters.profSkills'}                  -- DATA-13a: a cap risen
R.lessonsFor = function(prof, char)
    local k, sig = tostring(prof) .. '|' .. tostring(char), FS.busSig(LESSON_EVENTS)
    local m = lessonsMemo[k]
    if m and m.sig == sig then return m.idx end
    local c = FS.ask('Characters', 'char', char) or {}
    local ids = {}
    for _, id in pairs(c.spells and c.spells.ids or {}) do ids[id] = true end
    local idx = trainerLessons({lessons = {}}, prof, c.side, ids, char)
    lessonsMemo[k] = {sig = sig, idx = idx}
    return idx
end
-- DATA-13b (12-09, Lenna Mendwell at Tailoring 68: "there is no heavy woolen gloves available at the trainer"; the route sent
-- her to Lawrence Schneider, whose list showed it, by Forever's recipe list's learn skill 60): who teaches a lesson to a
-- character, and from what skill. A trainer's own read wins: the skill it asks (DATA-13); else the recipe's learn skill
-- (`base`, PROF-60), and for a trainer not read yet the skill a trainer seen teaching it asks (DATA-13: trainers seen
-- first; the list only where none seen teaches it). A trainer that showed the lesson to that character "unavailable"
-- though the skill and level it asks were there refuses it (DATA-13a): passed for it until a read of that character
-- shows it otherwise. Returns the teachers at the lowest skill asked, that skill, and the trainers that refused it.
function R.teachers(e, base)
    local refused, asks, seenAsk = {}, {}, nil
    for _, npc in ipairs(e and e.npcs or {}) do
        local rd = e.reads and e.reads[npc]
        local ask = (rd and rd.skill) or base
        if ask and rd and rd.mine and rd.category == 'unavailable' and (rd.had or 0) >= ask
                and (rd.level or 0) <= (rd.lvl or 0) then
            refused[#refused + 1] = npc
        else
            asks[#asks + 1] = {npc = npc, ask = rd and rd.skill}
            if rd and rd.skill and (not seenAsk or rd.skill < seenAsk) then seenAsk = rd.skill end
        end
    end
    local best, at = {}, nil
    for _, a in ipairs(asks) do
        local ask = a.ask or seenAsk or base
        if ask then
            if not at or ask < at then best, at = {a.npc}, ask
            elseif ask == at then best[#best + 1] = a.npc end
        end
    end
    -- DATA-13a (11-17, 12-09: Georgio Bolero, whose list never opened to her, named beside Sellandus who was seen teaching
    -- it): the trainers seen teaching it; the guide's other trainers only where no trainer seen does
    local seen = {}
    for _, n in ipairs(best) do if e.reads and e.reads[n] then seen[#seen + 1] = n end end
    if #seen > 0 then best = seen end
    return best, at, refused
end
-- The same for a lesson by name, read now (Crafting's learn step: the app's plan holds, the trainers' reads do not).
local learnBase = {}
function R.teachersNow(prof, char, name)
    local L = R.lessonsFor(prof, char).byName[lower(tostring(name))]
    if not L then return nil end
    local idx = learnBase[prof]
    if not idx then
        idx = {}
        for _, r in ipairs(R.recipes(prof)) do idx[lower(r.name)] = r.orange or false end
        learnBase[prof] = idx
    end
    local base = idx[lower(tostring(name))] or L.skill
    return R.teachers(L, base)
end

-- The house's live check on a pattern: certain only when listed now (a listing within the hour).
local function housePatternLive(item)
    local c = FS.ask('House checks', 'check', key(item), R.LIVE)
    return c and c.low or nil
end

-- PROF-62: one route a profession for a character, to `goal` (300; the push's 150). opts: upfront (PROF-70), noHouse.
function R.route(world, prof, char, goal, opts)
    opts = opts or {}
    goal = goal or R.GOAL
    local s, max = skillOf(char, prof)
    if GATHERING[prof] then
        return {prof = prof, char = char, from = s, to = goal, segments = {}, trainings = {}, totals = {}, gold = 0,
                spend = 0, back = 0, sources = {}, learns = {}, blockers = {}, gathering = true, uses = {}, other = {}}
    end
    if not s then
        return {prof = prof, char = char, to = goal, segments = {}, trainings = {}, totals = {}, gold = 0, sources = {},
                learns = {}, uses = {}, other = {}, blockers = {{at = 0, why = 'no ' .. prof .. ' skill read'}}}
    end
    local cinfo = FS.ask('Characters', 'char', char) or {}
    local level = cinfo.level or 1
    local spells = {}
    for _, id in pairs(cinfo.spells and cinfo.spells.ids or {}) do spells[id] = true end
    local held, bk = world.held, world.books
    local known = bk.known[char .. '|' .. prof] or {}
    local function keysOf(r)
        local ks = {r.prof .. '|' .. lower(r.name)}
        if r.kind == 'item' then ks[2] = r.prof .. '|#' .. tostring(r.id) end
        return ks
    end
    local function lookup(map, r)
        for _, k in ipairs(keysOf(r)) do if map[k] ~= nil then return map[k] end end
        return nil
    end
    -- the leveler's own window: each recipe's entry, its colour at the skill the window was read at
    local myBook = bk.entries[char .. '|' .. prof] or {}
    local liveAt = tonumber(myBook._skill)
    local entryOf, matched = {}, {}
    for spell, e in pairs(myBook) do
        if type(spell) == 'number' and type(e) == 'table' and e.name then
            entryOf[prof .. '|' .. lower(e.name)] = {spell = spell, e = e}
            if e.item then entryOf[prof .. '|#' .. key(e.item)] = {spell = spell, e = e} end
        end
    end
    -- PROF-51, PROF-54 (11-15: "it still is trying to get her to buy an arclight spanner. this has to stop now"): a
    -- recipe's tools: held by the leveler (bags, bank, worn) or on its way to it; else held by another of ours, mailed to
    -- it; else sold by a vendor, bought once. A tool none of these gives keeps the recipe off the route.
    local toolMemo = {}
    local function toolsOf(e)
        local list = {}
        for _, t in ipairs(e and e.tools or {}) do
            local item = tostring(t)
            local tl = toolMemo[item]
            if tl == nil then
                tl = false
                if (FS.ask('Characters', 'count', item, nil, char) or 0) > 0 or R.toolOnWay(char, item) then
                    tl = {item = item, how = 'held'}
                else
                    for _, c in ipairs(world.chars or {}) do
                        if c ~= char and (FS.ask('Characters', 'count', item, nil, c) or 0) > 0 then
                            tl = {item = item, how = 'mail', who = c}
                            break
                        end
                    end
                    local price = not tl and vendorBuy(item)
                    if price then tl = {item = item, how = 'buy', cost = price} end
                end
                toolMemo[item] = tl
            end
            if not tl then return nil end
            list[#list + 1] = tl
        end
        return list
    end
    local function hasTools(e) return toolsOf(e) ~= nil end
    local lessons = trainerLessons(world, prof, cinfo.side, spells, char)
    local cands, byKey = {}, {}
    local function add(r, learnAt, how, fee, src, mine)
        local c = {r = r, learn = learnAt, how = how, fee = fee, src = src, qty = lookup(bk.qty, r) or r.qty or 1,
                   spell = mine and mine.spell or r.spell, entry = mine and mine.e, tools = mine and toolsOf(mine.e) or nil}
        local d = mine and mine.e.diff
        if d and liveAt == s and (d == 'orange' or d == 'yellow' or d == 'green' or d == 'grey') then c.live, c.liveAt = d, s end
        c.trip = R.tripCost(c)                                                          -- PROF-70d
        c.far = R.far(c)                                                                -- PROF-70e
        cands[#cands + 1] = c
        byKey[prof .. '|' .. lower(r.name)] = c
        return c
    end
    for _, r in ipairs(R.recipes(prof)) do
        tick()
        local L = (r.kind == 'item' and lessons.byItem[tostring(r.id)]) or lessons.byName[lower(r.name)]
        local learnAt = r.orange or (L and L.skill)                                  -- PROF-60: never a guess
        local mine = lookup(entryOf, r)
        if mine and not hasTools(mine.e) then learnAt = nil end                     -- PROF-52 takes one from the bank
        local sideOk = not r.side or not cinfo.side or tostring(r.side):find(cinfo.side, 1, true) ~= nil
        local how, fee, src
        if lookup(known, r) or (mine and mine.e.learned) then how, fee = 'known', 0
        elseif not sideOk then how = nil
        elseif r.source == 'auto' and not (mine and mine.e.learned == false) then how, fee = 'auto', 0
        elseif r.source == 'trainer' or r.source == 'auto' then         -- PROF-32: the window's own word wins
            -- PROF-29a/b: a lesson the trainer teaches (its level reached); DATA-13a: not one it showed as used
            if L and L.category ~= 'used' and #L.npcs > 0 and (L.level or 0) <= level then
                -- DATA-13b: the trainers that teach it to him, from the skill the first of them asks
                local npcs, at = R.teachers(L, learnAt)
                if learnAt and #npcs > 0 then
                    learnAt = at
                    how, fee, src = 'trainer', L.cost or 0, {kind = 'trainer', lesson = L.name, npcs = npcs, cost = L.cost or 0}
                end
            end
        elseif r.book then
            local item = tostring(r.book)
            if (held[item] or 0) > 0 then how, fee, src = 'held', 0, {kind = 'held', item = item}
            else
                -- PROF-26: a vendor of his side (Forever's list names the pattern's sellers), at the guide's price
                local price = vendorBuy(item)
                if price then
                    for _, v in ipairs(r.vendors or {}) do
                        local fac = v.fac or v[7]
                        if not cinfo.side or not fac or tostring(fac):find(cinfo.side, 1, true) then
                            how, fee = 'vendor', price
                            -- PROF-70e: a seller in a capital before one outside them
                            local inCap = v[4] ~= nil and FS.game.CAPITALS[tonumber(v[4]) or 0] ~= nil
                            if not src or (inCap and not (src.map and FS.game.CAPITALS[tonumber(src.map) or 0])) then
                                src = {kind = 'vendor', item = item, cost = price, npc = v[1], name = v[2], map = v[4],
                                       x = v[5], y = v[6]}
                            end
                        end
                    end
                end
                local live = housePatternLive(item)                             -- certain only when listed now
                if live and (not fee or live < fee) then how, fee, src = 'house', live, {kind = 'house', item = item, cost = live} end
            end
        end
        if how and learnAt then
            add(r, learnAt, how, fee, src, mine)
            if mine then matched[mine.spell] = true end
        end
    end
    -- PROF-62 ("adapts with new recipes ... found recipes"): a learned recipe of his window that Forever's list lacks
    -- counts at its window's colour, at the skill now
    for spell, e in pairs(myBook) do
        if type(spell) == 'number' and type(e) == 'table' and e.name and e.learned and not matched[spell] and e.item
                and type(e.reagents) == 'table' and #e.reagents > 0 and not byKey[prof .. '|' .. lower(e.name)] and hasTools(e) then
            local parts = {}
            for _, g in ipairs(e.reagents) do parts[#parts + 1] = {item = key(g.item), count = g.count or 1} end
            local r = {prof = prof, kind = 'item', id = FS.game.itemId(e.item), spell = spell, name = e.name, parts = parts,
                       qty = math.max(1, tonumber(e.qty) or 1)}
            local c = add(r, s, 'known', 0, nil, {spell = spell, e = e})
            c.bookOnly = true
        end
    end
    local memo
    local function fresh(laterNeed)
        memo = {base = memo and memo.base or {}, unitT = {}, held = held, laterNeed = laterNeed, stock = {}, stocked = {},
                sold = {}, pv = 0, stockVer = 0, noHouse = opts.noHouse, upfront = opts.upfront, stick = opts.stick}
        memo.canMake = function(r) return lookup(bk.learnedAny, r) == true end
        memo.own = function(r, t)                       -- this route's own recipes, learned by t, made by the leveler
            if r.prof ~= prof then return nil end
            local c = byKey[prof .. '|' .. lower(r.name)]
            return c and t >= c.learn and c or nil
        end
        memo.qtyOf = function(r) return lookup(bk.qty, r) or r.qty or 1 end
        -- FARM-24: leather is skinned or bought, never made from lesser leather while someone skins
        memo.leatherRule = function(item, r)
            if not world.gatherers.Skinning then return false end
            local function leather(x)
                local it = FS.ask('Item data', 'item', FS.game.itemId(x))
                return it and it.classId == 7 and it.subclassId == 6
            end
            if not leather(item) then return false end
            for _, p in ipairs(r.parts) do if not leather(p.item) then return false end end
            return true
        end
        return memo
    end
    local out, laterNeed = nil, {}
    for _ = 1, R.PASSES do                         -- what the route's own crafts feed its later steps settles over a few
        out = oneRoute(world, prof, char, goal, s, max, cands, fresh(laterNeed))
        local nextNeed, same = {}, true
        local mk = itemsIndex()
        for item, n in pairs(out.consumed) do
            for _, r in ipairs(mk[item] or {}) do
                if r.prof == prof and byKey[prof .. '|' .. lower(r.name)] then nextNeed[item] = n end
            end
        end
        for name, n in pairs(out.made) do
            local c = byKey[prof .. '|' .. lower(name)]
            if c and c.r.kind == 'item' then
                local item = tostring(c.r.id)
                nextNeed[item] = (nextNeed[item] or 0) + n * c.qty
            end
        end
        for k, v in pairs(nextNeed) do if math.abs((laterNeed[k] or 0) - v) > 1 then same = false end end
        for k in pairs(laterNeed) do if not nextNeed[k] then same = false end end
        laterNeed = nextNeed
        if same then break end
    end
    for item, n in pairs(out.totals) do               -- the parts: what is held, where the rest comes from
        local need = math.ceil(n - 1e-6)
        if need > 0 then
            local b = base(world, item, memo)
            local e = {need = need, held = held[item] or 0, how = b and b.how or 'held', cost = b and b.cost or usual(item),
                       via = b and b.who}
            e.short = (not b) and math.max(0, need - e.held) or 0
            out.sources[item] = e
            if e.short > 0 then
                out.blockers[#out.blockers + 1] = {at = 0, item = item,
                    why = string.format('%s: %d short and nothing sells, gathers or makes it', nameOf(item), e.short)}
            end
        end
    end
    out.level = level
    return out
end

------------------------------------------------------------------------------------------------- the build
-- Every route the account reads, worked out in slices (PROF-70a), kept until what decides it changes (PROF-62a: its
-- skill, cap, recipes, the window's read, the prices) or 15 minutes pass (5 for a push route, PROF-70).
local cache = {}            -- key -> route
local results = {}          -- the last build: routes by char|prof, push routes, claims by character, the push
local building, buildDirty = nil, true

local TRAINER_READS = {'Professions.trainer'}         -- DATA-13b: a trainer's read can move who teaches what, and when
local function routeKey(char, prof, goal, opts)
    local s, max = skillOf(char, prof)
    local book = FS.ask('Professions', 'book', prof, char)
    local learned = 0
    for k, r in pairs(book or {}) do if type(k) == 'number' and type(r) == 'table' and r.learned then learned = learned + 1 end end
    local corr = {}
    for _, col in ipairs({'orange', 'yellow', 'green'}) do corr[#corr + 1] = string.format('%.2f', (R.correction(prof, col))) end
    return table.concat({char, prof, tostring(goal), tostring(s), tostring(max), learned, tostring(book and book._skill),
        tostring(FS.ask('Prices', 'stamp')), table.concat(corr, ','), FS.busSig(TRAINER_READS),          -- DATA-13b
        math.floor(now() / ((opts and opts.upfront) and R.UPFRONT_SECS or R.CACHE_SECS)),
        opts and opts.upfront and 'u' or '', opts and opts.noHouse and 'n' or '', tostring(opts and opts.stickAt or '')}, '|')
end
local function cached(world, char, prof, goal, opts)
    local k = routeKey(char, prof, goal, opts)
    if cache[k] then return cache[k] end
    local r = R.route(world, prof, char, goal, opts)
    cache[k] = r
    return r
end

-- JOURNEY-06j (11-30: "it seems like when i reload to send a debug the entire plan gets changed"): the playing
-- character's push route keeps its recipe at each point for the whole city visit, saved so a reload keeps it: the
-- first route of the visit picks, every build after takes those picks while they still give the point with every part
-- sourced (Crafting's JOURNEY-06h holds the route itself between builds).
function R.stickOf(c, prof, goal)
    if c ~= me() then return nil end
    local v = FS.ask('Errands', 'visit')
    local s = R:saved()
    s.stick = s.stick or {}
    local k = c .. '|' .. prof
    local st = s.stick[k]
    -- JOURNEY-06m (11-30): out of a city the last visit's picks hold (a trip for a pattern keeps the plan it was for)
    if not (v and v.at) then return (st and st.goal == goal) and st or nil end
    if not st or st.visit ~= v.at or st.goal ~= goal then
        st = {visit = v.at, goal = goal, picks = {}}
        s.stick[k] = st
    end
    return st
end
local function stickTo(st, r)
    if not st then return end
    for t, x in pairs(r.perAt or {}) do
        if type(t) == 'number' and x.recipe and st.picks[t] == nil then st.picks[t] = x.recipe end
    end
end

-- 11-29: a character's next push: the lowest legacy mark one of its legacy crafts is under, and every craft under it
-- ({{prof, skill}}, mark); nothing when its level cannot train to that mark yet (Forever's rank gates).
-- JOURNEY-06c: a character's next secondary push: of the secondaries it has under a legacy mark its level can train
-- to, the lowest mark first, then in his order (Cooking, Fishing, First Aid). {prof, skill, mark, order}, else nothing.
R.SECONDARY_PUSH = {'Cooking', 'Fishing', 'First Aid'}
function R.secondaryPush(char)
    local level = (FS.ask('Characters', 'char', char) or {}).level or 0
    local best
    for i, prof in ipairs(R.SECONDARY_PUSH) do
        local on = prof == 'Fishing' or (R.levels(char, prof) and R.recipes(prof)[1] ~= nil)
        local s = on and skillOf(char, prof) or nil
        if s and s < R.GOAL then
            local mark
            for _, m in ipairs(R.MARKS) do if s < m.skill then mark = m.skill; break end end
            if mark and level >= (R.MARK_RANK[mark] or 0) and (not best or mark < best.mark) then
                best = {prof = prof, skill = s, mark = mark, order = i}
            end
        end
    end
    return best
end
function R.pushCrafts(char)
    local low
    for _, prof in ipairs(LEVELED) do
        if CRAFTS[prof] and R.levels(char, prof) then
            local s = skillOf(char, prof)
            if s and s < R.GOAL and (not low or s < low) then low = s end
        end
    end
    if not low then return {}, nil end
    local mark
    for _, m in ipairs(R.MARKS) do if low < m.skill then mark = m.skill; break end end
    local level = (FS.ask('Characters', 'char', char) or {}).level or 0
    if not mark or level < (R.MARK_RANK[mark] or 0) then return {}, nil end
    local out = {}
    for _, prof in ipairs(LEVELED) do
        if CRAFTS[prof] and R.levels(char, prof) then
            local s = skillOf(char, prof)
            if s and s < mark then out[#out + 1] = {prof = prof, skill = s} end
        end
    end
    return out, mark
end

local function buildAll()
    local chars = R.playing()
    local world = {held = holdingsOf(chars), books = booksOf(chars), lessons = {}, gatherable = {}, gatherers = {},
                   bookMakers = {}, chars = chars}
    -- PROF-01c: a learned recipe of a window Forever's list does not carry (smelting: Mining's window) makes its part
    local listed = itemsIndex()
    for ck, book in pairs(world.books.entries) do
        local prof = ck:match('|(.+)$')
        for spell, e in pairs(book) do
            if type(spell) == 'number' and type(e) == 'table' and e.learned and e.item and type(e.reagents) == 'table'
                    and #e.reagents > 0 then
                local item = key(e.item)
                local dup = false
                for _, r in ipairs(listed[item] or {}) do if r.name == e.name then dup = true end end
                for _, r in ipairs(world.bookMakers[item] or {}) do if r.name == e.name then dup = true end end
                if not dup then
                    local parts = {}
                    for _, g in ipairs(e.reagents) do parts[#parts + 1] = {item = key(g.item), count = g.count or 1} end
                    world.bookMakers[item] = world.bookMakers[item] or {}
                    table.insert(world.bookMakers[item], {prof = prof, kind = 'item', id = FS.game.itemId(e.item), spell = spell,
                                                         name = e.name, parts = parts, qty = math.max(1, tonumber(e.qty) or 1)})
                end
            end
        end
    end
    for _, c in ipairs(chars) do
        for _, g in ipairs({'Herbalism', 'Mining', 'Skinning'}) do
            if (FS.ask('Characters', 'skill', g, c) or 0) > 0 then world.gatherers[g] = world.gatherers[g] or c end
        end
    end
    local out = {routes = {}, push = {}, pushBy = {}, uses = {}, at = now(), chars = chars}
    local live = {}
    for _, c in ipairs(chars) do
        for _, prof in ipairs(LEVELED) do
            if R.levels(c, prof) and R.recipes(prof)[1] then
                local s = skillOf(c, prof)
                if s and s < R.GOAL then
                    local r = cached(world, c, prof, R.GOAL)
                    out.routes[c .. '|' .. prof] = r
                    live[routeKey(c, prof, R.GOAL)] = true
                    for item, n in pairs(r.uses or {}) do out.uses[item] = (out.uses[item] or 0) + n end
                end
            end
        end
        -- PROF-70, MONEY-02b (11-29): each push craft's route to its mark by the gold it takes up front.
        -- JOURNEY-06d (11-29: "why aren't we focusing on the cheapest one to get to 150 push?", "1 yes"): a push is one
        -- profession; the character's cheapest by the same order (the gold that cannot be gathered, then the gold up
        -- front) is its push, the others wait for it whole.
        local level = (FS.ask('Characters', 'char', c) or {}).level or 0
        local pc, mark = R.pushCrafts(c)
        if #pc > 0 then
            out.pushBy[c] = {}
            for _, e in ipairs(pc) do
                local st = R.stickOf(c, e.prof, mark)                                     -- JOURNEY-06j
                local o = {upfront = true, stick = st and st.picks, stickAt = st and st.visit}
                local r = cached(world, c, e.prof, mark, o)
                live[routeKey(c, e.prof, mark, o)] = true
                stickTo(st, r)
                local cc = math.floor((r.pocketTo150 or 0) + 0.5)
                local g = math.floor((r.gatherTo150 or 0) + 0.5)
                local back = math.floor((r.backTo150 or 0) + 0.5)                         -- PROF-70b
                local p = {char = c, level = level, mark = mark, prof = e.prof, cost = cc, gather = g, back = back,
                           net = math.max(0, cc - back), hard = math.max(0, cc - g - back),
                           crafts = {{prof = e.prof, skill = e.skill, cost = cc, gather = g, back = back, route = r}}}
                out.pushBy[c][e.prof] = p
                if R.better(p, out.push[c]) then out.push[c] = p end
            end
        end
    end
    -- JOURNEY-06c (11-29: "secondaries only after primaries are all caught up, cooking first, then fishing, then first
    -- aid"): each character's next secondary push, worked out only once no primary push is left at its mark (the
    -- primaries reach each milestone first)
    out.spush = {}
    local lowest
    for _, p in pairs(out.push) do if not lowest or (p.mark or 0) < lowest then lowest = p.mark or 0 end end
    do
        for _, c in ipairs(chars) do
            local sp = R.secondaryPush(c)
            if sp and lowest and sp.mark >= lowest then sp = nil end
            if sp then
                local level = (FS.ask('Characters', 'char', c) or {}).level or 0
                local p = {char = c, level = level, mark = sp.mark, crafts = {}, secondary = sp.prof, order = sp.order,
                           cost = 0, gather = 0, hard = 0}
                if sp.prof == 'Fishing' then
                    p.fishing = {skill = sp.skill}                          -- levels by fishing: no route
                else
                    local st = R.stickOf(c, sp.prof, sp.mark)                             -- JOURNEY-06j
                    local o = {upfront = true, stick = st and st.picks, stickAt = st and st.visit}
                    local r = cached(world, c, sp.prof, sp.mark, o)
                    live[routeKey(c, sp.prof, sp.mark, o)] = true
                    stickTo(st, r)
                    local cc = math.floor((r.pocketTo150 or 0) + 0.5)
                    local g = math.floor((r.gatherTo150 or 0) + 0.5)
                    local back = math.floor((r.backTo150 or 0) + 0.5)                     -- PROF-70b
                    p.crafts[1] = {prof = sp.prof, skill = sp.skill, cost = cc, gather = g, back = back, route = r}
                    p.cost, p.gather, p.back = cc, g, back
                    p.net, p.hard = math.max(0, cc - back), math.max(0, cc - g - back)
                end
                out.spush[c] = p
            end
        end
    end
    for k in pairs(cache) do if not live[k] then cache[k] = nil end end
    out.held = world.held
    return out
end

-- The build runs as a task, in slices; asks read the last one. Changes within a second are one build; a change during a
-- build starts another once it ends.
R.SETTLE = 1
local scheduled, again = false, false
local replan = false                                -- OTHER-18: his switch asked for a build over the app's plan
local lessonAsked = false                           -- DATA-13b: a trainer's read took a lesson out of the plan
local appPlan
local function start()
    if appPlan and not replan then scheduled, again, buildDirty = false, false, false; return end   -- OTHER-18
    replan = false
    local forLesson = lessonAsked                    -- DATA-13b: this build answers a lesson taken
    lessonAsked = false
    scheduled, again = false, false
    building = coroutine.create(function()
        R.beginLookups()
        local out = buildAll()
        R.endLookups()
        return out
    end)
    -- 11-29 (the stutter): the last slice, the claims and the news (whose listeners work at once) each a frame of their own
    local phase = 'build'
    R:task(function()
        if phase == 'claims' then R.makeClaims(); phase = 'say'; return true end
        if phase == 'say' then
            R:announce('built')
            if forLesson then R:announce('lessonsChanged') end           -- DATA-13b
            if again then R.dirty('again') end
            return nil
        end
        sliceStart = FS.game.ms()
        local ok, res = coroutine.resume(building)
        if not ok then building = nil; R.endLookups(); error(res) end
        if coroutine.status(building) == 'dead' then
            building = nil
            results = res or results
            buildDirty = again
            phase = 'claims'
            R.buildCount = (R.buildCount or 0) + 1                                   -- OTHER-14q: builds this session
        end
        return true
    end, {label = 'routes'})
end
-- OTHER-18 (12-01, his lag: "the game can't handle it ... is there any other way to build this software?", then "we move
-- crafting to the app the same way", "we need to just stick to the plan unless something changes"): the routes come from
-- the desktop app, worked out from the saved file of his last /reload or logout (Data/Plans.lua, forever/squire_plans.py),
-- and the game keeps that plan until its next load: nothing he does in play builds them again here (a craft's point, a
-- loot, the bank, a trainer, a town, a level), only his own switch of who levels what (the Settings page). Without a
-- plan of the app's for this version and this account, the game plans as before.
R.REPLAN = {levelers = true, lesson = true}
-- DATA-13b: a trainer read that takes a lesson out of his plan (the trainer refuses it, or asks more skill than the plan
-- learns it at) is "something changes": the routes are built again here, the app's plan too.
function R.readTakesLesson(npc)
    npc = tonumber(npc)
    local char = me()
    if not (npc and char) then return false end
    local function teaches(list)
        for _, n in ipairs(list or {}) do if tonumber(n) == npc then return true end end
        return false
    end
    local function hit(route)
        for _, l in ipairs(type(route) == 'table' and route.learns or {}) do
            if l.how == 'trainer' and type(l.src) == 'table' and teaches(l.src.npcs) then
                local npcs, at = R.teachersNow(l.prof or route.prof, char, l.name)
                if npcs and (not teaches(npcs) or (at or 0) > (l.at or 0)) then return true end
            end
        end
        return false
    end
    for k, r in pairs(results.routes or {}) do
        if k:match('^(.*)|') == char and hit(r) then return true end
    end
    for _, set in ipairs({results.push and {results.push[char]} or {}, results.pushBy and results.pushBy[char] or {}}) do
        for _, p in pairs(set) do
            for _, e in ipairs(type(p) == 'table' and p.crafts or {}) do if hit(e.route) then return true end end
        end
    end
    return false
end
function R.takeAppPlan()
    local mine, version = me(), FS.game.version()
    for _, p in pairs(type(FS.appPlans) == 'table' and FS.appPlans or {}) do
        local c = type(p) == 'table' and p.craft
        if type(c) == 'table' and type(c.results) == 'table' and p.version == version and type(p.keys) == 'table'
                and p.keys[mine] then
            results = c.results
            if type(c.stick) == 'table' then R:saved().stick = c.stick end           -- JOURNEY-06j: the picks it made
            appPlan = {stamp = p.stamp, saved = p.saved, me = p.me}
            buildDirty = false
            return true
        end
    end
    return false
end
function R.fromApp() return appPlan end
local function taken()
    local phase = 'claims'
    R:task(function()
        if phase == 'claims' then R.makeClaims(); phase = 'say'; return true end
        R:announce('built')
        return nil
    end, {label = 'routes'})
end
function R.dirty(why)
    if why == 'lesson' then lessonAsked = true end
    if appPlan and not R.REPLAN[why] then return end            -- OTHER-18: the app's plan holds until the next load
    if appPlan then replan = true end
    buildDirty = true
    if building then again = true; return end
    if scheduled then return end
    scheduled = true
    R:after(R.SETTLE, start, 'routes')
end

------------------------------------------------------------------------------------------------------ the push
-- MONEY-02b, JOURNEY-06 (11-29, his crafting design): the next push picks itself across every playing character and
-- the six legacy crafts: the lowest mark first (every 150 push before any 225 push), then within a mark the least gold
-- that cannot be gathered or farmed instead, then the least gold up front. A character whose level cannot train to
-- its mark has no push yet (the rank gates).
function R.better(p, best)
    if not best then return true end
    if (p.mark or 0) ~= (best.mark or 0) then return (p.mark or 0) < (best.mark or 0) end
    if (p.order or 0) ~= (best.order or 0) then return (p.order or 0) < (best.order or 0) end      -- JOURNEY-06c
    if p.hard ~= best.hard then return p.hard < best.hard end
    local pn, bn = p.net or p.cost, best.net or best.cost                                    -- PROF-70b
    if pn ~= bn then return pn < bn end
    if p.cost ~= best.cost then return p.cost < best.cost end
    if p.char ~= best.char then return p.char < best.char end
    return tostring(p.prof or '') < tostring(best.prof or '')
end
function R.candidate()
    local best
    for _, p in pairs(results.push or {}) do if R.better(p, best) then best = p end end
    for _, p in pairs(results.spush or {}) do if R.better(p, best) then best = p end end     -- JOURNEY-06c
    return best
end
-- A character's push: its primary one, or its secondary one when that comes first (JOURNEY-06c). JOURNEY-06d: the
-- push under way keeps its profession until it reaches its mark (prices moving never switch it mid-way).
function R.push(char)
    local p, sp = results.push and results.push[char], results.spush and results.spush[char]
    local lock = FS.ask('Crafting', 'locked')
    local held = lock and lock.char == char and lock.prof and results.pushBy and results.pushBy[char]
    if held and held[lock.prof] then p = held[lock.prof] end
    if sp and R.better(sp, p) then return sp end
    return p
end
function R.routeOf(char, prof)
    local p = R.push(char)
    for _, e in ipairs(p and p.crafts or {}) do if e.prof == prof then return e.route end end
    return results.routes and results.routes[char .. '|' .. prof]
end

------------------------------------------------------------------------------------------- what the routes keep
-- PROF-64, PROF-01f, PROF-01h: every material a route uses to the profession's end is kept where it is held (the bank:
-- crafting materials wait there, BANK-05), never sold or destroyed; a craft of this visit takes its share out (the
-- crafter's stock, Modes/Crafting.lua). Until the first routes are worked out every trade good waits (Q-BANK-09).
local claimsBy = {}
-- PROF-64c (11-30 later, Lenna: "the tooltip has to be very very specific for what it is for, what part of the process
-- ... why the spring water why the leather, why is half of it going into the bank"): each material a route keeps says
-- which crafts of which route use it, at which skill, and where the profession stands now: "Engineering (you are 192):
-- Large Seaforium Charge 200-219". Worked out once a build, every route and push looked over once.
local purposeBy = {}
local function notePurposes()
    purposeBy = {}
    local seen = {}
    local function add(item, words)
        local k = tostring(item)
        purposeBy[k] = purposeBy[k] or {}
        if not seen[k .. words] then
            seen[k .. words] = true
            table.insert(purposeBy[k], words)
        end
    end
    local function scan(prof, route)
        if type(route) ~= 'table' then return end
        for _, seg in ipairs(route.segments or {}) do
            local words = string.format('%s (you are %s): %s %d-%d', tostring(prof), tostring(route.from or '?'),
                tostring(seg.recipe), seg.from or 0, (seg.to or 1) - 1)
            for item in pairs(seg.parts or {}) do add(item, words) end
            for item in pairs(seg.made or {}) do add(item, words) end
            for t = seg.from or 0, (seg.to or 0) - 1 do
                local pa = route.perAt and route.perAt[t]
                for item in pairs(pa and pa.raw or {}) do add(item, words) end
            end
        end
    end
    for k, r in pairs(results.routes or {}) do scan(k:match('|(.+)$') or '?', r) end
    for _, set in ipairs({results.push or {}, results.spush or {}}) do
        for _, p in pairs(set) do
            for _, e in ipairs(p.crafts or {}) do scan(e.prof, e.route) end
        end
    end
end
function R.purposes(item) return purposeBy[tostring(item)] end
local purposesOf                                   -- the build its purposes were written for
function R.makeClaims()
    claimsBy = {}
    if purposesOf ~= results then notePurposes(); purposesOf = results end           -- once a build (OTHER-18)
    local uses = {}
    for item, n in pairs(results.uses or {}) do uses[item] = n end
    for _, set in ipairs({results.push or {}, results.spush or {}}) do                    -- JOURNEY-06c: secondaries too
        for _, p in pairs(set) do
            for _, e in ipairs(p.crafts) do for item, n in pairs(e.route.uses or {}) do uses[item] = math.max(uses[item] or 0, n) end end
        end
    end
    for _, c in ipairs(results.chars or {}) do
        local list = {}
        local counts = FS.ask('Characters', 'counts', c) or {}        -- 11-29: one read a character, not one an item
        for item, n in pairs(uses) do
            local held = counts[tostring(item)] or 0
            if held > 0 then
                local ps = purposeBy[tostring(item)] or {}
                local words = #ps > 0 and table.concat(ps, '; ', 1, math.min(#ps, 3)) .. (#ps > 3 and string.format('; and %d more', #ps - 3) or '')
                    or 'its crafts'
                list[#list + 1] = {item = item, count = math.min(held, math.ceil(n - 1e-6)), where = 'bank',
                                   never = {'sell', 'destroy'},
                                   why = string.format('For %s. The routes use %d in all; kept in the bank until those crafts '
                                       .. '(PROF-64, 64c)', words, math.ceil(n - 1e-6))}
            end
        end
        claimsBy[c] = list
    end
end
-- FARM-55 (11-29: "if crafters need the items i gathered they go to the crafters first, then the auction house"): while
-- he farms, of what he holds, his own routes' share is kept (banked, PROF-64); each other crafter whose route uses an
-- item gets what it is short of (its route's use less what it holds and has on the way) by mail, the one furthest behind
-- its pace first; the rest is no route's, so it goes to the house or a vendor (Selling). {[crafter] = {[item] = n}}.
-- FARM-55a (11-29: "4. yes"): Leveling mode too; Crafting Mode has the job board for its crafter
R.CRAFTERS_FIRST = {Farming = true, Leveling = true, Party = true}
local function farming()
    return R.CRAFTERS_FIRST[FS.ask('Director', 'mode') or ''] == true and FS.ask('Crafting', 'on') ~= true   -- MODE-02
end
-- MAIL-31 (11-29: "since idlewood is the miner, stop mailing tidwell his ore, its unusable. just wait for tidwell to ask for
-- bars instead"): what a character can make something of: a reagent of a recipe it has learned, or a part of its routes'
-- own crafts (and of the parts it makes itself, in a profession it has). Ore is the miner's: the crafter asks for bars.
local usableMemo = {}
function R.usable(char)
    local stamp = tostring(results.at)
    local m = usableMemo[char or '']
    if m and m.at == stamp then return m.set end
    local set = {}
    for _, book in pairs(FS.ask('Professions', 'books', char) or {}) do
        for spell, r in pairs(type(book) == 'table' and book or {}) do
            if type(spell) == 'number' and type(r) == 'table' and r.learned and type(r.reagents) == 'table' then
                for _, g in ipairs(r.reagents) do set[key(g.item)] = true end
            end
        end
    end
    -- a part's own parts count when this character makes that part itself: a recipe it has learned (or one of its own
    -- not read yet), as Crafting's own part crafts are told (PROF-20a)
    local function knows(prof, name)
        local book = FS.ask('Professions', 'book', prof, char)
        for k, r in pairs(type(book) == 'table' and book or {}) do
            if type(k) == 'number' and type(r) == 'table' and r.name and r.name:lower() == tostring(name):lower() then
                return r.learned == true
            end
        end
        return nil
    end
    local function walk(parts, depth)
        for _, p in ipairs(parts or {}) do
            set[key(p.item)] = true
            local u = p.u
            if u and u.how == 'make' and depth < 4 and u.prof and u.recipe and (skillOf(char, u.prof) or 0) > 0 then
                local k = knows(u.prof, u.recipe)
                if k == true or (k == nil and u.own) then walk(u.partUnits, depth + 1) end
            end
        end
    end
    local function routeParts(r)
        for _, sg in ipairs(type(r) == 'table' and r.segments or {}) do
            if sg.partUnits and #sg.partUnits > 0 then walk(sg.partUnits, 0)
            else for _, p in ipairs(sg.c and sg.c.r and sg.c.r.parts or {}) do set[key(p.item)] = true end end
        end
    end
    for k, r in pairs(results.routes or {}) do
        if k:match('^(.*)|') == char then routeParts(r) end
    end
    for _, set2 in ipairs({results.pushBy and results.pushBy[char] or {}}) do
        for _, p in pairs(set2) do for _, e in ipairs(p.crafts or {}) do routeParts(e.route) end end
    end
    usableMemo[char or ''] = {at = stamp, set = set}
    return set
end
local function usesOf(char)
    local out, behind = {}, {}
    local can = R.usable(char)                                                     -- MAIL-31
    for k, r in pairs(results.routes or {}) do
        local c, prof = k:match('^(.*)|(.-)$')
        if c == char and type(r) == 'table' then
            local pc = R.pace(char, prof)
            for item, n in pairs(r.uses or {}) do
                local id = tostring(item)
                if can[id] then
                    out[id] = (out[id] or 0) + n
                    behind[id] = math.max(behind[id] or 0, pc and pc.behind or 0)
                end
            end
        end
    end
    return out, behind
end
-- What a character holds of each item, with what is on its way to it by mail or the job board. OTHER-11l (12-02, his
-- Darkshire ride: each bag change copied every other character's counts once for every item he held, ~600 copies and
-- 500 KB of throwaway a time): read once a character, `heldOf`.
local function heldOf(char)
    local out = FS.ask('Characters', 'counts', char) or {}                        -- a copy of its own
    for _, src in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(src, 'transit', char) or {}) do
            if t.item then
                local id = tostring(FS.game.itemId(t.item) or t.item)
                out[id] = (out[id] or 0) + (t.count or 0)
            end
        end
    end
    return out
end
local function heldAll(char, item) return heldOf(char)[tostring(item)] or 0 end
-- OTHER-11l: each character's route uses, once a build and skill (its pace orders who is sent first)
local usesMemo = {}
local function usesOfKept(char)
    local key = tostring(results.at) .. '|' .. tostring(FS.busSig({'Characters.profSkills', 'Characters.levelUp'}))
    local m = usesMemo[char]
    if m and m.key == key then return m.u, m.b end
    local u, b = usesOf(char)
    usesMemo[char] = {key = key, u = u, b = b}
    return u, b
end
local farmMemo = {}
function R.farmShares(char)
    char = char or me()
    local key = tostring(results.at) .. '|' .. tostring(FS.busSig({'Characters.bags', 'Characters.bank', 'Mail.transit'}))
    if farmMemo.key == key and farmMemo.char == char then return farmMemo.out end
    local mine = usesOfKept(char)
    local others = {}
    for _, c in ipairs(results.chars or {}) do
        if c ~= char then
            local u, b = usesOfKept(c)
            others[#others + 1] = {char = c, uses = u, behind = b}
        end
    end
    local heldBy = {}                                                              -- OTHER-11l: once a character
    local function holding(c, id)
        local h = heldBy[c]
        if not h then h = heldOf(c); heldBy[c] = h end
        return h[id] or 0
    end
    local counts = FS.ask('Characters', 'counts', char) or {}
    -- what Mail can send: whole unbound stacks in the bags (Q-MAIL), never what a vendor sells (MAIL-06: each buys its own)
    local stacksOf = {}
    for _, c in pairs(FS.ask('Characters', 'bags', char) or {}) do
        for _, e in pairs(type(c) == 'table' and c.items or {}) do
            if e.item and not e.bound then
                local id = tostring(FS.game.itemId(e.item) or e.item)
                stacksOf[id] = stacksOf[id] or {}
                table.insert(stacksOf[id], e.count or 1)
            end
        end
    end
    local own, send, why = {}, {}, {}
    for item, held in pairs(counts) do
        local id = tostring(item)
        if (held or 0) > 0 then
            local keep = math.min(held, math.ceil((mine[id] or 0) - 1e-6))
            if keep > 0 then own[id] = keep end
            local vendor = FS.ask('World', 'vendorsOf', FS.game.itemId(id))
            local stacks = (vendor == nil or #vendor == 0) and stacksOf[id] or {}
            table.sort(stacks, function(a, b) return a > b end)
            -- his own share first, from the bank's and then the smallest bag stacks
            local reserve = math.max(0, keep - (FS.ask('Characters', 'count', id, 'bank', char) or 0))
            local free = {}
            for i = #stacks, 1, -1 do
                if reserve > 0 then reserve = reserve - stacks[i] else table.insert(free, 1, stacks[i]) end
            end
            local order = {}
            for _, o in ipairs(others) do
                local short = math.ceil((o.uses[id] or 0) - 1e-6) - holding(o.char, id)
                if short > 0 then order[#order + 1] = {char = o.char, short = short, behind = o.behind[id] or 0} end
            end
            table.sort(order, function(a, b) if a.behind ~= b.behind then return a.behind > b.behind end return a.char < b.char end)
            local taken = {}
            for _, o in ipairs(order) do
                local give = 0
                for i, n in ipairs(free) do                                 -- whole stacks that fit, as Mail takes them
                    if not taken[i] and n <= o.short - give then taken[i] = true; give = give + n end
                end
                if give > 0 then
                    send[o.char] = send[o.char] or {}
                    send[o.char][id] = give
                    why[id] = why[id] or {}
                    table.insert(why[id], string.format('%s %d', tostring(o.char):match('^(.-)%-') or o.char, give))
                end
            end
        end
    end
    local out = {own = own, send = send, why = why}
    farmMemo = {key = key, char = char, out = out}
    return out
end
local function farmClaims(char)
    local sh = R.farmShares(char)
    local list = {}
    for id, n in pairs(sh.own) do
        list[#list + 1] = {item = id, count = n, where = 'bank', never = {'sell', 'destroy'},
                           why = 'Kept for your own crafts (PROF-64)'}
    end
    local toMail = {}
    for _, items in pairs(sh.send) do for id, n in pairs(items) do toMail[id] = (toMail[id] or 0) + n end end
    for id, n in pairs(toMail) do
        list[#list + 1] = {item = id, count = n, where = 'bags', mail = n, never = {'sell', 'bank', 'destroy'},
                           why = 'Mailed to the crafters: ' .. table.concat(sh.why[id] or {}, ', ') .. ' (FARM-55)'}
    end
    return list
end
R:answer('farmShares', function(char) return R.farmShares(char) end)
R:answer('usable', function(char, item) return R.usable(char or me())[key(item)] == true end)
-- FARM-55: while the character he plays farms, each other crafter asks by mail for what its routes still lack
R:answer('stock', function(char)
    if not results.at or not farming() or not char or char == me() then return {} end
    local sh = R.farmShares(me())
    local out = {}
    for id, n in pairs(sh.send[char] or {}) do
        out[#out + 1] = {item = id, bank = n + heldAll(char, id), get = {'mail'},
                         why = 'Its crafts use it: crafters first, then the house (FARM-55)'}
    end
    return out
end)

R:answer('claims', function(char)
    char = char or me()
    if results.at and farming() and char == me() then return farmClaims(char) end        -- FARM-55
    if results.at then return claimsBy[char] or {} end
    if R.preClaims and R.preClaims[char] and FS.fieldRest() then return R.preClaims[char] end   -- OTHER-11e (115 ms)
    local out = {}                                   -- before the first build: every trade good waits
    R.preClaims = R.preClaims or {}
    R.preClaims[char] = out
    for _, where in ipairs({'bags', 'bank'}) do
        for _, cont in pairs(FS.ask('Characters', where, char) or {}) do
            for _, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
                local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
                if it and it.classId == 7 then
                    out[#out + 1] = {item = key(e.item), where = 'bank', never = {'sell', 'destroy'},
                                     why = "A profession's material: it waits until the routes are worked out"}
                end
            end
        end
    end
    return out
end)

------------------------------------------------------------------------------------------- PROF-61 bookkeeping
-- Every craft is recorded with its colour and what Classic's rule expected at his skill; every skill message with the
-- points it stands for (PROF-61a: two or more too), the newest weighing most.
local lastCraft
R.SKILL_AFTER = 3            -- seconds after a craft its skill message still counts for it (ours)
local function weighed(m)
    return {n = (m and m.n or 0) * R.DECAY, ups = (m and m.ups or 0) * R.DECAY, expected = (m and m.expected or 0) * R.DECAY}
end
function R.noteCraft(prof, spell, colour, skill, ups, item)
    if not (colour == 'orange' or colour == 'yellow' or colour == 'green' or colour == 'grey') then return nil end
    local exp = colour == 'orange' and 1 or 0
    local fr = spell and FS.ask('Recipe data', 'recipe', spell)
    if fr and (colour == 'yellow' or colour == 'green') and skill and (fr.gr or 0) > (fr.y or 0) and (fr.y or 0) > 0 then
        exp = math.max(0, math.min(1, (fr.gr - skill) / (fr.gr - fr.y)))
    end
    exp = exp * math.max(1, tonumber(ups) or 1)
    local all = skillUps()
    all[prof] = all[prof] or {}
    local m = weighed(all[prof][colour])
    m.n, m.expected = m.n + 1, m.expected + exp
    all[prof][colour] = m
    lastCraft = {prof = prof, colour = colour, at = FS.game.now()}
    return lastCraft
end
function R.noteSkillUp(prof, rank, before)
    local n = 1
    if rank and before then n = rank - before end
    if n < 1 then n = (rank and before) and 0 or 1 end
    n = math.min(n, R.MAX_POINTS)
    if n <= 0 then return false end
    local c = lastCraft
    if not (c and c.prof == prof and FS.game.now() - c.at <= R.SKILL_AFTER) then return false end
    local m = skillUps()[prof] and skillUps()[prof][c.colour]
    if not m then return false end
    m.ups = (m.ups or 0) + n
    return true
end
R:listen('Professions.crafted', function(...) R.noteCraft(...) end)
R:listen('Professions.skillUp', function(prof, rank, before)
    if R.noteSkillUp(prof, rank, before) then R.dirty('skill') end
end)

------------------------------------------------------------------------------------------------------- asks
R:answer('route', function(char, prof) return R.routeOf(char or me(), prof) end)
R:answer('routes', function() return results.routes end)
R:answer('levels', function(char, prof) return R.levels(char or me(), prof) end)
R:answer('leveler', function(prof) return R.leveler(prof) end)
-- {[profession] = the leveler with the most skill} (PROF-02 retired: every character levels what it has)
R:answer('levelers', function()
    local out = {}
    for _, prof in ipairs(LEVELED) do out[prof] = R.leveler(prof) end
    for prof in pairs(GATHERING) do out[prof] = R.leveler(prof) end
    return out
end)
R:answer('pace', function(char, prof) return R.pace(char or me(), prof) end)
-- The route a character levels a profession on to 300 (the pace's), never the push's up-front one.
R:answer('levelRoute', function(char, prof) return results.routes and results.routes[(char or me()) .. '|' .. tostring(prof)] end)
R:answer('paceLine', function(x) return R.paceLine(x) end)
R:answer('reachAt', function(level) return R.reachAt(level) end)
R:answer('marks', function() return R.MARKS end)
R:answer('push', function(char) return R.push(char or me()) end)
R:answer('pushAll', function() return results.push end)
R:answer('pushBy', function(char) return results.pushBy and results.pushBy[char or me()] end)
R:answer('candidate', R.candidate)
R:answer('pushCrafts', function(char) return (R.pushCrafts(char or me())) end)
R:answer('built', function() return results.at ~= nil and not buildDirty end)
-- OTHER-18: what the app writes into Data/Plans.lua (forever/squire_plans.py): the last build and the picks it made
R:answer('forApp', function() return {results = results, stick = R:saved().stick} end)
R:answer('fromApp', function() return appPlan end)
R:answer('held', function(item) return results.held and results.held[key(item)] or 0 end)
R:answer('toolOnWay', function(char, item) return R.toolOnWay(char or me(), item) end)
-- Flips asks it to keep plan materials out of flips: true when any route (any character's leveled profession, the
-- push's too) uses the item.
R:answer('material', function(item)
    local k = key(item)
    if not results.at then                           -- before the first build: every trade good may be one (Q-BANK-09)
        local it = FS.ask('Item data', 'item', FS.game.itemId(item))
        return it ~= nil and it.classId == 7
    end
    if (results.uses and (results.uses[k] or 0) > 0) then return true end
    for _, set in ipairs({results.push or {}, results.spush or {}}) do
        for _, p in pairs(set) do
            for _, e in ipairs(p.crafts or {}) do if (e.route.uses and (e.route.uses[k] or 0) > 0) then return true end end
        end
    end
    return false
end)
R:answer('playing', R.playing)
R:answer('onlyGathers', R.onlyGathers)
R:answer('lessons', function(prof, char) return R.lessonsFor(prof, char or me()) end)
-- DATA-13b: (teachers at the lowest skill asked, that skill, the trainers that refused it) of a lesson for a character
R:answer('teachers', function(prof, char, name) return R.teachersNow(prof, char or me(), name) end)
R:answer('teachersOf', function(L, base) return R.teachers(L, base) end)
R:answer('recipes', function(prof) return R.recipes(prof) end)
R:answer('correction', function(prof, colour) return R.correction(prof, colour) end)
R:answer('skillUps', function() return skillUps() end)
R:answer('confirmed', function(item) return R.confirmed(item) end)
R:answer('base', function(item) return base({gatherers = {}, gatherable = {}}, item, {base = {}}) end)
-- Rogue asks it for poisons: true/false once the window that makes it was read, nil before.
R:answer('knowsRecipeFor', function(item, char)
    local made = FS.ask('Recipe data', 'madeBy', item)
    local prof = made and made[1] and made[1].prof or 'Poisons'
    return FS.ask('Professions', 'knowsRecipeFor', item, char, prof)
end)
-- Tailoring asks it (BAG-12, 13): ArthasForever2's carried list of a character's learned recipes of a profession,
-- {[spell] = true}, for a window ForeverSquire has not read yet (as booksOf uses it); nothing when none was carried.
R:answer('carriedRecipes', function(char, prof)
    local cr = (R:saved().recipesKnown or {})[char]
    local list = type(cr) == 'table' and type(cr.v) == 'table' and cr.v[prof] or nil
    return type(list) == 'table' and list or nil
end)
R:answer('debug', function()
    local out = {built = results.at, dirty = buildDirty, building = building ~= nil, off = offs(), routes = {},
                 push = {}, fromApp = appPlan}                                                   -- OTHER-18
    for k, r in pairs(results.routes or {}) do
        local last = r.segments[#r.segments]
        out.routes[k] = string.format('%s -> %s: %d stretches, %dc net, %d blockers', tostring(r.from),
            tostring(last and last.to or r.from), #r.segments, math.floor(r.gold or 0), #(r.blockers or {}))
    end
    for c, p in pairs(results.push or {}) do
        local others = {}
        for prof, q in pairs(results.pushBy and results.pushBy[c] or {}) do
            if prof ~= p.prof then others[#others + 1] = string.format('%s %dc (%dc back)', prof, q.cost, q.back or 0) end
        end
        table.sort(others)
        out.push[c] = string.format('%s: %dc up front, %dc back (%dc could be gathered)%s', tostring(p.prof), p.cost,
            p.back or 0, p.gather,
            #others > 0 and ('; waiting: ' .. table.concat(others, ', ')) or '')
    end
    for c, p in pairs(results.spush or {}) do                                                      -- JOURNEY-06c
        out.push[c] = string.format('%s %d to %d: %dc up front', tostring(p.secondary), (p.crafts[1] or p.fishing or {}).skill or 0,
                                    p.mark or 0, p.cost or 0)
    end
    local cand = R.candidate()
    out.candidate = cand and cand.char
    out.stick = {}                                                                                 -- JOURNEY-06j
    for k, st in pairs(R:saved().stick or {}) do
        local n, first, last = 0, nil, nil
        for t in pairs(st.picks or {}) do
            n = n + 1
            if not first or t < first then first = t end
            if not last or t > last then last = t end
        end
        out.stick[k] = string.format('visit %s, to %s: %d picks (%s to %s)', tostring(st.visit), tostring(st.goal), n,
            tostring(first), tostring(last))
        -- OTHER-14q (11-30 later: Lenna's gizmos and leather, the report could not say what the route had picked): the
        -- picks as runs of skill, "170-174 Explosive Sheep"
        local runs, from, prev, name = {}, nil, nil, nil
        for t = first or 0, last or -1 do
            local r = st.picks and st.picks[t]
            if r ~= name or (prev and t ~= prev + 1) then
                if name then runs[#runs + 1] = string.format('%d-%d %s', from, prev, tostring(name)) end
                from, name = t, r
            end
            prev = t
        end
        if name then runs[#runs + 1] = string.format('%d-%d %s', from, prev, tostring(name)) end
        out.picks = out.picks or {}
        out.picks[k] = runs
    end
    -- OTHER-14q: what the routes keep, by item: "Whirring Bronze Gizmo 4"
    out.uses = {}
    local uses = {}
    for item, n in pairs(results.uses or {}) do uses[item] = n end
    for _, set in ipairs({results.push or {}, results.spush or {}}) do
        for _, p in pairs(set) do
            for _, e in ipairs(p.crafts or {}) do for item, n in pairs(e.route.uses or {}) do uses[item] = math.max(uses[item] or 0, n) end end
        end
    end
    for item, n in pairs(uses) do
        out.uses[#out.uses + 1] = string.format('%s %d', tostring(FS.ask('Item data', 'name', FS.game.itemId(item)) or item),
            math.ceil(n - 1e-6))
    end
    table.sort(out.uses)
    out.builds = R.buildCount
    return out
end)

------------------------------------------------------------------------------------------------------ events
R.def.init = function(m)
    local b = m:imported()                     -- ArthasForever2's skill-ups, bands, refusals and learned recipes, once
    local s = m:saved()
    if b then
        s.skillUps = b.skillUps and b.skillUps.account and b.skillUps.account.v or s.skillUps
        s.recipesKnown = b.recipesKnown or s.recipesKnown
        s.carried = {bands = b.bands, trainerRefused = b.trainerRefused}
    end
    -- PROF-02 (retired 11-29: every character levels every profession it has): ArthasForever2's one-leveler switches
    -- are carried once for the record only; they no longer decide anything
    if not s.levelersFrom then
        local db = FS.saved.db and FS.saved.db()
        local set = db and type(db.imported) == 'table' and db.imported.Settings and db.imported.Settings.settings
        local acct = set and set.account and set.account.v
        if type(acct) == 'table' then
            for prof, char in pairs(type(acct.levelers) == 'table' and acct.levelers or {}) do
                if CRAFTS[prof] or SECONDARY[prof] then levelers()[prof] = char end
            end
            if acct.cook then levelers().Cooking = acct.cook end

            s.levelersFrom = 'ArthasForever2'
        end
    end
end

R:listen('Core.ready', function()
    syncSettings()
    if not appPlan and R.takeAppPlan() then taken() else R.dirty('ready') end             -- OTHER-18
end)
R:listen('Core.settingChanged', function() R.forgetLeveler() end)                     -- OTHER-11ab: a resting switch
R:listen('Core.settingChanged', function(name, k, value)
    if name ~= R.name or syncing then return end
    for _, prof in ipairs(LEVELED) do
        if settingKey(prof) == k and (value == true) ~= R.levels(me(), prof) then
            R.setLeveler(prof, me(), value == true)
            syncSettings()
        end
    end
end)
-- The Settings page's switch of another character (prof, char, on): that character's own switch, kept with it.
R:listen('Settings.leveler', function(prof, char, on)
    if not (prof and char) then return end
    R.setLeveler(prof, char, on == true)
    if char == me() then syncSettings() else FS.setSettingOf(R.name, settingKey(prof), on == true, char) end
end)
for _, e in ipairs({'Characters.profSkills', 'Professions.read', 'Characters.levelUp', 'Characters.bank', 'Characters.spells',
                    'Professions.trainer', 'Bought.changed', 'Travel.town'}) do   -- JOURNEY-06k, JOURNEY-06j (a visit's picks)
    R:listen(e, function() R.dirty(e) end)
end
R:listen('Professions.trainer', function(npc) if R.readTakesLesson(npc) then R.dirty('lesson') end end)   -- DATA-13b
-- The held counts move the claims, not the routes: those are worked out again only when their key moves.
R:listen('Characters.bags', function()  -- 11-29: only a crafting item moved builds the routes again (not every loot)
    -- OTHER-18: with the app's plan the routes hold; what is kept of a crafting item follows the bags at once (PROF-64)
    if appPlan then if FS.bagsTouched(FS.bagsIs.crafting) then R.makeClaims() end; return end
    if FS.bagsTouched(FS.bagsIs.crafting) then FS.calm(R, 'bags', function() R.dirty('bags') end) end   -- 11-30
end)
R:listen('Characters.bank', function() if appPlan then R.makeClaims() end end)     -- OTHER-18: the bank's counts too
R:listen('Gear.kept', function() R.dirty('gear') end)          -- PROF-11: the gear's parts (the Gear worker's hook)

------------------------------------------------------------------------------------ what the routes want farmed
-- (The Farming chain's, squire/spec/farming.md.) FARM-19, MONEY-22, the-150-push's "buy then farm" and
-- gathering-asks-must-be-doable: `farmWants (char)`, the materials the crafter's routes need now that gathering or
-- farming brings: {{item, count, why}}. Only the character in Crafting Mode crafts (JOURNEY-06), so only its routes are
-- needed now: its push routes to 150, else the routes it levels. "Now" is each route's next 2 stretches from the skill
-- it has (the push's own horizon, his 11-21 "the next 2 steps past the gold ask farming"); Farming keeps each ask to an
-- hour of its quickest way (FARM-17), so nothing asks for days. A part the route gets by our own gathering (no house or
-- vendor price under it, PROF-63) is gathered in full for every route using it: Farming sums the asks (FARM-19). For the
-- push the path plans on the whole account's spare gold (the reserves kept): once it stops covering a stretch's house
-- parts, that stretch and the next ask those parts farmed (MONEY-22, MONEY-24's whole stretches). What the crafter holds
-- and has on its way comes off; what the others hold beyond their own wants Farming takes off (FARM-20).
R.FARM_STRETCHES = 2
R.PACE_STRETCHES = 1         -- 11-29: a pace catch-up's gathering is this visit's stretch (ours)
R.FARM_KEEP = 10             -- seconds an answer stands between builds (the gold walk reads the purses, ours)
local farmMemo = {}
local function ownHeld(char, item)
    local n = FS.ask('Characters', 'count', item, nil, char) or 0
    for _, src in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(src, 'transit', char) or {}) do
            if t.item and key(t.item) == item then n = n + (t.count or 0) end
        end
    end
    return n
end
local function accountSpare()
    local n = 0
    for _, c in ipairs(results.chars or {}) do
        local money = c == me() and FS.game.money() or ((FS.ask('Characters', 'char', c) or {}).money or 0)
        n = n + math.max(0, money - (FS.ask('Gold', 'reserveOf', c) or 0))
    end
    return n
end
-- Where the next n stretches of a route from skill s end (cut at its goal).
local function stretchesTo(route, s, goal, n)
    local to, k = s, 0
    for _, sg in ipairs(route.segments or {}) do
        if sg.to > s and sg.from < goal then
            k = k + 1
            to = math.min(goal, sg.to)
            if k >= n then break end
        end
    end
    return to
end
-- 11-29, his crafting design: in Crafting mode the account's push (any character he plays gathers for it); in
-- Leveling mode each character's own pace needs, sized to the catch-up of this visit (gathering-asks-must-be-doable).
function R.farmWants(char)
    char = char or me()
    local asker = char
    if not results.at then return {} end
    local on = FS.ask('Crafting', 'on') == true
    local whose = on and FS.ask('Crafting', 'crafter') or char
    if on and not whose then return {} end
    if farmMemo.at == results.at and farmMemo.char == asker and farmMemo.whose == whose and now() - farmMemo.t < R.FARM_KEEP then
        return farmMemo.list
    end
    local list = {}
    local push = on and R.push(whose) or nil
    if on then
        for _, e in ipairs(push and push.crafts or {}) do list[#list + 1] = {prof = e.prof, route = e.route, goal = push.mark or R.TO} end
    else
        for _, prof in ipairs(LEVELED) do
            local r = results.routes and results.routes[whose .. '|' .. prof]
            local pc = r and not r.gathering and R.pace(whose, prof)
            if pc and pc.behind > 0 then list[#list + 1] = {prof = prof, route = r, goal = pc.target, pace = true} end
        end
    end
    char = whose                              -- what it holds counts, its routes' asks
    for _, p in ipairs(list) do p.skill = skillOf(char, p.prof) or p.route.from or 0 end
    table.sort(list, function(a, b) if a.skill ~= b.skill then return a.skill < b.skill end return a.prof < b.prof end)
    local spare = push and accountSpare() or nil
    local acct, own = {}, {}                 -- what the account holds (the gold walk) and the crafter (the asks), used up
    local function take(pool, item, n, start)
        local a = pool[item]
        if a == nil then a = start(item); pool[item] = a end
        local use = math.min(a, n)
        pool[item] = a - use
        return n - use
    end
    local want, why = {}, {}
    local function ask(item, n, words)
        want[item] = (want[item] or 0) + n
        why[item] = why[item] or words
    end
    for _, p in ipairs(list) do
        local route, s, goal = p.route, p.skill, p.goal
        local made = {}                       -- what the route makes itself is never farmed
        for _, sg in ipairs(route.segments or {}) do
            if sg.c and sg.c.r and sg.c.r.kind == 'item' then made[tostring(sg.c.r.id)] = true end
        end
        -- the pace's catch-up asks for one stretch, this visit's (PROF-07, gathering-asks-must-be-doable)
        local gatherTo = stretchesTo(route, s, goal, p.pace and R.PACE_STRETCHES or R.FARM_STRETCHES)
        local lead = p.pace and 'behind the legacy pace, ' or ''
        local pastTo
        local early, past = {}, {}            -- a house part's shortfall before the gold runs out, and in the 2 past it
        for t = s, goal - 1 do
            local e = route.perAt and route.perAt[t]
            if not (e and e.raw) then break end
            if t >= gatherTo and (not spare or (pastTo and t >= pastTo)) then break end
            local cost, short = 0, {}
            for item, n in pairs(e.raw) do
                local src = route.sources and route.sources[item]
                if src and not made[item] then
                    local need = n * (e.crafts or 0)
                    local left = take(acct, item, need, function(x) return results.held and results.held[x] or 0 end)
                    if (src.how == 'house' or src.how == 'vendor') and left > 0 then cost = cost + left * (src.cost or 0) end
                    short[item] = {how = src.how, n = take(own, item, need, function(x) return ownHeld(char, x) end)}
                end
            end
            if spare and not pastTo then
                if cost > spare then pastTo = stretchesTo(route, t, goal, R.FARM_STRETCHES); spare = 0
                else spare = spare - cost end
            end
            for item, x in pairs(short) do
                if x.n > 0 then
                    if x.how == 'gather' and t < gatherTo then
                        ask(item, x.n, string.format('%s%s %d to %d: gathered, our own is its cheapest source (FARM-19)', lead, p.prof, s, gatherTo))
                    elseif x.how == 'held' and t < gatherTo then         -- no house, vendor or node of ours: farmed
                        ask(item, x.n, string.format('%s%s %d to %d: nothing sells it, so it is farmed (MONEY-22)', lead, p.prof, s, gatherTo))
                    elseif x.how == 'house' then
                        if not pastTo then early[item] = (early[item] or 0) + x.n
                        elseif t < pastTo then past[item] = (past[item] or 0) + x.n end
                    end
                end
            end
        end
        -- FARM-19: a part farmed past the gold is gathered in full, from the skill now on: none of it bought
        for item, n in pairs(past) do
            ask(item, n + (early[item] or 0), string.format("%s %d to %d: past the account's gold, gathered or farmed in full "
                .. '(MONEY-22, FARM-19)', p.prof, s, pastTo))
        end
    end
    local out = {}
    for item, n in pairs(want) do
        local c = math.ceil(n - 1e-6)
        if c > 0 then out[#out + 1] = {item = item, count = c, why = why[item]} end
    end
    table.sort(out, function(a, b) return a.item < b.item end)
    farmMemo = {at = results.at, char = asker, whose = char, t = now(), list = out}
    return out
end
R:answer('farmWants', function(char) return R.farmWants(char) end)
-- Said only when the crafter's asks change (a build follows every change of the bags).
local farmSig
local function farmChanged()
    farmMemo = {}
    local cr = FS.ask('Crafting', 'crafter')
    local t = {tostring(cr)}
    for _, w in ipairs(R.farmWants(me())) do t[#t + 1] = w.item .. ':' .. w.count end
    local sig = table.concat(t, ',')
    if sig == farmSig then return end
    farmSig = sig
    R:announce('farmWants')
end
R:listen('Craft routes.built', farmChanged)
R:listen('Crafting.changed', farmChanged)
