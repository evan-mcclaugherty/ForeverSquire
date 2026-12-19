-- Skill: the skills the companion levels (RULES.md SKILL-01): class training, pet training and riding
-- are Rules/Train.lua's; the crafts and Cooking are Rules/Prof.lua's; the gathering skills and Fishing's
-- pace are Rules/Gather.lua's (PROF-04b); here are Poisons (SKILL-04), First Aid (SKILL-06), the fishing
-- tournament (SKILL-08) and Lockpicking (SKILL-11), and every skill's place against its line, for the
-- best version of the level (SKILL-02). Weapon skills are not tracked.
-- Poisons and First Aid are levelled like a craft: wants for the parts and a `craft` reminder, the
-- cheapest point first (PROF-01, PROF-15), never a green recipe (PROF-14), sized to what is needed now
-- (PROF-07), whole makes the gold covers (MONEY-24's rule).
local _, NS = ...
local U, K = NS.U, NS.Know
local S = {}
NS.Skill = S

-- The realm clock and the calendar's holidays (Q-OTHER-11), for the tournament: {offset (seconds the
-- realm clock runs ahead of the server's), events = {{title, start, finish}}}, account-wide.
NS.Store.KINDS.calendar = '"account"'

S.CHANCE = {orange = 1, yellow = 0.75}      -- PROF-17 (ours, adjustable); green never for skill (PROF-14)
S.BATCH = 20                -- PROF-07: at most 20 makes a visit for a skill (ours, adjustable)
S.NO_PRICE = 50000          -- PROF-19: a part with no price counts as 5g a unit
-- SKILL-04: the Poisons lessons at the rogue trainer, {level, Poisons skill, name} (VMaNGOS 1.12
-- npc_trainer; Q-CRAFT-21). Kept ahead of those due within 2 levels (ours).
S.POISON_AHEAD = 2
S.POISON_LESSONS = {
    {20, 1, 'Crippling Poison'}, {24, 100, 'Mind-numbing Poison'}, {28, 120, 'Instant Poison II'},
    {30, 130, 'Deadly Poison'}, {32, 140, 'Wound Poison'}, {34, 150, 'Blinding Powder'},
    {36, 160, 'Instant Poison III'}, {38, 170, 'Deadly Poison II'}, {38, 170, 'Mind-numbing Poison II'},
    {40, 180, 'Wound Poison II'}, {44, 200, 'Instant Poison IV'}, {46, 210, 'Deadly Poison III'},
    {48, 220, 'Wound Poison III'}, {50, 230, 'Crippling Poison II'}, {52, 240, 'Instant Poison V'},
    {52, 240, 'Mind-numbing Poison III'}, {54, 250, 'Deadly Poison IV'}, {56, 260, 'Wound Poison IV'},
    {60, 280, 'Instant Poison VI'},
}
S.LOCK_BEHIND = 10          -- SKILL-11: more than 10 under the cap
-- SKILL-11b: the Lockpicking its boxes need at a spot of his list, {lowest, highest}, where it is not its row's start
-- (11-20 research: the client's Lock table, Forever's own build, with VMaNGOS's box-to-lock links). A box gives no
-- skill from 100 over its need (VMaNGOS's grey point; 2007 live-server reports land on it).
S.LOCK_BOXES = {['Lake Everstill'] = {70, 70}, ['Zoram Strand'] = {70, 110}, ['Durnholde Keep'] = {70, 110},
    ['the Slag Pit'] = {200, 225}, ['Blackrock Depths'] = {250, 250}, ["Tyr's Hand"] = {250, 250}}
S.LOCK_GREY = 100
-- 11-20 (his notes): on Forever the Slag Pit's upper Dented Footlockers give skill to 275, not 325
S.LOCK_STOP = {['the Slag Pit'] = 275}
-- SKILL-11c (11-20: "i'm wondering if we only train when we are high enough level to open the next level locked boxes?
-- like as soon as we can open the next level of lockboxes then i'm told to go level my lockpicking and where to go";
-- "1. yes. 2. no."): what he picks locks for, by the skill it needs: the mobs' lockboxes and the dungeons' doors (his
-- lists of 11-20, the doors verified)
S.LOCK_TARGETS = {
    {25, 'Heavy Bronze Lockboxes'}, {70, 'Iron Lockboxes'}, {125, 'Strong Iron Lockboxes'},
    {150, "Gnomeregan's Back Workshop Door"},
    {175, "Steel Lockboxes and Scarlet Monastery's Armory and Cathedral doors"},
    {225, 'Reinforced Steel, Mithril, Thorium and Eternium Lockboxes'},
    {250, "Blackrock Depths' Garrison, Prison and Mechanism"},
    {280, "Scholomance's Front Gate"},
    {300, "Stratholme's Service Entrance Gates and Dire Maul's doors"},
}

-- The target his level allows (the highest at or under 5 x level) and the next one: {skill, what, level}.
function S.lockTarget(level)
    local cap = math.min(300, 5 * (level or 1))
    local due, nxt
    for _, t in ipairs(S.LOCK_TARGETS) do
        if t[1] <= cap then due = t elseif not nxt then nxt = t end
    end
    local function wrap(t) return t and {skill = t[1], what = t[2], level = math.ceil(t[1] / 5)} or nil end
    return wrap(due), wrap(nxt)
end
-- SKILL-08: the Stranglethorn Fishing Extravaganza (Classic: Sundays 2 to 4 pm realm time, Q-OTHER-11):
-- 40 Speckled Tastyfish to Riggle Bassbait in Booty Bay; 150 Fishing; lures. Prep rows from 3 days
-- before, "be on the coast" within 6 h (times ours).
S.TOURNEY = {
    title = 'fishing extravaganza', wday = 0, hour = 14, hours = 2, skill = 150, fish = 40,
    prep = 3 * 86400, coast = 6 * 3600,
    lures = {'6533', '6532', '6530', '6529'},   -- Aquadynamic Fish Attractor, Bright Baubles, Nightcrawlers, Shiny Bauble
    lureCount = 12,                             -- one a 10 minutes for the 2 hours (ours, adjustable)
    -- SKILL-08c (11-22: "please add draught of waterwalking to the fishing competition list needed for it, have it ready
    -- for the fishing tournament, need 10 total topped off"): Draught of Water Walking (8827, the client's), 10 in the bags
    draught = '8827', draughts = 10,
    place = {name = 'Booty Bay', zone = 'Stranglethorn Vale', map = 1434, x = 0.268, y = 0.765},
}

---------------------------------------------------------------------------------------------------
-- Levelling by making (Poisons, First Aid).

-- What a part costs to buy a unit: a vendor without a limit, else the house's usual price; nil when
-- neither (never bought on a guess).
function S.buyPrice(ctx, item)
    return ctx:vendorBuyPrice(item) or ctx:usual(item)
end

-- PROF-15: a part held counts at what it would fetch; one to buy at its price; no price, 5g (PROF-19).
function S.partCost(ctx, item)
    if ctx:held(item) > 0 then
        return (ctx.heldWorth and ctx:heldWorth(item, 1)) or ctx:vendorPrice(item)
    end
    return S.buyPrice(ctx, item) or S.NO_PRICE
end

-- PROF-01, PROF-14, PROF-15, PROF-31: the cheapest point among the recipes a profession's window says
-- are learned and still orange or yellow. nil when the window was never read (FACTS principle 3).
function S.cheapestPoint(ctx, prof)
    local rec = ctx:mine('recipes')
    local book = rec and rec[prof]
    if type(book) ~= 'table' then return nil end
    local best
    for spell, r in U.spairs(book) do
        local chance = type(r) == 'table' and r.learned and S.CHANCE[r.diff or '']
        if chance and r.item and type(r.reagents) == 'table' and #r.reagents > 0 then
            local cost = 0
            for _, p in ipairs(r.reagents) do cost = cost + S.partCost(ctx, tostring(p.item)) * (p.count or 1) end
            local per = cost / chance
            if not best or per < best.per or (per == best.per and tostring(spell) < tostring(best.spell)) then
                best = {spell = spell, r = r, per = per, chance = chance}
            end
        end
    end
    return best
end

-- Whole makes the bags, bank and gold cover, up to `crafts` (MONEY-24's rule: whole crafts only).
function S.affordable(ctx, r, crafts)
    local spare = NS.Money and NS.Money.spare(ctx) or ctx:money()
    local n = 0
    while n < crafts do
        local cost = 0
        for _, p in ipairs(r.reagents) do
            local item, each = tostring(p.item), p.count or 1
            local short = math.min(each, (n + 1) * each - ctx:held(item))
            if short > 0 then
                local price = S.buyPrice(ctx, item)
                if not price then return n end
                cost = cost + short * price
            end
        end
        if cost > 0 and cost > spare then return n end
        spare = spare - cost
        n = n + 1
    end
    return n
end

-- Plan the makes for `points` of a skill: the parts as wants (in the bags in a town, BANK-11) and a
-- craft reminder. Returns the makes planned.
function S.levelBy(ctx, prof, points, why)
    local pick = S.cheapestPoint(ctx, prof)
    if not pick or points <= 0 then return 0 end
    local crafts = math.min(S.BATCH, math.ceil(points / pick.chance))
    crafts = S.affordable(ctx, pick.r, crafts)
    if crafts <= 0 then return 0 end
    local where = ctx:inTown() and 'bags' or 'any'
    local name = pick.r.name or ctx:name(pick.r.item)
    local parts = {}
    for _, p in ipairs(pick.r.reagents) do
        local item, n = tostring(p.item), (p.count or 1) * crafts
        parts[#parts + 1] = {item = item, count = n}
        ctx:want{item = item, count = n, where = where, tier = 'prof', profession = prof,
            why = string.format('For %d %s: %s', crafts, name, why)}
    end
    ctx:remind{id = 'skill-' .. prof, kind = 'craft', text = 'Make ' .. crafts .. ' ' .. name, item = tostring(pick.r.item),
        count = crafts, spell = pick.spell, profession = prof, parts = parts, tier = 'prof', why = why}
    return crafts
end

-- A vendor for a want of these rules: the cheapest unlimited seller seen, else the guide's.
local function vendorOffer(ctx, w)
    for _, item in ipairs(w.items) do
        for _, s in ipairs(ctx:sellers(item)) do
            if not s.limited and s.price then
                ctx:offer{kind = 'vendor', npc = s.npc, item = item, count = w.unmet, cost = math.ceil(s.price * w.unmet),
                    why = 'Sold by ' .. tostring(s.name or 'a vendor')}
                return
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- SKILL-04: Poisons is raised by making, kept ahead of the trainer's lessons due within 2 levels,
-- never past the cap, at the least gold a point. From level 20, once learned (SKILL-05).
function S.poisonTarget(level, max)
    local need, lesson = 0, nil
    for _, l in ipairs(S.POISON_LESSONS) do
        if l[1] <= level + S.POISON_AHEAD and l[2] > need then need, lesson = l[2], l end
    end
    return math.min(need, max or need), lesson
end

NS.Rules.add{id = 'SKILL-04', title = 'Poisons kept ahead of the lessons',
    wants = function(ctx)
        if ctx:class() ~= 'ROGUE' then return end
        local rank, max = ctx:skill('Poisons')
        if not rank or rank <= 0 then return end
        local target, lesson = S.poisonTarget(ctx:level(), max)
        if rank >= target or not lesson then return end
        S.levelBy(ctx, 'Poisons', target - rank, string.format('Poisons %d of %d, for %s at level %d', rank, target,
            lesson[3], lesson[1]))
    end,
    source = function(ctx, w) if w.rule == 'SKILL-04' then vendorOffer(ctx, w) end end,
}

-- SKILL-06 (PROF-03, PROF-04): First Aid is levelled on a character switched on for it, on the pace
-- line, from the house's cloth like a craft. Not switched on (or not yet set): nothing. When the craft
-- plan (Rules/Prof.lua) levels First Aid as one of its secondaries, it is the craft plan's: one plan a
-- profession, never two rows for one skill.
NS.Rules.add{id = 'SKILL-06', title = 'First Aid on the pace',
    wants = function(ctx)
        if NS.Prof and NS.Prof.CRAFTED and NS.Prof.CRAFTED['First Aid'] then return end
        if ctx:setting('firstAid') ~= true then return end
        local rank, max = ctx:skill('First Aid')
        if not rank or rank <= 0 then return end
        local line = NS.Gather and NS.Gather.line(ctx:level()) or 6 * ctx:level()
        local target = math.min(line, max or line)
        if rank >= target then return end
        -- PROF-04c: the pace is named as such, never a legacy mark
        S.levelBy(ctx, 'First Aid', target - rank, string.format('First Aid %d; the pace at level %d is %d', rank,
            ctx:level(), line))
    end,
    source = function(ctx, w) if w.rule == 'SKILL-06' then vendorOffer(ctx, w) end end,
}

-- SKILL-11 (built with SKILL-01): Lockpicking keeps up with its cap (5 x level). More than 10 under it,
-- a quiet line names the place for its skill, from his list (Data/NodeData.lua). The cheap lockboxes
-- at the house are the house page's (step E).
function S.lockPlace(ctx, rank)
    local side = ({Alliance = 'A', Horde = 'H'})[ctx:me().faction or '']
    for _, p in ipairs(ctx:ref('guide.nodes', 'lockpicking') or {}) do
        if rank >= p[1] and rank < p[2] and (not p[3] or p[3] == side) then return p[4], p end
    end
end

-- The capitals' continents (NodeData's bands leave the cities out).
S.CITY_CONTINENT = {['Stormwind City'] = 'EK', Ironforge = 'EK', Undercity = 'EK', Darnassus = 'K', Orgrimmar = 'K',
    ['Thunder Bluff'] = 'K'}

-- SKILL-11a (11-18: "why didn't it tell me where to go or at what level i can go?"): his list's spots for the
-- skill, each {name, zone, map, x, y, level (the zone's band, else its own), band = {lo, hi}}; the one on the
-- character's continent first.
function S.lockSpots(ctx, row)
    local zones = ctx:ref('guide.nodes', 'zones') or {}
    local here = ctx:where().zone
    local cont = here and (zones[here] and zones[here][3] or S.CITY_CONTINENT[here])
    local out = {}
    for i, s in ipairs(row and row[5] or {}) do
        local z = zones[s[2]]
        local need = S.LOCK_BOXES[s[1]] or {row[1], row[1]}                      -- SKILL-11b
        out[#out + 1] = {name = s[1], zone = s[2], map = s[3] or nil, x = s[4] or nil, y = s[5] or nil,
            level = s[6] or (z and z[1]) or nil, own = s[6] and true or nil,          -- its own level, else the zone's
            band = z and {z[1], z[2]} or nil, cont = z and z[3] or nil, i = i, low = need[1], high = need[2]}
    end
    if cont then
        -- his continent's first, his list's order kept within each (table.sort is not stable: the index decides)
        table.sort(out, function(a, b)
            local ca, cb = a.cont == cont, b.cont == cont
            if ca ~= cb then return ca end
            return a.i < b.i
        end)
    end
    return out
end

local function spotName(s)
    return s.name == s.zone and s.name or (s.name .. ', ' .. s.zone)
end

-- SKILL-11b (11-20, Bumblewit, level 26, Lockpicking 130 in Lake Everstill: "say something like 'up to lockpicking 150'
-- ... based NOT on levels based on the max lockpicking skill i can get from that area"; "the earlier i can get OUT of
-- here the better and move on to the next lockpicking site"; "you CANNOT go past 5X your level"): of the row's spots
-- on his continent, the one whose best boxes he can open (the highest need under his skill), else the first. It is
-- picked "up to N": the cap (5 x level), the row's end (his list's next place), its boxes' grey point, or the skill
-- at which a better spot of the row opens (its best boxes' need), whichever comes first. {spot, n, why}.
function S.lockStop(ctx, rank, row, spots, cap, capWhy)
    local home = spots[1] and spots[1].cont
    local best
    for _, s in ipairs(spots) do
        if s.cont == home and s.high <= rank and (not best or s.high > best.high) then best = s end
    end
    best = best or spots[1]
    if not best then return nil end
    local n, why = cap, capWhy or string.format('your cap at level %d (5 more a level)', ctx:level())
    local function less(v, w) if v < n then n, why = v, w end end
    less(math.min(300, S.LOCK_STOP[best.name] or (best.high + S.LOCK_GREY)), 'where its boxes stop giving skill')
    for _, s in ipairs(spots) do
        if s.cont == home and s.high > best.high and s.high > rank then
            less(s.high, string.format("where %s's boxes (%d) open: more skill a pick", s.name, s.high))
        end
    end
    if row and row[2] and row[2] < 300 then less(row[2], 'where the next place on your list starts') end
    return {spot = best, n = n, why = why}
end

NS.Rules.add{id = 'SKILL-11', title = 'Lockpicking for what it opens',
    wants = function(ctx)
        if ctx:class() ~= 'ROGUE' then return end
        local rank = ctx:skill('Lockpicking')
        if not rank or rank <= 0 then return end                                 -- Pick Lock not learned yet
        local level = ctx:level()
        local cap = math.min(300, 5 * level)
        -- SKILL-11c: only when his level allows a target his skill has not reached: no line between targets, none ahead
        local due, nxt = S.lockTarget(level)
        local goal = due and rank < due.skill and due or nil
        local nextText = nxt and string.format(' Next: %d at level %d for %s.', nxt.skill, nxt.level, nxt.what) or ''
        local place, row = S.lockPlace(ctx, math.min(rank, 299))
        local spots = S.lockSpots(ctx, row)
        local here = ctx:where().zone
        local atSpot = false
        for _, s in ipairs(spots) do if s.zone == here then atSpot = true end end
        if not goal then
            -- SKILL-11b: at a spot of his list, picking there gives him nothing he needs now: it says to stop
            if atSpot and nxt then
                ctx:remind{id = 'lockpicking', kind = 'remind', where = 'field', tier = 'prof',
                    text = string.format('Lockpicking done for now: next %d at level %d', nxt.skill, nxt.level),
                    why = string.format('Lockpicking %d opens everything your level allows (%s at %d).%s%s', rank,
                        due and due.what or 'nothing yet', due and due.skill or 0, nextText,
                        rank >= cap and string.format(' It cannot go past 5 x your level: %d at level %d.', cap, level) or '')}
            end
            return
        end
        if not atSpot and ctx:inTown() then return end                         -- a line out in the world
        local stop = S.lockStop(ctx, rank, row, spots, goal.skill, string.format('%s (%d)', goal.what, goal.skill))
        -- SKILL-11a: the row names the spot (and the level it opens at), the arrow points there, the why
        -- gives every spot of his list with its map position and its zone's levels
        local text, at = string.format('Lockpicking to %d', goal.skill), nil
        local best = stop and stop.spot
        if best then
            if best.level and level < best.level then
                text = string.format('Lockpicking to %d: %s from level %d', goal.skill, best.name, best.level)
            else
                text = stop.n >= goal.skill and string.format('Lockpicking to %d at %s', goal.skill, spotName(best))
                    or string.format('Lockpicking to %d: %s up to %d', goal.skill, spotName(best), stop.n)
                if best.map and best.x then
                    at = {map = best.map, x = best.x / 100, y = best.y / 100, zone = best.zone, name = best.name}
                end
            end
        end
        local lines = {}
        for _, s in ipairs(spots) do
            local pos = s.x and string.format(' (%d, %d)', math.floor(s.x + 0.5), math.floor(s.y + 0.5)) or ''
            local lv = (s.own and string.format('from level %d', s.level))
                or (s.band and string.format('a level %d-%d zone', s.band[1], s.band[2])) or nil
            lines[#lines + 1] = spotName(s) .. pos .. (lv and (', ' .. lv) or '')
        end
        ctx:remind{id = 'lockpicking', kind = 'remind', where = 'field', tier = 'prof', text = text, place = at,
            why = string.format('For %s: Lockpicking %d of %d.%s%s%s%s', goal.what, rank, goal.skill,
                stop and string.format(' Up to %d at %s: %s.', stop.n, stop.spot.name, stop.why) or '',
                place and (' ' .. place .. '.') or '', #lines > 0 and (' ' .. table.concat(lines, '; ') .. '.') or '', nextText)}
    end}

-- SKILL-08: the fishing tournament, for the one fisherman (SKILL-07). The next one's start and end:
-- the calendar's own window when it was read, else Sunday 2 to 4 pm realm time (Q-OTHER-11).
function S.tourney(ctx)
    local now = ctx.now or 0
    local cal = ctx:fact('calendar', 'account')
    local best
    for _, e in ipairs(cal and cal.events or {}) do
        if tostring(e.title or ''):lower():find(S.TOURNEY.title, 1, true) and (e.finish or 0) > now
                and (not best or e.start < best[1]) then
            best = {e.start, e.finish}
        end
    end
    if best then return best[1], best[2] end
    local off = cal and cal.offset or 0
    local day = math.floor((now + off) / 86400)
    local sunday = day - (day + 4) % 7                   -- 1970-01-01 was a Thursday
    for k = 0, 1 do
        local s = (sunday + 7 * k + S.TOURNEY.wday) * 86400 + S.TOURNEY.hour * 3600 - off
        if s + S.TOURNEY.hours * 3600 > now then return s, s + S.TOURNEY.hours * 3600 end
    end
end

local function inText(secs)
    if secs >= 86400 then return 'in ' .. math.floor(secs / 86400 + 0.5) .. ' days' end
    if secs >= 3600 then return 'in ' .. math.floor(secs / 3600 + 0.5) .. ' h' end
    return 'in ' .. math.max(1, math.floor(secs / 60 + 0.5)) .. ' min'
end

NS.Rules.add{id = 'SKILL-08', title = 'The fishing tournament',
    wants = function(ctx)
        if ctx:setting('fisherman') ~= ctx.char then return end
        local start, finish = S.tourney(ctx)
        if not start then return end
        local now, T = ctx.now, S.TOURNEY
        -- SKILL-08c: between tournaments the draughts held (up to 10) are kept, never sold, for the next one
        local held = ctx:held(T.draught)
        if (start - now > T.prep or now >= finish) and held > 0 then
            ctx:keep{item = T.draught, count = math.min(held, T.draughts), where = 'any', tier = 'prof',
                why = 'Draught of Water Walking for the next fishing tournament: ' .. T.draughts .. ' kept'}
        end
        if start - now > T.prep or now >= finish then return end
        -- SKILL-08c: 10 in the bags from the prep rows on, through the tournament, topped off as they are used
        ctx:want{item = T.draught, count = T.draughts, where = 'bags', tier = 'prof',
            why = 'Draught of Water Walking for the fishing tournament: ' .. T.draughts .. ', topped off'}
        local rank = ctx:skill('Fishing') or 0
        local when = now >= start and 'on now' or inText(start - now)
        local goal = string.format('Catch %d Speckled Tastyfish on the coast and hand them to Riggle Bassbait in Booty Bay',
            T.fish)
        if now >= start then
            -- SKILL-08b: the Speckled Tastyfish caught so far, by name (Game/Field.lua shouts at 40)
            local caught = 0
            for _, h in ipairs(ctx:stacks('bags')) do
                if ctx:name(h.item) == 'Speckled Tastyfish' then caught = caught + (h.count or 1) end
            end
            ctx:remind{id = 'tourney', kind = 'remind', where = 'field', tier = 'prof', place = T.place,
                text = string.format('Fishing tournament: %d of %d Tastyfish', caught, T.fish),
                why = goal .. '; it ends ' .. inText(finish - now) .. '.'}
            return
        end
        if rank < T.skill then
            ctx:remind{id = 'tourney-skill', kind = 'remind', tier = 'prof',
                text = 'Fishing to ' .. T.skill .. ' for the tournament',
                why = string.format('The fishing tournament is %s and needs %d Fishing; you have %d.', when, T.skill, rank)}
        end
        ctx:want{items = T.lures, count = T.lureCount, where = 'bags', tier = 'prof',
            why = 'Lures for the fishing tournament (' .. when .. ')'}
        if start - now <= T.coast then
            ctx:remind{id = 'tourney-coast', kind = 'remind', where = 'field', tier = 'prof', place = T.place,
                text = 'Be on the Stranglethorn coast', why = 'The fishing tournament starts ' .. when .. '. ' .. goal .. '.'}
        else
            ctx:remind{id = 'tourney-prep', kind = 'remind', tier = 'prof',
                text = 'Fishing tournament ' .. when, why = goal .. '. Go to Booty Bay, Stranglethorn Vale.'}
        end
    end,
    source = function(ctx, w) if w.rule == 'SKILL-08' then vendorOffer(ctx, w) end end,
}

---------------------------------------------------------------------------------------------------
-- SKILL-02: every levelled skill against its line for the level: the best version of the level
-- (step F's check reads this). {{skill, rank, max, target, behind}}, the furthest behind first.
function S.levels(ctx)
    local out = {}
    local level = ctx:level()
    local G = NS.Gather
    local function add(skill, target)
        local rank, max = ctx:skill(skill)
        if not rank or rank <= 0 then return end
        out[#out + 1] = {skill = skill, rank = rank, max = max, target = target, behind = math.max(0, target - rank)}
    end
    local line = G and G.line(level) or 6 * level
    for _, prof in ipairs({'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring'}) do
        if ctx:leveler(prof) == ctx.char then add(prof, line) end
    end
    for _, prof in ipairs({'Herbalism', 'Mining', 'Skinning'}) do
        if ctx:leveler(prof) == ctx.char then add(prof, G and G.target(level) or line) end
    end
    if ctx:setting('cook') == ctx.char then add('Cooking', line) end
    if ctx:setting('fisherman') == ctx.char then add('Fishing', line) end
    if ctx:setting('firstAid') == true then add('First Aid', line) end
    if ctx:class() == 'ROGUE' then
        local rank, max = ctx:skill('Poisons')
        if rank then add('Poisons', (S.poisonTarget(level, max))) end
        add('Lockpicking', math.min(300, 5 * level))
    end
    table.sort(out, function(a, b)
        if a.behind ~= b.behind then return a.behind > b.behind end
        return a.skill < b.skill
    end)
    return out
end
