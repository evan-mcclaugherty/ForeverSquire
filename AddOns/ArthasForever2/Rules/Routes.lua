-- Routes: the profession route overhaul's ground (PROF-60, PROF-61). Pure: facts and data through ctx, never the game.
--   * PROF-60: Forever's own recipe list (Data/Recipes.lua, written by build_routedata.py from data/recipes.json): each
--     recipe's orange, yellow, green and grey, its parts and where it is learned. A trainer's recipe has no orange
--     there: its learn skill is the trainer's lesson (the guide's, a live trainer's over it), and never guessed: one
--     whose lesson is not known is left out.
--   * PROF-61: the chance of a point at a skill: orange always; yellow and green by Classic's rule,
--     (grey - skill) / (grey - yellow), corrected by his own crafts once enough are recorded (Game/Professions.lua
--     records each craft: its colour, what the rule expected, whether it gave a point).
-- PROF-62/63/67 below: the route itself, read-only until shown (route_report.py).
local _, NS = ...
local U = NS.U
local RT = {}
NS.Routes = RT

RT.SOURCE = {t = 'trainer', a = 'auto', b = 'book'}
RT.MEASURED = 20             -- crafts of a colour before his own rate is used (ours)
NS.Store.KINDS.skillUps = 'account'   -- {[prof] = {[colour] = {n, ups, expected}}} (Game/Professions.lua)

local parsed
-- The list, read on first use: {byProf = {[prof] = {recipe}}, byName = {[prof|name] = recipe},
-- byProduct = {[prof|item] = recipe}}; a recipe is {prof, kind ('item'|'spell'), id, name, orange, yellow, green, grey,
-- source ('trainer'|'auto'|'book'), book (the pattern's item), parts = {{item, count}}}.
function RT.data()
    if parsed then return parsed end
    local out = {byProf = {}, byName = {}, byProduct = {}}
    for _, line in ipairs(NS.RecipeData and NS.RecipeData.rows or {}) do
        local f = {}
        for part in (line .. '|'):gmatch('([^|]*)|') do f[#f + 1] = part end
        local r = {prof = f[1], kind = f[2] == 'i' and 'item' or 'spell', id = tonumber(f[3]), name = f[4],
            orange = tonumber(f[5]), yellow = tonumber(f[6]), green = tonumber(f[7]), grey = tonumber(f[8]),
            source = RT.SOURCE[f[9]] or (f[9] ~= '' and f[9] or nil), book = tonumber(f[10]), parts = {}}
        for id, qty in (f[11] or ''):gmatch('(%d+):(%d+)') do r.parts[#r.parts + 1] = {item = id, count = tonumber(qty)} end
        if r.prof and r.prof ~= '' and r.name then
            local list = out.byProf[r.prof] or {}
            out.byProf[r.prof] = list
            list[#list + 1] = r
            out.byName[r.prof .. '|' .. r.name:lower()] = out.byName[r.prof .. '|' .. r.name:lower()] or r
            if r.kind == 'item' and r.id then
                local k = r.prof .. '|' .. tostring(r.id)
                out.byProduct[k] = out.byProduct[k] or r
            end
        end
    end
    parsed = out
    return out
end
function RT.reset() parsed = nil end

function RT.recipes(prof) return RT.data().byProf[prof] or {} end
-- Forever's entry for a recipe of a window (by the item it makes, else its name).
function RT.find(prof, r)
    local d = RT.data()
    if type(r) ~= 'table' then return nil end
    if r.item then
        local hit = d.byProduct[prof .. '|' .. tostring(U.itemId(r.item) or r.item)]
        if hit then return hit end
    end
    return r.name and d.byName[prof .. '|' .. tostring(r.name):lower()] or nil
end

-- PROF-60: the skill a recipe is learned at: its orange (auto and patterns), else its trainer's lesson; nil when
-- neither says (never a guess).
function RT.learnAt(ctx, r)
    if r.source ~= 'trainer' and r.orange then return r.orange end
    local RC = NS.Recipes
    local L = RC and RC.lessonFor and RC.lessonFor(ctx, r.prof, {item = r.kind == 'item' and r.id or nil, name = r.name})
    if L and tonumber(L.skill) then return tonumber(L.skill) end
    -- a live trainer's list names the lesson but not its skill: the guide's lesson lists of its profession, by name, say it
    local g = RT.guideSkill(ctx, r.name, r.prof)
    if g then return g end
    return r.orange
end

-- The skill the guide's lesson lists of a profession's trainers give a lesson, by its name (both sides: the same
-- lesson). By profession: Alchemy's Lesser Healing Potion is not First Aid's (11-20).
local guideIdx = setmetatable({}, {__mode = 'k'})
function RT.guideSkill(ctx, name, prof)
    local view = ctx.view
    if not view or type(name) ~= 'string' then return nil end
    local idx = guideIdx[view]
    if not idx then
        idx = {}
        local lists = view.refAll and view:refAll('guide.lessons') or {}
        local trainers = view.refAll and view:refAll('guide.trainers') or {}
        for _, tr in pairs(trainers) do
            local list = type(tr) == 'table' and type(tr[1]) == 'string' and tonumber(tr[2]) and lists[tonumber(tr[2])]
            for _, e in ipairs(type(list) == 'table' and list or {}) do
                local n, sk = type(e) == 'table' and e[1], type(e) == 'table' and tonumber(e[3])
                if type(n) == 'string' and sk and sk > 0 then
                    local k = tr[1] .. '|' .. n:lower()
                    if not idx[k] or sk < idx[k] then idx[k] = sk end
                end
            end
        end
        guideIdx[view] = idx
    end
    return idx[tostring(prof) .. '|' .. name:lower()]
end

-- The colour a recipe shows at skill s, by Forever's numbers: nil below its learn skill.
function RT.colourAt(r, s, learn)
    learn = learn or r.orange
    if not learn or s < learn then return nil end
    if r.yellow and s < r.yellow then return 'orange' end
    if r.green and s < r.green then return 'yellow' end
    if r.grey and s < r.grey then return 'green' end
    return 'grey'
end

-- PROF-61: Classic's rule for the chance of a point at s.
function RT.ruleChance(r, s, learn)
    local c = RT.colourAt(r, s, learn)
    if c == 'orange' then return 1 end
    if c == 'yellow' or c == 'green' then
        if not (r.grey and r.yellow) or r.grey <= r.yellow then return c == 'yellow' and 1 or 0 end
        return math.max(0, math.min(1, (r.grey - s) / (r.grey - r.yellow)))
    end
    return 0
end

-- PROF-61: his own crafts' correction of the rule for a colour (what they gave over what the rule expected), once
-- enough are recorded; 1 before.
function RT.correction(ctx, prof, colour)
    local all = ctx.view and ctx.view:get('skillUps', 'account')
    local m = all and all[prof] and all[prof][colour]
    if not (m and (m.n or 0) >= RT.MEASURED and (m.expected or 0) > 0) then return 1, m end
    return (m.ups or 0) / m.expected, m
end
-- PROF-61a (11-21, the legacy points' extra skill-ups: "we need to be recalculating when we get those extra skillups"):
-- the points one craft is expected to give follow his recorded crafts past one too (orange as well, once measured), up to
-- RT.MAX_POINTS.
RT.MAX_POINTS = 5
function RT.chance(ctx, r, s, learn)
    local base = RT.ruleChance(r, s, learn)
    if base <= 0 then return 0 end
    local c = RT.colourAt(r, s, learn)
    return math.max(0, math.min(RT.MAX_POINTS, base * RT.correction(ctx, r.prof, c)))
end


---------------------------------------------------------------------------------------------------
-- PROF-62, PROF-63, PROF-67 (11-20: "we need a plan that adapts with new recipes, bought recipes, found recipes ...
-- based on orange turning yellow, yellow turning green"; "BULLET PROOF ... as cheaply and as fastly as we can without
-- wasting money"): one route a profession, from the skill now to the profession's end. Each point is made by the
-- recipe whose expected cost for that point is lowest: what one craft costs (its parts at their cheapest real source,
-- less what it gives back), over the points one craft is expected to give, plus its learning spread over the points
-- it gives. Green only where nothing orange or yellow is left (gear-before-craft-leveling).
--   * A recipe counts when it is learned, auto, taught by a trainer this character may use (PROF-60a), or its pattern
--     has a source (RC.source).
--   * A part's source: a vendor; the house (its own offer; else its usual price where it really sells, DATA-04: a
--     plan, not a buy: the buy itself waits for the house's own check); a gatherer of ours who can (G.places), at its
--     auction value (PROF-63); one of our recipes (one of ours has learned it, or this route learns it by then), from
--     parts with a source; what is only held counts up to what is held.
--   * A part this route makes itself is made by the leveler, and its crafts give points too: one craft's points are
--     its own chance and its parts'.
--   * What a craft gives back: a part a later step of the route uses (up to what it uses, at what it would cost), else
--     a sale at the house only on sales his scans confirmed (AH-59c), at their median, for at most a week of them;
--     else the vendor.
--   * PROF-67: Cooking and First Aid route like the six crafts; Fishing has no recipes: it levels by fishing, as a
--     gathering profession levels by gathering (no route).
-- Read-only for now: route_report.py shows it.
RT.GOAL = 300
RT.CAPS = {{at = 75, skill = 50, level = 10, word = 'Journeyman'}, {at = 150, skill = 125, level = 20, word = 'Expert'},
    {at = 225, skill = 200, level = 35, word = 'Artisan'}}
RT.DEPTH = 3                 -- how deep a part may be made from our own recipes (ours)
RT.SALE_CUT = 0.05           -- the house's cut on what a craft gives back (AH-03)
RT.SELL_DAYS = 7             -- a route's leftovers counted as sold: at most a week of his scans' confirmed sales (ours)
RT.PASSES = 3                -- passes to settle what the route's own crafts feed its later steps (ours)
RT.WITHIN = 0.10             -- PROF-16: within 10% of the cheapest point, the one the bags and bank already pay for wins
RT.BATCH = 10                -- PROF-07: points of a step's first batch, what a step falls back to when gold is short
RT.CACHE_SECS = 900          -- a route is worked out again after this long, or once its skill, recipes or prices change
-- PROF-70 (11-21, the 150 push: "it needs to always be looking for alternative routes that are cheaper"): a push route
-- (opts.upfront) is worked out again at least this often, so what was farmed, bought or checked at the house since
-- moves it (ours; 11-21: once a minute froze the game and made the farm asks jump, so every 5 minutes)
RT.UPFRONT_SECS = 300

local function itemsIndex()
    local d = RT.data()
    if d.makers then return d.makers end
    local m = {}
    for _, list in pairs(d.byProf) do
        for _, r in ipairs(list) do
            if r.kind == 'item' and r.id then
                local k = tostring(r.id)
                m[k] = m[k] or {}
                m[k][#m[k] + 1] = r
            end
        end
    end
    d.makers = m
    return m
end

-- The playing characters and what all of them hold (bags, bank, mail, on its way).
-- OTHER-14 (11-27, his stutter report: plan pieces of 36-48 ms in PROF-70a, FIGHT-04, AH-56, AH-61; replayed on his
-- saved data, the time went to the same lookups asked thousands of times a build): what the playing characters hold, read once a
-- plan (a route never changes it).
local holdingsMemo = setmetatable({}, {__mode = 'k'})
local function holdings(ctx)
    local m = holdingsMemo[ctx.view]
    if m and m.current == ctx.current then return m.out, m.chars end
    local P = NS.Prof
    local chars = P and P.playing and P.playing(ctx) or {ctx.char}
    local out = {}
    for _, c in ipairs(chars) do
        for item, n in pairs(P.heldCounts(NS.Rules.context(ctx.view, c, ctx.current, ctx.rule, ctx.out), c) or {}) do
            out[item] = (out[item] or 0) + n
        end
    end
    holdingsMemo[ctx.view] = {out = out, chars = chars, current = ctx.current}
    return out, chars
end
-- The characters' books, read once a plan: learned by any of them, how many a craft makes, and each one's own learned
-- ({[char .. '|' .. prof] = {[key] = true}}), by the recipe's name and the item it makes.
local booksMemo = setmetatable({}, {__mode = 'k'})
local function books(view, chars)
    local m = booksMemo[view]
    if m and m.chars == table.concat(chars, ',') then return m end
    local each = NS.Prof and NS.Prof.each or pairs
    local tick = NS.Planner.deepTick
    local learnedAny, qty, known = {}, {}, {}
    for _, c in ipairs(chars) do
        for p, b in pairs(view:get('recipes', c) or {}) do
            for _, r in each(type(b) == 'table' and b or {}) do
                tick()
                if type(r) == 'table' and r.name then
                    local keys = {p .. '|' .. r.name:lower()}
                    local id = r.item and U.itemId and U.itemId(r.item) or tonumber(r.item)
                    if id then keys[2] = p .. '|#' .. tostring(id) end
                    for _, k in ipairs(keys) do
                        if r.learned then
                            learnedAny[k] = true
                            local ck = c .. '|' .. p
                            known[ck] = known[ck] or {}
                            known[ck][k] = true
                        end
                        if tonumber(r.qty) and tonumber(r.qty) > 0 then qty[k] = tonumber(r.qty) end
                    end
                end
            end
        end
    end
    m = {chars = table.concat(chars, ','), learnedAny = learnedAny, qty = qty, known = known}
    booksMemo[view] = m
    return m
end

-- A part's source that is not a craft: {how, cost[, who]} or nil. Once a route.
function RT.base(ctx, item, memo)
    item = tostring(item)
    if memo.base[item] ~= nil then return memo.base[item] or nil end
    local best
    local function take(how, cost, extra)
        if cost and (not best or cost < best.cost) then
            best = {how = how, cost = cost}
            for k, v in pairs(extra or {}) do best[k] = v end
        end
    end
    take('vendor', ctx:vendorBuyPrice(item))
    local HR = NS.HouseRules
    if not memo.noHouse then                     -- MONEY-07: getting ahead spends nothing at the house
        -- PROF-62c (11-22, his partner's Cooking at 64 held behind Blood Sausage: its 3 Spider Ichor listed at 23c, over
        -- the 20c a need pays (AH-43), so the plan bought none and asked nothing, while the route counted them at the
        -- usual 17c: "it was held back because of a bug ... please fix whatever you need to so she can craft again";
        -- "or if she can find it in the auction house"): the house is a part's source only on the offer the plan itself
        -- buys on (HR.buyOffer: its check at the price, else the usual price for what sells there), never the usual
        -- price over the house's own "none at the price"
        local ok, o = pcall(function() return HR and HR.buyOffer and HR.buyOffer(ctx, item, 1, true) end)   -- AH-43b
        if ok and o and o.cost then take('house', o.cost)
        elseif not ok and ctx:worth(item) > 0 then take('house', ctx:usual(item), {usual = true}) end
    end
    local G = NS.Gather
    if G and G.places then
        for _, c in ipairs(memo.chars) do
            local okP, places = NS.Planner.protect(G.places, ctx, c, item)
            if okP and places and #places > 0 then
                take('gather', ctx:usual(item) or 0, {who = c})          -- PROF-63: gathered, at its auction value
                break
            end
        end
    end
    memo.base[item] = best or false
    return best
end

-- PROF-70: whether the account can gather or farm an item (a node, skinning or a drop one of ours can get), once a route.
function RT.canGather(ctx, item, memo)
    item = tostring(item)
    memo.gatherable = memo.gatherable or {}
    local hit = memo.gatherable[item]
    if hit ~= nil then return hit end
    local yes = false
    local G = NS.Gather
    if G and G.places then
        for _, c in ipairs(memo.chars or {}) do
            local ok, places = NS.Planner.protect(G.places, ctx, c, item)
            if ok and places and #places > 0 then yes = true; break end
        end
    end
    if not yes and NS.Farm and NS.Farm.canFarm then
        local ok, f = NS.Planner.protect(NS.Farm.canFarm, ctx, item)
        yes = ok and f or false
    end
    memo.gatherable[item] = yes
    return yes
end

local function addScaled(into, from, k)
    for key, n in pairs(from or {}) do into[key] = (into[key] or 0) + n * k end
end

-- One unit of a part at skill t: {how, cost, pts, raw = {[item] = n bought or gathered}, made = {[recipe] = crafts},
-- recipe, prof, who, limit}, or nil. pts: the points its making gives the leveler.
function RT.unitAt(ctx, item, t, memo, depth)
    item = tostring(item)
    depth = depth or 0
    local cache = memo.unitT
    if cache.t ~= t or cache.pv ~= memo.pv or cache.sv ~= memo.stockVer then
        cache = {t = t, pv = memo.pv, sv = memo.stockVer}
        memo.unitT = cache
    end
    local key = item .. ':' .. depth
    if cache[key] ~= nil then return cache[key] or nil end
    cache[key] = false                                       -- no loops through our own recipes
    local best
    local b = RT.base(ctx, item, memo)
    -- made earlier on this route for this: used first, at what it was counted back at
    if (memo.stock[item] or 0) >= 1 then
        best = {how = 'stock', cost = b and b.cost or 0, pts = 0, raw = {[item] = 1}, made = {}, uses = {[item] = 1}}
        cache[key] = best
        return best
    end
    if b then
        best = {how = b.how, cost = b.cost, pts = 0, raw = {[item] = 1}, made = {}, uses = {[item] = 1}, who = b.who,
            usual = b.usual}
    end
    -- what a point is worth now: a make whose crafts give points may beat a cheaper buy
    local function score(u) return u.cost - (u.pts or 0) * (memo.pv or 0) end
    if depth < RT.DEPTH then
        for _, r in ipairs(itemsIndex()[item] or {}) do
            local own = memo.own(r, t)
            if (own or memo.canMake(r)) and not memo.leatherRule(item, r) then
                local q = memo.qtyOf(r)
                local sum, pts, raw, made, uses, ok = 0, 0, {}, {}, {}, true
                for _, p in ipairs(r.parts) do
                    local u = RT.unitAt(ctx, p.item, t, memo, depth + 1)
                    if not u then ok = false; break end
                    sum = sum + u.cost * p.count
                    pts = pts + (u.pts or 0) * p.count
                    addScaled(raw, u.raw, p.count)
                    addScaled(made, u.made, p.count)
                    addScaled(uses, u.uses, p.count)
                end
                if ok then
                    if own then
                        pts = pts + (RT.chanceOf(ctx, own, t) or 0)
                        made[r.name] = (made[r.name] or 0) + 1
                    end
                    local u = {how = 'make', cost = sum / q, pts = pts / q, raw = {}, made = {}, uses = {[item] = 1},
                        recipe = r.name, prof = r.prof}
                    addScaled(u.raw, raw, 1 / q)
                    addScaled(u.made, made, 1 / q)
                    addScaled(u.uses, uses, 1 / q)
                    if not best or score(u) < score(best) then best = u end
                end
            end
        end
    end
    local held = memo.held[item] or 0
    if not best and held > 0 then                                -- only what is held
        best = {how = 'held', cost = ctx:usual(item) or ctx:vendorPrice(item) or 0, pts = 0, raw = {[item] = 1}, made = {},
            uses = {[item] = 1}, limit = held}
    end
    cache[key] = best or false
    return best
end

-- What one unit of r's product gives back at skill t (one craft makes q), and where it goes: 'stock' (a later step
-- uses it), 'house' (sales his scans confirmed, AH-59c: at most the units they saw sold in the last week, less what
-- this route already counted on), 'vendor'; a craft's units past the house's room go to the vendor. Read only; the
-- step books it: returns the unit's worth, where, and how many of the q go to the house.
local function giveBack(ctx, r, t, memo, q)
    if r.kind ~= 'item' or not r.id then return 0, nil, 0 end
    local item = tostring(r.id)
    local later = (memo.laterNeed[item] or 0) - (memo.stocked[item] or 0)
    if later > 0 then
        local b = RT.base(ctx, item, memo)
        if b then return b.cost, 'stock', 0 end
    end
    local vendor = ctx:vendorPrice(item) or 0
    local E = NS.Earn
    local ok, median = false, nil
    if E and E.confirmed then ok, median = E.confirmed(ctx, item) end
    if ok and tonumber(median) then
        local p = ctx:price(item) or {}
        local week = tonumber(p.sold7) or 0
        local room = math.max(0, week - (memo.sold[item] or 0))
        local net = math.floor(tonumber(median) * (1 - RT.SALE_CUT))
        if room > 0 and net > vendor then
            local n = math.min(room, q)
            return (net * n + vendor * (q - n)) / q, 'house', n
        end
    end
    return vendor, 'vendor', 0
end

-- A candidate's colour at skill t: the window's own at the skill it was read at (the live truth; a recipe it shows grey
-- is grey from there on), else Forever's numbers. A recipe Forever's list does not have (new, or found) is known only
-- at the window's colour, at the skill now.
function RT.colourOf(c, t)
    if c.live and t == c.liveAt then return c.live end
    if c.live == 'grey' and t >= (c.liveAt or t) then return 'grey' end
    if c.bookOnly then return nil end
    return RT.colourAt(c.r, t, c.learn)
end
-- Its chance of a point there: orange always; else Classic's rule on Forever's numbers, corrected by his crafts
-- (PROF-61); a recipe without Forever's numbers only by his own measured rate for its colour, never guessed.
function RT.chanceOf(ctx, c, t)
    local colour = RT.colourOf(c, t)
    -- PROF-61a: a recipe whose window says it gives more than one skill-up gives that many
    local ups = math.max(1, tonumber(c.mine and c.mine.e and c.mine.e.skillUps) or tonumber(c.entry and c.entry.skillUps) or 1)
    if colour == 'orange' then return math.min(RT.MAX_POINTS, ups * RT.correction(ctx, c.r.prof, 'orange')) end
    if colour ~= 'yellow' and colour ~= 'green' then return 0 end
    if c.bookOnly then
        local _, m = RT.correction(ctx, c.r.prof, colour)
        if m and (m.n or 0) >= RT.MEASURED then return math.max(0, math.min(RT.MAX_POINTS, (m.ups or 0) / m.n)) end
        return 0
    end
    local r = c.r
    local base = 1
    if r.grey and r.yellow and r.grey > r.yellow then base = math.max(0, math.min(1, (r.grey - t) / (r.grey - r.yellow))) end
    return math.max(0, math.min(RT.MAX_POINTS, base * ups * RT.correction(ctx, r.prof, colour)))
end

local function oneRoute(ctx, cctx, prof, char, goal, s, max, cands, memo)
    local out = {prof = prof, char = char, from = s, to = goal, segments = {}, trainings = {}, totals = {}, blockers = {},
        gold = 0, spend = 0, spendTo150 = 0, back = 0, sources = {}, learns = {}, made = {}, sold = {}, consumed = {},
        uses = {}, perAt = {}, pocketTo150 = 0, upfront = memo.upfront or nil}
    local Pl = NS.Planner
    local cap = (max and max > 0) and max or 75
    local t, seg = s, nil
    local learned = {}
    local function learn(c)
        if learned[c.r.name] or c.how == 'known' or c.how == 'auto' then return end
        learned[c.r.name] = true
        out.learns[#out.learns + 1] = {at = t, name = c.r.name, how = c.how, fee = c.fee or 0, item = c.src and c.src.item,
            prof = c.r.prof}
        out.gold = out.gold + (c.fee or 0)
        out.spend = out.spend + (c.fee or 0)
        if t < 150 then
            out.spendTo150 = out.spendTo150 + (c.fee or 0)
            out.pocketTo150 = out.pocketTo150 + (c.fee or 0)                    -- PROF-70: the gold up front
        end
    end
    local byName = {}
    for _, c in ipairs(cands) do byName[c.r.name] = c end
    while t < goal do
        if t >= cap then
            local nextCap
            for _, c in ipairs(RT.CAPS) do if c.at == cap then nextCap = c end end
            if not nextCap then break end
            out.trainings[#out.trainings + 1] = {at = t, word = nextCap.word, level = nextCap.level}
            cap = cap + 75
        end
        if Pl and Pl.deepTick then Pl.deepTick() end
        local list, greens = {}, {}
        for _, c in ipairs(cands) do
            local colour = t >= c.learn and RT.colourOf(c, t) or nil
            if colour == 'orange' or colour == 'yellow' or colour == 'green' then
                local ch = RT.chanceOf(cctx, c, t)
                local sum, pts, raw, made, uses, ok = 0, 0, {}, {}, {}, true
                for _, p in ipairs(c.r.parts) do
                    local u = RT.unitAt(cctx, p.item, t, memo, 0)
                    if not u then ok = false; break end
                    sum = sum + u.cost * p.count
                    pts = pts + (u.pts or 0) * p.count
                    addScaled(raw, u.raw, p.count)
                    addScaled(made, u.made, p.count)
                    addScaled(uses, u.uses, p.count)
                end
                local ppc = ch + pts
                if ok and ppc > 0 then
                    local back, where, toHouse = giveBack(cctx, c.r, t, memo, c.qty)
                    local net = sum - back * c.qty
                    local span = math.max(1, (c.r.grey or t + 1) - math.max(t, c.learn))
                    local per = math.max(0, net) / ppc + ((c.how == 'known' or c.how == 'auto') and 0 or (c.fee or 0) / span)
                    -- PROF-16: what the parts cost beyond what is held (held counts until the route has used it)
                    local pocket, gatherPocket = 0, 0
                    for item, n in pairs(raw) do
                        local avail = (memo.held[item] or 0) - (out.consumed[item] or 0)
                        if avail < n then
                            local b = RT.base(cctx, item, memo)
                            local add = (n - math.max(0, avail)) * (b and b.cost or 0)
                            pocket = pocket + add
                            -- PROF-70: of it, what the account could gather or farm instead
                            if memo.upfront and RT.canGather(cctx, item, memo) then gatherPocket = gatherPocket + add end
                        end
                    end
                    -- PROF-70 (11-21, the 150 push: what is short is gold now, the sales come later): a push route ranks a
                    -- point by the gold it takes up front, what the account holds free, not by what it nets once sold
                    if memo.upfront then
                        per = pocket / ppc + ((c.how == 'known' or c.how == 'auto') and 0 or (c.fee or 0) / span)
                    end
                    local e = {c = c, per = per, ppc = ppc, ch = ch, colour = colour, net = net, raw = raw, made = made,
                        uses = uses, where = where, sum = sum, back = back, toHouse = toHouse, pocket = pocket,
                        gatherPocket = gatherPocket}
                    if colour == 'green' then greens[#greens + 1] = e else list[#list + 1] = e end
                end
            end
        end
        -- PROF-62b (11-20: "grind anyway"): a green-only stretch is ground; the route never waits
        if #list == 0 then list = greens end
        local cheapest
        for _, e in ipairs(list) do if not cheapest or e.per < cheapest then cheapest = e.per end end
        local best
        for _, e in ipairs(list) do
            if e.per <= cheapest * (1 + RT.WITHIN) + 1e-9 then
                if not best or e.pocket < best.pocket or (e.pocket == best.pocket and (e.per < best.per
                        or (e.per == best.per and (e.ppc > best.ppc or (e.ppc == best.ppc and e.c.r.name < best.c.r.name))))) then
                    best = e
                end
            end
        end
        if not best then
            local want = {}
            for _, r in ipairs(RT.recipes(prof)) do
                local col = RT.colourAt(r, t, r.orange)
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
        if not seg or seg.recipe ~= best.c.r.name then
            seg = {from = t, to = t, recipe = best.c.r.name, how = best.c.how, fee = best.c.fee, crafts = 0, parts = {},
                colours = {}, gold = 0, made = {}, back = {}, c = best.c, colour = best.colour, batch = 0}
            out.segments[#out.segments + 1] = seg
        end
        local crafts = 1 / best.ppc
        if t - seg.from < RT.BATCH then seg.batch = seg.batch + crafts end              -- PROF-07: its first batch
        out.perAt[t] = {per = best.per, recipe = best.c.r.name, colour = best.colour, crafts = crafts}
        addScaled(out.uses, best.uses, crafts)
        seg.to, seg.crafts = t + 1, seg.crafts + crafts
        seg.colours[best.colour] = true
        seg.gold = seg.gold + math.max(0, best.net) * crafts
        out.gold = out.gold + best.net * crafts
        out.spend = out.spend + best.sum * crafts
        if t < 150 then out.spendTo150 = out.spendTo150 + best.sum * crafts end      -- the stretch to 150 (for the gold to 150, step 4)
        if t < 150 then out.pocketTo150 = out.pocketTo150 + best.pocket * crafts end -- PROF-70: beyond what is held
        if t < 150 then out.gatherTo150 = (out.gatherTo150 or 0) + (best.gatherPocket or 0) * crafts end
        if best.where ~= 'stock' then out.back = out.back + best.back * best.c.qty * crafts end
        for _, p in ipairs(best.c.r.parts) do seg.parts[p.item] = (seg.parts[p.item] or 0) + crafts * p.count end
        addScaled(seg.made, best.made, crafts)
        addScaled(out.made, best.made, crafts)
        -- what is bought or gathered: the route's own stock first
        for item, n in pairs(best.raw) do
            local need = n * crafts
            local have = (memo.stock[item] or 0)
            local use = math.min(have, need)
            if use > 0 then memo.stock[item] = have - use; memo.stockVer = memo.stockVer + 1 end
            out.consumed[item] = (out.consumed[item] or 0) + need
            if need - use > 0 then out.totals[item] = (out.totals[item] or 0) + (need - use) end
        end
        -- what it gives back
        if best.c.r.kind == 'item' and best.c.r.id then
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

-- A pattern at the house is certain only on the house's own check (a listing seen within the day); on its usual price it
-- may never be listed again: the route leaves it out and RT.watch says what it would save.
local function housePatternLive(ctx, item)
    local HR = NS.HouseRules
    local ok, o = pcall(function() return HR and HR.buyOffer and HR.buyOffer(ctx, item, 1) end)
    return ok and o and not o.guess and o.cost or nil
end

function RT.route(ctx, prof, char, goal, opts)
    opts = opts or {}
    goal = goal or RT.GOAL
    local view = ctx.view
    local cctx = (char == ctx.char) and ctx or NS.Rules.context(view, char, ctx.current, ctx.rule, ctx.out)
    local sk = view:get('skills', char)
    local s = sk and sk[prof] and sk[prof].rank
    local max = sk and sk[prof] and sk[prof].max
    -- a gathering profession levels by gathering (the Gather rules: PROF-04b), not by a route of crafts
    if NS.Prof and NS.Prof.GATHERING and NS.Prof.GATHERING[prof] then
        return {prof = prof, char = char, from = s, to = goal, segments = {}, trainings = {}, totals = {}, gold = 0, spend = 0,
            back = 0, sources = {}, learns = {}, blockers = {}, gathering = true}
    end
    if not s then
        return {prof = prof, char = char, to = goal, segments = {}, trainings = {}, totals = {}, gold = 0, sources = {},
            learns = {}, blockers = {{at = 0, why = 'no ' .. prof .. ' skill read'}}}
    end
    local each = NS.Prof and NS.Prof.each or pairs
    local held, chars = holdings(ctx)
    -- what our characters have learned, and how many one craft makes (their books say): by the recipe's name and by
    -- the item it makes (the book names a spell, "Smelt Copper", where Forever's list names its bar)
    -- 11-21 (Ashgrove's stutter report): these loops read every character's books before the route's first pause point,
    -- the plan's longest step; each recipe is one now (and 11-27, once a plan: books())
    local tick = NS.Planner.deepTick
    local bk = books(view, chars)
    local learnedAny, qty = bk.learnedAny, bk.qty
    local known = bk.known[char .. '|' .. prof] or {}
    local function keysOf(r)
        local ks = {r.prof .. '|' .. r.name:lower()}
        if r.kind == 'item' and r.id then ks[2] = r.prof .. '|#' .. tostring(r.id) end
        return ks
    end
    local function lookup(map, r)
        for _, k in ipairs(keysOf(r)) do if map[k] ~= nil then return map[k] end end
        return nil
    end
    -- the leveler's own window: each recipe's entry (its spell, its colour at the skill the window was read at)
    local myBook = (view:get('recipes', char) or {})[prof]
    myBook = type(myBook) == 'table' and myBook or {}
    local liveAt = tonumber(myBook._skill)
    local entryOf, matched = {}, {}
    for spell, e in each(myBook) do
        tick()
        if type(e) == 'table' and e.name then
            entryOf[prof .. '|' .. e.name:lower()] = {spell = spell, e = e}
            local id = e.item and U.itemId and U.itemId(e.item) or tonumber(e.item)
            if id then entryOf[prof .. '|#' .. tostring(id)] = {spell = spell, e = e} end
        end
    end
    -- the candidates: how each is had, the skill it is learned at, what learning it costs, and its source (PROF-01's
    -- lessons and pattern buys)
    local cands, byKey = {}, {}
    local RC = NS.Recipes
    local function add(r, learnAt, how, fee, src, mine)
        local c = {r = r, learn = learnAt, how = how, fee = fee, src = src, qty = lookup(qty, r) or 1,
            spell = mine and mine.spell, entry = mine and mine.e}
        -- the window's colour, at the skill it was read at (only while that is the skill now: a stale read says nothing)
        local d = mine and mine.e.diff
        if d and liveAt == s and (d == 'orange' or d == 'yellow' or d == 'green' or d == 'grey') then c.live, c.liveAt = d, s end
        cands[#cands + 1] = c
        byKey[prof .. '|' .. r.name:lower()] = c
        return c
    end
    local P = NS.Prof
    for _, r in ipairs(RT.recipes(prof)) do
        tick()
        local learnAt = RT.learnAt(cctx, r)
        local mine = lookup(entryOf, r)
        -- a recipe its window says needs a tool he holds none of is left out (PROF-52 takes one from the bank)
        if mine and P and P.hasTools and not P.hasTools(cctx, mine.e) then learnAt = nil end
        local how, fee, src
        if lookup(known, r) then how, fee = 'known', 0
        elseif r.source == 'auto' then how, fee = 'auto', 0
        elseif RC and RC.source then
            -- guarded where the plan may still pause (Core/Planner.lua P.protect, 11-21: a pcall here lost the source)
            local okS, s0 = NS.Planner.protect(RC.source, cctx, prof, {learned = false, name = r.name,
                item = r.kind == 'item' and tostring(r.id) or nil})
            if okS and s0 then how, fee, src = s0.kind, s0.cost or 0, s0 end
            -- a pattern the account knows of, at the house: certain only when listed now
            if how == 'house' and src and src.item then
                local live = not opts.noLivePatterns and housePatternLive(cctx, src.item) or nil
                if live then fee = live
                elseif not opts.speculative then how, fee, src = nil, nil, nil end
            end
        end
        -- a pattern none of ours has seen yet: Forever's list names its item; a vendor (seen, or the guide's) or the
        -- house's usual price for it
        if not how and r.book then
            local item = tostring(r.book)
            local okV, sellers = pcall(function() return cctx:sellers(item) end)
            for _, sl in ipairs(okV and sellers or {}) do
                if sl.price and (not fee or sl.price < fee) then
                    how, fee = 'vendor', sl.price
                    src = {kind = 'vendor', item = item, cost = sl.price, npc = sl.npc, name = sl.name, limited = sl.limited,
                        ready = (cctx:skill(prof) or 0) >= (learnAt or 0), skill = learnAt}
                end
            end
            local live = not opts.noLivePatterns and housePatternLive(cctx, item) or nil
            local u = live or (opts.speculative and cctx:usual(item)) or nil
            if u and (not fee or u < fee) then
                how, fee = 'house', u
                src = {kind = 'house', item = item, cost = u, ready = (cctx:skill(prof) or 0) >= (learnAt or 0), skill = learnAt}
            end
        end
        if how and learnAt then
            add(r, learnAt, how, fee, src, mine)
            if mine then matched[mine.spell] = true end
        end
    end
    -- PROF-62 ("adapts with new recipes ... found recipes"): a recipe of his window that Forever's list does not have
    -- counts at its window's colour, at the skill now; learned, or with a source
    for spell, e in each(myBook) do
        if type(e) == 'table' and e.name and not matched[spell] and e.item and type(e.reagents) == 'table'
                and #e.reagents > 0 and not byKey[prof .. '|' .. e.name:lower()]
                and not (P and P.hasTools and not P.hasTools(cctx, e)) then
            local parts = {}
            for _, g in ipairs(e.reagents) do parts[#parts + 1] = {item = tostring(g.item), count = g.count or 1} end
            local r = {prof = prof, kind = 'item', id = tonumber(U.itemId and U.itemId(e.item) or e.item) or e.item,
                name = e.name, parts = parts}
            local how, fee, src
            if e.learned then how, fee = 'known', 0
            elseif RC and RC.source then
                local okS, s0 = NS.Planner.protect(RC.source, cctx, prof, e)                  -- P.protect (11-21)
                if okS and s0 and s0.ready then how, fee, src = s0.kind, s0.cost or 0, s0 end
            end
            if how then
                local c = add(r, s, how, fee, src, {spell = spell, e = e})
                c.bookOnly = true
                if tonumber(e.qty) and tonumber(e.qty) > 0 then c.qty = tonumber(e.qty) end
            end
        end
    end
    local memo
    local function fresh(laterNeed)
        memo = {base = memo and memo.base or {}, unitT = {}, held = held, chars = chars, laterNeed = laterNeed,
            stock = {}, stocked = {}, sold = {}, pv = 0, stockVer = 0, noHouse = opts.noHouse, upfront = opts.upfront}
        memo.canMake = function(r) return lookup(learnedAny, r) == true end
        -- this route's own recipes, learned by t, made by the leveler
        memo.own = function(r, t)
            if r.prof ~= prof then return nil end
            local c = byKey[prof .. '|' .. r.name:lower()]
            return c and t >= c.learn and c or nil
        end
        memo.qtyOf = function(r) return lookup(qty, r) or 1 end
        -- FARM-24: leather is skinned or bought, never made from lesser leather while someone skins
        memo.leatherRule = function(item, r)
            local P = NS.Prof
            if not (P and P.leatherFromLeather and P.someoneSkins) then return false end
            local reagents = {}
            for _, x in ipairs(r.parts) do reagents[#reagents + 1] = {item = x.item, count = x.count} end
            return P.leatherFromLeather(cctx, item, {reagents = reagents}) and P.someoneSkins(cctx) or false
        end
        return memo
    end
    -- passes: what the route's own crafts feed its later steps settles over a few
    local out, laterNeed = nil, {}
    for _ = 1, RT.PASSES do
        out = oneRoute(ctx, cctx, prof, char, goal, s, max, cands, fresh(laterNeed))
        local nextNeed, same = {}, true
        local makes = itemsIndex()
        for item, n in pairs(out.consumed) do
            for _, r in ipairs(makes[item] or {}) do
                if r.prof == prof and byKey[prof .. '|' .. r.name:lower()] then nextNeed[item] = n end
            end
        end
        -- and what later steps made on the spot that an earlier step of the route could have made for them
        for name, n in pairs(out.made) do
            local c = byKey[prof .. '|' .. name:lower()]
            if c and c.r.kind == 'item' and c.r.id then
                local item = tostring(c.r.id)
                nextNeed[item] = (nextNeed[item] or 0) + n * c.qty
            end
        end
        for k, v in pairs(nextNeed) do if math.abs((laterNeed[k] or 0) - v) > 1 then same = false end end
        for k in pairs(laterNeed) do if not nextNeed[k] then same = false end end
        laterNeed = nextNeed
        if same then break end
    end
    -- the parts: what is held, where the rest comes from
    for item, n in pairs(out.totals) do
        local need = math.ceil(n - 1e-6)
        if need > 0 then
            local b = RT.base(cctx, item, memo)
            local e = {need = need, held = held[item] or 0, how = b and b.how or 'held', cost = b and b.cost or ctx:usual(item),
                via = b and b.who, usual = b and b.usual}
            e.short = (not b) and math.max(0, need - e.held) or 0
            out.sources[item] = e
            if e.short > 0 then
                out.blockers[#out.blockers + 1] = {at = 0, item = item,
                    why = string.format('%s: %d short and nothing sells, gathers or makes it', ctx:name(item), e.short)}
            end
        end
    end
    return out
end

-- A route kept until what decides it changes (its skill and cap, the window read, what is learned, the price feed) or
-- RT.CACHE_SECS pass: working one out takes 20-200 ms (11-20, his Engineering), too much for every plan.
local routeCache, routeCount = {}, 0
function RT.cacheKey(ctx, prof, char, goal, opts)
    local view = ctx.view
    local sk = view:get('skills', char)
    local e = type(sk) == 'table' and sk[prof] or {}
    local book = (view:get('recipes', char) or {})[prof]
    local learned = 0
    for _, r in (NS.Prof and NS.Prof.each or pairs)(type(book) == 'table' and book or {}) do
        if type(r) == 'table' and r.learned then learned = learned + 1 end
    end
    local refs = view.store and view.store.refs or {}
    local stamp = refs.prices and refs.prices.stamp or 0
    local specs = NS.Recipes and NS.Recipes.specs and table.concat(NS.Recipes.specs(ctx), ',') or ''
    -- PROF-61a: a new measure of his points a craft works the route out again
    local corr = {}
    for _, col in ipairs({'orange', 'yellow', 'green'}) do corr[#corr + 1] = string.format('%.2f', (RT.correction(ctx, prof, col))) end
    specs = specs .. '|' .. table.concat(corr, ',')
    return table.concat({char, prof, tostring(goal), tostring(e.rank), tostring(e.max), learned,
        tostring(type(book) == 'table' and book._skill or ''), tostring(stamp), specs,
        math.floor((view.now or 0) / ((opts and opts.upfront) and RT.UPFRONT_SECS or RT.CACHE_SECS)),
        opts and opts.noHouse and 'n' or '', opts and opts.speculative and 's' or '',
        opts and opts.noLivePatterns and 'l' or '', opts and opts.upfront and 'u' or '',
        (NS.Gather and NS.Gather.leveling and NS.Gather.leveling(ctx)) and 'L' or ''}, '|')     -- FARM-32c
end
function RT.cached(ctx, prof, char, goal, opts)
    local k = RT.cacheKey(ctx, prof, char, goal, opts)
    local hit = routeCache[k]
    if hit then return hit end
    local r = RT.route(ctx, prof, char, goal, opts)
    if routeCount >= 64 then routeCache, routeCount = {}, 0 end
    routeCache[k], routeCount = r, routeCount + 1
    return r
end
function RT.forget() routeCache, routeCount = {}, 0 end

-- PROF-62 (11-20: "adapts with new recipes, bought recipes, found recipes"): the patterns the house sometimes has that
-- would make the route cheaper: the route with them allowed, against the certain one. {route, watch = {{name, fee,
-- at}}, saves}: what the patterns used would save in all.
function RT.watch(ctx, prof, char, goal, certain)
    certain = certain or RT.cached(ctx, prof, char, goal)
    local maybe = RT.cached(ctx, prof, char, goal, {speculative = true})
    local had = {}
    for _, l in ipairs(certain.learns or {}) do had[l.name] = true end
    local out = {}
    for _, l in ipairs(maybe.learns or {}) do
        if l.how == 'house' and not had[l.name] then out[#out + 1] = {name = l.name, fee = l.fee, at = l.at} end
    end
    local reach = function(r)
        local last = r.segments[#r.segments]
        return last and last.to or r.from or 0
    end
    return {route = maybe, watch = out, saves = (certain.gold or 0) - (maybe.gold or 0),
        further = reach(maybe) - reach(certain)}
end

-- The crafts a stretch of a route takes between two skills (a step cut at the path's top).
function RT.craftsBetween(route, from, to)
    local n = 0
    for x = from, to - 1 do
        local e = route.perAt and route.perAt[x]
        if e then n = n + (e.crafts or 0) end
    end
    return n
end

-- What a route's stretches use of each item, from its start through segment i (direct parts, what its crafts make on
-- the way, and their own parts): {[item] = n}.
function RT.usesThrough(route, i)
    local out = {}
    local seg = route.segments and route.segments[i]
    if not seg then return out end
    -- the route's uses are whole-route totals; a stretch's share is counted from its direct parts and made parts
    for k = 1, i do
        local sg = route.segments[k]
        for item, n in pairs(sg.parts or {}) do out[item] = (out[item] or 0) + n end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- PROF-64 (11-20: "3. the whole profession"; "we need to store materials for the professions ahead of time as we
-- collect"): the stockpile. What the route uses to the profession's end is kept (PROF-01b, Rules/Prof.lua P.holdNeeds)
-- and goes to its crafter (MAIL-11, P.materialHomes). Here: the stretches ahead are bought at the house only on a real
-- dip, on the house's own check (a listing within the hour at most RT.DIP of its usual price): the next RT.AHEAD
-- stretches after the one being made, less what is held and what the plan already buys this visit. PROF-65: under 150
-- it rides on the push's tier; past 150 it is getting ahead (gold left after everything else).
RT.DIP = 0.85                -- a real dip: at most 85% of its normal price (AH-58's new price test, ours)
RT.AHEAD = 2                 -- stretches ahead the stockpile buys on dips (ours)
RT.FEED_DAYS = 2             -- a listing the price feed saw within this many days is worth a search (ours)

-- What the price feed's last scan says of an item: its cheapest listing, its normal price, and whether that scan is
-- recent enough to send a search (the house's own check decides any buy).
function RT.feedSeen(ctx, item)
    local p = ctx:price(item)
    if type(p) ~= 'table' or not tonumber(p.last) or (tonumber(p.qty) or 0) <= 0 then return nil end
    if p.at and ctx.view and ctx.view.now and ctx.view.now - p.at > RT.FEED_DAYS * 86400 then return nil end
    return {last = tonumber(p.last), normal = tonumber(p.normal) or ctx:usual(item)}
end

local function leveledRoutes(ctx)
    local P = NS.Prof
    local out = {}
    local rec = ctx:mine('recipes') or {}
    for _, prof in ipairs(U.keys(rec)) do
        if P and P.CRAFTED and P.CRAFTED[prof] and P.levels(ctx.view, ctx.char, prof) and RT.recipes(prof)[1] then
            local s = ctx:skill(prof)
            if s and s < RT.GOAL then out[#out + 1] = {prof = prof, s = s, route = RT.cached(ctx, prof, ctx.char, RT.GOAL)} end
        end
    end
    return out
end
RT.leveledRoutes = leveledRoutes

-- What this visit's crafts already buy of an item (PROF-01's walk).
local function walkBuys(ctx, item)
    local P = NS.Prof
    local plan = P and P.plan and P.plan(ctx)
    local n = 0
    for _, c in ipairs(plan and plan.crafts or {}) do
        for _, p in ipairs(c.parts or {}) do
            if p.item == item and p.how == 'buy' and not c.noBuy then n = n + math.max(0, p.short or 0) end
        end
    end
    return n
end

NS.Rules.add{id = 'PROF-64', title = 'The stockpile: the stretches ahead on dips',
    wants = function(ctx)
        if not ctx.current then return end                                     -- the one playing buys its own
        local P = NS.Prof
        local held = P and P.heldCounts and P.heldCounts(ctx, ctx.char) or {}
        local push = (P and P.LEGACY_PUSH or 0)
        for _, lr in ipairs(leveledRoutes(ctx)) do
            local route = lr.route
            local last = math.min(#route.segments, 1 + RT.AHEAD)
            if last >= 2 then
                -- PROF-65: what the stretches under 150 use rides on the push's tier; the rest is getting ahead
                local under, over = {}, {}
                for k = 1, last do
                    local sg = route.segments[k]
                    local pool = (P.CRAFTS[lr.prof] and push > 0 and sg.from < push) and under or over
                    for item, n in pairs(sg.parts or {}) do pool[item] = (pool[item] or 0) + n end
                end
                local sg = route.segments[last]
                local items = {}
                for item in pairs(under) do items[item] = true end
                for item in pairs(over) do items[item] = true end
                for _, item in ipairs(U.keys(items)) do
                    local seen = RT.feedSeen(ctx, item)
                    local normal = seen and seen.normal
                    -- only on a dip the price feed saw (the house's own check confirms it before any buy); a vendor's
                    -- part is the vendor's, with its craft
                    local b = RT.base(ctx, item, {base = {}, chars = {ctx.char}})
                    if normal and seen.last <= normal * RT.DIP and not (b and b.how == 'vendor') then
                        local have = (held[item] or 0) + walkBuys(ctx, item)
                        local u = math.max(0, math.ceil((under[item] or 0) - 1e-6) - have)
                        have = math.max(0, have - math.ceil((under[item] or 0) - 1e-6))
                        local o = math.max(0, math.ceil((over[item] or 0) - 1e-6) - have)
                        for _, x in ipairs({{u, 'legacy'}, {o, 'ahead'}}) do
                            if x[1] > 0 then
                                ctx:want{item = item, count = x[1], tier = x[2], where = 'any', mail = false, onlyRule = 'PROF-64',
                                    order = 900, dip = true, quietCheck = true, dipLimit = math.floor(normal * RT.DIP),
                                    why = string.format('%s to %d: stocked on a dip (%s to %d)', lr.prof, sg.to, tostring(sg.recipe), sg.to)}
                            end
                        end
                    end
                end
            end
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'PROF-64' or (w.unmet or 0) <= 0 then return end
        local HR = NS.HouseRules
        local item = w.items[1]
        local check = HR and ctx:houseCheck(item, HR.LIVE)
        local limit = w.dipLimit
        if not (check and limit) then return end                                  -- trips on live checks only
        local units, cost = HR.within(check, limit, w.unmet)
        if units > 0 then
            ctx:offer{kind = 'house', item = item, count = units, cost = cost,
                why = string.format('A dip: %d at or under %s each', units, U.money(limit))}
        end
    end}

---------------------------------------------------------------------------------------------------
-- PROF-69 (11-20: "we should be actively finding patterns now to prepare for green only stretches if we can"): every
-- pattern the house sometimes has that would make a leveler's route cheaper, or carry it past a green-only or stuck
-- stretch, is looked for at every house visit, and bought when listed at no more than it is worth to the route: the
-- gold it saves (the points it would make, each at the certain route's cost less its own), or, where it carries the
-- route past a stretch nothing else can, its usual price with the margin a recipe may cost (AH-45). Bought by whoever
-- is at the house; MAIL-07 sends it to its leveler.
function RT.patternValues(ctx, prof, char)
    -- against the route without the house's patterns (a listing now included: it stays hunted until bought)
    local certain = RT.cached(ctx, prof, char, RT.GOAL, {noLivePatterns = true})
    local maybe = RT.cached(ctx, prof, char, RT.GOAL, {speculative = true})
    local had = {}
    for _, l in ipairs(certain.learns or {}) do had[l.name] = true end
    local out = {}
    for _, l in ipairs(maybe.learns or {}) do
        if l.how == 'house' and not had[l.name] and l.item then
            local save, unblocks, greenOnly = 0, false, false
            for x, e in pairs(maybe.perAt or {}) do
                if e.recipe == l.name then
                    local c = certain.perAt and certain.perAt[x]
                    if not c then unblocks = true
                    else
                        if c.colour == 'green' and e.colour ~= 'green' then greenOnly = true end
                        save = save + math.max(0, (c.per or 0) - (e.per or 0))
                    end
                end
            end
            out[#out + 1] = {name = l.name, item = l.item, at = l.at, fee = l.fee, save = save, unblocks = unblocks,
                greenOnly = greenOnly, prof = prof}
        end
    end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end

RT.PATTERN_CHECKS = 8        -- patterns searched a house visit, the most worth first (ours)
NS.Rules.add{id = 'PROF-69', title = 'Patterns hunted at the house',
    wants = function(ctx)
        if not ctx.current then return end                                     -- whoever is at the house
        local P = NS.Prof
        if not P then return end
        local found = {}
        local levelers = ctx:setting('levelers') or {}
        local seen = {}
        for _, prof in ipairs(U.keys(type(levelers) == 'table' and levelers or {})) do
            local lead = levelers[prof]
            if P.CRAFTED[prof] and RT.recipes(prof)[1] and not seen[prof] then
                seen[prof] = true
                local lctx = P.ctxFor and P.ctxFor(ctx, lead) or ctx
                local s = lctx:skill(prof)
                -- what the leveler's path already buys (AH-56) is not hunted twice
                local pathBuys = {}
                local lp = P.plan and P.plan(lctx)
                for _, b in ipairs(lp and lp.recipeBuys or {}) do pathBuys[tostring(b.item)] = true end
                if s and s < RT.GOAL then
                    for _, v in ipairs(RT.patternValues(lctx, prof, lead)) do
                        -- its worth: a stretch nothing else (or only green) makes, up to its usual price (no premium ahead of
                        -- time); else the gold it saves, at most a recipe's margin over its usual price (AH-45)
                        local usual = ctx:usual(v.item)
                        local HR = NS.HouseRules
                        local limit = 0
                        if usual and (v.unblocks or v.greenOnly) then limit = usual
                        elseif usual then limit = math.min(math.floor(v.save), math.floor(usual * (HR and HR.RECIPE_OVER or 1))) end
                        local seen = RT.feedSeen(ctx, v.item)
                        if limit > 0 and ctx:held(v.item) <= 0 and seen and seen.last <= limit and not pathBuys[tostring(v.item)] then
                            local tier = (P.CRAFTS[prof] and v.at < (P.LEGACY_PUSH or 150) and (P.LEGACY_PUSH or 0) > 0) and 'legacy' or 'ahead'
                            found[#found + 1] = {v = v, limit = limit, tier = tier, lead = lead, prof = prof,
                                rank = (v.unblocks or v.greenOnly) and 1 or 2}
                        end
                    end
                end
            end
        end
        table.sort(found, function(a, b)
            if a.rank ~= b.rank then return a.rank < b.rank end
            if a.v.save ~= b.v.save then return a.v.save > b.v.save end
            return a.v.name < b.v.name
        end)
        for i = 1, math.min(#found, RT.PATTERN_CHECKS) do
            local f, v = found[i], found[i].v
            ctx:want{item = v.item, count = 1, tier = f.tier, where = 'any', mail = false, onlyRule = 'PROF-69',
                order = 901, patternLimit = f.limit, recipeFor = v.name, profession = f.prof, quietCheck = true,
                why = string.format('%s for %s at %d: %s', v.name, NS.Planner.short(f.lead), v.at,
                    v.unblocks and 'carries the route past a stretch nothing else can'
                    or (v.greenOnly and 'in place of a green-only stretch')
                    or ('saves about ' .. U.money(math.floor(v.save))))}
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'PROF-69' or (w.unmet or 0) <= 0 then return end
        local HR = NS.HouseRules
        local item = w.items[1]
        local check = HR and ctx:houseCheck(item, HR.LIVE)
        if not check then return end
        local units, cost = HR.within(check, w.patternLimit or 0, 1)
        if units > 0 then
            ctx:offer{kind = 'house', item = item, count = units, cost = cost,
                why = string.format('Listed at %s: worth up to %s to the route', U.money(cost), U.money(w.patternLimit or 0))}
        end
    end}
