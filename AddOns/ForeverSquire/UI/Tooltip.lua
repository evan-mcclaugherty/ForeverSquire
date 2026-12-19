-- ForeverSquire UI: Tooltip (squire/spec/director.md, "Tooltip"; ArthasForever2's UI/Tooltip.lua: UI-33..38, 36a, 48,
-- 50). An item's worth and what it is for, on its own tooltip: the plan for the hovered stack, what a vendor pays and
-- the house likely gives, its sales, a roll's premium, its disenchant, make or buy, whom it is an upgrade for, who holds
-- it and what the plans still need of it. Alt-click on an item leads to the nearest vendor that sells it, else the
-- nearest house. It reads the modules' answers only when an item tooltip fills, keeps an item's lines a few seconds and
-- the bags' plan until the bags change, and runs nothing while no tooltip shows (11-29: nothing scans the price feed or
-- every character's bags a hover).
local _, FS = ...
local T = FS.module('Tooltip', {
    job = "An item's worth and what it is for, on its tooltip; alt-click leads to whoever sells it.",
})
T.CACHE = 3                   -- Q-ITEM-08: seconds an item's lines are kept (the game fills its tooltip again and again)
T.PLAN_KEEP = 10              -- seconds the bags' plan is kept for the tooltip; a bag or bank change reads it again
T.MAX_PARTS = 6               -- UI-48: parts listed before "and N more"
T.MAX_NEEDS = 3
T.STAMP = 30                  -- MAIL-04: a stamp a piece
T.LIVE = 3600                 -- AH-30: a house check counts as live for an hour

local GOLD, WHITE, SOFT, GREY = {1, 0.82, 0}, {1, 1, 1}, {0.80, 0.83, 0.88}, {0.6, 0.6, 0.6}
local RED = {0.95, 0.45, 0.45}
T.GOOD, T.BAD = {0.35, 1, 0.35}, {1, 0.45, 0.4}
-- UI-50: how a part is got, by colour: the house, a vendor, or made by one of ours
T.HOW = {house = {0.4, 0.8, 1}, vendor = {1, 1, 1}, make = {1, 0.65, 0.25}}
-- the plan, coloured by what becomes of the stack
T.FATE = {keep = {0.45, 0.95, 0.45}, wear = {0.45, 0.95, 0.45}, bank = SOFT, sell = {1, 0.6, 0.3}, vendor = {1, 0.6, 0.3},
          house = {1, 0.75, 0.3}, mail = {0.45, 0.8, 1}, wait = GREY}
T.VERB = {keep = 'Keep', wear = 'Put on', bank = 'Bank', sell = 'Sell (junk)', vendor = 'Sell at a vendor',
          house = 'Sell at the house', wait = 'Waits'}

local function me() return FS.game.me() end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(math.floor(c or 0)) .. 'c') end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function short(key)
    local c = FS.ask('Characters', 'char', key)
    local n = c and c.name or tostring(key or ''):match('^(.-)%-') or tostring(key)
    return (n:match('^%S+%s+(.+)$')) or n                         -- "Corwin Ashgrove" -> "Ashgrove"
end
-- Q-ITEM-07: colour codes out of words.
local function clean(s) return (tostring(s or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end

-- Lines: two sides (short values), a label with its wrapped text, or plain (FS.game.tipLines draws them). `text` is the
-- plain words, for the tests.
local function pair(left, right, rc) return {left = left, right = right, lc = GOLD, rc = rc or WHITE, text = left .. ': ' .. right} end
local function labelled(label, body, color) return {label = label, body = body, color = color or SOFT, text = label .. ': ' .. body} end
local function plain(text, color) return {text = text, color = color or WHITE} end

------------------------------------------------------------------------------------------------------- the plan
-- The bags' plan (Bags: what each stack becomes and what every module wants kept), Mail's letters as last planned at
-- the mailbox (never planned again here: ~15 ms on his data) and the job board's mail for this character: read on the
-- first hover and kept until the bags change or T.PLAN_KEEP passes (~8 ms on his data, the first hover after a change).
local planMemo = {}
local function plan()
    local now = FS.game.now()
    if planMemo.at and now - planMemo.at < T.PLAN_KEEP then return planMemo end
    planMemo = {at = now, wants = FS.ask('Bags', 'wants') or {},
                letters = FS.ask('Mail', 'planned') or {}, jobs = FS.ask('Job board', 'jobs') or {}}
    return planMemo
end
-- What each stack in his bags becomes: read only for an item he carries (a link or a house row of one he lacks never
-- asks), on the wants already read.
local function fatesOf(p)
    if not p.fates then p.fates = FS.ask('Bags', 'fates', nil, p.wants) or {} end
    return p.fates
end
-- Who holds what, every character's bags and bank (as last seen) and what is on its way to it by mail, by item key:
-- built once on the first hover and kept like the plan (a hover never walks every character's bags).
local holdMemo = {}
local function holdings()
    local now = FS.game.now()
    if holdMemo.at and now - holdMemo.at < T.PLAN_KEEP then return holdMemo.by end
    local by = {}
    local function add(item, char, where, n)
        local k = tostring(item)
        local h = by[k]
        if not h then h = {}; by[k] = h end
        local x = h[char]
        if not x then x = {bags = 0, bank = 0, mail = 0}; h[char] = x end
        x[where] = x[where] + (n or 1)
    end
    for char in pairs(FS.ask('Characters', 'all') or {}) do
        for _, where in ipairs({'bags', 'bank'}) do
            for _, c in pairs(FS.ask('Characters', where, char) or {}) do
                for _, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                    if e.item then add(e.item, char, where, e.count) end
                end
            end
        end
        for _, t in ipairs(FS.ask('Mail', 'transit', char) or {}) do
            if t.item then add(t.item, char, 'mail', t.count) end
        end
    end
    holdMemo = {at = now, by = by}
    return by
end
function T.holders(key) return holdings()[tostring(key)] or {} end

local function stale() planMemo = {}; holdMemo = {} end

local function wantOf(wants, key)
    return wants[key] or wants[tostring(FS.game.itemId(key) or '')]
end

-- UI-33, UI-35: the plan for the hovered stack (else this character's first stack of it), the same words as To do's; a
-- soulbound stack is never "mail to". Then what the plans still need of it (UI-33's plan needs).
function T.planLines(item)
    local out = {}
    local p = plan()
    local key = item.key
    local f
    local carried = item.bag ~= nil or ((T.holders(key)[me()] or {}).bags or 0) > 0
    local fates = carried and fatesOf(p) or {}
    for _, x in ipairs(fates) do
        if item.bag and x.bag == item.bag and x.slot == item.slot then f = x; break end
    end
    if not f and not item.bag then
        for _, x in ipairs(fates) do if x.item == key then f = x; break end end
    end
    local mailTo
    if f then
        for _, L in ipairs(p.letters) do
            for _, part in ipairs(L.parts or {}) do
                if part.bag == f.bag and part.slot == f.slot then mailTo = L end
            end
        end
    end
    local id = tostring(FS.game.itemId(key) or '')
    local job
    for _, j in ipairs(p.jobs) do
        if j.kind == 'mail' and tostring(j.item) == id then job = j end
    end
    if (mailTo or job) and item.bound then
        out[#out + 1] = plain('Soulbound: this one cannot be mailed', RED)
    elseif mailTo then
        out[#out + 1] = labelled('Plan', 'Mail to ' .. short(mailTo.to), T.FATE.mail)
    elseif f and f.fate then
        local verb = T.VERB[f.fate] or f.fate
        if f.fate == 'bank' and f.move and f.move < (f.count or 0) then verb = 'Bank ' .. f.move .. ' of ' .. f.count end
        out[#out + 1] = labelled('Plan', verb .. (f.why and ('. ' .. clean(f.why)) or ''), T.FATE[f.fate] or WHITE)
    end
    -- what the plans still need of it
    local needs = {}
    local w = wantOf(p.wants, key)
    if w and type(w.bags) == 'number' and w.bags > 0 then
        local held = FS.ask('Characters', 'count', key, 'bags') or 0
        if held < w.bags then
            local why = clean(w.why and w.why[1] or '')
            local said = f and clean(f.why or '') == why            -- the plan line already says why
            needs[#needs + 1] = (w.bags - held) .. ' more in your bags' .. ((not said and why ~= '') and (': ' .. why) or '')
        end
    end
    local cw = FS.ask('Crafting', 'wants')
    local n = cw and cw.items and (cw.items[id] or cw.items[key] or cw.items[tonumber(id)])
    local cr = FS.ask('Crafting', 'crafter')
    if n and cr then
        local held = FS.ask('Characters', 'count', tonumber(id) or key, nil, cr) or 0
        if held < n then
            local why = cw.why and (cw.why[id] or cw.why[key] or cw.why[tonumber(id)])
            needs[#needs + 1] = string.format("%s's %s uses %d (%d held)", short(cr), clean(why or 'route'), math.ceil(n - 1e-6), held)
        end
    end
    if job and not item.bound then
        needs[#needs + 1] = string.format('mail %d to %s for its crafts', job.count or 0, short(job.to))
    end
    for i, t in ipairs(needs) do
        if i > T.MAX_NEEDS then break end
        out[#out + 1] = labelled('Needs', t)
    end
    return out
end

------------------------------------------------------------------------------------------------------- its worth
-- UI-36a (his Lesser Magic Wands: "i can't see any numbers in the tooltips"): about how many sell a day and how many
-- were listed at the feed's last scan, with its time; for a stack, how long its sales take.
function T.salesBody(key, count)
    local per = FS.ask('House prices', 'perDay', key)
    local qty, listings, at = FS.ask('Prices', 'fields', key, nil, 'qty', 'listings', 'at')
    if per == nil and qty == nil and listings == nil then return nil end
    local parts = {}
    if per == nil then parts[#parts + 1] = 'sales a day unknown'
    elseif per < 1 then parts[#parts + 1] = 'under 1 sold a day'
    else
        local n = per >= 10 and math.floor(per + 0.5) or (math.floor(per * 10 + 0.5) / 10)
        parts[#parts + 1] = 'about ' .. n .. ' sold a day'
    end
    local listed = qty or listings
    if listed then parts[#parts + 1] = listed .. ' listed' end
    local text = table.concat(parts, ', ')
    if at then text = text .. ' (feed, ' .. FS.game.clockText(at) .. ')' end
    if (count or 1) > 1 and per and per >= 1 then
        local hours = count / (per / 24)
        text = text .. string.format('; your %d: about %s of sales', count,
            hours < 1 and 'under an hour' or (hours < 48 and (math.floor(hours + 0.5) .. ' h') or (math.floor(hours / 24 + 0.5) .. ' days')))
    end
    return text
end

-- UI-33, UI-34, UI-36: what a vendor pays, what the house likely gives (the feed's usual, a guess until the house checks
-- it), the house's own check within the hour, the sales, and a roll's premium over the plain item.
function T.worthLines(key, count)
    local out = {}
    count = math.max(1, count or 1)
    local function each(c) return money(c) .. ' each' .. (count > 1 and (', ' .. money(c * count) .. ' for ' .. count) or '') end
    local id = FS.game.itemId(key)
    if id and FS.ask('Item data', 'item', id) then
        local v = FS.ask('House prices', 'vendorPrice', key) or 0
        if v > 0 then out[#out + 1] = pair('Vendor pays', each(v))
        else out[#out + 1] = pair('Vendor pays', 'nothing', GREY) end
    end
    local h = FS.ask('House prices', 'usual', key)
    if h then out[#out + 1] = pair('Likely sells', each(h) .. ' (checked there)') end
    local c, age = FS.ask('House checks', 'check', key, T.LIVE)
    if c and c.low then
        out[#out + 1] = pair('At the house now', money(c.low) .. ' each (' .. math.floor((age or 0) / 60 + 0.5) .. ' min ago)')
    end
    local sb = T.salesBody(key, count)
    if sb then out[#out + 1] = labelled('At the house', sb) end
    if id and tostring(key) ~= tostring(id) then
        local plainPrice = FS.ask('House prices', 'usual', tostring(id))
        if h and plainPrice then
            local d = h - plainPrice
            out[#out + 1] = pair('This roll', (d >= 0 and '+' or '-') .. money(math.abs(d)) .. ' over the plain one', d >= 0 and T.GOOD or T.BAD)
        end
    end
    return out
end

-- UI-34: what it disenchants into and about what that is worth, and the net after the stamp when the enchanter is
-- another of his characters (the piece is mailed to it).
function T.disenchantLine(key)
    local worth = FS.ask('Enchanting', 'worth', key, 1)
    if not worth or worth <= 0 then return nil end
    local names = {}
    for _, m in ipairs(FS.ask('Enchanting', 'mats', key) or {}) do names[#names + 1] = nameOf(m.item) end
    local ench = FS.ask('Enchanting', 'enchanter')
    local body = table.concat(names, ', ') .. ': about ' .. money(worth)
    if ench and ench ~= me() then
        local net = worth - T.STAMP
        body = body .. (net > 0 and (', ' .. money(net) .. ' after the stamp to ' .. short(ench)) or ', less than the stamp to ' .. short(ench))
    end
    return labelled('Disenchants', body)
end

-- UI-37: whom it is an upgrade for (Gear): held pieces at any gain, house pieces at the minimum upgrade.
function T.upgradeLine(key, link)
    local list = FS.ask('Gear', 'upgradeFor', key, link, next(T.holders(key)) ~= nil) or {}
    if #list == 0 then return nil end
    local parts = {}
    for i, x in ipairs(list) do
        if i > 4 then break end
        local whose = (x.key == me()) and 'your' or (short(x.key) .. "'s")
        local gain = x.empty and ('empty ' .. tostring(x.slotName)) or string.format('%s +%d%%', tostring(x.slotName), math.floor(x.gain * 100 + 0.5))
        parts[#parts + 1] = whose .. ' ' .. gain .. (x.ahead and ' (soon)' or '')
    end
    return labelled('Upgrade for', table.concat(parts, '; '), T.GOOD)
end

-- UI-33: who holds it, everywhere: each playing character's bags and bank (as last seen) and what is on its way by mail.
function T.heldLine(key)
    local h = T.holders(key)
    local chars = {}
    for c in pairs(h) do chars[#chars + 1] = c end
    table.sort(chars)
    local held = {}
    for _, c in ipairs(chars) do
        local x, parts = h[c], {}
        if x.bags > 0 then parts[#parts + 1] = x.bags .. ' bags' end
        if x.bank > 0 then parts[#parts + 1] = x.bank .. ' bank' end
        if x.mail > 0 then parts[#parts + 1] = x.mail .. ' on the way' end
        if #parts > 0 then held[#held + 1] = short(c) .. ' ' .. table.concat(parts, ', ') end
    end
    if #held == 0 then return nil end
    return labelled('Held', table.concat(held, '; '))
end

--------------------------------------------------------------------------------------------------- make or buy
-- UI-48, UI-50 (11-17: "the total price to make the item from its parts"; 11-20: "i want to see a Craft vs Buy prices"):
-- an item one of our characters' recipes makes. The recipe told: the playing character's learned one, else another's
-- learned one, else one not learned yet by a character with that profession.
function T.maker(id)
    local list = FS.ask('Recipe data', 'madeBy', id)
    if type(list) ~= 'table' then return nil end
    local mine = me()
    local best, bestRank
    local chars = FS.ask('Characters', 'all') or {}
    for _, r in ipairs(list) do
        if type(r.r) == 'table' and #r.r > 0 then
            for key in pairs(chars) do
                if FS.ask('Characters', 'skill', r.prof, key) then
                    local learned = FS.ask('Professions', 'knowsRecipeFor', id, key, r.prof) == true
                    local rank = (learned and 0 or 2) + (key == mine and 0 or 1)
                    if not bestRank or rank < bestRank then
                        best, bestRank = {char = key, prof = r.prof, r = r, learned = learned}, rank
                    end
                end
            end
        end
    end
    return best
end

-- The price to buy one, and where: the cheaper of an unlimited vendor's (never one sold only at a high reputation,
-- MAIL-06's test) and the house's usual (DATA-03).
function T.buyPrice(item)
    local v = FS.ask('World', 'vendorPrice', tostring(FS.game.itemId(item) or item))
    local vu = v and v.unit and not (v.faction and (v.rank or 0) > 3) and v.unit or nil
    local h = FS.ask('House prices', 'usual', tostring(item))
    if vu and (not h or vu <= h) then return vu, 'vendor' end
    if h then return h, 'house' end
    return nil
end

-- A part's cheapest way for n of it: bought (the house or a vendor), or made from its own parts when one of our learned
-- recipes makes it (two levels down at most). {item, n, cost, how, alt = {how, cost}}.
function T.partWay(item, n, depth)
    depth = depth or 1
    local buy, where = T.buyPrice(item)
    local make
    local m = depth <= 2 and T.maker(FS.game.itemId(item))
    if m and m.learned then
        local total, priced = 0, true
        for _, g in ipairs(m.r.r) do
            local p = T.partWay(tostring(g[1]), g[2] or 1, depth + 1)
            if p.cost then total = total + p.cost else priced = false end
        end
        if priced then make = total / math.max(1, m.r.c or 1) end
    end
    local out = {item = tostring(item), n = n}
    local function cost(each) return math.floor(each * n + 0.5) end
    if buy and (not make or buy <= make) then
        out.cost, out.how = cost(buy), where
        if make then out.alt = {how = 'make', cost = cost(make)} end
    elseif make then
        out.cost, out.how = cost(make), 'make'
        if buy then out.alt = {how = where, cost = cost(buy)} end
    end
    return out
end

local function hex(c) return string.format('|cff%02x%02x%02x', math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)) end

-- The make-or-buy block, or nothing when none of our characters' recipes makes it: Make and Buy (the cheaper green,
-- the dearer red), the verdict, then each part by its cheapest way with the other way's price.
function T.costLines(key)
    local id = FS.game.itemId(key)
    local m = id and T.maker(id)
    if not m then return nil end
    local out, total, unpriced, parts = {}, 0, false, {}
    for _, g in ipairs(m.r.r) do
        local p = T.partWay(tostring(g[1]), g[2] or 1, 1)
        if p.cost then total = total + p.cost else unpriced = true end
        parts[#parts + 1] = p
    end
    local qty = math.max(1, m.r.c or 1)
    local make = math.floor(total / qty + 0.5)
    local buy, where = T.buyPrice(key)
    local makeWins = not buy or (not unpriced and make < buy)
    out[#out + 1] = plain('Make or buy', GOLD)
    out[#out + 1] = pair('  Make', (unpriced and 'at least ' or '') .. money(make) .. (qty > 1 and ' each' or ''),
        buy and (makeWins and T.GOOD or T.BAD) or WHITE)
    out[#out + 1] = pair('  Buy', buy and (money(buy) .. (where == 'vendor' and ' at a vendor' or ' at the house')) or 'nobody sells it',
        buy and (makeWins and T.BAD or T.GOOD) or GREY)
    if buy and not unpriced then
        local d = math.abs(buy - make)
        out[#out + 1] = plain(d == 0 and '  The same either way' or string.format('  %s it: %s cheaper', makeWins and 'Make' or 'Buy', money(d)), T.GOOD)
    end
    out[#out + 1] = plain('  Its parts' .. (qty > 1 and (' (for ' .. qty .. ')') or '') .. ', the cheapest way', GOLD)
    for i, p in ipairs(parts) do
        if i > T.MAX_PARTS then
            out[#out + 1] = plain('    and ' .. (#parts - T.MAX_PARTS) .. ' more', SOFT)
            break
        end
        local right = p.cost and (money(p.cost) .. '  ' .. hex(T.HOW[p.how] or WHITE) .. p.how .. '|r') or 'no price'
        if p.alt then right = right .. string.format('  |cff999999(%s %s)|r', p.alt.how, money(p.alt.cost)) end
        local l = pair('    ' .. p.n .. ' ' .. clean(nameOf(p.item)), right, p.cost and WHITE or GREY)
        l.lc = SOFT
        l.text = clean(l.text)
        out[#out + 1] = l
    end
    if not m.learned then
        out[#out + 1] = plain('  Recipe not learned yet (' .. short(m.char) .. ', ' .. m.prof .. ')', GREY)
    elseif m.char ~= me() then
        out[#out + 1] = plain('  Made by ' .. short(m.char), SOFT)
    end
    return out
end

----------------------------------------------------------------------------------------------------- all of it
-- The lines for an item the tooltip shows ({key, link, count, bag, slot, bound}, FS.game.tipItem), in this order: the
-- plan, the worth, the disenchant, make or buy, whom it is an upgrade for, who holds it, what the plans need.
function T.lines(item)
    local out = {}
    local function add(l) if l then out[#out + 1] = l end end
    local function addAll(list) for _, l in ipairs(list or {}) do out[#out + 1] = l end end
    local planned = T.planLines(item)
    local needs = {}
    for _, l in ipairs(planned) do if l.label == 'Needs' then needs[#needs + 1] = l else out[#out + 1] = l end end
    addAll(T.worthLines(item.key, item.count))
    local favor = FS.ask("Merchant's Favor", 'tip', item.key)                -- CRATE-22: sold only for Favor
    if favor then add(labelled("Merchant's Favor", favor)) end
    add(T.disenchantLine(item.key))
    addAll(T.costLines(item.key))
    add(T.upgradeLine(item.key, item.link))
    add(T.heldLine(item.key))
    addAll(needs)
    return out
end

-- Q-ITEM-08: an item's lines kept T.CACHE seconds by item, count and slot (the game fills the tooltip again and again
-- while it is hovered).
local cache = {}
function T.forItem(item)
    if type(item) ~= 'table' or not item.key then return nil end
    local ck = table.concat({item.key, tostring(item.count), tostring(item.bag), tostring(item.slot), tostring(item.bound)}, '|')
    local now = FS.game.now()
    local hit = cache[ck]
    if hit and now - hit.at < T.CACHE then return hit.lines end
    for k, c in pairs(cache) do if now - c.at >= T.CACHE then cache[k] = nil end end
    local lines = T.lines(item)
    cache[ck] = {at = now, lines = lines}
    return lines
end

------------------------------------------------------------------------------------------------------ alt-click
-- UI-38 ("yes alt click ok", 11-10): alt-click on an item leads to the nearest vendor that sells it for gold, else for
-- Merchant's Favor (his own errand, Now, as a Find pick is); with no vendor known, it says who holds it and leads to the
-- nearest house.
local function placeOf(npc)
    local n = FS.ask('World', 'npc', npc)
    if not (n and n.map and n.x and n.y) then return nil end
    return {map = n.map, x = n.x, y = n.y, name = n.name, npc = n.id or npc}
end
local function nearest(list)
    local best, bestD
    for _, s in ipairs(list) do
        local d = FS.ask('Travel', 'yards', s.place)
        if d and (not bestD or d < bestD) then best, bestD = s, d end
    end
    return best or list[1]
end
function T.sellers(key)
    local out = {}
    local id = tostring(FS.game.itemId(key) or key)
    local vp                                                   -- the guide's price where the vendor's own is not known
    for _, npc in ipairs(FS.ask('World', 'vendorsOf', id) or {}) do
        local place = placeOf(npc)
        if place then
            local items = FS.ask('World', 'sells', npc)
            local e = type(items) == 'table' and (items[tostring(key)] or items[id]) or nil
            local price = e and e.price
            if not price and not (e and e.favor) then
                vp = vp or FS.ask('World', 'vendorPrice', id) or false
                price = vp and vp.unit or nil
            end
            local favor = e and e.favor and (FS.ask("Merchant's Favor", 'costAt', id, npc) or e.favor) or nil   -- CRATE-22
            out[#out + 1] = {npc = npc, name = place.name, place = place, favor = favor, price = price}
        end
    end
    return out
end
function T.lead(place, words, why)
    T:need('go', {words = words, why = why, urgency = 'now', place = place, asked = true})
end
function T.point(link)
    local key = FS.game.itemKey(link)
    if not key then return false end
    local name = clean(nameOf(key))
    local gold, favor = {}, {}
    for _, s in ipairs(T.sellers(key)) do
        if s.favor then favor[#favor + 1] = s else gold[#gold + 1] = s end
    end
    local s = nearest(gold) or nearest(favor)
    if s then
        local how = s.favor and (" for " .. (type(s.favor) == 'number' and (s.favor .. ' ') or '') .. "Merchant's Favor")
            or (s.price and (' for ' .. money(s.price)) or '')
        FS.game.say(string.format('%s: %s sells it%s.', name, tostring(s.name), how))
        T.lead(s.place, 'Go to ' .. tostring(s.name), 'You alt-clicked ' .. name .. ': ' .. tostring(s.name) .. ' sells it' .. how .. ' (UI-38)')
        return true
    end
    local held = {}
    local h = T.holders(key)
    local chars = {}
    for c in pairs(h) do chars[#chars + 1] = c end
    table.sort(chars)
    for _, c in ipairs(chars) do
        local n = h[c].bags + h[c].bank + h[c].mail
        if n > 0 then held[#held + 1] = short(c) .. ' ' .. n end
    end
    local houses = {}
    for _, id in ipairs(FS.ask('World', 'places', 'house') or {}) do
        local place = placeOf(id)
        if place and not FS.ask('Auction', 'neutral', place.name) then houses[#houses + 1] = {place = place, name = place.name} end
    end
    local h = nearest(houses)
    FS.game.say(name .. ': no vendor known sells it.' .. (#held > 0 and (' Held by ' .. table.concat(held, ', ') .. '.') or '')
        .. (h and ' Leading to the nearest auction house.' or ' No auction house known yet.'))
    if h then
        T.lead(h.place, 'Go to the auction house', 'You alt-clicked ' .. name .. ': no vendor known sells it (UI-38)')
        return true
    end
    return false
end

-- Stop, arriving, or a pick in Find ends the errand.
T:listen('Companion.stop', function() T:drop('go') end)
T:listen('Find.picked', function() T:drop('go') end)
T:listen('Travel.arrived', function(owner, key) if owner == 'Tooltip' and key == 'go' then T:drop('go') end end)

-- The bags' plan is read again after any change to the bags, the bank or what is worn.
for _, e in ipairs({'Characters.bags', 'Characters.bank', 'Characters.equipped', 'Core.settingChanged', 'Director.mode'}) do
    T:listen(e, stale)
end

-- The hooks, once every addon has loaded; a module switched off or stopped adds nothing (its guard).
T:listen('Core.ready', function()
    FS.game.hookItemTips(function(item) return FS.guard(T, 'item tooltip', T.forItem, item) end)
    FS.game.onAltItemClick(function(link) FS.guard(T, 'alt-click', T.point, link) end)
end)

T:answer('lines', function(item) return T.lines(item) end)
T:answer('debug', function()
    local n = 0
    for _ in pairs(cache) do n = n + 1 end
    return {cached = n, planAge = planMemo.at and (FS.game.now() - planMemo.at) or nil}
end)
