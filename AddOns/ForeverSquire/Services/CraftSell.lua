-- ForeverSquire service: Crafts to sell (squire/spec/crafting.md, "Crafts to sell"; ArthasForever2's Rules/Money.lua
-- E.board, E.craftRow, E.batch, E.learnable and its PROF-41 rule: PROF-41a, 41b, 42, 42a, 43, 43a, 43b, MONEY-15, AH-59a,
-- 59c, MONEY-24; memory buys-need-sales-proof, money-audit-1125).
-- Every recipe a playing character knows, and the ones it can learn now, weighed as a craft to sell: the product at the
-- price his own scans saw it sell at, after the house's cut and the deposit at risk, against its parts at three amounts
-- of work (buy all, make parts, also gather). 11-28 Gold B (needs by value) in place of MONEY-15's fixed lanes: a craft
-- that clears its bar, on the character playing, asks Gold for its parts' gold as one whole craft (MONEY-24), its minutes
-- what the batch brings back at his gold an hour less his time making and posting it; once paid, its parts ride in the
-- bags (the bank's, a vendor's, the house's) and the executor makes it in a city (PROF-01a). Selling sells what it makes.
-- Pure: the game only through other modules' asks.
local _, FS = ...
local S = FS.module('Crafts to sell', {
    job = 'Crafts that pay: every recipe weighed for gold, and the batch made and sold once Gold pays its parts.',
    saved = {version = 1, limit = 20000},
})
-- Numbers. "Ours" are adjustable (RULES.md).
S.TOP, S.LEARN = 10, 5        -- PROF-41: the ten best by gold now and the five best not yet learned
S.MIN_CRAFT = 100             -- PROF-43: a profit craft makes at least 1s a craft
S.BATCH_SHARE = 0.2           -- PROF-43: a batch is a fifth of a day's sales
S.BATCH_MAX = 20              -- PROF-43: at most 20
S.MARGIN = 1.30               -- PROF-43a: it clears its parts by 30% after the cut
S.SALES_MIN, S.SALES_DAYS = 10, 3   -- AH-59c: 10 sales his scans confirmed in 7 days, on 3 days
S.SELLERS = 3                 -- AH-59a: 3 sellers behind its price (AH-59d: no count of scans)
S.CUT, S.SELL_CHANCE = 0.05, 0.5    -- the house's cut; half the deposit comes back with a sale (AH-10)
S.LIVE = 3600                 -- AH-30: the house's own check counts for an hour
S.CRAFT_SECONDS = 3           -- his time a craft, set against what the batch brings (ours)
S.POST_MINUTES = 2            -- his time posting a batch at the house (ours)
S.PLAN_MAX = 3                -- crafts to sell asked of Gold at once on the character playing (ours)
S.SETTLE = 2                  -- seconds after a change before the board is worked out again (ours)
S.SLICE = 3                   -- milliseconds of board work a frame (ours; PROF-70a)
S.CRAFTS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring'}
S.LEVELS = {'Buy all', 'Make parts', 'Also gather'}

local function me() return FS.game.me() end
local function down(v) return math.floor(v + 1e-6) end
local function short(char) return tostring(char or ''):match('^(.-)%-') or tostring(char) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end
local function lower(s) return tostring(s or ''):lower() end
local function key(item) return tostring(FS.game.itemId(item) or item) end
local function count(item, where, char) return FS.ask('Characters', 'count', tostring(item), where, char) or 0 end

------------------------------------------------------------------------------------------------- the prices
-- The product's gates and price (PROF-42, AH-59a, AH-59c, DATA-04): nil and why, or the price it sells at (the lower of
-- the usual price and the median his scans saw it sell at) and its sales a day.
function S.product(item)
    local sales, days, listings, sellers, soldP, soldDay =
        FS.ask('Prices', 'fields', item, nil, 'sales7', 'soldDays', 'listings', 'sellers', 'soldP', 'soldDay')
    if (tonumber(sales) or 0) < S.SALES_MIN then return nil, 'too few sales confirmed by your scans (AH-59c)' end
    if (tonumber(days) or 0) < S.SALES_DAYS then return nil, 'sales seen on too few days (AH-59c)' end
    local s = tonumber(sellers)
    if not s or s <= 0 then s = tonumber(listings) end
    if not s or s < S.SELLERS then return nil, 'too few sellers behind its price (AH-59a)' end
    local usual = FS.ask('House prices', 'usual', item)
    if not usual or (FS.ask('House prices', 'reliableWorth', item) or 0) <= 0 then return nil, 'no reliable price' end
    if tonumber(soldP) and soldP > 0 and soldP < usual then usual = soldP end
    local per = tonumber(soldDay)
    return usual, per and per / 100 or FS.ask('House prices', 'perDay', item) or 0
end

-- PROF-43: a batch is a fifth of a day's sales, at most 20, in what it makes.
function S.batch(perDay, qty)
    local items = math.max(1, math.min(S.BATCH_MAX, math.floor((perDay or 0) * S.BATCH_SHARE)))
    return math.max(1, math.ceil(items / math.max(1, qty or 1)))
end

-- A part's offer to buy one now: a vendor's (World's own price), else the house's own check within the hour at the
-- price a craft's part may pay (AH-43, 43b). {unit, how} or nil.
function S.offer(item)
    local v = FS.ask('World', 'vendorPrice', item)
    local best
    if v and v.unit and v.unit > 0 and not (v.faction and (v.rank or 0) > 3) then best = {unit = v.unit, how = 'vendor'} end
    local c = FS.ask('House checks', 'check', item, S.LIVE)
    local limit = FS.ask('Buying', 'limit', item, true)
    if c and c.low and limit and c.low <= limit and (not best or c.low < best.unit) then best = {unit = c.low, how = 'house', limit = limit} end
    return best
end

------------------------------------------------------------------------------------------------- the board
-- What one of a part costs at each amount of work: {buy (an offer now), worth (PROF-42a: the offer, else the usual
-- price), make (one of ours makes it from bought parts), makeBy, gather (one of ours gathers it)}. Once a build.
local function partInfo(env, item)
    local hit = env.parts[item]
    if hit then return hit end
    local o = S.offer(item)
    local out = {buy = o and o.unit, how = o and o.how}
    out.worth = out.buy or FS.ask('House prices', 'usual', item)
    for _, m in ipairs(env.makers[item] or {}) do
        local sum, ok = 0, true
        for _, g in ipairs(m.r.reagents or {}) do
            local gi = key(g.item)
            local go = S.offer(gi)
            local w = go and go.unit or FS.ask('House prices', 'usual', gi)
            if not w then ok = false; break end
            sum = sum + w * (g.count or 1)
        end
        local unit = ok and sum / math.max(1, tonumber(m.r.qty) or 1) or nil
        if unit and (not out.make or unit < out.make) then out.make, out.makeBy, out.makeSpell, out.makeProf, out.makeR = unit, m.char, m.spell, m.prof, m.r end
    end
    for _, d in ipairs(FS.ask('Drops', 'droppers', item) or {}) do                        -- a node one of ours gathers
        if (d.kind == 'h' and env.gatherers.Herbalism) or (d.kind == 'n' and env.gatherers.Mining) then
            out.gather = d.kind == 'h' and env.gatherers.Herbalism or env.gatherers.Mining
            break
        end
    end
    env.parts[item] = out
    return out
end

-- One recipe on the board, or nil and why (ArthasForever2's E.craftRow): the profit a craft at each amount of work
-- (the product's price after the cut and the deposit at risk, less the parts at their usual price; tools are free,
-- PROF-42), the gold in for a batch (the parts nobody holds), and today's: profit times the batch where it clears 1s a
-- craft (PROF-43) and its parts by 30% (PROF-43a), whatever gold he holds (PROF-43b).
function S.row(env, maker, prof, spell, item, reagents, qty, name)
    if not (item and type(reagents) == 'table' and #reagents > 0) then return nil, 'no parts known' end
    item = key(item)
    local price, perDay = S.product(item)
    if not price then return nil, perDay end
    qty = math.max(1, tonumber(qty) or 1)
    local crafts = S.batch(perDay, qty)
    local commodity = FS.ask('House prices', 'commodity', item)
    local fee = (FS.ask('House prices', 'deposit', item, crafts * qty, 3, nil, commodity) or 0) * S.SELL_CHANCE / crafts
    local sale = down(price * qty * (1 - S.CUT)) - fee                                  -- PROF-42
    local cost, gold, canBuy = {0, 0, 0}, {0, 0, 0}, true
    local parts = {}
    for _, g in ipairs(reagents) do
        local pk = key(g.item)
        local per = g.count or 1
        local pi = partInfo(env, pk)
        local need = per * crafts
        local shortBy = math.max(0, need - (env.held[pk] or 0))
        local value = pi.buy or pi.worth                                                -- PROF-42a
        local best = (value and pi.make) and math.min(value, pi.make) or value or pi.make
        if not best then return nil, 'a part has no price' end
        if pi.buy then cost[1] = cost[1] + pi.buy * per; gold[1] = gold[1] + pi.buy * shortBy else canBuy = false end
        cost[2] = cost[2] + best * per
        gold[2] = gold[2] + best * shortBy
        gold[3] = gold[3] + (pi.gather and 0 or best) * shortBy
        parts[#parts + 1] = {item = pk, per = per, buy = pi.buy, how = pi.how, make = pi.make, makeBy = pi.makeBy,
                             gather = pi.gather, made = pi.make ~= nil and (not pi.buy or pi.make < pi.buy) or nil}
    end
    cost[3] = cost[2]
    local row = {item = item, name = name or nameOf(item), spell = spell, prof = prof, char = maker, qty = qty, price = price,
                 sale = sale, parts = parts, levels = {}, batch = crafts, today = 0}
    for i = 1, 3 do
        if i > 1 or canBuy then
            local profit = sale - cost[i]
            local margin = cost[i] <= 0 or sale >= cost[i] * S.MARGIN                    -- PROF-43a
            local perCraft = gold[i] / crafts
            local lv = {profit = profit, gold = gold[i], n = crafts,
                        afford = perCraft > 0 and math.min(crafts, math.floor((env.ball or 0) / perCraft)) or crafts,   -- PROF-43b
                        today = (profit >= S.MIN_CRAFT and margin) and profit * crafts or 0}
            row.levels[i] = lv
            if lv.today > row.today then row.today, row.best = lv.today, i end
        end
    end
    if not row.best then return nil, 'under 1s a craft, or under 30% over its parts (PROF-43, 43a)' end
    return row
end

-- PROF-41a (11-25 audit: Sparkwright at Engineering 44 offered recipes learned at 85 to 160): a recipe he can learn now:
-- the skill Forever's list learns it at is reached, and a trainer of his side teaches it at his level or its pattern is
-- held by one of ours or sold by a vendor (World's own price); never a Merchant's Favor recipe (CRATE-19's).
local function learnSource(env, r, char, skill, level)
    if not (r.orange and r.orange <= (skill or 0)) or r.fav then return nil end
    if r.source == 'trainer' or r.source == 'auto' then
        local lk = tostring(r.prof) .. '|' .. tostring(char)
        local lessons = env.lessons[lk]
        if lessons == nil then lessons = FS.ask('Craft routes', 'lessons', r.prof, char) or false; env.lessons[lk] = lessons end
        local L = lessons and ((r.kind == 'item' and lessons.byItem[tostring(r.id)]) or lessons.byName[lower(r.name)])
        if L and L.category ~= 'used' and #(L.npcs or {}) > 0 and (L.level or 0) <= level then
            return {kind = 'trainer', cost = L.cost or 0, lesson = L.name}
        end
    elseif r.book then
        local book = tostring(r.book)
        if (FS.ask('Craft routes', 'held', book) or 0) > 0 then return {kind = 'held', cost = 0, item = book} end
        local v = FS.ask('World', 'vendorPrice', book)
        if v and v.unit and v.unit > 0 and not (v.faction and (v.rank or 0) > 3) then
            return {kind = 'vendor', cost = v.unit, item = book}
        end
    end
    return nil
end

-- The board, worked out in slices (PROF-70a): {rows (the ten best for gold now), learn (the five best not learned yet),
-- all (every row that pays), profs = {[profession] = the best row or false}, at}.
local board = {rows = {}, learn = {}, all = {}, profs = {}}
local building, scheduled, again = nil, false, false
local sliceStart
local function tick()
    if coroutine.running() and sliceStart and FS.game.ms() - sliceStart >= S.SLICE then coroutine.yield() end
end
local function buildBoard()
    local chars = FS.ask('Craft routes', 'playing') or {}
    local env = {parts = {}, held = {}, makers = {}, gatherers = {}, lessons = {}, ball = FS.ask('Gold', 'spendable') or 0}
    local books = {}
    for _, c in ipairs(chars) do
        books[c] = FS.ask('Professions', 'books', c) or {}
        for _, where in ipairs({'bags', 'bank'}) do
            for _, cont in pairs(FS.ask('Characters', where, c) or {}) do
                for _, e in pairs(type(cont) == 'table' and type(cont.items) == 'table' and cont.items or {}) do
                    local k = key(e.item)
                    env.held[k] = (env.held[k] or 0) + (e.count or 1)
                end
            end
        end
        for _, g in ipairs({'Herbalism', 'Mining'}) do
            if (FS.ask('Characters', 'skill', g, c) or 0) > 0 then env.gatherers[g] = env.gatherers[g] or c end
        end
        for prof, book in pairs(books[c]) do                               -- what each makes (level 2: make parts)
            for spell, r in pairs(type(book) == 'table' and book or {}) do
                if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table'
                        and #r.reagents > 0 then
                    local k = key(r.item)
                    env.makers[k] = env.makers[k] or {}
                    table.insert(env.makers[k], {char = c, prof = prof, spell = spell, r = r})
                end
            end
        end
    end
    local rows, learn, seen, seenLearn = {}, {}, {}, {}
    local order = {me()}
    for _, c in ipairs(chars) do if c ~= me() then order[#order + 1] = c end end
    for _, c in ipairs(order) do
        local info = FS.ask('Characters', 'char', c) or {}
        for _, prof in ipairs(S.CRAFTS) do
            local book = books[c] and books[c][prof]
            local skill = FS.ask('Professions', 'skill', prof, c)
            if type(book) == 'table' or skill then
                local learned = {}
                for spell, r in pairs(type(book) == 'table' and book or {}) do
                    tick()
                    if type(spell) == 'number' and type(r) == 'table' and r.item then
                        local item = key(r.item)
                        if r.learned then
                            learned[lower(r.name)] = true
                            if not seen[item] then
                                local row = S.row(env, c, prof, spell, item, r.reagents, r.qty, r.name)
                                if row then seen[item] = true; rows[#rows + 1] = row end
                            end
                        end
                    end
                end
                for _, r in ipairs(skill and FS.ask('Craft routes', 'recipes', prof) or {}) do
                    tick()
                    if r.kind == 'item' and not learned[lower(r.name)] and not seen[tostring(r.id)] and not seenLearn[tostring(r.id)]
                            and S.product(tostring(r.id)) then                     -- the product's gates first: most fail
                        local src = learnSource(env, r, c, skill, info.level or 1)
                        if src then
                            local row = S.row(env, c, prof, r.spell, r.id, r.parts, r.qty, r.name)
                            if row then
                                seenLearn[tostring(r.id)] = true
                                row.learn = src
                                learn[#learn + 1] = row
                            end
                        end
                    end
                end
            end
        end
    end
    local function rank(a, b) if a.today ~= b.today then return a.today > b.today end return a.item < b.item end
    table.sort(rows, rank)
    table.sort(learn, rank)
    local out = {all = rows, rows = {}, learn = {}, profs = {}, at = FS.game.time(), ball = env.ball}
    for i = 1, math.min(S.TOP, #rows) do out.rows[i] = rows[i] end
    for i = 1, math.min(S.LEARN, #learn) do out.learn[i] = learn[i] end
    -- MONEY-29b: a line for each crafting profession on the account (all six): its best craft's profit, or none
    for _, prof in ipairs(S.CRAFTS) do out.profs[prof] = false end
    for _, r in ipairs(rows) do if not out.profs[r.prof] then out.profs[r.prof] = r end end
    return out
end
local function start()
    scheduled, again = false, false
    building = coroutine.create(buildBoard)
    S:task(function()
        sliceStart = FS.game.ms()
        local ok, res = coroutine.resume(building)
        if not ok then building = nil; error(res) end
        if coroutine.status(building) == 'dead' then
            building = nil
            board = res or board
            S.refresh()
            S:announce('board')
            if again then S.dirty() end
            return nil
        end
        return true
    end, {label = 'crafts to sell'})
end
function S.dirty()
    if building then again = true; return end
    if scheduled then return end
    scheduled = true
    S:after(S.SETTLE, start, 'board')
end

------------------------------------------------------------------------------------------------- the plan
-- PROF-41b (11-25 audit), MONEY-02c (11-29: Crafting Mode is account-wide): while a legacy push runs every other
-- craft waits, and the house works only for the push: a craft to sell asks for nothing then.
-- MONEY-02d (12-15, Lenna Bumblewit's Engineering crafts to sell waiting on Lenna Mendwell's push: "Should her crafts to sell
-- keep being planned during Lenna Mendwell's push?" "yes"): only the push character's own wait; every other character's go on
function S.waits()
    if FS.ask('Crafting', 'on') ~= true then return nil end
    local cr = FS.ask('Crafting', 'crafter')
    if cr ~= me() then return nil end                                                          -- MONEY-02d
    return "Waits for Crafting Mode's legacy push" .. (cr and (' (' .. short(cr) .. ')') or '')
end

-- His own learned recipe that makes an item: the entry, its spell and profession.
function S.myRecipeFor(item)
    for prof, book in pairs(FS.ask('Professions', 'books', me()) or {}) do
        for spell, r in pairs(type(book) == 'table' and book or {}) do
            if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and key(r.item) == tostring(item)
                    and type(r.reagents) == 'table' then
                return r, spell, prof
            end
        end
    end
    return nil
end

-- The character playing's crafts to sell, the best first (at most PLAN_MAX): each with what this batch takes, the
-- crafts of its parts he makes himself first (level 2), and the gold its buys take as one ask (MONEY-24).
local planMemo = {at = -1}
function S.plan()
    local t = FS.game.now()
    if planMemo.list and planMemo.board == board and t - planMemo.at < 2 then return planMemo.list end
    local out = {}
    if S.waits() then planMemo = {list = out, board = board, at = t}; return out end
    local mine = me()
    local listed = {}
    for _, l in ipairs(FS.ask('Selling', 'listings') or {}) do
        if l.item and (not l.char or l.char == mine) then listed[key(l.item)] = (listed[key(l.item)] or 0) + (l.count or 0) end
    end
    for _, row in ipairs(board.all or {}) do
        if #out >= S.PLAN_MAX then break end
        if row.char == mine and (row.best == 1 or row.best == 2) then
            -- a batch made and not yet sold is not made again: what is held or listed of it counts
            local have = count(row.item, 'bags') + count(row.item, 'bank') + (listed[row.item] or 0)
            local crafts = row.batch - math.floor(have / row.qty)
            if crafts > 0 then
                local p = {row = row, crafts = crafts, parts = {}, subs = {}, cost = 0, heldValue = 0}
                local ok = true
                for _, pt in ipairs(row.parts) do
                    local need = pt.per * crafts
                    -- a material a profession's route keeps is never made into something to sell (PROF-64)
                    if FS.ask('Craft routes', 'material', pt.item) then ok = false; break end
                    local held = count(pt.item, 'bags') + count(pt.item, 'bank')
                    local use = math.min(need, held)
                    p.heldValue = p.heldValue + use * (FS.ask('House prices', 'usual', pt.item) or pt.buy or 0)
                    p.parts[#p.parts + 1] = {item = pt.item, need = need, how = 'held'}
                    local shortBy = need - use
                    if shortBy > 0 then
                        if row.best == 2 and pt.made and pt.makeBy == mine then
                            -- his own part craft (PROF-20): its parts bought at their offers
                            local subR, subSpell, subProf = S.myRecipeFor(pt.item)
                            if not subR then ok = false; break end
                            local n = math.ceil(shortBy / math.max(1, tonumber(subR.qty) or 1))
                            p.subs[#p.subs + 1] = {item = pt.item, spell = subSpell, prof = subProf, count = n}
                            for _, g in ipairs(subR.reagents or {}) do
                                local gi = key(g.item)
                                local gneed = (g.count or 1) * n
                                if FS.ask('Craft routes', 'material', gi) then ok = false; break end
                                local gheld = count(gi, 'bags') + count(gi, 'bank')
                                local gshort = math.max(0, gneed - gheld)
                                p.parts[#p.parts + 1] = {item = gi, need = gneed, how = 'held'}
                                if gshort > 0 then
                                    local o = S.offer(gi)
                                    if not o then ok = false; break end
                                    p.parts[#p.parts].how, p.parts[#p.parts].short, p.parts[#p.parts].unit = o.how, gshort, o.unit
                                    p.cost = p.cost + gshort * (o.how == 'house' and (o.limit or o.unit) or o.unit)
                                end
                            end
                        else
                            local o = S.offer(pt.item)
                            if not o then ok = false; break end
                            local e = p.parts[#p.parts]
                            e.how, e.short, e.unit = o.how, shortBy, o.unit
                            p.cost = p.cost + shortBy * (o.how == 'house' and (o.limit or o.unit) or o.unit)
                        end
                    end
                    if not ok then break end
                end
                if ok then
                    p.id = 'sell:' .. row.item
                    -- B: the batch's gold back, less the parts already held at their worth, in his minutes, less his time
                    local back = row.sale * crafts - p.heldValue
                    p.minutes = (FS.ask('Gold', 'minutes', math.max(0, back)) or 0)
                        - (crafts + #p.subs) * S.CRAFT_SECONDS / 60 - S.POST_MINUTES
                    p.paid = p.cost <= 0 or FS.ask('Gold', 'funded', p.id) == true
                    out[#out + 1] = p
                end
            end
        end
    end
    planMemo = {list = out, board = board, at = t}
    return out
end

local function forMe(key) return not key or key == me() end
-- MONEY-24: one ask a batch, its vendor and house parts together.
S:answer('spend', function(char)
    if not forMe(char) then return {} end
    local out = {}
    for _, p in ipairs(S.plan()) do
        if p.cost > 0 then
            out[#out + 1] = {id = p.id, cost = p.cost, minutes = p.minutes,
                             words = string.format('Parts to make %d %s to sell', p.crafts * p.row.qty, p.row.name),
                             why = string.format('About %s profit a batch (%s, PROF-43)', money(down(p.row.levels[p.row.best].profit * p.crafts)),
                                 S.LEVELS[p.row.best])}
        end
    end
    return out
end)
-- Once paid, the parts ride in the bags in a city (the bank's first, a vendor's then), the house's asked of Buying as
-- paid already (funds); before, only what is held comes out of the bank.
S:answer('stock', function(char)
    if not forMe(char) or not FS.ask('Professions', 'inCity') then return {} end
    local out = {}
    for _, p in ipairs(S.plan()) do
        for _, pt in ipairs(p.parts) do
            out[#out + 1] = {item = pt.item, bags = pt.need, urgency = 'soon',
                             get = (p.paid and pt.how == 'vendor') and {'bank', 'vendor'} or {'bank'},
                             why = string.format('To make %d %s to sell (PROF-43)', p.crafts * p.row.qty, p.row.name)}
        end
    end
    return out
end)
S:answer('houseBuys', function(char)
    if not forMe(char) then return {} end
    local out = {}
    for _, p in ipairs(S.plan()) do
        if p.paid then
            for _, pt in ipairs(p.parts) do
                if pt.how == 'house' and (pt.short or 0) > 0 then
                    out[#out + 1] = {item = pt.item, count = pt.short, maxUnit = FS.ask('Buying', 'limit', pt.item, true) or pt.unit,
                                     part = true, funds = true, urgency = 'soon',
                                     why = string.format('To make %d %s to sell (PROF-43)', p.crafts * p.row.qty, p.row.name)}
                end
            end
        end
    end
    return out
end)
-- The executor's crafts: his own part crafts first, then the batch; only once its gold is paid (a whole craft).
S:answer('crafts', function(char)
    if not forMe(char) then return {} end
    local out = {}
    for _, p in ipairs(S.plan()) do
        if p.paid then
            local why = string.format('To sell: %d %s, about %s profit (%s; PROF-43)', p.crafts * p.row.qty, p.row.name,
                money(down(p.row.levels[p.row.best].profit * p.crafts)), S.LEVELS[p.row.best])
            for _, sub in ipairs(p.subs) do
                out[#out + 1] = {key = 'part:' .. sub.item, item = sub.item, spell = sub.spell, prof = sub.prof, count = sub.count,
                                 urgency = 'soon', why = 'A part for ' .. p.row.name .. ' to sell (PROF-20)'}
            end
            out[#out + 1] = {key = p.row.item, item = p.row.item, spell = p.row.spell, prof = p.row.prof, count = p.crafts,
                             urgency = 'soon', why = why}
        end
    end
    return out
end)

-- The plan's asks moved: Gold plans again (a moment later, never inside its own plan), the executor shows again.
local spendSig, craftSig
function S.refresh()
    planMemo = {at = -1}
    local asks, crafts = {}, {}
    for _, p in ipairs(S.plan()) do
        asks[#asks + 1] = p.id .. '=' .. p.cost .. ':' .. math.floor(p.minutes)
        crafts[#crafts + 1] = p.id .. (p.paid and '+' or '-') .. p.crafts
    end
    local a, c = table.concat(asks, ','), table.concat(crafts, ',')
    if a ~= spendSig then
        spendSig = a
        S:after(0.1, function() S:announce('spendChanged') end, 'spend changed')
    end
    if c ~= craftSig then
        craftSig = c
        S:announce('crafts')
    end
end

S:answer('board', function()
    return {rows = board.rows, learn = board.learn, profs = board.profs, at = board.at, waits = S.waits(), ball = board.ball}
end)
S:answer('plan', function() return S.plan() end)
S:answer('debug', function()
    local out = {built = board.at, building = building ~= nil, rows = {}, plan = {}, waits = S.waits()}
    for _, r in ipairs(board.rows or {}) do
        out.rows[#out.rows + 1] = string.format('%s (%s, %s): %dc today at %s', tostring(r.name), short(r.char), r.prof,
            down(r.today), S.LEVELS[r.best] or '?')
    end
    for _, p in ipairs(S.plan()) do out.plan[#out.plan + 1] = p.id .. (p.paid and ' paid' or ' waits for gold') end
    return out
end)

------------------------------------------------------------------------------------------------------ events
for _, e in ipairs({'Core.ready', 'Professions.read', 'Characters.profSkills', 'Prices.indexed', 'AUCTION_HOUSE_CLOSED',
                    'Characters.levelUp'}) do
    S:listen(e, function() S.dirty() end)
end
for _, e in ipairs({'Gold.plan', 'Characters.bags', 'Characters.bank', 'Crafting.changed', 'Travel.town',
                    'Professions.runEnded'}) do
    S:listen(e, function()                 -- 11-29: crafts to sell are made in towns; a loot in the field changes nothing
        if (e == 'Characters.bags' or e == 'Gold.plan') and FS.ask('Travel', 'inTown') == false then return end
        S.refresh()
    end)
end
