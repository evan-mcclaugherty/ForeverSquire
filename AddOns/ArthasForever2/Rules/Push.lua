-- Push: the 150 push (RULES.md MONEY-02b..02f, PROF-70, PROF-71; 11-21: "once a player turns 25 we need all resources
-- to get that person primary professions to skill 150 ... above everything, everything goes on hold to accomplish this.
-- either by farming or auction house or anything. we have to keep in mind other characters will be doing this too").
--   * Who: a playing character at level 25 or more with a legacy craft (PROF-05) it levels still under 150. Of those,
--     the cheapest to finish goes first ("4. cheapest"): the gold its routes take up front to 150 (PROF-70), what the
--     account holds counted free. One at a time.
--   * What it takes: after ready to fight and class training, the push character's crafts to 150 come first; every
--     other character's spare gold goes to it, mailed when its buys need it, and their crafting waits ("3. pause their
--     crafting and send gold"). Everything else on the money list waits until the push has its gold.
--   * Buy first, then farm ("5. buy whatever we can first and tell me what to farm"): the route's steps the account's
--     gold covers are bought; the next steps past it become gather and farm asks (PROF-71).
-- Pure: the facts only; the planner holds and mails the gold (Core/Planner.lua).
local _, NS = ...
local U = NS.U
local Push = {}
NS.Push = Push

Push.LEVEL = 25             -- MONEY-02b: from this level (his)
Push.TO = 150               -- MONEY-02b: the legacy point's skill (his)
Push.FARM_STEPS = 2         -- PROF-71: route steps past the gold that are farmed now (ours; gathering asks stay doable)

local function short(c) return NS.Planner.short(c) end

-- A character's legacy crafts under 150 that it levels: {{prof, skill}}, by name.
function Push.crafts(ctx, char)
    local P = NS.Prof
    if not (P and P.CRAFTS) then return {} end
    local view = ctx.view
    local cctx = P.ctxFor(ctx, char)
    local rec = view:get('recipes', char) or {}
    local out = {}
    for _, prof in ipairs(U.keys(P.CRAFTS)) do
        if P.levels(view, char, prof) then
            local s = P.skill(cctx, prof, type(rec[prof]) == 'table' and rec[prof] or nil)
            if s and s < Push.TO then out[#out + 1] = {prof = prof, skill = s} end
        end
    end
    return out
end

-- PROF-70: the route a push craft follows: ranked by the gold it takes up front.
function Push.route(ctx, prof, char)
    local RT = NS.Routes
    return RT.cached(NS.Prof.ctxFor(ctx, char), prof, char, RT.GOAL, {upfront = true})
end

-- The gold a character's push crafts still take up front to 150, each craft's, and of it what the account could gather
-- or farm instead (PROF-70).
function Push.cost(ctx, char)
    local total, list, gather = 0, {}, 0
    for _, e in ipairs(Push.crafts(ctx, char)) do
        -- never under a pcall: the plan pauses inside a route between frames, which a pcall cannot (11-21: the cost
        -- came back 0 in the game and the wrong character became the push character)
        local r = Push.route(ctx, e.prof, char)
        local c = r and math.floor((r.pocketTo150 or 0) + 0.5) or 0
        local g = r and math.floor((r.gatherTo150 or 0) + 0.5) or 0
        list[#list + 1] = {prof = e.prof, skill = e.skill, cost = c, gather = g}
        total, gather = total + c, gather + g
    end
    return total, list, gather
end

-- MONEY-02b: the push character now, or nil: {char, level, crafts = {{prof, skill, cost, gather}}, cost, gather}.
-- "4. cheapest ... whatever can be gathered the easiest should go first": the least gold that must be spent (what
-- cannot be gathered or farmed instead) first, then the least gold up front.
-- JOURNEY-06 (11-27: "the big push to 150.... that character goes into crafting mode and then the entire resources of my
-- game from all aspects go to that one character in crafting mode"; "i really only thing one character is able to enter
-- Craft Mode at a time"; "5 yes, but cheapest crafting mode to 150 gets to hold the crafting mode first in order of
-- cheapest"): the 150 push is Crafting Mode. It runs only for the character he switched Crafting Mode on for (the
-- account's settings `craftMode` = {char, at}); Push.candidate is who would take it, the cheapest to 150 first, for the
-- suggestion row (Rules/Journey.lua).
function Push.crafter(view)
    local s = view and view:get('settings', 'account')
    local cm = type(s) == 'table' and type(s.craftMode) == 'table' and s.craftMode or nil
    return cm and cm.char or nil
end
function Push.target(ctx)
    local P = NS.Prof
    local crafter = Push.crafter(ctx.view)
    if not (crafter and P and P.memo and NS.Routes) then return nil end
    return P.memo(ctx, 'push:target', function()
        local id = ctx.view:get('identity', crafter)
        local level = id and id.level or 0
        if level < Push.LEVEL or #Push.crafts(ctx, crafter) == 0 then return nil end
        local cost, list, gather = Push.cost(ctx, crafter)
        return {char = crafter, level = level, crafts = list, cost = cost, gather = gather, hard = cost - gather}
    end)
end
function Push.candidate(ctx)
    local P = NS.Prof
    if not (P and P.memo and NS.Routes) then return nil end
    return P.memo(ctx, 'push:candidate', function()
        local best
        for _, c in ipairs(P.playing(ctx)) do
            local id = ctx.view:get('identity', c)
            local level = id and id.level or 0
            if level >= Push.LEVEL and #Push.crafts(ctx, c) > 0 then
                local cost, list, gather = Push.cost(ctx, c)
                local hard = cost - gather
                if not best or hard < best.hard or (hard == best.hard and (cost < best.cost
                        or (cost == best.cost and c < best.char))) then
                    best = {char = c, level = level, crafts = list, cost = cost, gather = gather, hard = hard}
                end
            end
        end
        return best
    end)
end

-- PROF-70a (11-21, the stutter report: "plan" 100-400 ms once a minute): every route the plan reads is worked out first,
-- in the plan's first step where it can pause between frames (Core/Planner.lua), so no later step, which cannot pause,
-- works one out: the push's, and each playing character's professions it levels.
function Push.warm(ctx)
    local P, RT = NS.Prof, NS.Routes
    if not (P and RT and RT.recipes) then return end
    Push.target(ctx)
    Push.candidate(ctx)                                                           -- JOURNEY-06: the suggestion's
    for _, c in ipairs(P.playing(ctx)) do
        local rec = ctx.view:get('recipes', c) or {}
        for _, prof in ipairs(U.keys(rec)) do
            if P.CRAFTED[prof] and P.levels(ctx.view, c, prof) and RT.recipes(prof)[1] then
                local s = P.skill(P.ctxFor(ctx, c), prof, type(rec[prof]) == 'table' and rec[prof] or nil)
                if s and s < RT.GOAL then P.routeOf(ctx, prof, c) end
            end
        end
    end
end

-- PROF-72 (11-21: "i want to get the shammy, druid, and mage to 25 first and not spend time crafting, but not lose the
-- gathering, buying, and saving for crafting"; "1. whole account 2. dips. 3. no keep it this is separate from the push
-- crafting mode 4. only when i press it. 5. wait"): leveling mode, one switch for the account (the companion's "Lvl",
-- /af leveling), on until he switches it off. While on, nothing is crafted to level a profession and no profession
-- lesson or rank is trained (crafts for fighting and quests go on); what the routes use is kept and the house buys it
-- only on a real dip (PROF-64); gathering goes on along the way, never a trip; the push's gold stays with each
-- character, held, never mailed.
-- PROF-72a (11-23: "i didn't know it was just an account wide button, not for each character. i don't want to have to
-- switch it on and off every time i log into each character"; "1. yes 2. yes 3. no 4. yes, we need to push to 150 as
-- soon as possible"): leveling mode is each character's own (its settings' `leveling`). One never set levels below
-- level 25 (Push.LEVELING_BELOW) once the account has used the switch (a click of Lvl since, or the old account switch
-- on); an account that never did stays off, as before.
Push.LEVELING_BELOW = 25
function Push.levelingOf(view, char)
    if not char then return false end
    if Push.crafter(view) == char then return false end                -- JOURNEY-06: Crafting Mode is not leveling
    local s = view:get('settings', char)
    if type(s) == 'table' and s.leveling ~= nil then return s.leveling == true end
    local acct = view:get('settings', 'account')
    if not (type(acct) == 'table' and (acct.levelingByLevel or acct.leveling == true)) then return false end
    local id = view:get('identity', char)
    return (id and id.level or 0) < Push.LEVELING_BELOW
end
function Push.leveling(ctx, char) return Push.levelingOf(ctx.view, char or ctx.char) end

-- Whether a character's crafting waits for the push (MONEY-02c): a push runs and it is someone else's.
function Push.paused(ctx, char)
    local t = Push.target(ctx)
    return t ~= nil and t.char ~= (char or ctx.char)
end

-- Whether a craft is one the push climbs (the push character's craft under 150).
function Push.isPushCraft(ctx, char, prof)
    local t = Push.target(ctx)
    if not (t and t.char == char) then return false end
    for _, e in ipairs(t.crafts) do if e.prof == prof then return true end end
    return false
end

-- MONEY-02d: what the other playing characters can send it: their spare gold above the floor, less their own class
-- training held (MONEY-02 comes first) and a stamp each. What the walk plans the push's buys on; the planner decides
-- what is mailed.
function Push.pool(ctx)
    local t = Push.target(ctx)
    if not t then return 0 end
    local P, M, T = NS.Prof, NS.Money, NS.Train
    local sum = 0
    for _, c in ipairs(P.playing(ctx)) do
        if c ~= t.char and not Push.levelingOf(ctx.view, c) then                                   -- PROF-72a
            local cctx = P.ctxFor(ctx, c)
            local spare = (M and M.spare and M.spare(cctx)) or cctx:money()
            if T and T.dueHold then spare = spare - T.dueHold(cctx) end                    -- MONEY-02c: due now
            local stamp = NS.Planner and NS.Planner.STAMP or 30
            if spare > stamp then sum = sum + spare - stamp end
        end
    end
    return sum
end

-- "Leatherworking 111" pieces.
function Push.craftsText(t)
    local o = {}
    for _, e in ipairs(t.crafts) do o[#o + 1] = string.format('%s %d', e.prof, e.skill) end
    return table.concat(o, ' and ')
end

-- MONEY-02e: one quiet line on top of the character he plays: whose push it is, what it still takes, and this
-- character's part in it.
NS.Rules.add{id = 'MONEY-02b', title = 'The 150 push',
    wants = function(ctx)
        if not ctx.current then return end
        local t = Push.target(ctx)
        -- PROF-72: leveling mode says so instead
        if Push.leveling(ctx) then
            ctx:remind{id = 'leveling', kind = 'remind', tier = 'legacy', text = 'Leveling mode: crafting waits',
                why = 'This character levels: nothing is crafted to level its professions and no profession lesson is '
                    .. 'trained. What it gathers is kept for the crafts and mailed to whoever needs it'
                    .. (t and (', ' .. short(t.char) .. "'s 150 push first") or '')
                    .. '; the house buys their materials only on a dip; its gold stays its own. Leveling Mode on the companion\'s side switches '
                    .. 'it off for this character.'}
            return
        end
        if not t then return end
        local mine = t.char == ctx.char
        local text = mine and ('The 150 push: your ' .. Push.craftsText(t) .. ' to 150')
            or ('The 150 push: ' .. short(t.char) .. "'s " .. Push.craftsText(t) .. ' to 150')
        local why
        local gatherText = (t.gather or 0) > 0 and string.format(' (%s of it could be gathered or farmed instead)',
            U.money(t.gather)) or ''
        if mine then
            why = string.format('About %s up front at today\'s prices%s, what the account holds counted free. Every '
                .. 'character\'s spare gold and materials come to you; what the gold does not reach is on your farm list.',
                U.money(t.cost), gatherText)
        else
            why = string.format('About %s up front%s. Your spare gold goes to %s (a mail when its buys need it) and your '
                .. 'own crafting waits until it is done; gather what its farm list asks.', U.money(t.cost), gatherText,
                short(t.char))
        end
        ctx:remind{id = 'push', kind = 'remind', tier = 'legacy', text = text, why = why, push = t.char, cost = nil}
    end}

