-- Gather: gathering as a source, the pace's reach, and the gathering skills (RULES.md PROF-04a,
-- PROF-04b, FARM-17..23, FIELD-04; MONEY-22 and MONEY-23 for what is gathered or made when gold is short).
--   * A short want of something a node or a beast's skin gives gets a `gather` source (cost 0, its
--     minutes estimated), only from nodes in zones the gatherer's level reaches that its skill can
--     gather (PROF-04a, Data/NodeData.lua: his roadmap of 11-16), never green or "Scarce" while the
--     house has a price (FARM-18), only what buying cannot cover (MONEY-22), never what another
--     character holds (FARM-20), at most an hour of it (FARM-17), the same answer for every want of an
--     item (FARM-19).
--   * Who gathers: the character that wants it when it can; else a gatherer (only gathering
--     professions, FARM-22); else any character with the profession (FARM-23). Another's gathering
--     costs the stamp that brings it.
--   * Each gathering profession's leveler gets a quiet field line when it falls behind the pace or the
--     zones, naming the nearest nodes that still give skill; never a trip (PROF-04b, FARM-21). The
--     next rank's gold is saved ahead (FARM-21).
--   * Supplies (food, potions, bandages) are made from what the bags hold when buying them is past
--     the gold (MONEY-23).
--   * G.errands puts the gathering rows in their place: out in the world ahead of the town errands but
--     never ahead of a stop at his feet (FIELD-04), in a town after the town's work (CITY-16).
local _, NS = ...
local U, K = NS.U, NS.Know
local G = {}
NS.Gather = G

G.SKILL_OF = {herb = 'Herbalism', mine = 'Mining', skin = 'Skinning'}
G.KIND_OF = {Herbalism = 'herb', Mining = 'mine', Skinning = 'skin'}
G.GATHERING = {Herbalism = true, Mining = true, Skinning = true}
-- Primary professions (two a character); a character whose only ones gather is a gatherer (FARM-22).
G.PRIMARY = {Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Leatherworking = true,
    Tailoring = true, Jewelcrafting = true, Herbalism = true, Mining = true, Skinning = true}
G.YIELD = {herb = 2, mine = 1.5, skin = 1}            -- units a node or a skin gives when it gives the item (ours)
G.NODE_MINUTES = {herb = 1.5, mine = 1.5, skin = 1}   -- a node found, or a beast killed and skinned (ours)
G.DOABLE_MINUTES = 60      -- FARM-17: one gather ask is at most an hour (ours, adjustable)
G.GREY_AFTER = 100         -- a node gives no skill from its skill + 100 (Classic)
-- FARM-32b (11-21, his table: "Peacebloom 1 ... turns grey 100", Silverleaf and Copper Vein the same, every other node at
-- its skill + 100; Idlewood at Herbalism 100 still shown Peacebloom): a node of skill 1 counts its colours from 0.
function G.colourBase(skill)
    skill = tonumber(skill) or 1
    return skill <= 1 and 0 or skill
end
G.CAP = 300
G.ZONES_NAMED = 2          -- zones a row's tooltip names
G.SIDE = {Alliance = 'A', Horde = 'H'}
G.VERB = {herb = 'Pick', mine = 'Mine', skin = 'Skin'}
-- FARM-21: the rank lessons by the cap they lift (Q-CRAFT-25: skill 50 at level 10, 125 at 20, 200 at 35).
G.RANKS = {[75] = {'Journeyman', 50, 10}, [150] = {'Expert', 125, 20}, [225] = {'Artisan', 200, 35}}
G.SAVE_LEVELS = 2          -- MONEY-09: savings due within 2 levels are held as gold

---------------------------------------------------------------------------------------------------
-- The pace.

-- PROF-04's line: 150 at 25, 225 at 45, 300 at 60, straight between (6 a level before 25). The crafts'
-- own (Rules/Prof.lua) when it is loaded, so there is one line.
function G.line(level)
    if NS.Prof and NS.Prof.line then return NS.Prof.line(level) end
    level = math.max(1, math.min(60, tonumber(level) or 1))
    if level <= 25 then return 6 * level end
    if level <= 45 then return math.floor(150 + (level - 25) * 75 / 20 + 0.5) end
    return math.floor(225 + (level - 45) * 5 + 0.5)
end

-- What a gathering skill should be at: on PROF-04's line and ahead of the zones, 5 x (level + 2)
-- (FARM-21), whichever is higher; never past 300.
function G.target(level)
    return math.min(G.CAP, math.max(G.line(level), 5 * ((tonumber(level) or 1) + 2)))
end

---------------------------------------------------------------------------------------------------
-- The node data (Data/NodeData.lua, the guide.nodes reference).

local indexes = setmetatable({}, {__mode = 'k'})

-- {zones, nodes, byItem = {[item key] = {{zone, kind, name, skill, top, spawns, chance}, ...}}}.
function G.data(ctx)
    local zones = ctx:ref('guide.nodes', 'zones') or {}
    local nodes = ctx:ref('guide.nodes', 'nodes') or {}
    local idx = indexes[nodes]
    if not idx then
        idx = {}
        for zone, rows in pairs(nodes) do
            for _, r in ipairs(rows) do
                local gives = r[8] or {}
                for i = 1, #gives, 2 do
                    local k = tostring(gives[i])
                    local list = idx[k]
                    if not list then list = {}; idx[k] = list end
                    list[#list + 1] = {zone = zone, kind = r[1], name = r[2], skill = r[3], top = r[4] or r[3],
                        spawns = r[5] or 0, x = r[6], y = r[7], chance = gives[i + 1] or 100}
                end
            end
        end
        for _, list in pairs(idx) do
            table.sort(list, function(a, b)
                if a.zone ~= b.zone then return a.zone < b.zone end
                return a.name < b.name
            end)
        end
        indexes[nodes] = idx
    end
    return {zones = zones, nodes = nodes, byItem = idx}
end

-- Whether a node or skin gives this item at all.
function G.isNodeItem(ctx, item)
    return G.data(ctx).byItem[tostring(U.itemId(item) or item)] ~= nil
end

-- A character's level, side, skills and zone, from its facts.
local function whoIs(ctx, char)
    local id = ctx:fact('identity', char) or {}
    local where = ctx:fact('where', char) or {}
    return {char = char, level = id.level or 1, side = G.SIDE[id.faction or ''], skills = ctx:fact('skills', char) or {},
        zone = where.zone}
end

local function rankOf(who, prof)
    local s = who.skills[prof]
    if s and (s.rank or 0) > 0 then return s.rank, s.max or 0 end
    return nil
end

-- PROF-04a: a zone is in reach when his roadmap's band starts at or below the character's level, and
-- it is not the other faction's home zone (as the farm spots never are; an unknown side keeps out of both).
function G.inReach(zone, who)
    if not zone then return false end
    if (zone[1] or 99) > who.level then return false end
    if zone[4] and zone[4] ~= who.side then return false end
    return true
end

-- Nearest first, without a position (rules have none): the zone he is in, then his continent, then
-- the band nearest his level, then (bySkill) the node needing the most skill, then the most spawns.
local function nearest(list, zones, who, bySkill)
    local here = who.zone and zones[who.zone]
    local cont = here and here[3]
    table.sort(list, function(a, b)
        local ha, hb = a.zone == who.zone, b.zone == who.zone
        if ha ~= hb then return ha end
        local za, zb = zones[a.zone] or {}, zones[b.zone] or {}
        if cont then
            local ca, cb = za[3] == cont, zb[3] == cont
            if ca ~= cb then return ca end
        end
        if (za[1] or 0) ~= (zb[1] or 0) then return (za[1] or 0) > (zb[1] or 0) end
        if bySkill and (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        if (a.spawns or 0) ~= (b.spawns or 0) then return (a.spawns or 0) > (b.spawns or 0) end
        if a.zone ~= b.zone then return a.zone < b.zone end
        return a.name < b.name
    end)
    return list
end
G.nearest = nearest

-- PROF-72: leveling mode, for the account (Rules/Push.lua's Push.leveling reads the same switch).
function G.leveling(ctx)
    return NS.Push and NS.Push.levelingOf and NS.Push.levelingOf(ctx.view, ctx.char) or false      -- PROF-72a
end

-- FARM-32c (11-21, asked whether a gather ask should skip a node grey for the gatherer and buy instead: "when not in
-- leveling mode yes"): out of leveling mode a herb or ore node that gives the gatherer no skill (FARM-32b: grey at its
-- skill + 100, skill-1 nodes at 100) is no place to gather; the material is bought instead (the house, or it waits for
-- the gold). In leveling mode (PROF-72) every node on the way is gathered, grey or not. Skinning is unchanged (his
-- table was herbs and ore).
G.GREY_SKIPPED = {herb = true, mine = true}
function G.greyFor(rank, e)
    return G.GREY_SKIPPED[e.kind] and rank >= G.colourBase(e.skill or 1) + G.GREY_AFTER or false
end

-- Where a character can gather an item now (PROF-04a): nodes in its zones that its skill gathers,
-- nearest first; out of leveling mode never one grey for it (FARM-32c) unless `all` (what it could pick at all).
function G.places(ctx, char, item, all)
    local d = G.data(ctx)
    local who = whoIs(ctx, char)
    local skipGrey = not all and not G.leveling(ctx)
    local out = {}
    for _, e in ipairs(d.byItem[tostring(U.itemId(item) or item)] or {}) do
        local rank = rankOf(who, G.SKILL_OF[e.kind])
        if rank and rank >= (e.skill or 1) and G.inReach(d.zones[e.zone], who)
                and not (skipGrey and G.greyFor(rank, e)) then
            out[#out + 1] = e
        end
    end
    return nearest(out, d.zones, who)
end

-- "Copper Vein in Elwynn Forest and Dun Morogh (Mining 1)".
function G.describe(places)
    local e = places[1]
    if not e then return nil end
    local zones, seen = {}, {}
    for _, p in ipairs(places) do
        if p.name == e.name and not seen[p.zone] and #zones < G.ZONES_NAMED then seen[p.zone] = true; zones[#zones + 1] = p.zone end
    end
    local what = e.kind == 'skin' and ('Skin beasts for ' .. e.name) or e.name
    return string.format('%s in %s (%s %d)', what, table.concat(zones, ' and '), G.SKILL_OF[e.kind], e.skill or 1)
end

---------------------------------------------------------------------------------------------------
-- Who gathers (FARM-22, FARM-23).

local function planned(ctx)
    local out = {}
    for _, c in ipairs(ctx:keys('identity')) do
        local s = ctx:fact('settings', c)
        if not (s and s.resting) then out[#out + 1] = c end         -- MAIL-30: a resting one is asked nothing
    end
    return out
end
G.planned = planned

-- FARM-22: a character whose professions are only gathering ones (at least one). Its gathering skill
-- rises by gathering, never by crafting (smelting is Mining's craft: Rules/Prof.lua asks this).
function G.isGatherer(view, char)
    local skills = view:get('skills', char)
    if not skills then return false end
    local any = false
    for name, s in pairs(skills) do
        if G.PRIMARY[name] and type(s) == 'table' and (s.rank or 0) > 0 then
            if not G.GATHERING[name] then return false end
            any = true
        end
    end
    return any
end

-- Who gathers this want's item, and where: the character that wants it when it can (each character
-- is self-sufficient, mail only when it wins: REDESIGN round 2); else the gatherers when any has the
-- profession (FARM-22, FARM-23); else every character that has it shares the ask, the highest skill
-- first. Returns char, places.
function G.gatherer(ctx, item)
    local own = G.places(ctx, ctx.char, item)
    if #own > 0 then return ctx.char, own end
    local d = G.data(ctx)
    local profs = {}
    for _, e in ipairs(d.byItem[tostring(U.itemId(item) or item)] or {}) do profs[G.SKILL_OF[e.kind]] = true end
    local gatherers, others = {}, {}
    for _, c in ipairs(planned(ctx)) do
        if c ~= ctx.char then
            local who = whoIs(ctx, c)
            local has = false
            for p in pairs(profs) do if rankOf(who, p) then has = true end end
            if has then
                if G.isGatherer(ctx.view, c) then gatherers[#gatherers + 1] = c else others[#others + 1] = c end
            end
        end
    end
    local pool = #gatherers > 0 and gatherers or others
    local best, bestPlaces, bestRank
    for _, c in ipairs(pool) do
        local places = G.places(ctx, c, item)
        if #places > 0 then
            local r = rankOf(whoIs(ctx, c), G.SKILL_OF[places[1].kind]) or 0
            if not best or r > bestRank or (r == bestRank and c < best) then best, bestPlaces, bestRank = c, places, r end
        end
    end
    return best, bestPlaces
end

---------------------------------------------------------------------------------------------------
-- Gold (MONEY-22, MONEY-23): what buying can cover.

-- The gold this want may spend: the planner's own budget when it gives one; else the purse, less the
-- floor below ready-to-fight (MONEY-18, MONEY-19). The planner spends in money-list order, so this
-- is the most there can be.
function G.budget(ctx, w)
    if ctx.out and ctx.out.budget then return ctx.out.budget(w.char, w.tier) or 0 end
    local M = NS.Money
    if not M then return ctx:money() end
    return w.tier == 'fight' and M.purse(ctx) or M.spare(ctx)
end

-- How many of n the house or a vendor can supply within the gold: the cheapest unit first.
function G.buyable(ctx, w, item, n)
    if w and w.noBuy then return 0 end          -- MONEY-24: a craft the gold cannot cover gathers its parts
    local unit, most
    local HR = NS.HouseRules
    local noHouse = w and (w.rule == 'FIGHT-03' or w.rule == 'FIGHT-04' or w.noHouse)   -- FIGHT-03b, FIGHT-04c
    local o = not noHouse and HR and HR.buyOffer and HR.buyOffer(ctx, item, n)
    if o and (o.count or 0) > 0 then unit, most = o.cost / o.count, o.count end
    local v = ctx:vendorBuyPrice(item)
    if v and (not unit or v <= unit) then unit, most = v, n end
    if not unit then return 0 end
    if unit <= 0 then return math.min(n, most) end
    return math.max(0, math.min(n, most, math.floor(G.budget(ctx, w) / unit)))
end

-- FARM-20: what the other planned characters hold of it, unbound, in their bags, bank or mailbox: it
-- comes by mail and is not gathered (the planner's mail source takes what is spare).
function G.othersHold(ctx, item)
    local n = 0
    for _, c in ipairs(planned(ctx)) do
        if c ~= ctx.char then
            for _, h in ipairs(ctx.out.holdingsOf(c)) do
                if h.item == item and not h.bound and (h.place == 'bags' or h.place == 'bank' or h.place == 'mail') then
                    n = n + h.count
                end
            end
        end
    end
    return n
end

-- FARM-18: green or "Scarce" (Q-ITEM-14) is bought, never farmed, while the house has any price.
function G.buyOnly(ctx, item)
    local info = ctx:info(item)
    if not info then return true end                               -- Q-ITEM-02: decide nothing
    if (info.quality or 0) < K.QUALITY.uncommon and not ctx:flags(item).scarce then return false end
    if ctx:usual(item) then return true end
    return ctx.houseCheck and ctx:houseCheck(item) ~= nil or false
end

-- One answer per plan for each character's item (FARM-19), and the like.
local memos = setmetatable({}, {__mode = 'k'})
local function memo(ctx)
    local m = memos[ctx.view]
    if not m then m = {}; memos[ctx.view] = m end
    return m
end

-- The gather offer for a short want of an item, or nil.
function G.offer(ctx, w, item)
    if w.unmet <= 0 or not ctx:info(item) or not G.isNodeItem(ctx, item) then return nil end
    for _, s in ipairs(w.sources or {}) do if s.kind == 'gather' then return nil end end   -- one ask a want
    if G.buyOnly(ctx, item) then return nil end                                         -- FARM-18
    local m = memo(ctx)
    local key = 'gather|' .. ctx.char .. '|' .. item
    if m[key] == false then return nil end            -- FARM-19: bought for one want, so for every one
    local who, places = G.gatherer(ctx, item)
    if not who then m[key] = false; return nil end
    local n = w.unmet - G.othersHold(ctx, item)                                          -- FARM-20
    -- MONEY-22: the house while the gold is there; once an item is gathered for one want it is
    -- gathered for all (FARM-19), so only the first want of it asks the purse. A craft's part the
    -- craft plan already found the gold short for (noBuy, MONEY-24) is gathered whole.
    if m[key] == nil and not w.noBuy then n = n - G.buyable(ctx, w, item, n) end
    if n <= 0 then
        if m[key] == nil then m[key] = false end
        return nil
    end
    m[key] = true
    -- FARM-17: doable now: no more than an hour of it.
    local e = places[1]
    local per = math.max(0.05, (e.chance or 100) / 100 * (G.YIELD[e.kind] or 1))
    local each = G.NODE_MINUTES[e.kind] or 1.5
    local most = math.max(1, math.floor(G.DOABLE_MINUTES / each * per))
    n = math.min(n, most)
    local by = who ~= ctx.char and who or nil
    return {kind = 'gather', item = item, count = n, cost = by and NS.Planner.STAMP or 0,
        minutes = math.ceil(n / per * each), from = by, zone = e.zone,
        why = (by and (NS.Planner.short(by) .. ' gathers it: ') or '') .. G.describe(places)}
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- FARM-17 (with FARM-18, FARM-19, FARM-20, FARM-22, FARM-23, PROF-04a, MONEY-22): a short want of a
-- gathered material gets the gathering that buying, the mail and the gold leave to it.
NS.Rules.add{id = 'FARM-17', title = 'Gathered, an hour at most',
    source = function(ctx, w)
        if w.unmet <= 0 then return end
        for _, item in ipairs(w.items) do
            local o = G.offer(ctx, w, item)
            if o then ctx:offer(o); return end
        end
    end}

-- The nodes of one kind that still give a skill of `rank` in a character's reach, nearest first.
function G.skillNodes(ctx, who, kind, rank)
    local d = G.data(ctx)
    local out = {}
    for zone, rows in pairs(d.nodes) do
        if G.inReach(d.zones[zone], who) then
            for _, r in ipairs(rows) do
                if r[1] == kind and (r[3] or 1) <= rank and rank < G.colourBase(r[4] or r[3] or 1) + G.GREY_AFTER then
                    out[#out + 1] = {zone = zone, kind = kind, name = r[2], skill = r[3], top = r[4], spawns = r[5]}
                end
            end
        end
    end
    return nearest(out, d.zones, who, true)
end

-- The trainers who teach a profession, of this character's side (guide.trainers: {profession, lessons}).
function G.trainers(ctx, prof)
    local side = G.SIDE[ctx:me().faction or '']
    local out, lessons = {}, nil
    for npc, t in U.spairs(ctx.view:refAll('guide.trainers')) do
        if type(t) == 'table' and t[1] == prof then
            local n = ctx:ref('guide.npcs', npc)
            if n and (not side or tostring(n[2]):find(side, 1, true)) then
                out[#out + 1] = npc
                lessons = lessons or (t[2] and ctx:ref('guide.lessons', t[2]))
            end
        end
    end
    return out, lessons
end

-- FARM-21: the next rank's lesson for a cap: {name, cost, skill, level}, from the guide's lessons.
function G.nextRank(ctx, prof, max)
    local r = G.RANKS[max]
    if not r then return nil end
    local npcs, lessons = G.trainers(ctx, prof)
    local out = {name = r[1] .. ' ' .. prof, skill = r[2], level = r[3], npcs = npcs}
    for _, l in ipairs(lessons or {}) do
        if type(l) == 'table' and tostring(l[1]):find('^' .. r[1]) and (l[5] or 0) == 0 then
            out.name, out.cost = l[1], l[2]
            if (l[3] or 0) > 0 then out.skill = l[3] end
            if (l[4] or 0) > 0 then out.level = l[4] end
        end
    end
    -- DATA-09a (11-23, the whole-process review): the trainers seen teaching it and the price they asked come before
    -- the guide's (DATA-13), as for the crafts' ranks
    local RC = NS.Recipes
    if RC and RC.lessons then
        local ok, idx = NS.Planner.protect(RC.lessons, ctx, prof)       -- OTHER-14: it pauses inside
        local L = ok and type(idx) == 'table' and idx.byName and idx.byName[tostring(out.name):lower()] or nil
        if L then
            if type(L.npcs) == 'table' and #L.npcs > 0 then out.npcs = L.npcs end
            if L.live and L.cost then out.cost = L.cost end
        end
    end
    return out
end

-- PROF-04b, FARM-21: each gathering profession's leveler (PROF-03: only the character switched on
-- for it) keeps up with the pace and the zones. Behind: one quiet line out in the world with the gap
-- and the nearest nodes that still give skill, never a trip and never the big button. Under a cap of
-- 300: the next rank is trained once its skill, level and gold are there (MONEY-20), its gold saved ahead.
NS.Rules.add{id = 'PROF-04b', title = 'Gathering keeps up with the pace',
    wants = function(ctx)
        local who = whoIs(ctx, ctx.char)
        for _, prof in ipairs({'Herbalism', 'Mining', 'Skinning'}) do
            local rank, max = rankOf(who, prof)
            -- PROF-02a: every character leveling it keeps up and trains its ranks, not only the first named
            if rank and NS.Prof and NS.Prof.levels(ctx.view, ctx.char, prof) then
                local target = G.target(who.level)
                local kind = G.KIND_OF[prof]
                if rank < target and rank < (max or 0) and not ctx:inTown() then          -- out in the world
                    local nodes = G.skillNodes(ctx, who, kind, rank)
                    local e = nodes[1]
                    local what = e and (kind == 'skin' and ('in ' .. e.zone) or e.name) or prof
                    -- PROF-04c: the words name the pace, never a legacy mark
                    local why = string.format('%s %d; the pace at level %d is %d.', prof, rank, who.level, target)
                    if e then why = why .. ' ' .. G.describe(nodes) .. ' still gives skill.'
                    else why = why .. ' No node in your zones gives skill yet.' end
                    ctx:remind{id = 'pace-' .. prof, kind = 'remind', where = 'field', tier = 'prof', profession = prof,
                        text = string.format('%s %s: %d behind', G.VERB[kind], what, target - rank), why = why}
                end
                -- FARM-21: the next rank (cap under 300): trained once its skill and level are there; its
                -- gold saved from when the pace brings both within 2 levels (MONEY-09)
                if (max or 0) > 0 and max < G.CAP then
                    local nr = G.nextRank(ctx, prof, max)
                    if nr and (nr.cost or 0) > 0 then
                        local later = who.level + G.SAVE_LEVELS
                        local due = rank >= nr.skill and who.level >= nr.level
                        local soon = (rank >= nr.skill or G.target(later) >= nr.skill) and later >= nr.level
                        local paid = (NS.Money and NS.Money.spare(ctx) or ctx:money()) >= nr.cost
                        local why = string.format('%s %d of %d: %s lifts the cap (%s, at %s %d and level %d)', prof, rank,
                            max, nr.name, U.money(nr.cost), prof, nr.skill, nr.level)
                        if due then
                            -- the trainer's row, waiting for the gold while it is short (TRAIN-02's way)
                            ctx:remind{id = 'rank-' .. prof, kind = 'train', tier = 'training', cost = nr.cost,
                                profession = prof, lesson = nr.name, waiting = (not paid) or nil,
                                place = #nr.npcs > 0 and {kind = 'trainer', npcs = nr.npcs} or nil,
                                -- DATA-09a: no trainer known for it: greyed, never a "here" row holding the button
                                grey = #nr.npcs == 0 and ('No trainer of ' .. nr.name .. ' known yet') or nil,
                                text = paid and ('Train ' .. nr.name) or ('Save for ' .. nr.name), trainText = 'Train ' .. nr.name,
                                why = why}
                        elseif soon then
                            -- FARM-21a (11-20: "it was stuck on saving for journeyman. that's not a todo or an action"): a
                            -- rank not due yet is gold held, greyed, never a row to do (MONEY-09's save row)
                            local held = rank < nr.skill and string.format('Held for %s %d', prof, nr.skill)
                                or string.format('Held for level %d', nr.level)
                            ctx:remind{id = 'rank-' .. prof, kind = 'save', tier = 'training', cost = nr.cost,
                                profession = prof, lesson = nr.name, text = 'Save for ' .. nr.name, grey = held, why = why}
                        end
                    end
                end
            end
        end
    end}

-- The same for Fishing (PROF-04b): time only, so behind the line it is the "Go fish" lane on Make
-- Money (step E's page) with the best water for its skill: the zone in reach whose water needs the
-- most Fishing it has. {rank, target, gap, zone, need} for the fisherman, or nil.
function G.fishing(ctx)
    local fisher = ctx:setting('fisherman')
    if fisher ~= ctx.char then return nil end
    local who = whoIs(ctx, ctx.char)
    local rank = rankOf(who, 'Fishing')
    if not rank then return nil end
    local target = G.line(who.level)
    local waters = ctx:ref('guide.nodes', 'fishing') or {}
    local zones = ctx:ref('guide.nodes', 'zones') or {}
    -- the most demanding water it lands every catch in; else the easiest in reach
    local fits, low
    for zone, need in U.spairs(waters) do
        if G.inReach(zones[zone], who) then
            if need <= rank and (not fits or need > fits.need) then fits = {zone = zone, need = need} end
            if not low or need < low.need then low = {zone = zone, need = need} end
        end
    end
    local best = fits or low or {}
    return {rank = rank, target = target, gap = math.max(0, target - rank), zone = best.zone, need = best.need}
end

---------------------------------------------------------------------------------------------------
-- MONEY-23: supplies made, not bought, when buying them is past the gold.

G.SUPPLY_RULES = {['FIGHT-03'] = true, ['FIGHT-04'] = true, ['FIGHT-05'] = true, ['FIGHT-07'] = true}
G.MAKE_SECONDS = 3         -- a supply is a few seconds' cast (ours)

-- A learned recipe of this character that makes the item: {prof, spell, r}, or nil.
-- OTHER-14 (11-27, his stutter report: plan pieces of 36-48 ms in PROF-70a, FIGHT-04, AH-56, AH-61; replayed on his
-- saved data, the time went to the same lookups asked thousands of times a build): the books read once a plan and character, the first
-- recipe in their order for each item it makes.
local recipeIndex = setmetatable({}, {__mode = 'k'})
function G.recipeFor(ctx, item)
    local byView = recipeIndex[ctx.view]
    if not byView then byView = {}; recipeIndex[ctx.view] = byView end
    local idx = byView[ctx.char]
    if not idx then
        idx = {}
        local rec = ctx:mine('recipes')
        for prof, list in U.spairs(type(rec) == 'table' and rec or {}) do
            NS.Planner.deepTick()                               -- OTHER-14 (11-27): a pause a book
            if type(list) == 'table' then
                for spell, r in U.spairs(list) do
                    if type(r) == 'table' and r.learned and r.item and r.reagents then
                        local k = tostring(r.item)
                        if not idx[k] then idx[k] = {prof = prof, spell = spell, r = r} end
                    end
                end
            end
        end
        byView[ctx.char] = idx
    end
    return idx[tostring(item)]
end

NS.Rules.add{id = 'MONEY-23', title = 'Supplies made when gold is short',
    source = function(ctx, w)
        if w.unmet <= 0 or not G.SUPPLY_RULES[w.rule] then return end
        for _, item in ipairs(w.items) do
            local m = G.recipeFor(ctx, item)
            if m then
                local per = math.max(1, m.r.qty or 1)
                local crafts = math.ceil(w.unmet / per)
                -- only what the bags already hold the parts for: a make done where he stands
                for _, p in ipairs(m.r.reagents) do
                    crafts = math.min(crafts, math.floor(ctx:held(tostring(p.item), 'bags') / math.max(1, p.count or 1)))
                end
                if crafts > 0 then
                    local n = math.min(w.unmet, crafts * per)
                    n = n - G.buyable(ctx, w, item, n)                     -- buying wins while the gold is there
                    if n > 0 then
                        ctx:offer{kind = 'craft', item = item, count = n, cost = 0,
                            minutes = math.ceil(math.ceil(n / per) * G.MAKE_SECONDS / 60),
                            why = 'Made in your ' .. tostring(m.prof) .. ' window: the gold is short'}
                        return
                    end
                end
            end
        end
    end}

---------------------------------------------------------------------------------------------------
-- The gathering rows (FIELD-04, CITY-16; FARM-22). Core/Errands.lua calls this on a built list, before
-- its rows are made: E.build ... `if NS.Gather and NS.Gather.errands then NS.Gather.errands(out, plan,
-- view, char) end` just before `E.rows(out, view)`.

local function itemName(view, item)
    local id = U.itemId(item)
    local info = id and view:get('iteminfo', tostring(id))
    return info and info.name or U.itemName(item)
end

function G.errands(out, plan, view, char)
    local field = {key = 'field', kind = 'here', name = 'Out gathering', steps = {}, dist = 0}
    -- this character's own gathering moves to the field stop; another's gathering for it is not its
    -- work (the materials come by mail)
    for _, st in ipairs(out.stops) do
        local keep = {}
        for _, s in ipairs(st.steps) do
            if s.kind == 'gather' then
                if not s.from then field.steps[#field.steps + 1] = s end
            else
                keep[#keep + 1] = s
            end
        end
        st.steps = keep
    end
    -- FARM-22: what this character gathers for the others
    for _, w in ipairs(plan.wants or {}) do
        if w.char ~= char then
            for _, src in ipairs(w.sources or {}) do
                if src.kind == 'gather' and src.from == char and not src.waiting then
                    field.steps[#field.steps + 1] = {kind = 'gather', item = src.item or w.items[1], count = src.count,
                        forChar = w.char, want = w.n, rule = w.rule, tier = w.tier,
                        why = 'For ' .. NS.Planner.short(w.char) .. ': ' .. tostring(w.why)}
                end
            end
        end
    end
    -- FARM-27: out of town a picked spot's own row (FARM-06) stands for its item: no second row
    local pick = not out.inTown and view:get('farmPick', char) or nil
    if type(pick) == 'table' and pick.kind == 'item' and pick.item then
        local keep = {}
        for _, s in ipairs(field.steps) do
            if tostring(s.item) ~= tostring(pick.item) then keep[#keep + 1] = s end
        end
        field.steps = keep
    end
    local stops = {}
    for _, st in ipairs(out.stops) do if #st.steps > 0 then stops[#stops + 1] = st end end
    if #field.steps == 0 then out.stops = stops; return out end
    -- one row an item: the counts summed (UI-03: a few words)
    local total = {}
    for _, s in ipairs(field.steps) do
        s.name = s.name or itemName(view, s.item)
        total[s.item] = (total[s.item] or 0) + (s.count or 0)
    end
    for _, s in ipairs(field.steps) do s.text = 'Gather ' .. total[s.item] .. ' ' .. s.name end
    -- FIELD-04: out in the world, ahead of the town errands but after any stop at his feet and the
    -- work done where he stands; CITY-16: in a town, after the town's work
    local at = #stops + 1
    for i, st in ipairs(stops) do
        if st.grey then at = math.min(at, i) end
    end
    if not out.inTown then
        at = 1
        local feet = (NS.Errands and NS.Errands.AT_FEET) or 40
        for i, st in ipairs(stops) do
            if not st.grey and (st.kind == 'here' or (st.dist and st.dist <= feet)) then at = i + 1 end
        end
    end
    table.insert(stops, at, field)
    out.stops = stops
    return out
end
