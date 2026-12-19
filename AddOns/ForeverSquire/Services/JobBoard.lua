-- ForeverSquire service: Job board (squire/spec/crafting.md; ArthasForever2's Game/CraftMode.lua CM.jobs and
-- Core/Errands.lua E.helperSteps: JOURNEY-07, 07a, PROF-23, MONEY-02d, 02f, MAIL-02, 04, 06).
-- What the other characters do for the one in Crafting Mode: the materials its routes use that they hold, taken out of
-- their banks and mailed to it; gold for the 150 push; the parts they make for it. The jobs are kept for the account,
-- so logging into a helper picks up exactly what it has to do for the crafter (JOURNEY-07), and a job is never left to
-- the next city: its bank and its mailbox are trips of their own (JOURNEY-07a).
local _, FS = ...
local J = FS.module('Job board', {
    job = 'What the other characters do for the one in Crafting Mode: materials and gold mailed, parts made.',
    saved = {version = 1, limit = 120000},
})
J.STAMP = 30                 -- MAIL-04: a stamp; a letter is worth it only when what it carries is worth more
J.GOLD_MIN = 10000           -- postage must be worth it (11-14): no tiny gold mailed; less only when that finishes it
J.SEND_WAIT = 10             -- Q-MAIL-06: a send nobody answers is let go after this many seconds
J.ONE_LETTER = 1800          -- JOURNEY-07c: out of a town visit, how far back a letter counts as this visit's (ours)
J.BUY_OVER = 1.25            -- JOURNEY-07g: a maker's house buy pays up to this much over the usual price (ours)

local sending                -- the letter in flight: {to, parts, money, at}

local function me() return FS.game.me() end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end
local function short(char) return tostring(char or ''):match('^(.-)%-') or tostring(char) end
local function crafter() return FS.ask('Crafting', 'crafter') end
local function board()
    local s = J:saved()
    s.jobs = s.jobs or {by = {}}
    return s.jobs
end
local function transit()
    local s = J:saved()
    s.transit = s.transit or {}
    return s.transit
end

-- MAIL-06: a vendor's unlimited goods are never mailed: each buys its own.
local function vendorSells(item)
    local v = FS.ask('World', 'vendorPrice', tostring(FS.game.itemId(item)))
    return v ~= nil and v.unit ~= nil and not (v.faction and (v.rank or 0) > 3)
end
local function worth(item)
    return FS.ask('House prices', 'usual', tostring(item)) or FS.ask('House prices', 'vendorPrice', tostring(item)) or 0
end
-- What a character holds of an item, not bound, by place: bags, bank. 11-29 (the stutter: every item of a build copied
-- every character's bags and bank again): each character's read once a build, by item id.
local heldMemo = {}
local function heldMap(char)
    local m = heldMemo[char or '']
    if m then return m end
    m = {}
    for _, where in ipairs({'bags', 'bank'}) do
        for _, cont in pairs(FS.ask('Characters', where, char) or {}) do
            for _, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
                if not e.bound then
                    local k = tostring(FS.game.itemId(e.item))
                    local h = m[k] or {bags = 0, bank = 0}
                    h[where] = h[where] + (e.count or 1)
                    m[k] = h
                end
            end
        end
    end
    heldMemo[char or ''] = m
    return m
end
local function heldBy(char, item)
    local h = heldMap(char)[tostring(item)]
    return {bags = h and h.bags or 0, bank = h and h.bank or 0}
end
local function onTheWay(to, item)
    local n = 0
    for _, t in ipairs(transit()[to] or {}) do if t.item and tostring(t.item) == tostring(item) then n = n + t.count end end
    for _, t in ipairs(FS.ask('Mail', 'transit', to) or {}) do if t.item and tostring(FS.game.itemId(t.item)) == tostring(item) then n = n + (t.count or 0) end end
    return n
end
-- 11-29 (Sparkwright mailed Ashgrove the push's gold and To do asked for the same gold again): the gold already mailed to
-- a character, not in its inbox yet, counts as its own.
local function goldOnTheWay(to)
    local n = 0
    for _, t in ipairs(transit()[to] or {}) do n = n + (tonumber(t.money) or 0) end
    for _, t in ipairs(FS.ask('Mail', 'transit', to) or {}) do n = n + (tonumber(t.money) or 0) end
    return n
end

----------------------------------------------------------------------------------------------------- the jobs
-- For each helper: {kind = 'mail'|'gold'|'make', item, count, bags, bank, money, req, why}. Worked out for every playing
-- character from what each was last seen to hold, so the board holds across logins (JOURNEY-07).
-- JOURNEY-07b (11-29: Idlewood was to smelt 98 Bronze Bars while every ore sat on Tidwell, who mailed none: a loop): a part
-- another character makes takes its reagents from that maker's own book (a learned recipe keeps them).
local function idOf(item) return tostring(FS.game.itemId(item) or item) end
local function recipeOf(maker, prof, spell)
    local book = FS.ask('Professions', 'book', prof, maker)
    local r = type(book) == 'table' and book[tonumber(spell)] or nil
    if type(r) == 'table' and type(r.reagents) == 'table' then return r end
end
-- A learned recipe of the maker that makes the item: {prof, spell, name, qty, reagents}.
local function makerOf(maker, item)
    for prof, book in pairs(FS.ask('Professions', 'books', maker) or {}) do
        for spell, r in pairs(type(book) == 'table' and book or {}) do
            if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and idOf(r.item) == idOf(item)
                    and type(r.reagents) == 'table' and #r.reagents > 0 then
                return {prof = prof, spell = spell, name = r.name, qty = math.max(1, tonumber(r.qty) or 1), reagents = r.reagents}
            end
        end
    end
end

J.BY_MAIL = 'Its parts come by mail: take them from a mailbox (JOURNEY-07b)'
function J.build()
    heldMemo = {}
    local cr = crafter()
    local b = board()
    -- GEAR-24 (PROF-23's way, the Gear worker's hook): a piece a crafter makes for another character is a 'make' job on
    -- that crafter, Crafting Mode or not: {[crafter] = {{kind = 'make', item, count, prof, spell, name, to, gear, why}}}
    local gear = FS.ask('Gear', 'makeJobs') or {}
    if not cr then
        if b.crafter or next(b.gear or {}) or next(gear) then J:saved().jobs = {by = {}, gear = gear} end
        J.show()
        return
    end
    local wants = FS.ask('Crafting', 'wants') or {}              -- the crafter's routes' materials: {[item] = n}
    local by = {}
    local helpers = {}
    local crName = short(cr)
    -- 11-28 (OTHER-15): a character is never its own helper, even filed under two realms ("Ashgrove-Forever" beside
    -- "Ashgrove-CAMWOW ..."): To do had him mail his own materials to himself
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        if c ~= cr and short(c) ~= crName then helpers[#helpers + 1] = c end
    end
    -- JOURNEY-07b: what a helper's part is made of goes to that helper (below), never to the crafter
    local forMakers = {}
    for _, m in ipairs(wants.makes or {}) do
        if m.maker and m.maker ~= cr and short(m.maker) ~= crName then
            local r = recipeOf(m.maker, m.prof, m.spell)
            for _, g in ipairs(r and r.reagents or {}) do
                forMakers[idOf(g.item)] = true
                local sub = makerOf(m.maker, g.item)
                for _, g2 in ipairs(sub and sub.reagents or {}) do forMakers[idOf(g2.item)] = true end
            end
        end
    end
    for item, n in pairs(wants.items or {}) do
      -- MAIL-31: never what the crafter cannot make anything of (ore to a crafter with no Mining): its maker asks for it
      if not forMakers[idOf(item)] and FS.ask('Craft routes', 'usable', cr, item) ~= false then
        local mine = heldBy(cr, item)
        local need = math.ceil(n - 1e-6) - mine.bags - mine.bank - onTheWay(cr, item)
        if need > 0 and not vendorSells(item) then
            -- MONEY-02f: the push's materials go to it first, even from a character whose own leveling uses them; the
            -- most held first
            local holders = {}
            for _, h in ipairs(helpers) do
                local x = heldBy(h, item)
                if x.bags + x.bank > 0 then holders[#holders + 1] = {char = h, bags = x.bags, bank = x.bank} end
            end
            table.sort(holders, function(a, b2)
                if a.bags + a.bank ~= b2.bags + b2.bank then return a.bags + a.bank > b2.bags + b2.bank end
                return a.char < b2.char
            end)
            for _, h in ipairs(holders) do
                if need <= 0 then break end
                local take = math.min(need, h.bags + h.bank)
                need = need - take
                local fromBags = math.min(take, h.bags)
                by[h.char] = by[h.char] or {}
                table.insert(by[h.char], {kind = 'mail', item = tostring(item), count = take, bags = fromBags,
                                          bank = take - fromBags, to = cr, need = (wants.push and wants.push[item]) or nil,
                                          why = string.format("%s's %s uses %d (%d still short)", crName,
                                              tostring(wants.why and wants.why[item] or 'route'), math.ceil(n - 1e-6), take + need)})
            end
        end
      end
    end
    -- PROF-54: a tool the crafter's route needs that it does not hold (bags, bank, worn, on its way) goes to it from the
    -- helper holding one, never to a vendor or the house; first from one without that profession, else one not leveling
    -- it. A tool fills a need: never held back by its stamp (MAIL-03), and mailed though a vendor sells it (PROF-51: a
    -- tool held anywhere on the account is never bought again).
    for item, t in pairs(wants.tools or {}) do
        local where = FS.ask('Professions', 'toolWhere', item, cr)
        if where == nil or where == 'other' then
            local best
            for _, h in ipairs(helpers) do
                local x = heldBy(h, item)
                if x.bags + x.bank > 0 then
                    local has = (FS.ask('Professions', 'skill', t.prof, h) or 0) > 0
                    local rank = (not has) and 1 or ((not FS.ask('Craft routes', 'levels', h, t.prof)) and 2 or nil)
                    if rank and (not best or rank < best.rank or (rank == best.rank and h < best.char)) then
                        best = {char = h, rank = rank, bags = x.bags, bank = x.bank}
                    end
                end
            end
            if best then
                local fromBags = math.min(1, best.bags)
                by[best.char] = by[best.char] or {}
                table.insert(by[best.char], {kind = 'mail', item = tostring(item), count = 1, bags = fromBags,
                                             bank = 1 - fromBags, to = cr, tool = true, need = true,
                                             why = string.format('A tool for %s: %s (PROF-54)', crName, tostring(t.why))})
            end
        end
    end
    -- PROF-23, PROF-20a: a part another character makes becomes a step on that maker's plan, as many as the crafter's
    -- next visit makes of the craft it is for (none while that craft cannot be made); what is mailed to it already
    -- (a helper's spare) is not made again
    local mailed = {}
    for _, list in pairs(by) do
        for _, j in ipairs(list) do if j.kind == 'mail' then mailed[j.item] = (mailed[j.item] or 0) + j.count end end
    end
    local makes, order = {}, {}
    for _, m in ipairs(wants.makes or {}) do
        if m.maker and m.maker ~= cr and short(m.maker) ~= crName then
            local k = m.maker .. '|' .. tostring(m.spell or m.name)
            local e = makes[k]
            if not e then
                e = {maker = m.maker, item = m.item, prof = m.prof, spell = m.spell, name = m.name, qty = m.qty or 1,
                     units = 0, forName = {}}
                makes[k] = e
                order[#order + 1] = k
            end
            e.units = e.units + (m.units or (m.count or 0) * (m.qty or 1))
            if m.forName then e.forName[#e.forName + 1] = m.forName end
        end
    end
    for _, k in ipairs(order) do
        local e = makes[k]
        local item = tostring(FS.game.itemId(e.item) or e.item)
        local left = e.units - (mailed[item] or 0)
        local count = math.ceil(math.max(0, left) / math.max(1, e.qty) - 1e-9)
        if count > 0 then
            by[e.maker] = by[e.maker] or {}
            table.insert(by[e.maker], {kind = 'make', item = e.item, count = count, prof = e.prof, spell = e.spell,
                                       name = e.name, to = cr,
                                       why = string.format("%s's next crafts (%s) use %d %s made by %s (PROF-23)", crName,
                                           #e.forName > 0 and table.concat(e.forName, ', ') or 'its route', math.ceil(left),
                                           tostring(e.name), short(e.maker))})
        end
    end
    -- JOURNEY-07b: each make job's reagents: what the maker lacks (bags, bank, on its way, sent this build) is mailed to it
    -- from whoever holds it, the crafter first, then the helper holding the most; one it can make from what someone holds
    -- (a bar from ore) is a make job before it, sourced the same way.
    local everyone = {cr}
    for _, h in ipairs(helpers) do everyone[#everyone + 1] = h end
    local toMaker = {}
    local function sourceFor(maker, item, n, depth, forName)
        local k = idOf(item)
        toMaker[maker] = toMaker[maker] or {}
        local have = heldBy(maker, k)
        local short_ = math.ceil(n - 1e-6) - have.bags - have.bank - onTheWay(maker, k) - (toMaker[maker][k] or 0)
        if short_ <= 0 then return end
        local holders = {}
        for _, h in ipairs(everyone) do
            if h ~= maker then
                local x = heldBy(h, k)
                if x.bags + x.bank > 0 then holders[#holders + 1] = {char = h, bags = x.bags, bank = x.bank} end
            end
        end
        table.sort(holders, function(a, b2)
            if (a.char == cr) ~= (b2.char == cr) then return a.char == cr end
            if a.bags + a.bank ~= b2.bags + b2.bank then return a.bags + a.bank > b2.bags + b2.bank end
            return a.char < b2.char
        end)
        for _, h in ipairs(holders) do
            if short_ <= 0 then break end
            local take = math.min(short_, h.bags + h.bank)
            local fromBags = math.min(take, h.bags)
            short_ = short_ - take
            toMaker[maker][k] = (toMaker[maker][k] or 0) + take
            by[h.char] = by[h.char] or {}
            table.insert(by[h.char], {kind = 'mail', item = k, count = take, bags = fromBags, bank = take - fromBags,
                                      to = maker, need = true, toMaker = true,
                                      why = string.format('%s makes %s for %s: %d %s go to it (JOURNEY-07b)', short(maker),
                                          tostring(forName), crName, take, nameOf(k))})
        end
        local sub = (short_ > 0 and depth < 2) and makerOf(maker, k) or nil
        -- JOURNEY-07g (11-29: "if its cheaper to buy the ore then send the money to idlewood instead of buying the ore on
        -- tidwell, have him smelt it then send it"): what nobody of ours holds and the maker cannot make, the maker buys at
        -- the house (its usual price known), and the crafter mails it the gold its own purse lacks for it
        if short_ > 0 and not sub then
            local usual = FS.ask('House prices', 'usual', k)
            if usual and usual > 0 then
                by[maker] = by[maker] or {}
                table.insert(by[maker], 1, {kind = 'buy', item = k, count = short_, to = cr,
                                            maxUnit = math.ceil(usual * J.BUY_OVER),
                                            why = string.format('For the %s %s makes for %s: %d %s bought at the house (JOURNEY-07g)',
                                                tostring(forName), short(maker), crName, short_, nameOf(k))})
                toMaker[maker][k] = (toMaker[maker][k] or 0) + short_
                short_ = 0
            end
        end
        if short_ > 0 and depth < 2 then
            if sub then
                local crafts = math.ceil(short_ / sub.qty - 1e-9)
                by[maker] = by[maker] or {}
                table.insert(by[maker], 1, {kind = 'make', item = k, count = crafts, prof = sub.prof, spell = sub.spell,
                                            name = sub.name, to = cr, sub = true,
                                            why = string.format('For the %s %s makes for %s (JOURNEY-07b)', tostring(forName),
                                                short(maker), crName)})
                for _, g in ipairs(sub.reagents) do sourceFor(maker, g.item, crafts * (g.count or 1), depth + 1, sub.name) end
            end
        end
    end
    for _, maker in ipairs(helpers) do
        local list = {}
        for _, j in ipairs(by[maker] or {}) do if j.kind == 'make' and not j.sub then list[#list + 1] = j end end
        for _, j in ipairs(list) do
            local r = recipeOf(maker, j.prof, j.spell)
            for _, g in ipairs(r and r.reagents or {}) do sourceFor(maker, g.item, j.count * (g.count or 1), 1, j.name) end
        end
    end
    -- JOURNEY-07g: a maker's house buys are paid from its own purse first; the rest the crafter mails it, one letter
    for _, maker in ipairs(helpers) do
        local cost = 0
        for _, j in ipairs(by[maker] or {}) do if j.kind == 'buy' then cost = cost + j.count * j.maxUnit end end
        if cost > 0 then
            local purse = (FS.ask('Characters', 'char', maker) or {}).money or 0
            local need = cost - purse - goldOnTheWay(maker)
            if need > 0 then
                by[cr] = by[cr] or {}
                table.insert(by[cr], {kind = 'gold', money = need, to = maker, toMaker = true,
                                      why = string.format('%s buys at the house what it makes for you with: %s (JOURNEY-07g)',
                                          short(maker), money(cost))})
            end
        end
    end
    -- MONEY-02d: during the push every character's spare gold is held for what it still takes up front, the most spare
    -- first; the one he plays mails what it holds to the push character
    local gold = (wants.gold or 0) - goldOnTheWay(cr)
    if gold > 0 then
        local spare = {}
        for _, h in ipairs(helpers) do
            local m
            if h == me() then m = FS.ask('Gold', 'spendable') else m = (FS.ask('Characters', 'char', h) or {}).money end
            m = (m or 0) - J.STAMP
            if m > 0 then spare[#spare + 1] = {char = h, money = m} end
        end
        table.sort(spare, function(a, b2) if a.money ~= b2.money then return a.money > b2.money end return a.char < b2.char end)
        for _, s in ipairs(spare) do
            if gold <= 0 then break end
            local give = math.min(gold, s.money)
            -- MAIL-26 (his 11-29 pick): no small gold letter, unless it finishes the push (any amount, under 1s too)
            if give >= J.GOLD_MIN or give >= gold then
                gold = gold - give
                by[s.char] = by[s.char] or {}
                table.insert(by[s.char], {kind = 'gold', money = give, to = cr,
                                          why = string.format("For %s's 150 push: about %s up front still to pay", crName, money(wants.gold))})
            end
        end
    end
    -- MAIL-02, MAIL-04: a letter whose stamp is not worth it waits; MAIL-03 (his 11-29 pick): what fills a need (the
    -- push's materials, a tool) gains that need, so it goes whatever it would sell for
    for _, list in pairs(by) do
        for i = #list, 1, -1 do
            local j = list[i]
            if j.kind == 'mail' and not j.need and worth(j.item) * j.count < J.STAMP then table.remove(list, i) end
        end
    end
    J:saved().jobs = {crafter = cr, at = FS.game.time(), by = by, gear = gear}
    J.show()
end

function J.jobsOf(char)
    local b = board()
    local gear = (b.gear or {})[char or me()]                             -- GEAR-24: the gear jobs, after the crafter's
    if not b.crafter or b.crafter ~= crafter() then return gear or {} end
    if not gear or #gear == 0 then return b.by[char or me()] or {} end
    local out = {}
    for _, j in ipairs(b.by[char or me()] or {}) do out[#out + 1] = j end
    for _, j in ipairs(gear) do out[#out + 1] = j end
    return out
end
-- JOURNEY-07d (11-29: "had me login to idlewood for nothing ... it should have known this ahead of time"): a job a
-- helper can do now. A letter or gold: always (worked out from what it holds). A part to make: once one craft's every
-- reagent is there: held (bags and bank: the Bank row takes it out), on its way, coming in a letter another job sends
-- it, or made by another of its own jobs that can be done. Else what it lacks first ("30 Tin Bar").
local function recipeQty(r) return math.max(1, tonumber(r and r.qty) or 1) end
function J.doable(char, j, depth)
    if j.kind == 'buy' then                                            -- JOURNEY-07g: once its gold is in its purse
        local purse = ((char == me()) and FS.game.money() or (FS.ask('Characters', 'char', char) or {}).money or 0) + goldOnTheWay(char)
        if purse >= (j.count or 0) * (j.maxUnit or 0) then return true end
        return false, string.format('gold for %d %s', j.count or 0, nameOf(j.item))
    end
    if j.kind ~= 'make' then return true end
    depth = depth or 0
    local r = recipeOf(char, j.prof, j.spell)
    if not r then return false, tostring(j.name) .. ' is not learned' end
    local b = board()
    for _, g in ipairs(r.reagents) do
        local k = idOf(g.item)
        local h = heldBy(char, k)
        local have = h.bags + h.bank + onTheWay(char, k)
        for c2, list in pairs(b.by or {}) do
            for _, o in ipairs(list) do
                if o.kind == 'mail' and o.to == char and c2 ~= char and o.item and idOf(o.item) == k then have = have + (o.count or 0) end
                if c2 == char and o ~= j and o.kind == 'make' and o.item and idOf(o.item) == k and depth < 2
                        and J.doable(char, o, depth + 1) then
                    have = have + (o.count or 0) * recipeQty(recipeOf(char, o.prof, o.spell))
                end
                if c2 == char and o.kind == 'buy' and o.item and idOf(o.item) == k and J.doable(char, o) then
                    have = have + (o.count or 0)                                  -- JOURNEY-07g: bought at the house
                end
            end
        end
        local need = math.max(1, g.count or 1)
        if have < need then return false, string.format('%d %s', math.ceil(need * (j.count or 1) - have), nameOf(k)) end
    end
    return true
end
-- JOURNEY-07f: what a job is worth at the house (its goods, its gold, the parts it makes); a good with no price there is
-- worth a login whatever it is.
function J.worthOf(char, j)
    if j.kind == 'gold' then return math.huge end                      -- the push's gold: never left for a cheaper login
    local item, n = j.item, j.count or 1
    if j.kind == 'make' then n = n * recipeQty(recipeOf(char, j.prof, j.spell)) end
    local price = item and FS.ask('House prices', 'usual', idOf(item))
    if not price or price <= 0 then return math.huge end
    return price * n
end
-- Who has jobs it can do now, and how many: {[char] = n} (JOURNEY-07d: the tour names only those; JOURNEY-07f: and only
-- when they are worth his login there and back, else they wait for whenever he plays it).
function J.counts()
    local out = {}
    local login = FS.ask('Crafting', 'loginWorth') or 0
    for c, list in pairs(board().by or {}) do
        local n, worth = 0, 0
        for _, j in ipairs(list) do
            if J.doable(c, j) then n = n + 1; worth = worth + J.worthOf(c, j) end
        end
        if n > 0 and (c == crafter() or worth > login) then out[c] = n end
    end
    return out
end
-- JOURNEY-07d: the helpers whose jobs all wait, with what each lacks: {{char, lacks = {words}}}.
function J.stuck()
    local out = {}
    for c, list in pairs(board().by or {}) do
        local lacks, any = {}, false
        for _, j in ipairs(list) do
            local ok, why = J.doable(c, j)
            if ok then any = true; break end
            if why then lacks[#lacks + 1] = why end
        end
        if not any and #lacks > 0 then out[#out + 1] = {char = c, lacks = lacks} end
    end
    table.sort(out, function(a, b) return a.char < b.char end)
    return out
end

-------------------------------------------------------------------------------------------------- as rows
local function nearest(kind)
    local list = {}
    for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do
        local p = type(id) == 'table' and id or FS.ask('World', 'npc', id)
        if p and p.map then list[#list + 1] = p end
    end
    local best = FS.ask('Travel', 'nearest', list)          -- ROUTE-07: out of a town by the walk (Travel's)
    if not best then return nil end
    return {map = best.map, x = best.x, y = best.y, name = best.name or (kind == 'mailbox' and 'Mailbox' or 'Banker'), npc = best.id}
end

-- A job as a row: {key, words, why, place, wait, act}. JOURNEY-07a: its bank or its mailbox however far.
function J.rowOf(j, i)
    local to = short(j.to)
    local mailOpen = FS.ask('Mail', 'inbox') ~= nil and FS.game.mailShown()
    local bankOpen = FS.ask('Characters', 'bankOpen') == true
    if j.kind == 'mail' then
        local inBags = FS.ask('Characters', 'count', j.item, 'bags') or 0
        if inBags < j.count and (j.bank or 0) > 0 then
            if bankOpen then
                return {key = 'job' .. i, words = string.format('Take %d %s out for %s', j.bank, nameOf(j.item), to), why = j.why,
                        wait = 'The Bank row takes it out'}
            end
            return {key = 'job' .. i, words = string.format('Take %d %s out of the bank for %s', j.bank, nameOf(j.item), to),
                    why = j.why, place = nearest('bank')}
        end
        return {key = 'job' .. i, words = string.format('Mail %d %s to %s', j.count, nameOf(j.item), to), why = j.why,
                place = (not mailOpen) and nearest('mailbox') or nil, wait = sending and 'sending' or nil}
    elseif j.kind == 'gold' then
        return {key = 'job' .. i, words = string.format('Mail %s to %s for the 150 push', money(j.money), to), why = j.why,
                place = (not mailOpen) and nearest('mailbox') or nil, wait = sending and 'sending' or nil}
    elseif j.kind == 'buy' then
        -- JOURNEY-07g: the house row (Buying's) makes the buy on its own check; this is the job, pointing there
        local has = FS.ask('Characters', 'count', j.item, 'bags') or 0
        return {key = 'job' .. i, words = string.format('Buy %d %s at the house for %s', math.max(0, j.count - has), nameOf(j.item), to),
                why = j.why, place = nearest('house'),
                wait = has >= j.count and 'Bought' or nil}
    elseif j.kind == 'make' then
        -- PROF-33 (11-29: Idlewood's smelting greyed "Make it at the forge" with nowhere to go, then "Done: log back"): a
        -- part made at a forge or an anvil is made at the blacksmith trainer's, as the crafter's own crafts are
        local book = recipeOf(me(), j.prof, j.spell)
        local place = book and book.station and FS.ask('Crafting', 'stationPlace', book.station) or nil
        local req = {key = 'job:' .. tostring(j.spell or j.item), spell = j.spell, item = j.item, prof = j.prof,
                     count = j.count, name = j.name, place = place}
        local row = FS.ask('Professions', 'row', req) or {words = 'Make ' .. tostring(j.name)}
        -- JOURNEY-07b: parts sent to this maker and not yet taken from its mailbox
        if row.wait then
            local r = recipeOf(me(), j.prof, j.spell)
            for _, g in ipairs(r and r.reagents or {}) do
                if onTheWay(me(), idOf(g.item)) > 0 then row.wait = J.BY_MAIL; break end
            end
        end
        local city = FS.ask('Professions', 'inCity')
        local words = row.words .. ' for ' .. to
        if row.state == 'away' then words = row.words .. ': ' .. tostring(j.name) .. ' for ' .. to end   -- PROF-33c
        return {key = 'job' .. i, words = words, why = j.why, act = row.act, place = row.place,
                wait = row.wait or ((not city) and 'In a city with a bank (PROF-01a)' or nil), prof = j.prof}
    end
end

-- JOURNEY-07c (11-29: Tidwell mailed Idlewood 1 Tin Bar, then 1, then 1, three stamps, as the job grew; "3. yes"): what a
-- character sends one of ours goes as one letter: every job to it whose goods are in the bags (and its gold) on one
-- row, sent together. Once a letter went to it this visit, one carrying only more of what already went waits for the
-- next visit; something new still goes.
local function sentSince(to)
    local v = FS.ask('Errands', 'visit')
    local since = (v and v.at) or (FS.game.time() - J.ONE_LETTER)
    local items, any = {}, false
    for _, t in ipairs(transit()[to] or {}) do
        if t.from == me() and (t.at or 0) >= since then
            any = true
            if t.item then items[tostring(t.item)] = true end
        end
    end
    return any and items or nil
end
function J.letterRow(L)
    local to = short(L.to)
    local mailOpen = FS.ask('Mail', 'inbox') ~= nil and FS.game.mailShown()
    local names, gold, items, whys = {}, 0, {}, {}
    for _, e in ipairs(L.jobs) do
        local j = e.j
        if j.kind == 'gold' then gold = gold + (j.money or 0)
        else
            names[#names + 1] = string.format('%d %s', j.count, nameOf(j.item))
            items[tostring(j.item)] = true
        end
        whys[#whys + 1] = tostring(j.why)
    end
    local words
    if #names == 0 then words = string.format('Mail %s to %s for the 150 push', money(gold), to)
    else
        words = 'Mail ' .. table.concat(names, ', ') .. (gold > 0 and (' and ' .. money(gold)) or '') .. ' to ' .. to
    end
    local wait = sending and 'sending' or nil
    local sent = (not wait) and #names > 0 and sentSince(L.to)
    if sent then
        local new = false
        for k in pairs(items) do if not sent[k] then new = true end end
        if not new then wait = 'Sent to ' .. to .. ' this visit: more of the same goes with the next letter (JOURNEY-07c)' end
    end
    if #L.jobs > 1 then whys[#whys + 1] = 'One letter for all of it (JOURNEY-07c)' end
    return {key = 'letter:' .. tostring(L.to), words = words, why = table.concat(whys, '\n'),
            place = (not mailOpen) and nearest('mailbox') or nil, wait = wait, letter = L}
end

function J.rows(char)
    local out, letters = {}, {}
    for i, j in ipairs(J.jobsOf(char)) do
        local ready = j.kind == 'gold'
        if j.kind == 'mail' then
            local inBags = FS.ask('Characters', 'count', j.item, 'bags') or 0
            ready = not (inBags < j.count and (j.bank or 0) > 0)
        end
        if ready and j.to then
            local L = letters[j.to]
            if not L then
                L = {to = j.to, jobs = {}}
                letters[j.to] = L
                out[#out + 1] = L
            end
            L.jobs[#L.jobs + 1] = {i = i, j = j}
        else
            local r = J.rowOf(j, i)
            if r then out[#out + 1] = r end
        end
    end
    for k, x in ipairs(out) do if x.jobs then out[k] = J.letterRow(x) end end
    return out
end

-- Out of Crafting Mode on a helper (he picked his own mode), the jobs are needs of their own.
local shown = {}
-- OTHER-11p (12-02: at a vendor each sale built the board again and said it changed, and the bag plan worked every module
-- out again for it): it is said only when its rows or any character's jobs changed
local lastSig
local function boardSig(rows)
    local parts = {}
    for _, r in ipairs(rows) do parts[#parts + 1] = tostring(r.key) .. '=' .. tostring(r.words) .. '/' .. tostring(r.wait) end
    local b = J:saved().jobs
    for _, set in ipairs({b and b.by or {}, b and b.gear or {}}) do
        for char, list in pairs(set) do
            for _, j in ipairs(type(list) == 'table' and list or {}) do
                parts[#parts + 1] = tostring(char) .. ':' .. tostring(j.kind) .. ':' .. tostring(j.item) .. ':'
                    .. tostring(j.count) .. ':' .. tostring(j.to) .. ':' .. tostring(j.bank)
            end
        end
    end
    table.sort(parts)
    return table.concat(parts, '|')
end
function J.show()
    local inMode = FS.ask('Director', 'mode') == 'Crafting'
    local seen = {}
    local jobs = J.jobsOf()
    local onCrafter = inMode and crafter() == me()                          -- GEAR-24: its gear jobs are rows of its own
    local rows = J.rows()
    if not inMode or onCrafter then
        local open = FS.ask('Professions', 'current')
        for _, r in ipairs(rows) do
            local j = jobs[tonumber(tostring(r.key):match('^job(%d+)$')) or 0]
            for _, e in ipairs(r.letter and r.letter.jobs or {}) do                -- JOURNEY-07c: a letter's jobs
                if e.j.gear or e.j.toMaker then j = e.j end
            end
            if not onCrafter or (j and (j.gear or j.toMaker)) then             -- JOURNEY-07b: the crafter's own sends
                seen[r.key] = true
                -- PROF-36: with its window open, a part to make leads
                local urgency = (open and r.prof == open and not r.wait) and 'now' or 'soon'
                J:need(r.key, {words = r.words, why = r.why, urgency = urgency, place = r.place, wait = r.wait, act = r.act})
            end
        end
    end
    for k in pairs(shown) do if not seen[k] then J:drop(k) end end
    shown = seen
    local sig = boardSig(rows)
    if sig ~= lastSig then lastSig = sig; J:announce('changed') end                -- OTHER-11p
end

----------------------------------------------------------------------------------------------------- doing them
local function stacksOf(item, want)
    local out, total = {}, 0
    local list = {}
    for bag, cont in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
            if tostring(FS.game.itemId(e.item)) == tostring(item) and not e.bound then
                list[#list + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1}
            end
        end
    end
    table.sort(list, function(a, b) return a.count > b.count end)
    for _, s in ipairs(list) do
        if total >= want then break end
        out[#out + 1] = s
        total = total + s.count
    end
    return out, total
end

-- JOURNEY-07c: the one letter to a character, on his press at a mailbox: every job's stacks to it and its gold.
function J.sendLetter(to)
    if not FS.game.mailShown() then FS.game.say('Go to a mailbox: the letter goes from there.'); return end
    if sending then return end
    local parts, gold = {}, 0
    for _, j in ipairs(J.jobsOf()) do
        if j.to == to then
            if j.kind == 'gold' then gold = gold + (j.money or 0)
            elseif j.kind == 'mail' then
                for _, s in ipairs((stacksOf(j.item, j.count))) do parts[#parts + 1] = s end
            end
        end
    end
    local max = FS.game.maxAttachments()
    while #parts > max do table.remove(parts) end
    if #parts == 0 and gold <= 0 then FS.game.say('Nothing for that letter is in your bags: take it out of the bank first.'); return end
    if FS.game.money() < gold + J.STAMP * math.max(1, #parts) then FS.game.say('Not enough gold for that letter.'); return end
    local name = (FS.ask('Characters', 'char', to) or {}).name or short(to)
    if FS.game.sendLetter(name, 'For your crafts', parts, gold > 0 and gold or nil) then
        sending = {to = to, parts = parts, money = gold > 0 and gold or nil, at = FS.game.now()}
        local s = sending
        J:after(J.SEND_WAIT, function() if sending == s then sending = nil; FS.game.clearLetter(); J.show() end end, 'send wait')
    else
        FS.game.say('A stack would not attach: the letter waits.')
    end
end

-- His press on a job (inside his click): a letter at the mailbox, a craft through the executor.
function J.press(key)
    local to = tostring(key):match('^letter:(.+)$')
    if to then J.sendLetter(to); return end
    local i = tonumber(tostring(key):match('^job(%d+)$'))
    local j = i and J.jobsOf()[i]
    if not j then return end
    if j.kind == 'buy' then                                                        -- JOURNEY-07g: the house's row buys it
        FS.game.say('Bought at the house: open the auction house, its price is checked there first.')
        return
    end
    if j.kind == 'make' then
        local book = recipeOf(me(), j.prof, j.spell)                                   -- PROF-33: its forge
        local place = book and book.station and FS.ask('Crafting', 'stationPlace', book.station) or nil
        J:announce('make', {key = 'job:' .. tostring(j.spell or j.item), spell = j.spell, item = j.item, prof = j.prof,
                            count = j.count, name = j.name, place = place})
        return
    end
    if not FS.game.mailShown() then FS.game.say('Go to a mailbox: the letter goes from there.'); return end
    if sending then return end
    local name = (FS.ask('Characters', 'char', j.to) or {}).name or short(j.to)
    local subject = 'For your crafts'
    if j.kind == 'gold' then
        if FS.game.money() < j.money + J.STAMP then FS.game.say('Not enough gold for that letter.'); return end
        if FS.game.sendLetter(name, subject, {}, j.money) then sending = {to = j.to, parts = {}, money = j.money, at = FS.game.now()} end
    else
        local parts = stacksOf(j.item, j.count)
        local max = FS.game.maxAttachments()
        while #parts > max do table.remove(parts) end
        if #parts == 0 then FS.game.say(nameOf(j.item) .. ' is not in your bags: take it out of the bank first.'); return end
        if FS.game.money() < J.STAMP * #parts then FS.game.say('Not enough gold for the stamps.'); return end
        if FS.game.sendLetter(name, subject, parts, nil) then sending = {to = j.to, parts = parts, at = FS.game.now()}
        else FS.game.say('A stack would not attach: the letter waits.') end
    end
    if sending then
        local s = sending
        J:after(J.SEND_WAIT, function() if sending == s then sending = nil; FS.game.clearLetter(); J.show() end end, 'send wait')
    end
end

J:listen('MAIL_SEND_SUCCESS', function()
    local s = sending
    if not s then return end
    sending = nil
    local t = transit()
    t[s.to] = t[s.to] or {}
    for _, p in ipairs(s.parts) do
        table.insert(t[s.to], {item = tostring(FS.game.itemId(p.item)), count = p.count, at = FS.game.time(), from = me()})
    end
    if s.money then table.insert(t[s.to], {money = s.money, at = FS.game.time(), from = me()}) end
    FS.game.say('Sent to ' .. short(s.to) .. (s.money and (': ' .. money(s.money)) or (': ' .. #s.parts .. ' stacks')) .. '.')
    J.build()
end)
J:listen('MAIL_FAILED', function() if sending then sending = nil; FS.game.clearLetter(); J.show() end end)
-- Q-MAIL-15: what was on its way to a character is in its inbox once it opens its mailbox.
J:listen('MAIL_SHOW', function() transit()[me()] = nil end)

J:listen('Director.pressed', function(owner, key) if owner == 'Job board' then J.press(key) end end)
J:listen('Crafting.job', function(key) J.press(key) end)

------------------------------------------------------------------------------------------- what the jobs keep
-- JOURNEY-07d (11-29: Idlewood's 42 Copper Ore and 42 Tin Bar sat in its bank, its smelting greyed "In your bank",
-- nothing took them out, and To do sent him back to Tidwell): a part to make takes its reagents out of the maker's bank
-- and keeps them in its bags, as a crafter's own crafts do (Crafting's stock), its own part crafts' too.
J:answer('stock', function(char)
    char = char or me()
    local sum, order, why = {}, {}, {}
    for _, j in ipairs(J.jobsOf(char)) do
        if j.kind == 'make' then
            local r = recipeOf(char, j.prof, j.spell)
            for _, g in ipairs(r and r.reagents or {}) do
                local k = idOf(g.item)
                if not sum[k] then order[#order + 1] = k end
                sum[k] = (sum[k] or 0) + (j.count or 1) * math.max(1, g.count or 1)
                why[k] = why[k] or string.format('For %s for %s (JOURNEY-07d)', tostring(j.name), short(j.to))
            end
        end
    end
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = {item = k, bags = sum[k], get = {'bank'}, urgency = 'soon', why = why[k]} end
    return out
end)
-- A job's materials ride in the helper's bags until mailed (the Bank row takes the bank's out), never sold.
J:answer('claims', function(char)
    local out = {}
    for _, j in ipairs(J.jobsOf(char or me())) do
        if j.kind == 'mail' then
            out[#out + 1] = {item = j.item, count = j.count, where = 'bags', never = {'sell', 'destroy', 'bank'},
                             why = 'For ' .. short(j.to) .. "'s crafts: mailed to it (JOURNEY-07)"}
        elseif j.kind == 'buy' then
            out[#out + 1] = {item = j.item, count = j.count, where = 'bags', never = {'sell', 'destroy', 'bank'},
                             why = 'For what you make for ' .. short(j.to) .. ' (JOURNEY-07g)'}
        end
    end
    return out
end)
-- MONEY-02d: the gold a helper mails is held for it: ranked right after the reserve.
J:answer('spend', function(char)
    if char and char ~= me() then return {} end
    local out = {}
    for _, j in ipairs(J.jobsOf()) do
        if j.kind == 'gold' then
            out[#out + 1] = {id = 'job:gold:' .. tostring(j.to), cost = j.money, minutes = FS.ask('Crafting', 'pushMinutes') or 1e6,
                             words = 'Held for the 150 push', why = j.why}
        end
    end
    return out
end)
J:answer('transit', function(char) return transit()[char] end)
-- JOURNEY-07g: what this maker buys at the house for its jobs (Buying's wants; paid by the crafter's gold, `funds`)
J:answer('houseBuys', function(char)
    char = char or me()
    local out = {}
    for _, j in ipairs(J.jobsOf(char)) do
        if j.kind == 'buy' then
            local n = j.count - (FS.ask('Characters', 'count', j.item, 'bags', char) or 0)
            if n > 0 then
                out[#out + 1] = {item = j.item, count = n, maxUnit = j.maxUnit, part = true, funds = true, urgency = 'soon',
                                 why = j.why}
            end
        end
    end
    return out
end)
J:answer('jobs', function(char) return J.jobsOf(char) end)
J:answer('rows', function(char) return J.rows(char) end)
J:answer('counts', J.counts)
J:answer('stuck', J.stuck)
J:answer('byMail', function() return J.BY_MAIL end)
J:answer('debug', function()
    local b = board()
    local out = {crafter = b.crafter, at = b.at, by = {}}
    for c, list in pairs(b.by or {}) do
        local w = {}
        for _, j in ipairs(list) do
            w[#w + 1] = j.kind .. ' ' .. tostring(j.count or j.money) .. ' ' .. tostring(j.name or j.item or '')
                .. (j.to and j.kind == 'gold' and (' to ' .. short(j.to)) or '')
        end
        out.by[short(c)] = table.concat(w, ', ')
    end
    return out
end)

for _, e in ipairs({'Craft routes.built', 'Crafting.changed', 'Characters.bags', 'Characters.bank', 'Core.ready',
                    'Gear.jobs', 'Travel.town'}) do                                       -- Gear.jobs: its make jobs changed (GEAR-24)
    J:listen(e, function()                     -- 11-29: in the frame-budgeted queue, once a frame at most (a loot in a city
        if J.buildQueued then return end       -- built it inside the bag read: 10 ms in the test game, more in his)
        if (e == 'Characters.bags' or e == 'Characters.bank') and FS.ask('Travel', 'inTown') == false then return end
        J.buildQueued = true
        J:task(function() J.buildQueued = false; J.build(); return nil end, {label = 'build'})
    end)
end
for _, e in ipairs({'Director.mode', 'BANKFRAME_OPENED', 'BANKFRAME_CLOSED', 'MAIL_SHOW', 'MAIL_CLOSED', 'Travel.town',
                    'Professions.window', 'Travel.walks'}) do
    J:listen(e, function() J.show() end)
end
