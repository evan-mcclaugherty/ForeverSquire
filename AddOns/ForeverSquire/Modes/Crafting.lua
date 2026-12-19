-- ForeverSquire mode: Crafting (squire/spec/crafting.md; ArthasForever2's Game/CraftMode.lua, Rules/Push.lua's target
-- and Rules/Prof.lua's path: JOURNEY-06, 06a, 07, MONEY-02b..e, PROF-07a, 08, 26..29, 33, 38, 38a, 62a, 71).
-- 11-29, his crafting design: Crafting Mode is account-wide. While it is on every character is in it and all leveling
-- stops (questing and the pace); all resources go to the next legacy push, which picks itself (Craft routes'
-- candidate: the lowest mark first, then the cheapest): its character crafts, every other one does its part (the Job
-- board: materials and gold mailed, parts made). When a push reaches its mark the next one starts; with none left the
-- mode ends. Only the push searches the house (`housePaused`; selling his loot goes on, one switch). Secondary crafts
-- never level here. With it off (Leveling mode) the crafts keep the legacy pace as needs (below).
local _, FS = ...
-- 11-29 (CRAFT-MODE-01: "sharpening wheel, camping stuff, is for leveling, not crafting"; dungeons, fishing, training the
-- same day): in Crafting Mode the leveling modules' rows are not shown at all, and what they stock is neither bought at a
-- vendor nor taken out of the bank; what they keep stays kept. The push's own work, the bank, mail, vendors, the house,
-- selling, the job board, Merchant's Favor and the money makers stay.
local HIDES = {Dungeons = true, Party = true, Leveling = true, Quests = true, ['Class kit'] = true, Training = true,
               Fishing = true, Camping = true, ['First Aid'] = true, Cooking = true, Potions = true,
               ['Experience food'] = true, Supplies = true, Gear = true, Library = true, Hunter = true, Rogue = true,
               Shaman = true, Mage = true, Pace = true}
local C = FS.module('Crafting', {
    job = 'Crafting Mode (the account on its next legacy push) and the legacy pace while leveling.',
    saved = {version = 1, limit = 30000},
    mode = {shows = {now = true, steps = true, soon = 'town', way = 'near'}, hides = HIDES, side = true},   -- MODE-01
    settings = {
        {key = 'on', default = false, scope = 'account',
         words = 'Crafting Mode: every character works on the next legacy push (account-wide)'},
        {key = 'sellDuring', default = true, scope = 'account',
         words = 'Crafting Mode: keep selling your loot at the house (its gold funds the push)'},
    },
})
C.NOUN = {Alchemy = 'Alchemist', Blacksmithing = 'Blacksmith', Enchanting = 'Enchanter', Engineering = 'Engineer',
          Leatherworking = 'Leatherworker', Tailoring = 'Tailor', Cooking = 'Cook', ['First Aid'] = 'First Aid'}
C.RANK_COST = {Journeyman = 500, Expert = 5000, Artisan = 50000}    -- the guide's fee when no trainer list names it
C.SECONDARY_ORDER = {Cooking = 2, ['First Aid'] = 4}                -- PROF-04f: Cooking > Fishing > First Aid
C.MORE_IN_CITY = 3           -- PROF-38a: in a city every step whose parts are here shows; at most this many (ours)
C.GROUP_GAP = 3              -- JOURNEY-06l: a recipe coming back within this many points is one step with it (ours)
C.AHEAD_STACKS = 2           -- JOURNEY-06e: the push's vendor parts bought ahead, at most this many stacks past the visit's (ours)
C.LOGIN_MINUTES = 5          -- JOURNEY-07f: logging into a helper and back, in minutes of his time (ours)
C.SMALL_GOLD = 5000          -- JOURNEY-07f: with no gold rate measured yet, a top-up this cheap is bought (ours)
C.DEAR_OVER = 1.5            -- CITY-21c: the house's own price this far over the usual leaves the part to its helper (ours)
-- JOURNEY-07f: what a helper's login is worth in gold (his rate over C.LOGIN_MINUTES).
function C.loginWorth()
    local r = FS.ask('Gold', 'rate') or 0
    if r > 0 then return r * C.LOGIN_MINUTES / 60 end
    return C.SMALL_GOLD
end
-- JOURNEY-07f: the parts another of ours would make that this visit buys at the house instead: {[item] = {count, unit}}.
local insteadNow = {}
-- JOURNEY-06h (11-29: "have me running all over the place instead of crafting to 150": the route, worked out again after
-- every point on what the bags held then, chose Iron Shield Spike for one craft at a time, 6 Iron Bars at the house each):
-- in a city the push's route is set once for the visit, when it is first planned there, and kept until the visit ends,
-- its profession or mark changes, or the skill passes its end; everything is fetched, bought and made on that one plan.
local frozen = {}                    -- [char|prof] = {route, visit (its start), goal}
-- JOURNEY-06m (11-30: "if you are sending me on a mission to get a recipe from far away the crafting rows should at least
-- remain and stay the same while i venture out"): out of a city the last visit's route is kept; the next city's visit
-- plans anew.
function C.frozenRoute(cr, prof, route, goal)
    local v = FS.ask('Errands', 'visit')
    local k = tostring(cr) .. '|' .. tostring(prof)
    local f = frozen[k]
    local last = f and f.route.segments and f.route.segments[#f.route.segments]
    local s = FS.ask('Professions', 'skill', prof, cr) or 0
    local live = f and f.goal == goal and last and s < math.min(last.to, goal)
    if live and (not v or f.visit == v.at) then return f.route end
    frozen[k] = {route = route, visit = v and v.at or nil, goal = goal}
    return route
end
C.thaw = function() frozen = {} end

local function me() return FS.game.me() end
local function short(char) return tostring(char or ''):match('^(.-)%-') or tostring(char) end
-- JOURNEY-07a (11-29: "the todo should go from character to character that can help tidwell, then lastly log back into
-- tidwell"): the helpers still holding jobs for the crafter, most jobs first, never the one playing nor the crafter.
function C.tour(skip)
    local list = {}
    local cr = C.crafter()
    for c, n in pairs(FS.ask('Job board', 'counts') or {}) do
        if c ~= skip and c ~= cr and n > 0 then
            local makes = false                             -- JOURNEY-07b: who makes a part goes after who sends it things
            for _, j in ipairs(FS.ask('Job board', 'jobs', c) or {}) do if j.kind == 'make' then makes = true end end
            list[#list + 1] = {char = c, n = n, makes = makes}
        end
    end
    table.sort(list, function(a, b)
        if a.makes ~= b.makes then return not a.makes end
        if a.n ~= b.n then return a.n > b.n end
        return a.char < b.char
    end)
    return list
end
local function tourWords(list, from)
    local rest = {}
    for i = from, #list do rest[#rest + 1] = short(list[i].char) end
    return rest
end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function cm() local s = C:saved(); return type(s.cm) == 'table' and s.cm or nil end
function C.on() return cm() ~= nil end
-- The push character: whose push the account works on now.
function C.crafter() local x = cm(); return x and x.char or nil end

------------------------------------------------------------------------------------------------ on and off
local syncing = false
local function sync()
    syncing = true
    local v = C.on()
    if FS.setting(C.name, 'on') ~= v then FS.setSetting(C.name, 'on', v) end
    syncing = false
end
local function changed()
    C:announce('changed')
    C:announce('steps')
end
local function pushWords(p)
    local names = {}
    for _, c in ipairs(p and p.crafts or {}) do names[#names + 1] = string.format('%s %d', c.prof, c.skill or 0) end
    if p and p.fishing then names[#names + 1] = string.format('Fishing %d', p.fishing.skill or 0) end   -- JOURNEY-06c
    return string.format("%s's %s to %d", short(p and p.char), table.concat(names, ', '), p and p.mark or 150)
end
-- The push the account takes now (Craft routes' candidate): its character and mark, kept until it reaches its mark.
local function profOf(p) return p and p.crafts and p.crafts[1] and p.crafts[1].prof or nil end
local function pick(x, said)
    local cand = FS.ask('Craft routes', 'candidate')
    x.char, x.mark = cand and cand.char or nil, cand and cand.mark or nil
    x.secondary = cand and cand.secondary or nil                                   -- JOURNEY-06c
    x.prof = profOf(cand)                                                          -- JOURNEY-06d: one profession
    if cand and said then FS.game.say(said .. pushWords(cand) .. '.') end
    return cand
end
-- JOURNEY-06 (11-29): on for the whole account, on the push that picks itself; off.
function C.start()
    if C.on() then return end
    local x = {at = FS.game.time()}
    C:saved().cm = x
    local cand = pick(x)
    FS.game.say('Crafting Mode for every character: ' .. (cand and pushWords(cand) or 'the next legacy push, once the routes are worked out')
        .. '. Leveling waits on every character until it is done or you stop it.')
    sync()
    changed()
end
function C.stop(said)
    if not C.on() then return end
    C:saved().cm = nil
    FS.game.say(said or 'Leveling: every character is back on its own journey (MODE-01).')
    sync()
    changed()
end
-- The Director's ask: while Crafting Mode is on it is in control on every character (account-wide, 11-29).
function C.holds() return C.on() end

-- JOURNEY-06a (11-29): once the push reaches its mark the next push starts by itself, with a chat line; with none
-- left Crafting Mode ends. A push picked before the routes were worked out is picked once they are.
function C.advance()
    local x = cm()
    if not x or not FS.ask('Craft routes', 'built') then return false end
    local cur = x.char and FS.ask('Craft routes', 'push', x.char)
    -- JOURNEY-06d (11-29): a push picked before one profession at a time (no profession kept) is picked again, once
    local before = x.char and not x.prof and not x.secondary and cur and profOf(cur) ~= nil
    if before then
        pick(x, 'One profession at a time (JOURNEY-06d): ')
        changed()
        return true
    end
    if x.char and cur and cur.mark == x.mark and (#(cur.crafts or {}) > 0 or cur.fishing) and cur.secondary == x.secondary
            and profOf(cur) == x.prof then
        return false
    end
    local was, mark, wasProf = x.char, x.mark, x.prof
    local cand = FS.ask('Craft routes', 'candidate')
    if not cand then
        C.stop(was and string.format('Crafting Mode done: %s reached %d. No push is left, crafts or secondaries; the switch '
            .. 'is back on Leveling and every character on its own journey (JOURNEY-06a).', short(was), mark or 150) or nil)
        return true
    end
    pick(x, was and string.format('%s reached %d. Next push: ', short(was) .. (wasProf and ("'s " .. wasProf) or ''),
        mark or 150) or 'Crafting Mode: ')
    changed()
    return true
end

------------------------------------------------------------------------------------------------- where things are
-- PROF-29c (12-09, Lenna in Stormwind just logged in: "Learn Woolen Cape" pointed at Ironforge's trainer for a minute):
-- before Travel knows where he stands, the yards are the game's own position's, so a trainer in his city is nearest
local function nearestNpc(npcs)
    local best, bestYd, first, pos
    for _, id in ipairs(npcs or {}) do
        local n = FS.ask('World', 'npc', id)
        if n and n.map then
            first = first or n
            local yd = FS.ask('Travel', 'yards', n)
            if yd == nil and FS.ask('Travel', 'here') == nil then
                if pos == nil then pos = FS.game.position() or false end
                if pos and pos.wx then yd = FS.ask('Travel', 'apart', pos, n) end
            end
            if yd and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
        end
    end
    best = best or first
    return best and {map = best.map, x = best.x, y = best.y, name = best.name, npc = best.id} or nil
end
local function trainersOf(prof)
    local side = (FS.ask('Characters', 'me') or {}).side
    local out = {}
    for _, t in ipairs(FS.ask('World', 'trainersOf', prof) or {}) do
        if not t.spec and (not side or not t.side or tostring(t.side):find(side, 1, true)) then out[#out + 1] = t.npc end
    end
    return out
end
-- PROF-33: anvil and forge crafts are made at the blacksmith trainer, one stop with its lessons.
local function stationPlace(station)
    if not station then return nil end
    local s = station:lower()
    if s:find('anvil') or s:find('forge') then return nearestNpc(trainersOf('Blacksmithing')) end
    return nil
end

local trainerOpen = nil     -- the npc of a profession trainer's open window
local trainerName = nil     -- and its name (DATA-13b: the learn row names it)
local function atTrainer(npcs)
    if not trainerOpen then return false end
    for _, n in ipairs(npcs or {}) do if n == trainerOpen then return true end end
    return false
end

------------------------------------------------------------------------------------------------- the crafter's plan
-- PROF-04f, MAIL-29: every primary craft before Cooking, then First Aid; the lowest skill first.
local function profRank(prof)
    if ({Alchemy = 1, Blacksmithing = 1, Engineering = 1, Enchanting = 1, Leatherworking = 1, Tailoring = 1})[prof] then return 1 end
    return C.SECONDARY_ORDER[prof] or 5
end
local function sortProfs(out)
    table.sort(out, function(a, b)
        if profRank(a.prof) ~= profRank(b.prof) then return profRank(a.prof) < profRank(b.prof) end
        if a.skill ~= b.skill then return a.skill < b.skill end
        return a.prof < b.prof
    end)
    return out
end
-- The push character's professions and their routes: its legacy crafts under the push's mark, each on its route to the
-- mark by the gold up front (PROF-70); once no primary push is left, its secondary push's craft (JOURNEY-06c).
function C.profs(char)
    char = char or me()
    local out = {}
    local push = FS.ask('Craft routes', 'push', char)
    for _, e in ipairs(push and push.crafts or {}) do
        out[#out + 1] = {prof = e.prof, route = e.route, goal = push.mark or 150, push = true}
    end
    for _, p in ipairs(out) do p.skill = FS.ask('Professions', 'skill', p.prof, char) or p.route.from or 0 end
    return sortProfs(out)
end

-- The crafts a stretch takes between two skills (a step cut at the path's top).
local function craftsBetween(route, from, to)
    local n = 0
    for x = from, to - 1 do
        local e = route.perAt and route.perAt[x]
        if e then n = n + (e.crafts or 0) end
    end
    return n
end

local function learnedNow(prof, name, char)
    local book = FS.ask('Professions', 'book', prof, char)
    for k, r in pairs(book or {}) do
        if type(k) == 'number' and type(r) == 'table' and r.name and r.name:lower() == tostring(name):lower() then return r.learned == true, k, r end
    end
    return nil
end
local function bagSlotOf(item)
    for bag, cont in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
            if tostring(FS.game.itemId(e.item)) == tostring(item) then return bag, slot end
        end
    end
end

local function partsWhy(seg, frac)
    local list = {}
    for item, n in pairs(seg.parts or {}) do
        local need = math.ceil(n * frac - 1e-6)
        local b = FS.ask('Craft routes', 'base', item)
        local held = FS.ask('Characters', 'count', item) or 0
        list[#list + 1] = string.format('%d %s (%d held%s)', need, nameOf(item), held,
            b and (', ' .. b.how .. ' ' .. money(math.floor(b.cost + 0.5))) or '')
    end
    table.sort(list)
    return table.concat(list, ', ')
end

-- MONEY-02c, PROF-65: the push's gold ranks right after the reserve; past it the crafts go gold first, each buy paid
-- by what its products sell for (sales his scans confirmed, AH-59c). MONEY-24: the push's whole crafts rank in plan
-- order (`order`: the craft's place among the plan's asks), each copper worth the same, so an earlier craft is paid first.
C.PUSH_PER = 1e6
local function minutesFor(p, cost, value, order)
    if p.push then
        if order then return math.max(1, cost or 0) * (C.PUSH_PER - order) end
        return FS.ask('Crafting', 'pushMinutes') or 1e6
    end
    -- PROF-12 (the Gear worker's hook): under the skill that makes a piece one of ours would wear, leveling counts as
    -- that gear: its minutes come on top
    local g = FS.ask('Gear', 'gearAt', C.crafter(), p.prof)
    local gear = (g and (p.skill or 0) < (g.skill or 0)) and (g.minutes or 0) or 0
    return (FS.ask('Gold', 'minutes', math.max(0, value or 0)) or 0) + gear
end

-- 11-29: a wait for gold says what holds his gold (Ashgrove had 2g 6s and read "Waits for gold: 8s").
local function goldWait(cost)
    local w = 'Waits for gold: ' .. money(cost)
    local keep, _, repairs = FS.ask('Gold', 'reserve')
    if (keep or 0) > 0 and (FS.ask('Gold', 'spendable') or 0) < (cost or 0) then
        w = w .. ' (' .. money(keep) .. ((repairs or 0) > 0 and ' kept for your next spells and repairs)' or ' kept for your next spells)')
    end
    return w
end

------------------------------------------------------------------------------------------- this visit's crafts
-- What the crafter holds of an item for this visit: bags, bank and what is on its way to it by mail.
-- JOURNEY-06k (11-30: "3 times i went to the auction house and was done, just to leave and get the mail and it send me
-- right back"): what the playing crafter bought at the house and waits in its mailbox is held too (AH-48): it was paid;
-- counted as still to buy, its craft asked the gold again, the next crafts waited for it and came up one by one after
-- each mail collect.
local function heldOf(cr, item)
    local n = (FS.ask('Characters', 'count', tostring(item), 'bags', cr) or 0) + (FS.ask('Characters', 'count', tostring(item), 'bank', cr) or 0)
    for _, src in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(src, 'transit', cr) or {}) do
            if t.item and tostring(FS.game.itemId(t.item) or t.item) == tostring(item) then n = n + (t.count or 0) end
        end
    end
    if cr == me() then n = n + (FS.ask('Bought', 'transit', tostring(FS.game.itemId(item) or item)) or 0) end
    -- PROF-11 (the Gear worker's hook): what the crafter's planned gear takes of its parts is not the skill crafts'
    n = n - (FS.ask('Gear', 'kept', cr, item) or 0)
    return math.max(0, n)
end
-- A stretch's parts a craft, each with the source its route picked (PROF-20): {{item, count, u}}.
local function partsOf(sg)
    if sg.partUnits and #sg.partUnits > 0 then return sg.partUnits end
    local out = {}
    for _, p in ipairs(sg.c and sg.c.r and sg.c.r.parts or {}) do out[#out + 1] = {item = tostring(p.item), count = p.count or 1} end
    return out
end
-- A part made by one of the crafter's own learned recipes (its own profession's, or another window of its own:
-- smelting), PROF-20a; else nil.
local function ownMake(cr, u)
    if not (u and u.how == 'make' and u.recipe) then return nil end
    local learned, spell = learnedNow(u.prof, u.recipe, cr)
    if learned or (u.own and learned == nil) then return spell or u.spell end
    return nil
end
-- A part another of ours makes (PROF-23): the first playing character that learned its recipe.
local function otherMaker(cr, u)
    if not (u and u.how == 'make' and u.recipe) or ownMake(cr, u) then return nil end
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        if c ~= cr and learnedNow(u.prof, u.recipe, c) then
            local _, spell, e = learnedNow(u.prof, u.recipe, c)
            return c, spell, e
        end
    end
    return nil
end
-- PROF-20a: how many crafts of a part list this visit can make, up to `want`: a part held counts first; one bought this
-- visit (`buyable`) has no limit; one the crafter's own recipe makes counts what that recipe can make this visit; one
-- another of ours makes counts when `others` says so (the job board's ask); a gathered one only what is held.
local function canMake(cr, parts, want, depth, buyable, others, heldOnly)
    local k = want
    for _, p in ipairs(parts) do
        local per, u = p.count or 1, p.u
        local held = heldOf(cr, p.item)
        local avail = held
        local inst = insteadNow[tostring(p.item)]
        if u and (u.how == 'vendor' or u.how == 'house') and buyable(u, p.item) then avail = math.huge
        elseif inst and not heldOnly then avail = held + inst.count                          -- JOURNEY-07f
        elseif u and ownMake(cr, u) and depth < 4 then
            local subN = math.ceil(math.max(0, want * per - held) / math.max(1, u.qty or 1) - 1e-9)
            avail = held + (subN > 0 and canMake(cr, u.partUnits or {}, subN, depth + 1, buyable, others, heldOnly) or 0)
                * math.max(1, u.qty or 1)
        elseif u and u.how == 'make' and others then avail = math.huge end
        k = math.min(k, math.floor((avail + 1e-9) / per))
        if k <= 0 then return 0 end
    end
    return math.max(0, k)
end
-- The crafts a visit makes for n crafts of a part list: the crafter's own part crafts (PROF-20a: only as far as the craft
-- they are for is made this visit, what is held of the part counted first; deepest first), the parts another of ours
-- makes (PROF-23: this visit's count), and every part with its count and source.
local function visitOf(cr, parts, n, buyable, out, depth, forName)
    depth = depth or 0
    local k = canMake(cr, parts, n, depth, buyable, false)
    for _, p in ipairs(parts) do
        local per, u = p.count or 1, p.u
        local need = n * per
        local held = heldOf(cr, p.item)
        local spell = ownMake(cr, u)
        if spell and depth < 4 then
            local subN = math.max(0, math.ceil((k * per - held) / math.max(1, u.qty or 1) - 1e-9))
            if subN > 0 then
                local first = #out.parts + 1
                visitOf(cr, u.partUnits or {}, subN, buyable, out, depth + 1, nameOf(p.item))
                local buys = false                                -- MONEY-24b: whether its own parts are bought
                for i = first, #out.parts do
                    local pt = out.parts[i]
                    if (pt.how == 'vendor' or pt.how == 'house') and (pt.need or 0) - (pt.held or pt.need or 0) > 0 then buys = true end
                end
                -- what the held alone make of it (nothing bought): those go ahead while the craft waits for gold
                local fromHeld = buys and canMake(cr, u.partUnits or {}, subN, depth + 1, function() return false end, false) or subN
                out.subs[#out.subs + 1] = {item = p.item, count = subN, spell = spell, prof = u.prof, recipe = u.recipe,
                                           forName = forName, depth = depth, buys = buys, fromHeld = fromHeld,
                                           parts = u.partUnits, qty = u.qty}
            end
            out.parts[#out.parts + 1] = {item = p.item, need = math.min(need, held), how = 'held'}
        elseif insteadNow[tostring(p.item)] then                                             -- JOURNEY-07f
            local inst = insteadNow[tostring(p.item)]
            out.parts[#out.parts + 1] = {item = p.item, need = math.min(need, held + inst.count), held = held, how = 'house',
                                         cost = inst.unit, instead = true}
        else
            local maker, mspell, e = otherMaker(cr, u)
            if maker then
                -- the job board's ask: what this visit's craft takes once the other parts are here, none while it
                -- cannot be made (PROF-20a)
                local kk = canMake(cr, parts, n, depth, function() return true end, true)
                local units = math.max(0, kk * per - held)
                if units > 0 then
                    out.makes[#out.makes + 1] = {maker = maker, prof = u.prof, name = u.recipe, spell = mspell,
                        item = (e and e.item) or p.item, units = units, qty = math.max(1, u.qty or 1),
                        count = math.ceil(units / math.max(1, u.qty or 1) - 1e-9)}
                end
                out.parts[#out.parts + 1] = {item = p.item, need = math.min(need, held), how = 'held'}
            else
                out.parts[#out.parts + 1] = {item = p.item, need = need, held = held, how = u and u.how or 'held',
                                             cost = u and u.cost}
            end
        end
    end
    return k
end

-- JOURNEY-06e: the vendor parts of a push's every craft to its mark, its own part crafts' too (gross: what is held is
-- counted where it is bought): {[item] = {n, unit}}.
local function vendorAhead(cr, route, s, goal)
    local out = {}
    local function add(parts, n, depth)
        for _, pt in ipairs(parts) do
            local u = pt.u
            local need = n * (pt.count or 1)
            if u and u.how == 'vendor' then
                local x = out[tostring(pt.item)] or {n = 0, unit = u.cost}
                x.n = x.n + need
                out[tostring(pt.item)] = x
            elseif u and depth < 4 and ownMake(cr, u) then
                add(u.partUnits or {}, math.ceil(need / math.max(1, u.qty or 1) - 1e-9), depth + 1)
            end
        end
    end
    for _, sg in ipairs(route.segments or {}) do
        if sg.to > s and sg.from < goal then
            local n = math.ceil(craftsBetween(route, math.max(s, sg.from), math.min(sg.to, goal)) - 1e-6)
            if n > 0 then add(partsOf(sg), n, 0) end
        end
    end
    return out
end

-- PROF-36: the open window's crafts lead (a stable sort: the rest keep their order).
function C.windowFirst(list, profOf)
    local open = FS.ask('Professions', 'current')
    if not open then return list end
    local first, rest = {}, {}
    for _, s in ipairs(list) do
        if profOf(s) == open and not s.wait then first[#first + 1] = s else rest[#rest + 1] = s end
    end
    if #first == 0 then return list end
    for _, s in ipairs(rest) do first[#first + 1] = s end
    return first
end

-- The nearest vendor of his side that sells an item (World's, met first), as a place.
local function vendorPlace(item)
    local side = (FS.ask('Characters', 'me') or {}).side
    local ids = {}
    for _, id in ipairs(FS.ask('World', 'vendorsOf', FS.game.itemId(item) or item) or {}) do
        local n = FS.ask('World', 'npc', id)
        if n and (not side or not n.side or n.side == 'AH' or tostring(n.side):find(side, 1, true)) then ids[#ids + 1] = id end
    end
    return nearestNpc(ids)
end

-- MONEY-24: a whole craft's house part, asked of Buying as paid by the craft's own ask (funds), merged by item.
local function houseBuy(out, item, count, unit, why)
    for _, h in ipairs(out.houseBuys) do
        if h.item == item and h.funds then
            h.count = h.count + count
            h.maxUnit = math.max(h.maxUnit or 0, unit or 0)
            return
        end
    end
    out.houseBuys[#out.houseBuys + 1] = {item = item, count = count, maxUnit = unit, part = true, funds = true,
                                         urgency = 'soon', why = why}
end

-- PROF-51, PROF-52, PROF-54 (11-15: "it still is trying to get her to buy an arclight spanner. this has to stop now"):
-- a step's tool: in the bags or worn, nothing; in the bank, the Bank row takes it out; on its way, it waits for the mail;
-- on another of ours, the job board mails it (PROF-54); held by nobody of ours, bought once: from the nearest vendor
-- that sells it (Gold pays, World's own price), else at the house.
local toolSeen
local function toolStep(out, cr, item, recipe, p, city, mine)
    if toolSeen[item] then return end
    toolSeen[item] = true
    local where = FS.ask('Professions', 'toolWhere', item, cr)
    if where == 'bank' then
        if city then out.stock[#out.stock + 1] = {item = item, bags = 1, get = {'bank'}, urgency = 'soon', why = 'A tool for ' .. recipe} end
        return
    end
    if where ~= nil then return end                                          -- bags, worn, on its way, another's
    local id = 'craft:tool:' .. item
    local v = FS.ask('World', 'vendorPrice', item)
    local price = v and v.unit and v.unit > 0 and not (v.faction and (v.rank or 0) > 3) and v.unit or nil
    if price then
        out.spend[#out.spend + 1] = {id = id, cost = price, minutes = minutesFor(p, price, 0), words = 'Buy ' .. nameOf(item),
                                     why = 'A tool for ' .. recipe .. ': nobody of yours holds one (PROF-51)'}
        local paid = FS.ask('Gold', 'funded', id) == true
        if paid then out.stock[#out.stock + 1] = {item = item, bags = 1, get = {'vendor'}, urgency = 'soon', why = 'A tool for ' .. recipe} end
        local place = vendorPlace(item)
        table.insert(out.steps, 1, {key = 'tool:' .. item,
            words = string.format('Buy %s from %s (%s)', nameOf(item), tostring(place and place.name or 'a vendor'), money(price)),
            place = place, wait = (not paid) and goldWait(price) or nil,
            why = 'A tool for ' .. recipe .. ': nobody of yours holds one, so one is bought (PROF-51)'})
    elseif FS.ask('House prices', 'usual', item) then
        out.houseBuys[#out.houseBuys + 1] = {item = item, count = 1, minutes = minutesFor(p, FS.ask('House prices', 'usual', item), 0),
                                             urgency = 'soon', why = 'A tool for ' .. recipe .. ' (PROF-51)'}
        table.insert(out.steps, 1, {key = 'tool:' .. item, words = 'Buy ' .. nameOf(item) .. ' at the house',
            wait = 'Bought at the auction house', why = 'A tool for ' .. recipe .. ': nobody of yours holds one (PROF-51)'})
    else
        table.insert(out.steps, 1, {key = 'tool:' .. item, words = 'Find ' .. nameOf(item),
            wait = 'No vendor or listing known for it', why = 'A tool for ' .. recipe .. ': nobody of yours holds one (PROF-51)'})
    end
end

-- Everything the crafter does next: {steps, stock, houseBuys, spend, wants}. Worked out once a change.
local planGen, planMemo, spendSig = 0, nil, nil
local paceMemo
local function dirty() planGen = planGen + 1; planMemo = nil; paceMemo = nil end
-- what Gold has paid is read in the plan: a new gold plan lets it go, whichever listener hears 'Gold.plan' first (11-29:
-- Buying read our house buys on the new plan before we heard it, and kept the unpaid ones a second)
local goldSeen
local function goldMoved()
    local n = (FS.bus.counts or {})['Gold.plan'] or 0
    if n ~= goldSeen then goldSeen = n; dirty() end
end
-- A character's crafts on the given professions ({prof, route, goal, push}) as steps, with what they keep, buy and ask
-- of Gold: the push's in Crafting Mode, the pace's catch-up while leveling (opts.pace).
function C.planFor(cr, profs, opts)
    opts = opts or {}
    local out = {steps = {}, stock = {}, houseBuys = {}, spend = {}, wants = {items = {}, why = {}, makes = {}, tools = {}, push = {},
                                                                              gold = 0}}
    local mine = cr == me()
    local city = mine and FS.ask('Professions', 'inCity') or false
    local crafts = 0
    local blockedBy                                -- MONEY-24: the first whole craft Gold has not paid for
    toolSeen = {}
    local funded = function(id) return FS.ask('Gold', 'funded', id) == true end
    local push = (not opts.pace) and FS.ask('Craft routes', 'push', cr) or nil
    local stockBy, stockOrder = {}, {}            -- JOURNEY-06e: this visit's parts, one each, summed over its crafts
    insteadNow = {}                               -- JOURNEY-07f: worked out anew for this plan
    local ahead, aheadProf                        -- JOURNEY-06e: the push's vendor parts to its mark
    for _, p in ipairs(profs) do
        local route, prof = p.route, p.prof
        if p.push and not opts.pace then route = C.frozenRoute(cr, prof, route, p.goal) end   -- JOURNEY-06h, 06m
        if city and p.push and not opts.pace then
            ahead, aheadProf = ahead or {}, aheadProf or p
            for item, x in pairs(vendorAhead(cr, route, p.skill, p.goal)) do
                local a = ahead[item] or {n = 0, unit = x.unit}
                a.n = a.n + x.n
                a.unit = a.unit or x.unit
                ahead[item] = a
            end
        end
        -- the materials the routes use, for the job board (PROF-64, MONEY-02f)
        for item, n in pairs(route.uses or {}) do
            out.wants.items[item] = math.max(out.wants.items[item] or 0, n)
            out.wants.why[item] = out.wants.why[item] or (prof .. ' to ' .. p.goal)
            if p.push then out.wants.push[item] = true end                          -- MAIL-03: a need, mailed whatever it sells for
        end
        -- PROF-54: the tools the route needs that another of ours holds are mailed to the crafter (the job board)
        for item, tl in pairs(route.tools or {}) do
            out.wants.tools[item] = out.wants.tools[item] or {prof = prof, why = string.format('%s to %d: %s needs it',
                prof, p.goal, tostring(tl.recipe))}
        end
        local s = p.skill
        local _, max = FS.ask('Professions', 'skill', prof, cr)
        local level = (FS.ask('Characters', 'char', cr) or {}).level or 1
        -- PROF-08: at a cap under 300 the next rank is trained once the skill, the level and the gold are there
        if max and s >= max and max < 300 then
            for _, t in ipairs(route.trainings or {}) do
                if t.at >= max then
                    local id = 'craft:rank:' .. prof
                    local npcs = trainersOf(prof)
                    local names = {t.word .. ' ' .. (C.NOUN[prof] or prof), t.word .. ' ' .. prof}
                    local cost = C.RANK_COST[t.word] or 0
                    local lessons = FS.ask('Craft routes', 'lessons', prof, cr)
                    for _, n in ipairs(names) do
                        local L = lessons and lessons.byName[n:lower()]
                        if L and L.cost then cost = L.cost end
                    end
                    out.spend[#out.spend + 1] = {id = id, cost = cost, minutes = minutesFor(p, cost, 0),
                                                 words = 'Train ' .. t.word .. ' ' .. prof, why = prof .. ' is at its cap'}
                    local wait
                    if level < t.level then wait = string.format('%s %s needs level %d', t.word, prof, t.level)
                    elseif not funded(id) then wait = goldWait(cost) end
                    out.steps[#out.steps + 1] = {key = 'rank:' .. prof, words = 'Train ' .. t.word .. ' ' .. prof,
                        why = string.format('%s %d of %d: the cap rises at the trainer (PROF-08), %s', prof, s, max, money(cost)),
                        place = (not atTrainer(npcs)) and nearestNpc(npcs) or nil, wait = wait, lessons = names}
                    break
                end
            end
        else
            local seg
            for _, sg in ipairs(route.segments or {}) do if sg.to > s and sg.from < p.goal then seg = sg; break end end
            if not seg then
                local b = route.blockers and route.blockers[1]
                if b then out.steps[#out.steps + 1] = {key = 'blocked:' .. prof, words = prof .. ': stuck at ' .. tostring(b.at),
                    why = b.why, wait = 'Nothing sold, gathered or made gives skill here'} end
            else
                local c = seg.c
                local learned = (c.how == 'known' or c.how == 'auto') or learnedNow(prof, c.r.name, cr) == true
                -- JOURNEY-06g (11-29: "get all the materials, and then craft it all at the forge in one go for as many
                -- skill ups as we can in one go. if we have to stop at the trainer to learn a new recipe as we skill up
                -- that should be the only exception. we should carry on us patterns we pre bought"): the push in a city
                -- is planned to its mark at once: every craft a step, its materials fetched and bought together (as far as
                -- Gold pays, in plan order), and each recipe still to learn a step just before its craft, live once the
                -- skill reaches it (the trainer's), its pattern bought ahead and carried (a vendor's or the house's)
                local whole = p.push and not opts.pace                   -- JOURNEY-06m: in a city or out of one
                local function learnStep(sg, cc, reach)
                    local id = 'craft:learn:' .. prof .. ':' .. cc.r.name
                    local src = cc.src or {}
                    if (cc.fee or 0) > 0 then
                        out.spend[#out.spend + 1] = {id = id, cost = cc.fee, minutes = minutesFor(p, cc.fee, sg.gold, #out.spend),
                                                     words = 'Learn ' .. cc.r.name, why = prof .. ' route'}
                    end
                    local gold = (cc.fee or 0) <= 0 or funded(id)
                    local wait = (not gold) and goldWait(cc.fee) or nil
                    local early = (not reach) and string.format('Learned at %s %d (you are %d)', prof, cc.learn or sg.from, s) or nil
                    if cc.how == 'trainer' then
                        -- DATA-13b (12-09, Lenna Mendwell: "there is no heavy woolen gloves available at the trainer"): the
                        -- trainers' reads now, not the plan's (the app's plan holds until the next load): a trainer that
                        -- refused it to him is passed, one that asks more skill makes the step wait for it; the row names
                        -- the trainer (trainers stand together in a city)
                        local npcs, at, refused = FS.ask('Craft routes', 'teachers', prof, cr, cc.r.name)
                        npcs = npcs or src.npcs
                        if at and at > s and reach then early = string.format('Learned at %s %d (you are %d)', prof, at, s) end
                        local nobody
                        if npcs and #npcs == 0 then
                            local names = {}
                            for _, n in ipairs(refused or {}) do
                                local w = FS.ask('World', 'npc', n)
                                names[#names + 1] = w and w.name or tostring(n)
                            end
                            nobody = string.format('No trainer seen teaches it to you: %s showed it unavailable',
                                table.concat(names, ', '))
                        end
                        local place = (not atTrainer(npcs)) and nearestNpc(npcs) or nil
                        local by = place and place.name or (atTrainer(npcs) and trainerName) or nil
                        out.steps[#out.steps + 1] = {key = 'learn:' .. prof .. ':' .. cc.r.name,
                            words = string.format('Learn %s (%s)', cc.r.name, money(cc.fee or 0)) .. (by and (' · ' .. by) or ''),
                            wait = nobody or early or wait, lessons = {cc.r.name}, place = (not nobody) and place or nil,
                            why = string.format('%s %d to %d: the route learns it at the trainer (PROF-29)', prof, sg.from, sg.to)}
                    elseif cc.how == 'held' or cc.how == 'vendor' or cc.how == 'house' then
                        local item = src.item or (cc.r.book and tostring(cc.r.book))
                        local bag, slot
                        if mine then bag, slot = bagSlotOf(item) end                 -- (both values: `a and f()` keeps one)
                        if bag and slot then                                           -- PROF-28: read where he stands
                            out.stock[#out.stock + 1] = {item = item, bags = 1, get = {}, urgency = 'soon',
                                                         why = 'A pattern to learn: ' .. cc.r.name .. ' (JOURNEY-06g)'}
                            out.steps[#out.steps + 1] = {key = 'read:' .. tostring(item), words = 'Learn ' .. cc.r.name,
                                act = (not early) and {type = 'item', item = 'item:' .. tostring(FS.game.itemId(item) or item)} or nil, wait = early,   -- OTHER-19
                                why = 'The pattern is in your bags (PROF-28)'}
                        elseif (FS.ask('Characters', 'count', item, 'bank', cr) or 0) > 0 then
                            out.stock[#out.stock + 1] = {item = item, bags = 1, get = {'bank'}, urgency = 'soon',
                                                         why = 'A pattern to learn: ' .. cc.r.name}
                            out.steps[#out.steps + 1] = {key = 'fetch:' .. tostring(item),
                                words = 'Take ' .. nameOf(item) .. ' from the bank', place = nil,
                                wait = 'The Bank row takes it out', why = 'A pattern the route learns (PROF-28b)'}
                        elseif cc.how == 'vendor' then
                            if gold then out.stock[#out.stock + 1] = {item = item, bags = 1, get = {'vendor'}, urgency = 'soon',
                                                                       why = 'A pattern the route learns: ' .. cc.r.name} end
                            -- PROF-27, PROF-26b: for the character in Crafting Mode the trip is a row however far
                            out.steps[#out.steps + 1] = {key = 'buy:' .. tostring(item),
                                words = string.format('Buy %s from %s (%s)', nameOf(item), tostring(src.name or 'a vendor'), money(cc.fee or 0)),
                                place = src.map and {map = src.map, x = src.x, y = src.y, name = src.name, npc = src.npc} or nil,
                                wait = wait, why = string.format('%s %d to %d: its pattern (PROF-26)', prof, sg.from, sg.to)}
                        elseif cc.how == 'house' then
                            out.houseBuys[#out.houseBuys + 1] = {item = item, count = 1, minutes = minutesFor(p, cc.fee, sg.gold),
                                why = 'A pattern the route learns: ' .. cc.r.name, urgency = 'soon', part = whole or nil}
                            out.steps[#out.steps + 1] = {key = 'house:' .. tostring(item), words = 'Buy ' .. nameOf(item) .. ' at the house',
                                wait = 'Bought at the auction house', why = 'Listed at ' .. money(cc.fee or 0)}
                        end
                    end
                end
                if not learned and not whole then
                    learnStep(seg, c, true)
                else
                    -- the craft and, in a city, the steps after it whose parts are here (PROF-38, PROF-38a)
                    local segs, idx = {}, nil
                    for i, sg in ipairs(route.segments) do if sg == seg then idx = i end end
                    local wholeJob = p.push and not opts.pace                  -- JOURNEY-06g: the helpers' jobs to the mark
                    for i = idx, #route.segments do
                        local sg = route.segments[i]
                        if sg.from >= p.goal then break end
                        if not whole then
                            if #segs > 0 and (not (city or (p.push and not opts.pace)) or #segs >= C.MORE_IN_CITY) then break end   -- PROF-01j
                            local cc = sg.c
                            if #segs > 0 and not ((cc.how == 'known' or cc.how == 'auto') or learnedNow(prof, cc.r.name, cr) == true) then break end
                        end
                        segs[#segs + 1] = sg
                    end
                    -- the job board's ask (PROF-20a, PROF-23): this visit's parts another of ours makes, the steps a
                    -- visit to a city would show, whether he stands in one or not
                    local visitSegs = {}
                    for i = idx, #route.segments do
                        local sg = route.segments[i]
                        if sg.from >= p.goal then break end
                        if not wholeJob then
                            if #visitSegs >= C.MORE_IN_CITY then break end
                            local cc = sg.c
                            if #visitSegs > 0 and not ((cc.how == 'known' or cc.how == 'auto') or learnedNow(prof, cc.r.name, cr) == true) then break end
                        end
                        visitSegs[#visitSegs + 1] = sg
                    end
                    -- JOURNEY-06g: a recipe the route comes back to (Iron Shield Spike at 131, 132, 133 between others) is one
                    -- step, its crafts added up, where it first comes
                    local function grouped(list)
                        local out2, byName = {}, {}
                        for i, sg in ipairs(list) do
                            local from = (i == 1) and s or sg.from
                            local to = math.min(sg.to, p.goal)
                            local n = craftsBetween(route, from, to)
                            local g = byName[sg.c.r.name]
                            -- JOURNEY-06l (11-30: Bumblewit' Dark Leather Shoulders at 123 and again at 135 made one step of 9
                            -- crafts and 1g 44s, ahead of the 8s Barbaric Gloves between them): only a stretch close behind
                            -- its last is added to it
                            if g and from - g.to > C.GROUP_GAP then g = nil end
                            if g then
                                g.n, g.to, g.crafts = g.n + n, math.max(g.to, to), g.crafts + (sg.crafts or 0)
                            else
                                g = {sg = sg, from = from, to = to, n = n, crafts = sg.crafts or 0}
                                byName[sg.c.r.name] = g
                                out2[#out2 + 1] = g
                            end
                        end
                        return out2
                    end
                    local groups, visitGroups = grouped(segs), grouped(visitSegs)
                    local always = function() return true end
                    insteadNow = {}
                    local visitMakes = {}
                    for _, g in ipairs(visitGroups) do
                        local sg = g.sg
                        local n = math.max(1, math.ceil(g.n - 1e-6))
                        local v = {subs = {}, makes = {}, parts = {}}
                        visitOf(cr, partsOf(sg), n, always, v, 0, sg.c.r.name)
                        for _, m in ipairs(v.makes) do
                            m.forName = sg.c.r.name
                            visitMakes[#visitMakes + 1] = m
                        end
                        -- and a part only another of ours holds (its letter a helper's job): what this visit lacks of it
                        for _, pt in ipairs(v.parts) do
                            if pt.how == 'held' and pt.held ~= nil and (pt.need or 0) > pt.held then
                                visitMakes[#visitMakes + 1] = {item = pt.item, units = pt.need - pt.held, heldPart = true}
                            end
                        end
                    end
                    -- JOURNEY-07f (11-29: Idlewood logged into for 2 Smelt Bronze, "2. yes" to buying small top-ups at the
                    -- house): what another of ours would make for this visit is bought at the house instead when that
                    -- costs less than his login there and back (C.LOGIN_MINUTES of his gold rate); a part with no house
                    -- price is still made by the helper
                    local units = {}
                    for _, m in ipairs(visitMakes) do
                        local k = tostring(FS.game.itemId(m.item) or m.item)
                        units[k] = (units[k] or 0) + (m.units or 0)
                    end
                    local worth = C.loginWorth()
                    for k, u in pairs(units) do
                        local short = math.max(0, math.ceil(u - 1e-6))           -- the job's units: what is held is off already
                        local price = FS.ask('House prices', 'usual', k)
                        -- (CITY-21d, 11-29: in Crafting Mode the house's price is never a reason to log into a helper)
                        if short > 0 and price and price > 0 and price * short <= worth then
                            insteadNow[k] = {count = short, unit = price}
                        end
                    end
                    for _, m in ipairs(visitMakes) do
                        if not m.heldPart and not insteadNow[tostring(FS.game.itemId(m.item) or m.item)] then
                            out.wants.makes[#out.wants.makes + 1] = m
                        end
                    end
                    -- JOURNEY-06i (11-29: "it started with make 8 course grinding stone, then it interupted it to make a
                    -- thorium spike, then i had to make more course grinding stones. its like it can't just finish a task
                    -- without it changing its mind"): in the whole push a part the crafter makes itself is one step for
                    -- all the crafts that use it, every part made first, then the crafts in order
                    local partsAt, partAgg, partOrder = #out.steps + 1, {}, {}
                    local seenGroup = {}                         -- JOURNEY-06l: a recipe met again later is its own step
                    for _, g in ipairs(groups) do
                        local sg = g.sg
                        local cc = sg.c
                        local from, to = g.from, g.to
                        local n = math.max(1, math.ceil(g.n - 1e-6))
                        local frac = g.crafts > 0 and (g.n / g.crafts) or 1
                        local again = seenGroup[cc.r.name]
                        seenGroup[cc.r.name] = true
                        local tag = again and ('@' .. tostring(from)) or ''
                        -- JOURNEY-06g: a recipe still to learn: its learn step just before its craft (once)
                        if whole and not again and not ((cc.how == 'known' or cc.how == 'auto') or learnedNow(prof, cc.r.name, cr) == true) then
                            learnStep(sg, cc, s >= (cc.learn or sg.from or 0))
                        end
                        local entry = cc.entry or select(3, learnedNow(prof, cc.r.name, cr))
                        local stepKey = 'make:' .. prof .. ':' .. cc.r.name .. tag
                        -- PROF-20, PROF-20a: this visit's crafts: the crafter's own part crafts first, each part at the
                        -- source its route picked. MONEY-24: what the craft buys (its parts' crafts' too) is one ask
                        -- for gold, a whole craft; a house part counts as bought only once that ask is paid.
                        -- (its count assumes the buys: an unpaid craft waits whole, its part crafts with it)
                        local v = {subs = {}, makes = {}, parts = {}}
                        local craftId = 'craft:make:' .. prof .. ':' .. cc.r.name .. tag
                        local can = visitOf(cr, partsOf(sg), n, always, v, 0, cc.r.name)
                        -- JOURNEY-07e (11-29: "log back into tidwell and it has me repeat the same thing i just did, bank,
                        -- buy flux, then log into idlewood"): what a craft fetches and buys is for the crafts this visit can
                        -- make: a part only another of ours makes (Idlewood's Bronze Bars) counts as held or on its way, so
                        -- with none here its other parts wait with it, and the route moving by a craft never sends him
                        -- back to the bank or the vendor for parts of crafts that cannot be made
                        local share = 1
                        if #v.makes > 0 and n > 0 then share = math.max(0, math.min(1, (tonumber(can) or n) / n)) end
                        local cost, buys = 0, {}
                        for _, pt in ipairs(v.parts) do
                            local short = math.max(0, (pt.need or 0) - (pt.held or pt.need or 0))
                            if share < 1 then short = math.ceil(short * share - 1e-6) end
                            if short > 0 and (pt.how == 'vendor' or pt.how == 'house') then
                                local unit = pt.how == 'house' and (FS.ask('Buying', 'limit', pt.item, true) or pt.cost) or pt.cost
                                if unit then
                                    cost = cost + math.ceil(unit) * short
                                    buys[#buys + 1] = {item = pt.item, count = short, how = pt.how, unit = math.ceil(unit)}
                                end
                            end
                        end
                        local goldWaits
                        if cost > 0 then
                            out.spend[#out.spend + 1] = {id = craftId, cost = cost,
                                minutes = minutesFor(p, cost, (sg.value or 0) * frac, #out.spend),
                                words = string.format('Parts for %d %s', n, cc.r.name),
                                why = string.format('%s %d to %d: a whole craft (MONEY-24)', prof, from, to)}
                            if blockedBy then
                                goldWaits = 'Waits behind ' .. blockedBy .. ': whole crafts in plan order (MONEY-24)'
                            elseif not funded(craftId) then
                                goldWaits = goldWait(cost) .. ' (MONEY-24: a whole craft)'
                                blockedBy = cc.r.name
                            end
                        end
                        local why = string.format('%s %d to %d (%s): %d crafts. Parts: %s', prof, from, to,
                            tostring(sg.colour), n, partsWhy(sg, frac))
                        for _, pt in ipairs(v.parts) do
                            if pt.instead then
                                why = why .. string.format('\n%d %s bought at the house: less than a login to the one who makes '
                                    .. 'it (JOURNEY-07f)', insteadNow[tostring(pt.item)].count, nameOf(pt.item))
                            end
                        end
                        -- the crafter's own part crafts, deepest first (PROF-52b: a part's craft before the one it is for)
                        table.sort(v.subs, function(a, b) return a.depth > b.depth end)
                        for _, sub in ipairs(v.subs) do
                            -- MONEY-24b (11-29, "4 yes"): a part craft's crafts from held materials (bars from the ore
                            -- held) go ahead while its craft waits for gold; only those that buy wait with it
                            local count, gw = sub.count, nil
                            if goldWaits and sub.buys then
                                if (sub.fromHeld or 0) > 0 then count = sub.fromHeld else gw = goldWaits end
                            end
                            local sreq = {key = 'part:' .. tostring(sub.prof) .. ':' .. tostring(sub.recipe), spell = sub.spell,
                                          prof = sub.prof, count = count, item = sub.item, name = nameOf(sub.item)}
                            if whole then                                                       -- JOURNEY-06i
                                local a = partAgg[sreq.key]
                                if not a then
                                    a = {req = sreq, count = 0, full = 0, gw = gw, fors = {}}
                                    partAgg[sreq.key] = a
                                    partOrder[#partOrder + 1] = sreq.key
                                end
                                a.count, a.full = a.count + count, a.full + sub.count
                                a.parts = a.parts or sub.parts
                                a.gw = a.gw or gw
                                a.fors[#a.fors + 1] = tostring(sub.forName)
                            else
                            local srow = mine and FS.ask('Professions', 'row', sreq) or {words = 'Make ' .. count .. ' ' .. nameOf(sub.item)}
                            local swait = srow.wait or gw
                            if mine and not city then swait = swait or 'In a city with a bank (PROF-01a)' end
                            out.steps[#out.steps + 1] = {key = sreq.key, words = srow.words, act = srow.act, place = srow.place,
                                wait = swait, req = sreq,
                                why = string.format('A part for %s: %d %s, only as many as this visit makes of it (PROF-20a)',
                                    tostring(sub.forName), count * 1, nameOf(sub.item))
                                    .. (count < sub.count and string.format('; from what you hold, the other %d wait for the '
                                        .. 'gold with the craft (MONEY-24b)', sub.count - count) or '')}
                            end
                        end
                        local req = {key = stepKey, spell = cc.spell, prof = prof, count = n,
                                     item = cc.r.kind == 'item' and tostring(cc.r.id) or nil, skillOnly = true,
                                     colour = sg.colour, name = cc.r.name, place = stationPlace(entry and entry.station)}
                        -- MONEY-24c (11-30: Bumblewit' 9 Dark Leather Shoulders waited whole for 1g 44s with the parts of one
                        -- in his bags, and every craft after it behind them; his 11-29 "yes" to "may crafts that use only
                        -- materials you already have go ahead while gold is being saved?"): the crafts of a step what is held
                        -- makes go ahead; only the rest waits for the gold, and the crafts after it still wait behind it
                        local heldN = goldWaits and canMake(cr, partsOf(sg), n, 0, function() return false end, false, true) or 0
                        if heldN > 0 and heldN < n then
                            req.count = heldN
                            why = why .. string.format('\n%d from what you hold now; the other %d wait for the gold (MONEY-24c)',
                                heldN, n - heldN)
                        end
                        local row = mine and FS.ask('Professions', 'row', req) or {words = 'Make ' .. req.count .. ' ' .. cc.r.name}
                        local wait = row.wait
                        local noReagents = type(wait) == 'string' and (wait == 'Its reagents are not in your bags' or wait:find('^In your bank: '))
                        if share <= 0 and (noReagents or wait == nil) then                                  -- JOURNEY-07e
                            local m = v.makes[1]
                            wait = string.format('Waits for %s from %s (JOURNEY-07e)', nameOf(m.item), short(m.maker))
                            noReagents = false
                        end
                        if goldWaits and heldN <= 0 and (not wait or row.state == 'make' or noReagents) then wait = goldWaits end
                        -- PROF-01j (11-30: "leatherworking can be done anywhere, there is no special tools or devices
                        -- needed in cities"): in Crafting Mode the push's craft that needs no station is made wherever he is
                        local anywhere = p.push and not opts.pace and not (entry and entry.station)
                        if mine and not city and not anywhere then wait = wait or 'In a city with a bank (PROF-01a)' end
                        -- JOURNEY-06l: a recipe's later stretch waits for its skill (the crafts between come first)
                        if again and s < from then wait = string.format('At %s %d (you are %d)', prof, from, s) end
                        out.steps[#out.steps + 1] = {key = req.key, words = row.words, act = row.act, place = row.place, wait = wait,
                            req = req, why = why}
                        crafts = crafts + 1
                        -- this visit's parts in the bags: from the bank; a vendor's (Vendor buys, PROF-40) and the house's
                        -- only once Gold paid for the whole craft (MONEY-24)
                        if city then
                            local buyNow = cost <= 0 or (not goldWaits)
                            for _, pt in ipairs(v.parts) do
                                local need = (share < 1) and math.ceil((pt.need or 0) * share - 1e-6) or (pt.need or 0)
                                local waiting = math.max(0, (pt.need or 0) - need)                 -- JOURNEY-07e
                                if need > 0 or waiting > 0 then
                                    local k = tostring(pt.item)
                                    local x = stockBy[k]
                                    if not x then
                                        x = {item = pt.item, all = 0, funded = 0, whys = {}}
                                        stockBy[k] = x
                                        stockOrder[#stockOrder + 1] = k
                                    end
                                    x.all = x.all + need
                                    if need > 0 and not x.first then x.first = need end          -- JOURNEY-06f
                                    x.near = x.near or req.place                -- PROF-40a: where the craft is made
                                    x.waiting = (x.waiting or 0) + waiting
                                    if waiting > 0 then x.waitFor = x.waitFor or v.makes[1] end
                                    if pt.how == 'vendor' then
                                        x.vendor = true
                                        if buyNow then x.funded = x.funded + need end
                                    end
                                    x.whys[#x.whys + 1] = string.format('%d %s', n, cc.r.name)
                                    x.prof = prof
                                end
                            end
                            if buyNow then
                                for _, b in ipairs(buys) do
                                    if b.how == 'house' then
                                        houseBuy(out, b.item, b.count, b.unit,
                                            string.format('For %d %s (%s %d to %d)', n, cc.r.name, prof, from, to))
                                    end
                                end
                            end
                        end
                        -- PROF-51, PROF-52: its tools: the bank's taken out; one nobody of ours holds is bought
                        for _, t in ipairs(entry and entry.tools or {}) do
                            toolStep(out, cr, tostring(t), cc.r.name, p, city, mine)
                        end
                    end
                    -- JOURNEY-06i: the parts, one step each, before the crafts
                    for i, key2 in ipairs(partOrder) do
                        local a = partAgg[key2]
                        local sreq = a.req
                        -- never more than its own parts make (each craft counted the parts held as its own)
                        if a.parts then
                            local most = canMake(cr, a.parts, a.count, 1, always, false)
                            if most < a.count then a.count = math.max(0, most) end
                        end
                        sreq.count = a.count
                        local srow = mine and FS.ask('Professions', 'row', sreq) or {words = 'Make ' .. a.count .. ' ' .. nameOf(sreq.item)}
                        local swait = srow.wait or a.gw
                        table.insert(out.steps, partsAt + i - 1, {key = sreq.key, words = srow.words, act = srow.act,
                            place = srow.place, wait = swait, req = sreq,
                            why = string.format('Parts for %s: %d %s, all made first (JOURNEY-06i)', table.concat(a.fors, ', '),
                                a.count, nameOf(sreq.item))
                                .. (a.count < a.full and string.format('; the other %d wait for the gold with their crafts '
                                    .. '(MONEY-24b)', a.full - a.count) or '')})
                    end
                end
            end
        end
    end
    -- JOURNEY-06e (11-29, "2. yes": Tidwell bought Weak Flux 4 at a time, "for 5 Bronze Axe" then "for 7", and went back
    -- for each): a part this visit's crafts share is one need, their sum (Bags keeps the larger of one module's two
    -- asks, so the second craft's share sent him back). A push's vendor parts are bought once for its every craft to
    -- its mark, paid like its crafts (after them, in plan order: never ahead of a craft waiting for gold), and topped
    -- off only when the bags fall below this visit's crafts' need or to half the rest (the route moving by a few never
    -- sends him back).
    local aheadOn, extra, aheadBags = false, 0, {}
    if ahead and aheadProf then
        for k, a in pairs(ahead) do
            local x = stockBy[k]
            -- the bags' room: at most C.AHEAD_STACKS stacks past this visit's need; an unknown stack size buys nothing
            -- ahead (Q-ITEM-25)
            local it = FS.ask('Item data', 'item', tonumber(k))
            local stack = it and tonumber(it.stack)
            if stack and stack > 0 then
                local bags = math.min(math.ceil(a.n - 1e-6), (x and x.funded or 0) + C.AHEAD_STACKS * stack)
                aheadBags[k] = bags
                local have = math.max(x and x.funded or 0, heldOf(cr, k))
                if bags > have and a.unit then extra = extra + math.ceil(a.unit) * (bags - have) end
            end
        end
        local id = 'craft:ahead'
        if extra > 0 then
            out.spend[#out.spend + 1] = {id = id, cost = extra, minutes = minutesFor(aheadProf, extra, 0, #out.spend),
                words = string.format('Vendor parts for %s to %d', aheadProf.prof, aheadProf.goal),
                why = 'The push\'s vendor parts for every craft to its mark, bought at once (JOURNEY-06e)'}
        end
        aheadOn = extra <= 0 or funded(id)
    end
    for _, k in ipairs(stockOrder) do
        local x = stockBy[k]
        local why = 'For ' .. table.concat(x.whys, ', ') .. ' (' .. tostring(x.prof) .. ')'
        if x.all > 0 then out.stock[#out.stock + 1] = {item = x.item, bags = x.all, get = {'bank'}, urgency = 'soon', why = why} end
        -- JOURNEY-07e: what the bags hold for crafts waiting on another of ours' part stays in the bags (no bank trip
        -- now and another to take it out once the part comes); nothing more is fetched or bought for them
        if (x.waiting or 0) > 0 then
            local inBags = FS.ask('Characters', 'count', tostring(x.item), 'bags', cr) or 0
            local keep = math.min(inBags, x.all + x.waiting)
            if keep > x.all then
                local m = x.waitFor
                out.stock[#out.stock + 1] = {item = x.item, bags = keep, get = {}, urgency = 'soon',
                    why = why .. (m and ('; kept in the bags while ' .. nameOf(m.item) .. ' comes from ' .. short(m.maker)) or '')
                        .. ' (JOURNEY-07e)'}
            end
        end
        if x.vendor and x.funded > 0 then
            local a = aheadOn and aheadBags[k]
            -- JOURNEY-06f (11-29: Weak Flux "44 of 48, 4 to buy" after each Bronze Axe made, three trips to the supplies):
            -- the visit's crafts slide forward as each is made, so their need stays about the same; the top-off waits
            -- until the craft at hand is short (at an open vendor it tops off anyway, Vendor)
            local bags, refill, words = x.funded, math.max(0, (x.first or x.funded) - 1), why
            if a and a > x.funded then
                bags = a
                words = why .. '; with the rest of the push to ' .. tostring(aheadProf.goal) .. ' (JOURNEY-06e)'
            end
            out.stock[#out.stock + 1] = {item = x.item, bags = bags, refill = refill, get = {'bank', 'vendor'},
                                         urgency = 'soon', why = words, near = x.near, topOff = true}
        end
    end
    -- JOURNEY-06k: Buying takes what is on its way from the house off every want (AH-48); a craft's part counted it
    -- held already, so its ask carries it again
    if mine then
        for _, h in ipairs(out.houseBuys) do
            if h.funds then h.count = h.count + (FS.ask('Bought', 'transit', tostring(h.item)) or 0) end
        end
    end
    if opts.pace then
        -- PROF-72b (11-29: "yes" to ranking the pace's buys like the push's): never weighed against what the products sell
        -- for; paid in plan order, from the gold the other buys leave (gear first, its own rule)
        for i, sp in ipairs(out.spend) do
            sp.minutes = math.max(1, sp.cost or 0) * (C.PUSH_PER - i)
            sp.last, sp.always = true, true
        end
        return out
    end
    -- MONEY-02d: what the push still takes up front past the crafter's own gold. 11-29: past what the crafter keeps
    -- (its next level's training and repairs, never spent): the 2g 3s Sparkwright mailed Ashgrove went straight into
    -- his training savings and the push still waited for gold.
    if push and push.cost then
        local mineMoney = (FS.ask('Characters', 'char', cr) or {}).money or 0
        if mine then mineMoney = FS.game.money() end
        local keeps = FS.ask('Gold', 'reserveOf', cr) or 0
        out.wants.gold = math.max(0, push.cost + keeps - mineMoney)
    end
    -- JOURNEY-07: who has jobs for the crafter. 11-29 ("when do i log into them and send tidwell whatever he needs?"): each
    -- one's jobs are named; while the crafter still has crafts to do here the row waits for them, and once nothing here
    -- can be done it is the next step: log into the helper with the most jobs.
    if mine then
        local list = C.tour(cr)
        local stuck = (#list == 0) and FS.ask('Job board', 'stuck') or {}
        if #stuck > 0 then
            -- JOURNEY-07d: nobody can do its jobs now: no "log into", what each lacks instead
            local lines = {}
            for _, x in ipairs(stuck) do lines[#lines + 1] = short(x.char) .. ' lacks ' .. table.concat(x.lacks, ', ') end
            out.steps[#out.steps + 1] = {key = 'helpers', words = 'Helpers: their jobs wait for their parts',
                why = table.concat(lines, '\n') .. '\nNo login until what they lack is held, on its way or bought (JOURNEY-07d)',
                wait = lines[1]}
        end
        if #list > 0 then
            local names, lines = {}, {}
            for _, h in ipairs(list) do
                names[#names + 1] = string.format('%s (%d)', short(h.char), h.n)
                local jobs = {}
                for _, r in ipairs(FS.ask('Job board', 'rows', h.char) or {}) do jobs[#jobs + 1] = tostring(r.words) end
                lines[#lines + 1] = short(h.char) .. ': ' .. (#jobs > 0 and table.concat(jobs, '; ') or (h.n .. ' jobs'))
            end
            local doable = false
            for _, st in ipairs(out.steps) do if not st.wait then doable = true; break end end
            -- JOURNEY-07b: what the crafter itself sends a maker comes first
            for _, r in ipairs(FS.ask('Job board', 'rows', cr) or {}) do if not r.wait then doable = true; break end end
            local first = list[1]
            local after = tourWords(list, 2)
            local tail = (#after > 0 and (', then ' .. table.concat(after, ', ')) or '') .. '; then back here'
            out.steps[#out.steps + 1] = {key = 'helpers',
                words = doable and ('Helpers: ' .. table.concat(names, ', '))
                    or string.format('Next: log into %s (%d %s for you)%s', short(first.char), first.n,
                        first.n == 1 and 'job' or 'jobs', tail),
                why = 'Their jobs for you (log into each to do them; the mail they send comes to you):\n'
                    .. table.concat(lines, '\n'),
                wait = doable and 'After what you can do here: then log into ' .. short(first.char) or nil}
        end
    end
    return out
end
-- Gold plans again when what the crafts ask of it changes (its asks are read when it plans).
local function spendMoved(list)
    local sig = {}
    for _, a in ipairs(list) do sig[#sig + 1] = tostring(a.id) .. '=' .. tostring(a.cost) end
    sig = table.concat(sig, ',')
    if sig ~= spendSig then
        spendSig = sig
        C:after(0.1, function() C:announce('spendChanged') end, 'spend changed')
    end
end
-- JOURNEY-06c: a Fishing push levels by fishing: the step leads to the nearest water his Fishing lands every catch in
-- (Fishing's own spots, his measured waters first); at its cap, the next rank first.
function C.fishStep(cr, push)
    local s, max = FS.ask('Professions', 'skill', 'Fishing', cr)
    s = s or (push.fishing and push.fishing.skill) or 0
    local mark = push.mark or 150
    if max and s >= max and max < mark then
        return {key = 'fish:rank', words = string.format('Fishing is at its cap (%d): learn the next rank', max),
                why = 'A Fishing trainer teaches Journeyman; Expert is a book from Old Man Heming on the Booty Bay docks (level '
                    .. "20, Fishing 125), Artisan Nat Pagle's quest in Dustwallow Marsh (level 35, Fishing 225) (PROF-09, JOURNEY-06c)"}
    end
    local best, bestMin
    for _, sp in ipairs(FS.ask('Fishing', 'farmSpots', cr) or {}) do
        if sp.place then
            local m = FS.ask('Travel', 'minutes', sp.place) or FS.ask('Travel', 'yards', sp.place) or 1e9
            if not bestMin or m < bestMin then best, bestMin = sp, m end
        end
    end
    return {key = 'fish', words = string.format('Fish: Fishing %d to %d%s', s, mark, best and (' · ' .. tostring(best.zone)) or ''),
            place = best and best.place or nil,
            why = string.format('The push is Fishing to %d (secondaries after every primary: Cooking, Fishing, First Aid, '
                .. 'JOURNEY-06c). It levels by fishing: %s', mark, best and ('the nearest water your Fishing lands every catch in, '
                .. tostring(best.label or best.zone)) or 'no water known yet that your Fishing lands every catch in')}
end
function C.plan()
    goldMoved()
    if planMemo then return planMemo end
    local cr = C.crafter()
    local out
    if cr then out = C.planFor(cr, C.profs(cr))
    else out = {steps = {}, stock = {}, houseBuys = {}, spend = {}, wants = {items = {}, why = {}, makes = {}, tools = {}, push = {}, gold = 0}} end
    local fp = cr and cr == me() and FS.ask('Craft routes', 'push', cr)
    if fp and fp.fishing then table.insert(out.steps, 1, C.fishStep(cr, fp)) end
    planMemo = out
    spendMoved(C.spendAll())
    return out
end

-- TRAIN-05b (12-09, Lenna at Stormwind's tailoring trainers: "why can't the todo learn the recipes you want her to learn
-- when the tailoring vendor / trainer list is open?"): TRAIN-05a at a profession trainer. While its window is open, the
-- first row names every lesson the plan's steps want that this list shows available, as far as his gold goes (a step
-- that waits for gold the plan holds back is not among them), and the one to click first; his test switch (Training's
-- "presses the trainer's Train button") arms the trainer's own Train button while a wanted lesson is selected.
local function learnHere(steps, key)
    if not trainerOpen or FS.game.craftTrainerShown() == false then return nil end
    local want = {}
    for _, st in ipairs(steps or {}) do
        if st.lessons and not tostring(st.wait or ''):find('Waits for gold', 1, true) then
            for _, n in ipairs(st.lessons) do want[tostring(n):lower()] = true end
        end
    end
    if not next(want) then return nil end
    local list, left = {}, FS.game.money()
    for _, sv in ipairs(FS.game.craftTrainerServices()) do
        local n = tostring(sv.name):lower()
        if sv.category == 'available' and want[n] and (sv.cost or 0) <= left then
            list[#list + 1] = sv
            left = left - (sv.cost or 0)
            want[n] = nil
        end
    end
    if #list == 0 then return nil end
    local names, cost = {}, 0
    for _, sv in ipairs(list) do names[#names + 1] = sv.name; cost = cost + (sv.cost or 0) end
    local why = 'Wanted here for the route: ' .. table.concat(names, ', ') .. ' (' .. money(cost) .. '). '
    -- TRAIN-05c: the press buys them, unless the game once blocked it
    if not FS.ask('Professions', 'lessonBuyBlocked') then
        return {key = key, lessons = names,
                words = string.format('Learn %d %s here (%s)', #list, #list == 1 and 'lesson' or 'lessons', money(cost)),
                why = why .. 'Pressed, the To do learns them (TRAIN-05c)'}
    end
    local sel, chosen = FS.game.trainerSelected(), nil
    for _, sv in ipairs(list) do if sv.i == sel then chosen = sv end end
    local button = FS.setting('Training', 'trainButton') and FS.game.trainButton()
    if button and chosen then
        return {key = key, words = 'Learn ' .. chosen.name .. ' · the Train button (' .. money(chosen.cost or 0) .. ')',
                lessons = names, act = {type = 'macro', macrotext = '/click ' .. button},
                why = why .. 'The game buys lessons only by its own Train button: this press clicks it for the selected '
                    .. 'one (TRAIN-05a, TRAIN-05b)'}
    end
    return {key = key, lessons = names,
            words = string.format('Learn %d %s: click %s, then Train', #list, #list == 1 and 'lesson' or 'lessons', list[1].name),
            why = why .. 'The game lets only your own click on Train buy a lesson (TRAIN-05a, TRAIN-05b)'}
end

------------------------------------------------------------------------------------------------------ the steps
function C.steps()
    if not C.on() then return {} end
    local cr = C.crafter()
    if not cr then
        return {{key = 'waiting', words = 'Crafting Mode: working out the next legacy push',
                 why = 'The routes are worked out in a moment; then the cheapest push at the lowest mark starts',
                 wait = 'Working out the routes'}}
    end
    -- PROF-36: the open window's crafts lead
    if cr == me() then
        local steps = C.windowFirst(C.plan().steps, function(st) return st.req and st.req.prof end)
        local copy = {}                                   -- (the plan's own list stays as planned: rows go on a copy)
        for i, st in ipairs(steps) do copy[i] = st end
        steps = copy
        local here = learnHere(steps, 'learnHere')        -- TRAIN-05b: at a profession trainer, what to learn here first
        if here then table.insert(steps, 1, here) end
        -- PROF-08b (11-30 later, Lenna: "in crafting mode everything is grayed out with no specific reason why ... if she's
        -- broke ... why not in crafting mode say to go farm"): when every step waits and gold is what one waits for, the
        -- first row says how much gold, what is kept back and why, and how to earn it
        local open, gold = 0, false
        for _, st in ipairs(steps) do
            if not st.wait then open = open + 1 end
            if st.wait and tostring(st.wait):find('Waits for gold', 1, true) then gold = true end
        end
        -- UI-64: every step says the push it serves
        local sm = C.summary()
        if sm then
            local part = string.format("The push: %s's %s %d -> %d, for the next legacy point", tostring(sm.name),
                tostring(sm.prof), sm.skill, sm.mark)
            for _, st in ipairs(steps) do st.partOf = st.partOf or part end
        end
        if #steps > 0 and open == 0 and gold then
            local need = 0
            for _, sp in ipairs(C.plan().spend or {}) do
                if FS.ask('Gold', 'funded', sp.id) ~= true then need = need + (sp.cost or 0) end
            end
            local keep, training, repairs = FS.ask('Gold', 'reserve')
            local have = FS.game.money()
            local short = math.max(0, (keep or 0) + need - have)
            table.insert(steps, 1, {key = 'earn', words = 'Earn ' .. money(short) .. ' for the crafts · Farming',
                why = string.format('Every crafting step waits for gold. You have %s; %s is kept back for your next spells '
                    .. '(%s) and repairs (%s); the crafts still to buy need %s. Switch the mode to Farming (top of the list) '
                    .. 'or pick from the Make Money board, then come back to Crafting (PROF-08b)', money(have),
                    money(keep or 0), money(training or 0), money(repairs or 0), money(need))})
        end
        return steps
    end
    -- JOURNEY-07: a helper's list is its jobs for the crafter and nothing of its own
    local rows = FS.ask('Job board', 'rows', me()) or {}
    local out = {}
    for _, r in ipairs(rows) do out[#out + 1] = r end
    out = C.windowFirst(out, function(r) return r.prof end)
    local live = 0
    local byMail = FS.ask('Job board', 'byMail')
    for _, r in ipairs(out) do
        if not r.wait or r.wait == byMail or tostring(r.wait):find('^In your bank: ') then live = live + 1 end
    end
    if live == 0 then
        -- JOURNEY-07a: done here (or all that is left waits): the next helper with jobs for the crafter, and only after
        -- the last, back to the crafter; what waits here stays listed above it
        local list = C.tour(me())
        local nxt = list[1]
        if nxt then
            local after = tourWords(list, 2)
            out[#out + 1] = {key = 'done', words = string.format('Next: log into %s (%d %s for %s)', short(nxt.char), nxt.n,
                          nxt.n == 1 and 'job' or 'jobs', short(cr)),
                      why = 'Nothing left here for ' .. short(cr) .. "'s Crafting Mode. Then: "
                          .. (#after > 0 and (table.concat(after, ', ') .. ', then ') or '') .. 'back to ' .. short(cr) .. ' (JOURNEY-07a)'}
        else
            out[#out + 1] = {key = 'done', words = 'Done: log back into ' .. short(cr),
                      why = 'Every helper has done its jobs for ' .. short(cr) .. ': back to its crafts (what they mailed waits '
                          .. 'in its mailbox) (JOURNEY-07a)'}
        end
    end
    return out
end
C:answer('steps', C.steps)

-- UI-64 (11-30 later: "when in crafting mode give me numbers. and say like how much gold is being held for savings and
-- how much gold its gonna take to make the push ... what the main push is, to what level"): the push in numbers, for the
-- Companion's panel, its switch's tooltip and the window that asks before Crafting Mode starts. The push under way, else
-- the one the account would take: who, which profession, from where to which milestone, the points to go, the gold it
-- takes up front and gives back, what is still to buy, what the gold plan holds back (next spells, repairs), what he has
-- and what is short.
function C.summary()
    local p
    if C.on() and C.crafter() then p = FS.ask('Craft routes', 'push', C.crafter()) end
    p = p or FS.ask('Craft routes', 'candidate')
    if not p then return nil end
    local first = p.crafts and p.crafts[1] or {}
    local prof = first.prof or (p.fishing and 'Fishing') or p.secondary
    local skill = tonumber(first.skill) or (p.fishing and tonumber(p.fishing.skill)) or 0
    local mark = tonumber(p.mark) or 150
    local still = 0
    if C.on() then
        for _, sp in ipairs(C.plan().spend or {}) do
            if FS.ask('Gold', 'funded', sp.id) ~= true then still = still + (sp.cost or 0) end
        end
    else
        still = tonumber(p.cost) or 0
    end
    local keep, training, repairs = FS.ask('Gold', 'reserve')
    keep, training, repairs = keep or 0, training or 0, repairs or 0
    local have = FS.game.money()
    local who = FS.ask('Characters', 'char', p.char) or {}
    return {char = p.char, name = short(p.char), level = who.level, prof = prof, skill = skill, mark = mark,
            start = mark <= 150 and 0 or (mark - 75), points = math.max(0, mark - skill), on = C.on(),
            need = math.floor(C.on() and still or (tonumber(p.cost) or 0)),        -- what is still to pay, once under way
            cost = math.floor(tonumber(p.cost) or 0), back = math.floor(tonumber(p.back) or 0),
            gather = math.floor(tonumber(p.gather) or 0), still = math.floor(still), have = have, keep = keep,
            training = training, repairs = repairs, short = math.max(0, keep + still - have),
            others = #(p.crafts or {}) > 1 and pushWords(p) or nil}
end
C:answer('summary', C.summary)

------------------------------------------------------------------------------------------------------ presses
-- At a profession trainer one press learns the lessons the step names, last to first (Q-SPELL-06), within his gold.
local function train(names)
    local want = {}
    for _, n in ipairs(names or {}) do want[n:lower()] = true end
    -- TRAIN-15b (11-30: "i had the trainer filtered to show only unavailable"): read and bought with every filter on
    local shown = {}
    local n = FS.game.craftTrainerWithAll(function()
        local list, left = {}, FS.game.money()
        for _, sv in ipairs(FS.game.craftTrainerServices()) do
            if want[sv.name:lower()] then shown[sv.name:lower()] = sv end
            if sv.category == 'available' and want[sv.name:lower()] and sv.cost <= left then
                list[#list + 1] = sv
                left = left - sv.cost
            end
        end
        table.sort(list, function(a, b) return a.i > b.i end)
        -- TRAIN-05c (12-09): the press buys them, last to first (Q-SPELL-06), unless the game blocks it
        local blocked = FS.ask('Professions', 'lessonBuyBlocked') ~= nil
        if #list > 0 and not blocked then
            local got, cost = {}, 0
            for _, sv in ipairs(list) do
                local done, no = FS.game.buyCraftLesson(sv.i)
                if no then blocked = true; break end
                if done then table.insert(got, 1, sv.name); cost = cost + (sv.cost or 0) end
            end
            if not blocked then
                if #got > 0 then FS.game.say('Learned here: ' .. table.concat(got, ', ') .. ' (' .. money(cost) .. ').') end
                return #list
            end
        end
        -- TRAIN-05a (12-01): the game lets only his own click on Train buy a lesson
        if #list > 0 then
            local words = {}
            for i = #list, 1, -1 do words[#words + 1] = list[i].name end
            FS.game.say('The game lets only your own click buy a lesson: click ' .. tostring(list[#list].name)
                .. " in the trainer's list, then Train. To learn here: " .. table.concat(words, ', ') .. '.')
        end
        return #list
    end)
    if (n or 0) == 0 then
        -- DATA-13b: what this trainer's list shows of the step's lessons, and the skill it asks
        local who, why = trainerName or 'This trainer', {}
        for _, name in ipairs(names or {}) do
            local sv = shown[name:lower()]
            if not sv then why[#why + 1] = name .. ' is not in the list'
            elseif sv.category == 'used' then why[#why + 1] = name .. ' is learned already'
            elseif sv.category == 'unavailable' then
                why[#why + 1] = name .. ' shows unavailable' .. (sv.skill and string.format(' (it asks %s %d)',
                    sv.prof or 'skill', sv.skill) or '')
            else why[#why + 1] = name .. ' costs ' .. money(sv.cost or 0) end
        end
        FS.game.say(string.format('Nothing to learn here for this step: %s: %s.', who, table.concat(why, '; ')))
    end
end
C:listen('Director.pressed', function(owner, key)
    if owner ~= 'Crafting' then
        if owner == 'Crafting suggestion' then return end
        return
    end
    if key == 'start' then C.start(); return end
    if tostring(key):match('^pace:') then C.pressPace(key); return end
    local cr = C.crafter()
    if not cr then return end
    if key == 'done' or key == 'helpers' then                               -- JOURNEY-07a: the tour, said on his press
        for _, s in ipairs(C.steps()) do
            if s.key == key then FS.game.say(tostring(s.words) .. '. ' .. tostring(s.why or '')); break end
        end
        return
    end
    if cr ~= me() then C:announce('job', key); return end                   -- a helper's job (the Job board does it)
    if key == 'learnHere' then                                              -- TRAIN-05b: the chat names what to click
        local here = learnHere(C.plan().steps, key)
        if here and not here.act then train(here.lessons) end
        return
    end
    for _, s in ipairs(C.plan().steps) do
        if s.key == key then
            if s.req then C:announce('make', s.req)                         -- Professions makes it, inside his press
            elseif s.lessons and trainerOpen then train(s.lessons) end
            break
        end
    end
    dirty()
    changed()
end)

-- JOURNEY-06 (11-29): with Crafting Mode off, the push it would take first gets a quiet row on any character, a side
-- vein he presses when he likes.
local function suggest()
    if C.on() then C:drop('start'); return end
    local cand = FS.ask('Craft routes', 'candidate')
    if not cand then C:drop('start'); return end
    C:need('start', {words = 'Start Crafting Mode: ' .. pushWords(cand), urgency = 'someday',
        why = string.format('The next legacy push: the lowest mark, then the cheapest (about %s up front, %s of it could be '
            .. 'gathered). Pressed, every character works on it, and leveling waits, until the pushes are done or you stop it.',
            money(cand.cost or 0), money(cand.gather or 0))})
end

------------------------------------------------------------------------------------------ the legacy pace (Leveling)
-- 11-29, his crafting design (PROF-04's marks; PROF-72's "nothing crafted while leveling" replaced: "however you want to
-- roll out the plan for it to happen"): out of Crafting Mode every profession on every character keeps the legacy pace
-- (150 during level 24, 225 during 44, 300 during 59, straight between; Craft routes' `pace`). Behind the line its
-- catch-up is a Soon need, sized for a visit (PROF-07: to the line now, as far as its level's ranks reach), met in a
-- town he is in anyway: the crafts only in a town with a bank (PROF-01a), a lesson or rank at its trainer; never a trip
-- of its own. At or ahead of the line, nothing. Gathering keeps its pace on the way (Gathering), Fishing by fishing.
-- Its materials: held, from the bank, mailed by our characters (of two short of the same, the one furthest behind
-- its pace, PROF-04e), or bought once Gold pays for the whole craft (MONEY-24).
C.PACE_PROFS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Cooking',
                'First Aid'}
function C.paceProfs(char)
    local out = {}
    if C.on() or not char then return out end
    for _, prof in ipairs(C.PACE_PROFS) do
        if FS.ask('Craft routes', 'levels', char, prof) then
            local pc = FS.ask('Craft routes', 'pace', char, prof)
            local r = pc and pc.behind > 0 and FS.ask('Craft routes', 'levelRoute', char, prof)
            if r and not r.gathering then
                out[#out + 1] = {prof = prof, route = r, goal = pc.target, skill = pc.skill, line = pc.line,
                                 behind = pc.behind, pace = true}
            end
        end
    end
    return sortProfs(out)
end
function C.pacePlan()
    goldMoved()
    if paceMemo then return paceMemo end
    if C.on() then
        paceMemo = {steps = {}, stock = {}, houseBuys = {}, spend = {}, wants = {}}
    else
        paceMemo = C.planFor(me(), C.paceProfs(me()), {pace = true})
        spendMoved(C.spendAll())
    end
    return paceMemo
end
local paceShown = {}
function C.paceShow()
    paceMemo = nil
    local seen = {}
    if not C.on() then
        local plan = C.pacePlan()
        local city = FS.ask('Professions', 'inCity')
        local open = FS.ask('Professions', 'current')
        for _, st in ipairs(plan.steps) do
            if not st.req or city then
                local key = 'pace:' .. st.key
                seen[key] = true
                local prof = st.req and st.req.prof
                C:need(key, {words = st.words, urgency = (open and prof == open and not st.wait) and 'now' or 'soon',
                             place = st.place, act = st.act, wait = st.wait,
                             why = 'Behind the legacy pace (150 during level 24, 225 during 44, 300 during 59): ' .. tostring(st.why)})
            end
        end
        local here = learnHere(plan.steps, 'learnHere')                     -- TRAIN-05b
        if here then
            seen['pace:learnHere'] = true
            C:need('pace:learnHere', {words = here.words, urgency = 'now', act = here.act, why = here.why})
        end
    end
    for k in pairs(paceShown) do if not seen[k] then C:drop(k) end end
    paceShown = seen
end
-- His press on a pace need, inside his click: the craft through the executor, the lessons at an open trainer.
function C.pressPace(key)
    local k = tostring(key):sub(#'pace:' + 1)
    if k == 'learnHere' then                                                -- TRAIN-05b
        local here = learnHere(C.pacePlan().steps, k)
        if here and not here.act then train(here.lessons) end
        C.paceShow()
        return
    end
    for _, st in ipairs(C.pacePlan().steps) do
        if st.key == k then
            if st.req then C:announce('make', st.req)
            elseif st.lessons and trainerOpen then train(st.lessons) end
            break
        end
    end
    C.paceShow()
end
-- PROF-04e: what another character's catch-up is short of comes by mail from a character that holds it spare (Mail
-- sends what a `stock` by mail asks); of two short of the same material, the one furthest behind its pace asks.
local mailMemo = {at = -1}
local function paceAsks()
    local t = FS.game.now()
    if mailMemo.list and t - mailMemo.at < 2 then return mailMemo.list end
    local want = {}
    for _, c in ipairs(C.on() and {} or (FS.ask('Craft routes', 'playing') or {})) do
        for _, p in ipairs(C.paceProfs(c)) do
            local need = {}
            for _, sg in ipairs(p.route.segments or {}) do
                if sg.to > p.skill and sg.from < p.goal then
                    local from, to = math.max(sg.from, p.skill), math.min(sg.to, p.goal)
                    local frac = sg.crafts > 0 and (craftsBetween(p.route, from, to) / sg.crafts) or 1
                    for item, n in pairs(sg.parts or {}) do need[item] = (need[item] or 0) + n * frac end
                end
            end
            for item, n in pairs(need) do
                local count = math.ceil(n - 1e-6)
                local short = count - heldOf(c, item)
                local w = want[item]
                if short > 0 and (not w or p.behind > w.behind or (p.behind == w.behind and c < w.char)) then
                    want[item] = {char = c, behind = p.behind, count = count,
                                  why = string.format('%s %d of %d: behind the legacy pace, its catch-up uses %d (PROF-04e)',
                                      p.prof, p.skill, p.goal, count)}
                end
            end
        end
    end
    mailMemo = {at = t, list = want}
    return want
end
function C.paceMail(char)
    local out = {}
    for item, w in pairs(paceAsks()) do
        if w.char == char then out[#out + 1] = {item = item, bags = w.count, get = {'mail'}, urgency = 'soon', why = w.why} end
    end
    return out
end

------------------------------------------------------------------------------------------------------ asks
C:answer('crafter', C.crafter)
C:answer('on', C.on)
C:answer('hides', function() if C.on() then return HIDES end end)       -- CRAFT-MODE-01
C.HIDES = HIDES
C:answer('holds', function(char) return C.holds(char) end)
-- 11-29: in Crafting Mode the house searches only for the push: every other module's house buys and checks wait (the
-- gear finder, flips, Favor, crafts to sell...). Selling his loot (and its checks and relists) goes on while the
-- `sellDuring` switch is on (his 11-29 pick: its gold funds the push). True and why when a module's house work waits.
C.PUSH_OWNERS = {Crafting = true, ['Job board'] = true, Buying = true, Bought = true}   -- Buying's own: by their owners
C.SELL_OWNERS = {Selling = true, Relisting = true, ['House checks'] = true, ['House prices'] = true, Auction = true}
C:answer('housePaused', function(owner)
    if not C.on() or C.PUSH_OWNERS[owner] then return false end
    if owner == 'Crafts to sell' and C.crafter() ~= me() then return false end              -- MONEY-02d
    if C.SELL_OWNERS[owner] and FS.setting(C.name, 'sellDuring') ~= false then return false end
    return true, 'Crafting Mode: the house works only for the legacy push'
end)
C:answer('wants', function() return C.plan().wants end)
C:answer('stationPlace', function(station) return stationPlace(station) end)          -- PROF-33: the forge, the anvil
C:answer('loginWorth', C.loginWorth)
-- JOURNEY-06d: the push under way, kept on its profession until it reaches its mark (Craft routes reads it).
C:answer('locked', function()
    local x = cm()
    if not (x and x.char and x.prof) then return nil end
    return {char = x.char, prof = x.prof, mark = x.mark}
end)
C:answer('pushMinutes', function() return 1e6 end)
C:answer('plan', function() return C.plan() end)
local function concat(a, b)
    local out = {}
    for _, x in ipairs(a or {}) do out[#out + 1] = x end
    for _, x in ipairs(b or {}) do out[#out + 1] = x end
    return out
end
local function pushHere() return C.on() and C.crafter() == me() end
C:answer('stock', function(char)
    if char and char ~= me() then return C.paceMail(char) end
    return concat(pushHere() and C.plan().stock or nil, C.pacePlan().stock)
end)
C:answer('houseBuys', function(char)
    if char and char ~= me() then return {} end
    return concat(pushHere() and C.plan().houseBuys or nil, C.pacePlan().houseBuys)
end)
function C.spendAll() return concat(pushHere() and C.plan().spend or nil, C.pacePlan().spend) end
C:answer('spend', function(char)
    if char and char ~= me() then return {} end
    if pushHere() then C.plan() end
    return C.spendAll()
end)
C:answer('debug', function()
    local x = cm()
    local steps = {}
    for _, s in ipairs(C.steps()) do steps[#steps + 1] = s.words .. (s.wait and (' [' .. s.wait .. ']') or '') end
    local pace = {}
    for _, p in ipairs(C.paceProfs(me())) do pace[#pace + 1] = string.format('%s %d of %d', p.prof, p.skill, p.goal) end
    return {on = C.on(), crafter = x and x.char, mark = x and x.mark, prof = x and x.prof, at = x and x.at, holds = C.holds(),
            steps = steps, pace = pace}
end)

------------------------------------------------------------------------------------------------------ events
C.def.init = function(m)
    local s = m:saved()
    -- JOURNEY-06: ArthasForever2's Crafting Mode (its settings wait, read-only, for the Settings module), carried once
    if not s.fromAF2 then
        local db = FS.saved.db and FS.saved.db()
        local set = db and type(db.imported) == 'table' and db.imported.Settings and db.imported.Settings.settings
        local acct = set and set.account and set.account.v
        if type(acct) == 'table' then
            if type(acct.craftMode) == 'table' and acct.craftMode.char then
                s.cm = {at = acct.craftMode.at or FS.game.time()}          -- account-wide now: the push picks itself
            end
            s.fromAF2 = true
        end
    end
    if type(s.cm) == 'table' and s.cm.mark == nil then s.cm.char = nil end  -- one kept from before the marks: picked again
    s.optedOut = nil
end
C:listen('Core.ready', function() sync(); suggest(); C.paceShow() end)
-- MODE-01 (11-29: "a toggle switch with leveling and crafting on either side, can only be 1 of the 2"): the account's
-- switch turns it on or off for every character; a character's Farming, Free play or Party never does (MODE-02, 03).
C:listen('Director.switch', function(side)
    if side == 'Crafting' then C.start() elseif side == 'Leveling' then C.stop() end
end)
C:listen('Core.settingChanged', function(name, k, value)
    if name ~= C.name or k ~= 'on' or syncing then return end
    if (value == true) == C.on() then return end                         -- what sync() itself wrote
    if value then C.start() else C.stop() end
end)
-- OTHER-11s (12-02: every trainer's window, a class trainer's too, said Crafting 'changed' twice, and some fifteen modules
-- that follow the push (the bag plan, the bags, the gold, the trips, the routes) worked themselves out again): an open
-- trainer only changes where a step points (here, not there), so it says the steps and shows the pace's rows again
C:listen('TRAINER_SHOW', function()
    trainerOpen, trainerName = FS.game.craftNpc()
    dirty(); C:announce('steps'); C.paceShow()
end)
C:listen('TRAINER_CLOSED', function() trainerOpen, trainerName = nil, nil; dirty(); C:announce('steps'); C.paceShow() end)
-- TRAIN-05b: the open list changed (his click on Train, a lesson selected): the learn-here row is read again, and said
-- only when it changed (the plan stays as planned)
local hereSaid
C:listen('TRAINER_UPDATE', function()
    if not trainerOpen or FS.game.trainerFiltering then return end
    local on = C.on()
    local steps
    if on then steps = C.crafter() == me() and C.plan().steps or nil else steps = C.pacePlan().steps end
    local h = steps and learnHere(steps, 'learnHere')
    local sig = h and (h.words .. (h.act and ' !' or '')) or ''
    if sig == hereSaid then return end
    hereSaid = sig
    if on then C:announce('steps') else C.paceShow() end
end)
for _, e in ipairs({'Craft routes.built', 'Characters.bags', 'Characters.bank', 'Characters.profSkills', 'Professions.read',
                    'Professions.runEnded', 'Professions.made', 'Gold.plan', 'Travel.town', 'Job board.changed',
                    'TRADE_SKILL_SHOW', 'TRADE_SKILL_CLOSE', 'Professions.window', 'Bought.changed',
                    'Professions.trainer'}) do                                 -- DATA-13b: a trainer's read
    C:listen(e, function()
        if e == 'Characters.bags' and not FS.bagsTouched(FS.bagsIs.crafting) then return end   -- 11-29: no crafting item moved
        dirty()
        C:announce('steps')
        C.paceShow()
    end)
end
C:listen('Craft routes.built', function() C.advance(); suggest() end)
-- DATA-13b: routes built again because a trainer took a lesson out of the plan: the visit's route lets go (JOURNEY-06h)
C:listen('Craft routes.lessonsChanged', function() C.thaw(); dirty(); C:announce('steps'); C.paceShow() end)
C:listen('Characters.profSkills', function() C.advance() end)
for _, e in ipairs({'Characters.levelUp', 'PLAYER_XP_UPDATE', 'Director.mode', 'Crafting.changed'}) do
    C:listen(e, function() C.paceShow() end)
end
