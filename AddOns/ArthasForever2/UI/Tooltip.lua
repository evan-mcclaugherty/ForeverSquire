-- Tooltip: the row tooltip (UI-03a: why it is done and how it ties into the bigger plan) and the item
-- tooltip (UI-05: the same sentence as the companion and /af why; UI-33..36: worth, the plan, who holds
-- it, plan needs, a roll's premium, bag sizes). Alt-click on an item pins its nearest vendor, else the
-- nearest house (UI-38).
local _, NS = ...
local G, U = NS.Game, NS.U
local T = {}
NS.Tip = T

local GOLD, WHITE, SOFT, GREY, GREEN, RED = {1, 0.82, 0}, {1, 1, 1}, {0.80, 0.83, 0.88}, {0.6, 0.6, 0.6},
    {0.4, 0.85, 0.4}, {0.95, 0.45, 0.45}
T.MAX_STEPS = 8             -- step lines in a row tooltip before "and N more"
T.MAX_WHY = 4
T.CACHE_SECONDS = 2         -- Q-ITEM-08
T.CUT = 0.05                -- the faction house's cut (Q-AH-04), for the house's net

local function short(char) return NS.Planner.short(char) end
local function money(c) return U.money(c) end

-- Q-ITEM-07: colour codes out of names.
local function clean(s) return (tostring(s or ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')) end

local function itemName(item)
    local id = U.itemId(item)
    local info = id and NS.store and NS.store:get('iteminfo', tostring(id))
    if info and info.name then return info.name end
    local n = id and G.call('C_Item.GetItemNameByID', id)      -- Q-ITEM-02: asked at each draw, never stored
    return n or U.itemName(item)
end

---------------------------------------------------------------------------------------------------
-- The row tooltip: Why / The bigger plan / Good to know.

-- What each step does, in a few words.
local VERB = {['vendor-sell'] = 'Sell', ['house-sell'] = 'Post', ['bank-take'] = 'Take', ['bank-put'] = 'Bank',
    ['mail-send'] = 'Mail', ['mail-collect'] = 'Collect', ['vendor-buy'] = 'Buy', ['house-buy'] = 'Buy',
    equip = 'Put on', open = 'Open', disenchant = 'Disenchant', destroy = 'Destroy', craft = 'Make',
    gather = 'Gather', farm = 'Farm'}

function T.stepText(s)
    if s.reminder or s.kind == 'remind' or not VERB[s.kind] and s.kind ~= 'login' then
        if s.text then return clean(s.text) end
    end
    if s.kind == 'login' then
        return 'Log into ' .. short(s.from) .. (s.item and (' for ' .. (s.count or 1) .. ' ' .. (s.name or itemName(s.item))) or '')
    end
    local verb = VERB[s.kind] or s.kind
    local name = s.name or (s.item and itemName(s.item)) or ''
    local count = (s.count and s.count > 1) and (s.count .. ' ') or ''
    local out = verb .. ' ' .. count .. clean(name)
    if s.kind == 'mail-send' and s.to then out = out .. ' to ' .. short(s.to) end
    if s.kind == 'bank-take' and s.from == nil and s.why and tostring(s.why):match('^for: ') then out = out .. ' first' end
    if (s.kind == 'vendor-buy' or s.kind == 'house-buy') and s.cost and s.cost > 0 then out = out .. ' (' .. money(s.cost) .. ')' end
    return out
end

-- The live distance to a row's place, in yards (nil when unknown).
function T.yards(row)
    if not (row and row.place and NS.Pos) then return row and row.dist end
    local p = NS.Arrow and NS.Arrow.locate(row.place) or row.place
    local d = NS.Pos.distance(NS.Pos.read(), p)
    return d or row.dist
end

-- The secure attributes this row would put on the button (it then needs his own press, UI-09).
local function secureOf(row)
    local Act = NS.Act
    if not (Act and Act.secure and row) then return nil end
    local ok, attrs = pcall(Act.secure, row)
    return ok and attrs or nil
end
T.secureOf = secureOf

local function labelOf(row)
    local Act = NS.Act
    if Act and Act.label and row then
        local ok, text, state = pcall(Act.label, row)
        if ok and text then return text, state end
    end
    return row and row.title, 'ready'
end
T.labelOf = labelOf

-- UI-03a (the player, 11-16): the row's line already says what, the big button how and the right column where.
-- The tooltip is a plain explanation: why it is done, how it ties into the bigger plan, and anything
-- else worth knowing ("so if someone is wondering why we are doing what we are doing they can read all
-- the missing pieces").
T.MAX_REASONS = 4
T.MAX_LINKS = 4

-- The money list in his words (Planner.TIERS), for "the bigger plan".
T.TIER_TEXT = {
    must = 'This is something that is never lost or sold: quest items, tools and your kit.',
    fight = 'Part of being ready for the field, first on your money list: food, drink, potions, ammo, repairs and camp kit.',
    training = 'Part of training, second on your money list: the gold for your next spells and skills.',
    reagents = 'Part of your spell reagents, third on your money list: bought only from the gold left after your spells.',
    legacy = 'Part of the legacy push, fourth on your money list: every craft to 150 for its legacy point.',
    favor = "Part of Merchant's Favor, fifth on your money list: up to half of the gold left after training.",
    money = 'Part of making money, sixth on your money list.',
    gear = 'Part of your gear, seventh on your money list: the best pieces for your level.',
    prof = 'Part of your professions, eighth on your money list: your crafting skill keeping pace with your level.',
    ahead = 'Part of getting ahead, last on your money list: only once you are caught up.',
}
-- Rows that turn what nothing needs into gold or room, whatever their stacks' tier.
T.CLEARING = {
    ['vendor-sell'] = 'Nothing in your plans needs these, so they become gold and bag room.',
    ['house-sell'] = 'Nothing in your plans needs it, so it is sold at the house, where it fetches the most.',
    destroy = 'It is worth nothing and nothing needs it: it only takes bag room.',
    open = 'What is inside joins the plan like anything else you loot.',
    disenchant = 'Nothing in your plans needs it as a piece, and its materials are worth more than selling it.',
}
local FATE_KINDS = {['vendor-sell'] = true, ['house-sell'] = true, disenchant = true, destroy = true}

local function sentence(text)
    text = clean(text):gsub('^%s+', ''):gsub('%s+$', '')
    if text == '' then return nil end
    text = text:sub(1, 1):upper() .. text:sub(2)
    if not text:find('[%.!?]$') then text = text .. '.' end
    return text
end

-- The reasons, each once, with the items it covers when the row holds several (11-16: five belts each
-- listed "Disenchants into Strange Dust, Lesser Magic Essence").
function T.reasons(row)
    local steps = row.steps or {}
    local order, by = {}, {}
    local function add(why, name)
        local s = why and sentence(why)
        if not s or s:find('^For: ') then return end                     -- a helper step ("for: mail-send")
        local r = by[s]
        if not r then r = {text = s, names = {}, seen = {}}; by[s] = r; order[#order + 1] = r end
        if name and not r.seen[name] then r.seen[name] = true; r.names[#r.names + 1] = name end
    end
    for _, s in ipairs(steps) do add(s.why, s.item and clean(s.name or itemName(s.item)) or nil) end
    if #order == 0 and row.why then add(row.why) end
    local items = {}
    for _, s in ipairs(steps) do if s.item then items[clean(s.name or itemName(s.item))] = true end end
    local nItems = 0
    for _ in pairs(items) do nItems = nItems + 1 end
    local out = {}
    for _, r in ipairs(order) do
        -- several items under different reasons: say which
        if #order > 1 and nItems > 1 and #r.names > 0 then
            local names = #r.names <= 3 and table.concat(r.names, ', ') or (r.names[1] .. ', ' .. r.names[2] .. ' and ' .. (#r.names - 2) .. ' more')
            out[#out + 1] = names .. ': ' .. r.text
        else
            out[#out + 1] = r.text
        end
    end
    return out
end

-- The plan's craft rows (the errands'), for what a material or a part goes into.
local function craftRows()
    local out = {}
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if r.kind == 'craft' then out[#out + 1] = r end
    end
    return out
end
local function craftsUsing(item)
    local out = {}
    for _, r in ipairs(craftRows()) do
        for _, s in ipairs(r.steps or {}) do
            for _, p in ipairs(s.parts or {}) do
                if tostring(p.item or p[1]) == tostring(item) then out[#out + 1] = r; break end
            end
        end
    end
    return out
end

-- How the row ties into the bigger plan.
function T.links(row)
    local out, seen = {}, {}
    local function add(text)
        local s = text and sentence(text)
        if s and not seen[s] then seen[s] = true; out[#out + 1] = s end
    end
    local steps = row.steps or {}
    local plan = NS.plan
    -- the money list
    if T.CLEARING[row.kind] then
        add(T.CLEARING[row.kind])
    else
        -- the tier of what a want or a reminder asked for (a stack's own fate carries none)
        local best
        local R = NS.Planner and NS.Planner.TIER_RANK or {}
        for _, s in ipairs(steps) do
            if (s.want or s.wantN or s.reminder) and s.tier and R[s.tier] and (not best or R[s.tier] < R[best]) then best = s.tier end
        end
        if best and T.TIER_TEXT[best] then add(T.TIER_TEXT[best]) end
    end
    -- a part fetched for a craft: the craft it is for
    for _, s in ipairs(steps) do
        local n = s.want or s.wantN
        local w = n and plan and plan.wants and plan.wants[n]
        if w and w.craft and plan.reminders then
            for _, r in ipairs(plan.reminders) do
                if r.id == 'craft:' .. tostring(w.craft) then add('Then: ' .. clean(r.text)) end
            end
        end
    end
    -- a craft: what it uses, and who it is for
    if row.kind == 'craft' then
        for _, s in ipairs(steps) do
            local parts = {}
            for _, p in ipairs(s.parts or {}) do
                local item = p.item or p[1]
                parts[#parts + 1] = tostring(p.count or p[2] or 1) .. ' ' .. clean(itemName(item))
            end
            if #parts > 0 then add('It uses ' .. table.concat(parts, ', ') .. ' in all') end
            if s.forChar then add('Made for ' .. short(s.forChar) .. ': mailed once made') end
        end
    end
    -- a disenchant: what its materials go into
    if row.kind == 'disenchant' and NS.Disenchant and NS.Farming and NS.Farming.ctx then
        local ok, ctx = pcall(NS.Farming.ctx)
        if ok and ctx then
            local mats = {}
            for _, s in ipairs(steps) do
                local info = ctx:info(s.item)
                local okm, list = pcall(NS.Disenchant.mats, ctx, info)
                for _, m in ipairs(okm and list or {}) do mats[tostring(m.item)] = true end
            end
            local used = false
            local D = NS.Disenchant
            local okE, ench = pcall(D.enchanter, ctx)
            for _, item in ipairs(U.keys(mats)) do
                local name = D.NAMES[tonumber(item) or 0] or itemName(item)
                local into = craftsUsing(item)
                for _, r in ipairs(into) do
                    used = true
                    add('Its ' .. name .. ' goes into ' .. clean(r.title))
                end
                local okN, needs = pcall(D.needs, ctx, okE and ench or nil, item)
                if #into == 0 and okN and needs then
                    used = true
                    add((okE and ench and ench ~= ctx.char and (short(ench) .. "'s ") or 'Your ') .. 'Enchanting levels with its ' .. name)
                end
            end
            if not used then add('Nothing you craft uses its materials now: they sell at the house') end
        end
    end
    while #out > T.MAX_LINKS do table.remove(out) end
    return out
end

-- The numbers and the state worth knowing.
function T.notes(row)
    local out = {}
    local steps = row.steps or {}
    local cost, value, stacks = 0, 0, 0
    for _, s in ipairs(steps) do
        if (s.kind == 'vendor-buy' or s.kind == 'house-buy') then cost = cost + (s.cost or 0) end
        if FATE_KINDS[s.kind] then value = value + (s.value or 0) end
        if s.kind == 'mail-send' and s.stack then stacks = stacks + 1 end
    end
    if cost > 0 then out[#out + 1] = 'It costs about ' .. money(cost) .. ' in all.' end
    if value > 0 and row.kind ~= 'destroy' then
        out[#out + 1] = (row.kind == 'disenchant' and 'Its materials are worth about ' or 'It brings in about ') .. money(value) .. '.'
    end
    if stacks > 0 then
        out[#out + 1] = 'Postage: ' .. money(30 * stacks) .. ' (30c a stack).'
    end
    local C = NS.Companion
    if row.grey then
        out[#out + 1] = sentence('Not now: ' .. clean(row.grey)) .. (row.place and ' A click points the arrow there.' or '')
    elseif C and C.goGrey and C.goGrey(row) then                         -- UI-40
        out[#out + 1] = 'Getting ready to leave: it waits for your next visit; press Get Ready to Leave Town again to do it now.'
    else
        local kept = NS.Companion and NS.Companion.skippedText and NS.Companion.skippedText(row)
        if kept then
            out[#out + 1] = 'You kept it back this visit; press it at a mailbox to put a stack back.'
        else
            local text, state = labelOf(row)
            if state == 'grey' and text and clean(text) ~= clean(row.title) then out[#out + 1] = 'Not yet: ' .. clean(text) .. '.' end
        end
    end
    return out
end

-- {text, color, indent} lines: the title, then Why, The bigger plan, Good to know (each only when it says something).
function T.rowLines(row)
    local out = {}
    local function add(text, color, indent) out[#out + 1] = {text = text, color = color or WHITE, indent = indent} end
    if not row then return out end
    add(clean(row.title), GOLD)
    local function section(head, lines, color, max)
        if #lines == 0 then return end
        add(head, GOLD)
        for i, l in ipairs(lines) do
            if max and i > max then add('and ' .. (#lines - max) .. ' more', SOFT, true); break end
            add(l, color, true)
        end
    end
    local ok1, reasons = pcall(T.reasons, row)
    local ok2, links = pcall(T.links, row)
    local ok3, notes = pcall(T.notes, row)
    reasons = ok1 and reasons or {}
    if #reasons == 0 then reasons = {'No reason recorded.'} end
    section('Why', reasons, WHITE, T.MAX_REASONS)
    section('The bigger plan', ok2 and links or {}, WHITE)
    section('Good to know', ok3 and notes or {}, SOFT)
    return out
end

-- The styled tooltip on a row (UI-03): gold section words, the lines under them indented.
function T.showRow(owner, row)
    local tip = GameTooltip
    if not (tip and row) then return end
    tip:SetOwner(owner, 'ANCHOR_LEFT')
    tip:ClearLines()
    for i, l in ipairs(T.rowLines(row)) do
        local c = l.color
        if i == 1 then tip:SetText(l.text, c[1], c[2], c[3], 1, true)
        else tip:AddLine((l.indent and '   ' or '') .. l.text, c[1], c[2], c[3], true) end
    end
    tip:Show()
end
function T.hide()
    if GameTooltip then GameTooltip:Hide() end
end

---------------------------------------------------------------------------------------------------
-- The item tooltip.

local function facts(kind) return NS.store and NS.store.db.facts[kind] or {} end
local function fact(kind, key) return NS.store and (NS.store:get(kind, key)) end

-- The usual house price for an item key (DATA-03: the 7-day low, else the reference).
function T.usual(key)
    local r = NS.store and NS.store.refs and NS.store.refs.prices
    local p = r and r.data and r.data[tostring(key)]
    if not p then return nil end
    local v = p.low7 or p.ref or p.normal
    if v and v > 0 then return v end
    return nil
end

-- UI-36a (11-18, his Lesser Magic Wands: "the tooltip doesn't say how many sell daily ... i can't see any numbers in
-- the tooltips"): the feed's sales a day (prices.v: units an hour x 100, as HR.perDay reads it) and how many were
-- listed at its last scan, with that scan's time; nil when the feed has no row.
function T.sales(key)
    local r = NS.store and NS.store.refs and NS.store.refs.prices
    local p = r and r.data and r.data[tostring(key)]
    if not p then return nil end
    local per = (p.v ~= nil and p.v >= 0) and (p.v / 100 * 24) or nil
    return {perDay = per, listed = p.qty or p.listings, at = p.at}
end
function T.salesLine(key, count)
    local s = T.sales(key)
    if not s then return nil end
    local parts = {}
    if s.perDay == nil then parts[#parts + 1] = 'sales a day unknown'
    elseif s.perDay < 1 then parts[#parts + 1] = 'under 1 sold a day'
    else
        local n = s.perDay >= 10 and math.floor(s.perDay + 0.5) or (math.floor(s.perDay * 10 + 0.5) / 10)
        parts[#parts + 1] = 'about ' .. n .. ' sold a day'
    end
    if s.listed then parts[#parts + 1] = s.listed .. ' listed' end
    local text = 'At the house: ' .. table.concat(parts, ', ')
    if s.at then text = text .. ' (feed, ' .. date('%H:%M', s.at) .. ')' end
    if count and count > 1 and s.perDay and s.perDay >= 1 then
        local hours = count / (s.perDay / 24)
        text = text .. string.format('; your %d: about %s of sales', count,
            hours < 1 and 'under an hour' or (hours < 48 and (math.floor(hours + 0.5) .. ' h') or (math.floor(hours / 24 + 0.5) .. ' days')))
    end
    return text
end

-- The vendor price of one (0 when a vendor refused it, SELL-08).
function T.vendor(key)
    local id = U.itemId(key)
    local info = id and fact('iteminfo', tostring(id))
    if not info then return nil end
    local flags = fact('item', tostring(id)) or {}
    if flags.refuse then return 0 end
    return info.sell or 0
end

-- Who holds an item key, everywhere (UI-33): {{char, bags, bank, mail}}.
function T.holders(key)
    local out = {}
    for _, c in ipairs(U.keys(facts('identity'))) do
        local h = {char = c, bags = 0, bank = 0, mail = 0}
        for _, place in ipairs({'bags', 'bank'}) do
            local b = fact(place, c)
            if b then
                for _, info in pairs(b) do
                    if type(info) == 'table' and info.items then
                        for _, it in pairs(info.items) do
                            if it.item == key then h[place] = h[place] + (it.count or 1) end
                        end
                    end
                end
            end
        end
        local mb = fact('mailbox', c)
        for _, m in ipairs(mb and mb.mails or {}) do
            for _, it in ipairs(m.items or {}) do if it.item == key then h.mail = h.mail + (it.count or 1) end end
        end
        for _, t in ipairs(fact('transit', c) or {}) do if t.item == key then h.mail = h.mail + (t.count or 1) end end
        if h.bags + h.bank + h.mail > 0 then out[#out + 1] = h end
    end
    return out
end

-- The plan's stack for a hovered slot, or this character's first stack of the item.
local function stackFor(plan, key, stackId)
    if not plan then return nil end
    if stackId and plan.stacks[stackId] then return stackId end
    local me = G.charKey()
    for _, id in ipairs(U.keys(plan.stacks)) do
        local s = plan.stacks[id]
        if s.stack.char == me and s.stack.item == key and s.stack.place ~= 'worn' then return id end
    end
    return nil
end

-- CRATE-22: who sells an item for Merchant's Favor, cheapest first ({npc, name, place, favor, standing}), from
-- the Favor prices read at the vendors (the favorCost facts, Game/ExecItems.lua).
function T.favorSellers(key)
    local C = NS.Crate
    if not (C and NS.store) then return {} end
    return C.favorSellers(U.keys(facts('favorCost')), function(npc) return fact('favorCost', npc) end,
        function(npc) return fact('vendor', npc) end, key)
end

-- GEAR-13e (11-20: "i'd like to be able to see it"): "Blast (Firebolt): 2.3 a minute over 5 min of fighting (12 blasts;
-- used in its value from 20)", or nil.
function T.procLine(key)
    local V = NS.Value
    if not (V and V.procInfo) then return nil end
    local i = V.procInfo(key) or V.procInfo(tostring(U.itemId(key) or ''))
    if not i then return nil end
    local tail = i.state == 'settled' and 'settled: no longer counted'
        or (i.state == 'used' and 'used in its value')
        or string.format('used in its value from %d', V.PROC_TRUST or 20)
    local time = i.secs < 120 and string.format('%d s', math.floor(i.secs + 0.5))
        or string.format('%d min', math.floor(i.secs / 60 + 0.5))
    return string.format('Blast%s: %.1f a minute over %s of fighting (%d blasts; %s)', i.spell and (' (' .. i.spell .. ')') or '',
        i.rate, time, math.floor(i.blasts + 0.5), tail)
end

-- CRATE-22: "Merchant's Favor: 30 at Stondry Darkhammer (Friendly); you have 45", or nil.
function T.favorLine(key)
    local s = T.favorSellers(key)[1]
    if not s then return nil end
    local f = fact('favor', G.charKey())
    local st = s.standing and NS.Crate.STANDING_NAME[s.standing]
    return string.format("Merchant's Favor: %d at %s%s%s", s.favor, clean(s.name or 'its vendor'),
        st and (' (' .. st .. ')') or '', (f and f.amount) and ('; you have ' .. f.amount) or '')
end

---------------------------------------------------------------------------------------------------
-- UI-48 (11-17, over Brawler's Leather Boots in his Leatherworking window: "in my crafted gear i would like to
-- hover over my crafted items and get the total price to make the item from its parts in the tooltip"): an item
-- one of our characters' recipes makes shows what its parts cost, each at the cheaper of a vendor's price and the
-- house's usual (DATA-03); a part with neither says "no price" and the total is "at least".
T.MAX_PARTS = 6

-- Every recipe of ours by the item id it makes ({char, prof, r}), built again when a recipes fact changes.
local makersIdx, makersRev
function T.makers(id)
    if not (NS.store and id) then return nil end
    local rev = NS.store:kindRev('recipes')
    if not makersIdx or makersRev ~= rev then
        makersIdx, makersRev = {}, rev
        for _, c in ipairs(U.keys(facts('recipes'))) do
            local rec = fact('recipes', c)
            for _, prof in ipairs(U.keys(type(rec) == 'table' and rec or {})) do
                local book = rec[prof]
                if type(book) == 'table' then
                    for _, k in ipairs(U.keys(book)) do
                        local r = book[k]
                        local i = type(r) == 'table' and type(r.reagents) == 'table' and #r.reagents > 0 and U.itemId(r.item)
                        if i then
                            makersIdx[i] = makersIdx[i] or {}
                            table.insert(makersIdx[i], {char = c, prof = prof, r = r})
                        end
                    end
                end
            end
        end
    end
    return makersIdx[id]
end

-- The recipe the cost is told for: the character playing's own learned one, else another's learned one, else
-- one not learned yet (the playing character's first).
function T.maker(id)
    local list = T.makers(id)
    if not list then return nil end
    local me = G.charKey()
    local function rank(m) return (m.r.learned and 0 or 2) + (m.char == me and 0 or 1) end
    local best
    for _, m in ipairs(list) do
        if not best or rank(m) < rank(best) then best = m end
    end
    return best
end

-- A rule context on the plan in use, for the vendors' prices (Ctx:vendorBuyPrice: live captures, then the guide).
local function priceCtx()
    if not (NS.Rules and NS.Rules.context and NS.store) then return nil end
    local view = NS.planView or NS.store:view()
    local me, plan = G.charKey(), NS.plan
    local out = {holdingsOf = function(c)
            if plan and plan.holdings and plan.holdings[c] then return plan.holdings[c] end
            return NS.Planner.holdings(view, c)
        end,
        want = function() end, remind = function() end, offer = function() end}
    return NS.Rules.context(view, me, me, {id = 'UI-48', title = 'Cost to make'}, out)
end

-- One part's price: the cheaper of an unlimited vendor's and the house's usual, or nil.
function T.partPrice(item, ctx)
    local v = ctx and ctx:vendorBuyPrice(item)
    local h = T.usual(item)
    if v and h then return math.min(v, h) end
    return v or h
end

---------------------------------------------------------------------------------------------------
-- UI-50 (11-20, his Red Woolen Bag in the Tailoring window: "i want to see a Craft vs Buy prices. not just cost to make
-- in the tooltip"; "these tooltips are just hard to read honestly, they aren't color coded by any method, no
-- separations, just all gray and blob. make it simpler to just see the data i want to see please"; "on crafts that
-- have complex parts for example like the bag that has the cloth that could be made or bought... show that in a cool
-- way in the bag tooltip"): our lines come after a blank line, a gold label and its value; the value coloured by what
-- it means: green the cheaper or the better way, red the dearer, grey what is not known.
T.LABEL = GOLD
T.GOOD, T.BAD = {0.35, 1, 0.35}, {1, 0.45, 0.4}
-- how a part is got, by colour: bought at the house, at a vendor, or made by one of ours
T.HOW = {house = {0.4, 0.8, 1}, vendor = {1, 1, 1}, make = {1, 0.65, 0.25}}
-- the plan's colour by what becomes of the stack
T.FATE = {keep = {0.45, 0.95, 0.45}, hold = {0.45, 0.95, 0.45}, equip = {0.45, 0.95, 0.45}, sell = {1, 0.75, 0.3},
    vendor = {1, 0.6, 0.3}, mail = {0.45, 0.8, 1}, bank = SOFT, disenchant = {0.75, 0.55, 1}, destroy = {1, 0.4, 0.4},
    open = WHITE, use = WHITE}

local function hex(c) return string.format('|cff%02x%02x%02x', math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)) end
T.hex = hex
-- A line of label and value on two sides (short values only: a two-sided line never wraps).
local function pair(left, right, rc)
    return {left = left, right = right, lc = T.LABEL, rc = rc or WHITE,
        text = clean(left):gsub('^%s+', '') .. ': ' .. clean(right)}
end
-- A wrapped line: a gold label, then its text in its colour.
local function labelled(label, body, color)
    return {label = label, body = body, color = color or SOFT, text = label .. ': ' .. clean(body)}
end

-- UI-50: the price to buy one, and where: the cheaper of an unlimited vendor's and the house's usual.
local function buyPrice(item, ctx)
    local v = ctx and ctx:vendorBuyPrice(item)
    local h = T.usual(item)
    if v and (not h or v <= h) then return v, 'vendor' end
    if h then return h, 'house' end
    return nil
end
T.buyPrice = buyPrice

-- UI-50: a part's cheapest way, for n of it: bought (house or vendor), or made from its own parts when one of our
-- learned recipes makes it (two levels down at most). {item, n, cost, how, alt = {how, cost}: the other way}.
function T.partWay(item, n, ctx, depth)
    depth = depth or 1
    local buy, where = buyPrice(item, ctx)
    local make
    local m = depth <= 2 and T.maker(U.itemId(item))
    if m and m.r.learned then
        local total, priced = 0, true
        for _, g in ipairs(m.r.reagents or {}) do
            local p = T.partWay(g.item, g.count or 1, ctx, depth + 1)
            if p.cost then total = total + p.cost else priced = false end
        end
        if priced then make = total / math.max(1, m.r.qty or 1) end
    end
    local out = {item = item, n = n}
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

-- The make-or-buy block's lines, or nil when none of our recipes makes the item (UI-48, UI-50): Make and Buy, the
-- cheaper green and the dearer red, the verdict, then each part by its cheapest way, with the other way's price.
function T.costLines(key)
    local id = U.itemId(key)
    local m = id and T.maker(id)
    if not m then return nil end
    local ctx = priceCtx()
    local out, total, unpriced, parts = {}, 0, false, {}
    for _, g in ipairs(m.r.reagents) do
        local p = T.partWay(g.item, g.count or 1, ctx, 1)
        if p.cost then total = total + p.cost else unpriced = true end
        parts[#parts + 1] = p
    end
    local qty = math.max(1, m.r.qty or 1)
    local make = math.floor(total / qty + 0.5)
    local buy, where = buyPrice(key, ctx)
    -- BAG-11: a bag is priced by its slots: any plain bag of its size a vendor or the house sells will do
    local buyName
    local info = fact('iteminfo', tostring(id))
    local K = NS.Know
    if ctx and info and K and info.class == K.CLASS.container and info.sub == K.SUB.plainBag and NS.Bank and NS.Bank.bagPrices
            and NS.Bag and NS.Bag.bagSize then
        local size = NS.Bag.bagSize(ctx, tostring(id))
        local ok, prices = pcall(NS.Bank.bagPrices, ctx, {})
        local p = ok and size and prices[size]
        if p and p.price and p.item ~= tostring(id) and (not buy or p.price < buy) then
            buy, where, buyName = p.price, p.npc and 'vendor' or 'house', clean(itemName(p.item))
        end
    end
    local makeWins = not buy or (not unpriced and make < buy)
    out[#out + 1] = {text = 'Make or buy', color = T.LABEL}
    out[#out + 1] = pair('  Make', (unpriced and 'at least ' or '') .. money(make) .. (qty > 1 and ' each' or ''),
        buy and (makeWins and T.GOOD or T.BAD) or WHITE)
    out[#out + 1] = pair('  Buy', buy and (money(buy) .. (where == 'vendor' and ' at a vendor' or ' at the house')
            .. (buyName and (': ' .. buyName) or '')) or 'nobody sells it',
        buy and (makeWins and T.BAD or T.GOOD) or GREY)
    if buy and not unpriced then
        local d = math.abs(buy - make)
        out[#out + 1] = {text = d == 0 and '  The same either way' or string.format('  %s it: %s cheaper', makeWins and 'Make' or 'Buy', money(d)),
            color = T.GOOD}
    end
    out[#out + 1] = {text = '  Its parts' .. (qty > 1 and (' (for ' .. qty .. ')') or '') .. ', the cheapest way', color = T.LABEL}
    for i, p in ipairs(parts) do
        if i > T.MAX_PARTS then
            out[#out + 1] = {text = '    and ' .. (#parts - T.MAX_PARTS) .. ' more', color = SOFT}
            break
        end
        local right = p.cost and (money(p.cost) .. '  ' .. hex(T.HOW[p.how] or WHITE) .. p.how .. '|r') or 'no price'
        if p.alt then right = right .. string.format('  |cff999999(%s %s)|r', p.alt.how, money(p.alt.cost)) end
        local l = pair('    ' .. p.n .. ' ' .. clean(itemName(p.item)), right, p.cost and WHITE or GREY)
        l.lc = SOFT
        out[#out + 1] = l
    end
    local me = G.charKey()
    if not m.r.learned then
        out[#out + 1] = {text = '  Recipe not learned yet' .. (m.char ~= me and (' (' .. short(m.char) .. ', ' .. m.prof .. ')') or ''), color = GREY}
    elseif m.char ~= me then
        out[#out + 1] = {text = '  Made by ' .. short(m.char), color = SOFT}
    end
    return out
end

-- UI-50 with UI-34 (was: every character's bag sizes and reagent bag, a line each): who this bag would add slots to:
-- "Corwin Sparkwright 3 empty, a 6-slot; Corwin Ashgrove's reagent 6", else nobody.
function T.fitsText(id, info)
    local B = NS.Bag
    local size = B and B.bagSize and NS.Rules and (function()
        local ctx = priceCtx()
        return ctx and B.bagSize(ctx, tostring(id))
    end)()
    if not size then return nil end
    local reagent = info.sub == (NS.Know and NS.Know.SUB and NS.Know.SUB.reagentBag)
    local who = {}
    for _, c in ipairs(U.keys(facts('identity'))) do
        local st = fact('settings', c)
        local b = not (st and st.resting) and fact('bags', c)
        if b then
            if reagent then
                local r
                for _, cb in pairs(b) do if type(cb) == 'table' and cb.reagent then r = cb.size end end
                if (r or 0) < size then who[#who + 1] = short(c) .. (r and (' (reagent ' .. r .. ')') or ' (no reagent bag)') end
            else
                local empty, smaller = 0, {}
                for bag = 1, 4 do
                    local cb = b[bag]
                    if not cb or (cb.size or 0) == 0 then empty = empty + 1
                    elseif cb.size < size then smaller[#smaller + 1] = tostring(cb.size) end
                end
                local parts = {}
                if empty > 0 then parts[#parts + 1] = empty .. ' empty' end
                if #smaller > 0 then parts[#parts + 1] = 'over ' .. table.concat(smaller, ', ') end
                if #parts > 0 then who[#who + 1] = short(c) .. ' ' .. table.concat(parts, ', ') end
            end
        end
    end
    return #who > 0 and table.concat(who, '; ') or 'nobody: every bag is as big', #who > 0
end

-- The lines for an item (UI-33..36, UI-50). key: the item key; count: the stack hovered; stackId: its plan id when
-- it is a bag or bank slot; bound: the slot's bound flag (UI-35). Each line has `text` (plain: Browse and tests read
-- it); two-sided lines have left/right, labelled ones label/body.
function T.itemLines(key, count, stackId, bound)
    local out = {}
    local function add(l) out[#out + 1] = l end
    count = math.max(1, count or 1)
    local plan = NS.plan
    -- The plan: one sentence, the same as the companion and /af why (UI-05), coloured by what becomes of it.
    local sid = stackFor(plan, key, stackId)
    if sid then
        local sentence = NS.Why.stack(plan, sid)
        local s = plan.stacks[sid]
        local mails = false
        for _, p in ipairs(s.parts) do if p.fate == 'mail' then mails = true end end
        if (bound or s.stack.bound) and mails then
            -- UI-35: a soulbound stack is never shown as "mail to"; the plan wanting it is a rule to look at.
            add({text = 'Soulbound: it cannot be mailed (/af why tells what the plan wanted)', color = RED})
        elseif sentence then
            local fate = s.parts[1] and s.parts[1].fate
            add(labelled('Plan', clean(sentence), T.FATE[fate or ''] or WHITE))
        end
    end
    -- Worth (UI-33): each and the stack, at a vendor and at the house.
    local v = T.vendor(key)
    local function each(c) return money(c) .. ' each' .. (count > 1 and (', ' .. money(c * count) .. ' for ' .. count) or '') end
    if v and v > 0 then add(pair('Vendor pays', each(v)))
    elseif v == 0 then add(pair('Vendor pays', 'nothing', GREY)) end
    -- UI-36: a price from the feed is a guess until the house checks it.
    local h = T.usual(key)
    if h then add(pair('Likely sells', each(h) .. ' (checked there)')) end
    local sl = T.salesLine(key, count)
    if sl then add(labelled('At the house', (sl:gsub('^At the house: ', '')))) end
    -- A roll's premium over the plain item (UI-34).
    local id = U.itemId(key)
    if id and tostring(key) ~= tostring(id) then
        local plain = T.usual(tostring(id))
        if h and plain then
            local d = h - plain
            add(pair('This roll', (d >= 0 and '+' or '-') .. money(math.abs(d)) .. ' over the plain one', d >= 0 and T.GOOD or T.BAD))
        end
    end
    -- CRATE-22: sold only for Merchant's Favor; GEAR-13e: a weapon's blast measured
    local fl = T.favorLine(key)
    if fl then add(labelled("Merchant's Favor", (fl:gsub("^Merchant's Favor: ", '')))) end
    local pl = T.procLine(key)
    if pl then
        local lab, body = pl:match('^(.-): (.*)$')
        add(labelled(lab or 'Blast', body or pl))
    end
    -- UI-48, UI-50: make or buy, when one of our recipes makes it
    local okc, cost = pcall(T.costLines, key)
    if okc and cost then for _, l in ipairs(cost) do add(l) end end
    -- Who holds it (UI-33).
    local held = {}
    for _, x in ipairs(T.holders(key)) do
        local parts = {}
        for _, place in ipairs({'bags', 'bank', 'mail'}) do
            if x[place] > 0 then parts[#parts + 1] = x[place] .. ' ' .. place end
        end
        held[#held + 1] = short(x.char) .. ' ' .. table.concat(parts, ', ')
    end
    if #held > 0 then add(labelled('Held', table.concat(held, '; '))) end
    -- Plan needs (UI-33): what the plans still want of it.
    local needs = 0
    for _, w in ipairs(plan and plan.wants or {}) do
        local wants = false
        for _, item in ipairs(w.items) do if item == key then wants = true end end
        local unmet = w.unmet or (w.count - (w.have or 0))
        if wants and unmet > 0 then
            needs = needs + 1
            if needs <= 3 then add(labelled('Needs', short(w.char) .. ' ' .. unmet .. ' more: ' .. clean(w.why))) end
        end
    end
    -- A bag (UI-34, UI-50): whom it would add slots to.
    local info = id and fact('iteminfo', tostring(id))
    if info and info.class == (NS.Know and NS.Know.CLASS.container or 1) then
        local ok, fits, any = pcall(T.fitsText, id, info)
        if ok and fits then add(labelled('Fits', fits, any and SOFT or GREY)) end
    end
    return out
end

-- The hovered stack (Q-ITEM-09): the tooltip's own source, else the owner's bag and slot, else one.
function T.hovered(tt, link)
    local key = U.itemKey(link)
    local bag, slot
    local info = tt.GetPrimaryTooltipInfo and select(2, pcall(tt.GetPrimaryTooltipInfo, tt)) or nil
    if type(info) == 'table' and info.getterName == 'GetBagItem' and type(info.getterArgs) == 'table' then
        bag, slot = info.getterArgs[1], info.getterArgs[2]
    end
    if not (bag and slot) and tt.GetOwner then
        local ok, owner = pcall(tt.GetOwner, tt)
        if ok and type(owner) == 'table' then
            local okb, b = pcall(function()
                if owner.GetBagID then return owner:GetBagID() end
                local p = owner.GetParent and owner:GetParent()
                return p and p.GetID and p:GetID()
            end)
            local oks, s = pcall(function() return owner.GetID and owner:GetID() end)
            if okb and oks and type(b) == 'number' and type(s) == 'number' then bag, slot = b, s end
        end
    end
    if bag and slot then
        local it = G.call('C_Container.GetContainerItemInfo', bag, slot)
        if type(it) == 'table' and it.itemID and (U.itemKey(it.hyperlink) or tostring(it.itemID)) == key then
            local me = G.charKey()
            local place = 'bags'
            local plan = NS.plan
            if plan and not plan.stacks[me .. '|bags|' .. bag .. '|' .. slot] and plan.stacks[me .. '|bank|' .. bag .. '|' .. slot] then
                place = 'bank'
            end
            return key, it.stackCount or 1, me .. '|' .. place .. '|' .. bag .. '|' .. slot, it.isBound and true or false
        end
    end
    return key, 1, nil, nil
end

-- Lines cached 2 s per item, count and slot (Q-ITEM-08: asked again and again while hovered).
local cache = {}
function T.cachedLines(key, count, stackId, bound)
    local ck = table.concat({tostring(key), tostring(count), tostring(stackId), tostring(bound)}, '|')
    local now = G.clock()
    local hit = cache[ck]
    if hit and now - hit.at < T.CACHE_SECONDS and hit.plan == NS.plan then return hit.lines end
    local ok, lines = pcall(T.itemLines, key, count, stackId, bound)
    if not ok then lines = {} end
    for k, c in pairs(cache) do if now - c.at >= T.CACHE_SECONDS then cache[k] = nil end end
    cache[ck] = {at = now, lines = lines, plan = NS.plan}
    return lines
end

-- A per-tooltip guard so the lines go on once (Q-ITEM-08); cleared on OnTooltipCleared.
local added = setmetatable({}, {__mode = 'k'})
T.added = added

function T.add(tt, data)
    if not (tt and NS.store) then return end
    local link
    if tt.GetItem then
        local ok, _, l = pcall(tt.GetItem, tt)
        if ok then link = l end
    end
    if not link and type(data) == 'table' then
        link = data.hyperlink or (data.id and ('item:' .. data.id))
    end
    if not link or not tostring(link):find('item:') then return end
    if added[tt] == link then return end
    added[tt] = link
    local key, count, stackId, bound = T.hovered(tt, link)
    if not key then return end
    local lines = T.cachedLines(key, count, stackId, bound)
    if #lines == 0 then return end
    tt:AddLine(' ')                                         -- UI-50: a blank line between the game's lines and ours
    for _, l in ipairs(lines) do
        if l.right then
            local lc, rc = l.lc or T.LABEL, l.rc or WHITE
            tt:AddDoubleLine(l.left, l.right, lc[1], lc[2], lc[3], rc[1], rc[2], rc[3])
        elseif l.label then
            local c = l.color or SOFT
            tt:AddLine(T.hex(T.LABEL) .. l.label .. ':|r ' .. l.body, c[1], c[2], c[3], true)
        else
            local c = l.color or WHITE
            tt:AddLine(l.text, c[1], c[2], c[3], true)
        end
    end
    tt:Show()
end

local function hookTooltip(tt)
    if not (tt and tt.HookScript) then return end
    pcall(tt.HookScript, tt, 'OnTooltipCleared', function(t) added[t] = nil end)
    -- Q-ITEM-08: OnTooltipSetItem only where TooltipDataProcessor is missing.
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall) then
        pcall(tt.HookScript, tt, 'OnTooltipSetItem', function(t) pcall(T.add, t) end)
    end
end

---------------------------------------------------------------------------------------------------
-- Alt-click (UI-38, Q-ITEM-10): the nearest vendor that sells it for gold, else for Favor; otherwise
-- who holds it, and the nearest house.

-- Every seller of an item key: live captures, then the guide (DATA-09). {npc, name, place, favor, price}.
function T.sellers(key)
    local out, seen = {}, {}
    for _, npc in ipairs(fact('sells', tostring(key)) or {}) do
        local v = fact('vendor', npc)
        local it = v and v.items and v.items[tostring(key)]
        if it and v.place then
            seen[npc] = true
            out[#out + 1] = {npc = npc, name = v.name, place = v.place, favor = it.favor, price = it.price}
        end
    end
    local id = U.itemId(key)
    local refs = NS.store and NS.store.refs
    local g = id and refs and refs['guide.sells'] and refs['guide.sells'].data[id]
    for _, s in ipairs(g or {}) do
        if not seen[s.npc] and s.place then out[#out + 1] = {npc = s.npc, name = s.name, place = s.place} end
    end
    return out
end

local function nearest(list, here)
    local best, bestD
    for _, s in ipairs(list) do
        local p = NS.Arrow.locate(s.place)
        local d = NS.Pos.distance(here, p)
        if d and (not bestD or d < bestD) then best, bestD = s, d end
    end
    return best, bestD
end

function T.point(link)
    local key = U.itemKey(link)
    if not key then return false end
    local name = itemName(key)
    local here = NS.Pos.read()
    local gold, favor = {}, {}
    for _, s in ipairs(T.sellers(key)) do
        if s.favor then favor[#favor + 1] = s else gold[#gold + 1] = s end
    end
    local s = nearest(gold, here) or nearest(favor, here)
    if s then
        -- CRATE-22: a Favor price names the Favor it costs
        local favorText = " for Merchant's Favor"
        for _, f in ipairs(s.favor and T.favorSellers(key) or {}) do
            if f.npc == s.npc then favorText = ' for ' .. f.favor .. " Merchant's Favor" end
        end
        G.say(string.format('%s: %s sells it%s.', name, tostring(s.name), s.favor and favorText
            or (s.price and (' for ' .. money(s.price)) or '')))
        return NS.Arrow.pin(s.place, s.name, true, s.npc)
    end
    local held = {}
    for _, x in ipairs(T.holders(key)) do held[#held + 1] = short(x.char) .. ' ' .. (x.bags + x.bank + x.mail) end
    local houses = {}
    for _, p in ipairs(fact('place', 'house') or {}) do houses[#houses + 1] = {place = p, name = 'the auction house'} end
    local h = nearest(houses, here)
    G.say(name .. ': no vendor seen sells it.' .. (#held > 0 and (' Held by ' .. table.concat(held, ', ') .. '.') or '')
        .. (h and ' The nearest auction house is pinned.' or ' No auction house known yet.'))
    if h then return NS.Arrow.pin(h.place, 'The auction house', true) end
    return false
end

-- The hooks, at login, once every addon has loaded.
G.on('PLAYER_LOGIN', function()
    hookTooltip(GameTooltip)
    hookTooltip(ItemRefTooltip)
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tt, data)
            if tt == GameTooltip or tt == ItemRefTooltip then pcall(T.add, tt, data) end
        end)
    end
    if hooksecurefunc and HandleModifiedItemClick then
        hooksecurefunc('HandleModifiedItemClick', function(link)
            if IsAltKeyDown and IsAltKeyDown() and type(link) == 'string' and link:find('item:') then pcall(T.point, link) end
        end)
    end
end)
