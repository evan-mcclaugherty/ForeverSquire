-- ThreeCorners: the big window's Three Corners page (UI-47, 11-17: "i'd like a Three Corners browser by Craft and then
-- by whatever subcategory i don't know just make it pretty. each with their own cost so i know how much it is").
-- Everything the Commerce Authority's vendors sell for Merchant's Favor (their `favorCost` facts, CRATE-22: read
-- at each vendor, or carried over from the old addon), by craft (the profession a pattern teaches) and under it by
-- what it makes (Boots, Gloves, Bags, Potions...: the made item from the profession windows' reads), each with its
-- Favor cost, the standing it asks (CRATE-20, guessed from the price tiers), who already knows it or could learn
-- it, and whether the character playing can buy it now. Hover shows the item; Alt-click points the arrow at its
-- vendor (UI-38). Names the client has not loaded are asked for and drawn when they come (Q-ITEM-02).
-- The page is a list of lines (TC.lines, also the tests and /af corners); the frame only draws them.
local _, NS = ...
local G, U = NS.Game, NS.U
local TC = {}
NS.ThreeCorners = TC

TC.ROW_H = 20
TC.MAX_ROWS = 22
TC.LEFT_W = 190
TC.CRAFT_H = 24
-- CRATE-19a: the gold column: what its product earns a day and how fast it pays back its Favor
TC.COLS = {{key = 'standing', w = 70, title = 'Standing'}, {key = 'who', w = 120, title = 'Who'},
    {key = 'gold', w = 116, title = 'Gold a day'}, {key = 'status', w = 86, title = 'You'}, {key = 'favor', w = 50, title = 'Favor'}}
TC.QUESTION = 'Interface\\Icons\\INV_Misc_QuestionMark'

-- The crafts, in this order; "Other" holds what is no recipe (tabards, bags, containers).
TC.ORDER = {'Leatherworking', 'Tailoring', 'Blacksmithing', 'Engineering', 'Alchemy', 'Enchanting', 'Cooking',
    'First Aid', 'Fishing', 'Other'}
TC.PROF_OF_SUB = (NS.Recipes and NS.Recipes.PROF_OF_SUB) or {[1] = 'Leatherworking', [2] = 'Tailoring',
    [3] = 'Engineering', [4] = 'Blacksmithing', [5] = 'Cooking', [6] = 'Alchemy', [7] = 'First Aid', [8] = 'Enchanting',
    [9] = 'Fishing'}
-- What a pattern makes, head to toe, then the rest.
TC.GROUPS = {'Head', 'Neck', 'Shoulders', 'Cloaks', 'Chest', 'Shirts', 'Bracers', 'Gloves', 'Belts', 'Legs', 'Boots',
    'Rings', 'Trinkets', 'Weapons', 'Off-hands', 'Shields', 'Ranged', 'Ammo', 'Bags', 'Armor kits',
    'Potions and elixirs', 'Food', 'Bandages', 'Consumables', 'Reagents and parts', 'Tabards', 'Other', 'Not loaded yet'}
TC.SLOT = {INVTYPE_HEAD = 'Head', INVTYPE_NECK = 'Neck', INVTYPE_SHOULDER = 'Shoulders', INVTYPE_CLOAK = 'Cloaks',
    INVTYPE_CHEST = 'Chest', INVTYPE_ROBE = 'Chest', INVTYPE_BODY = 'Shirts', INVTYPE_WRIST = 'Bracers',
    INVTYPE_HAND = 'Gloves', INVTYPE_WAIST = 'Belts', INVTYPE_LEGS = 'Legs', INVTYPE_FEET = 'Boots',
    INVTYPE_FINGER = 'Rings', INVTYPE_TRINKET = 'Trinkets', INVTYPE_WEAPON = 'Weapons', INVTYPE_2HWEAPON = 'Weapons',
    INVTYPE_WEAPONMAINHAND = 'Weapons', INVTYPE_WEAPONOFFHAND = 'Weapons', INVTYPE_HOLDABLE = 'Off-hands',
    INVTYPE_SHIELD = 'Shields', INVTYPE_RANGED = 'Ranged', INVTYPE_RANGEDRIGHT = 'Ranged', INVTYPE_THROWN = 'Ranged',
    INVTYPE_AMMO = 'Ammo', INVTYPE_TABARD = 'Tabards', INVTYPE_BAG = 'Bags', INVTYPE_QUIVER = 'Bags'}

local function store() return NS.store end
local function me() return G.charKey() end
local function short(char) return NS.Planner and NS.Planner.short(char) or tostring(char) end
local function lower(s) return tostring(s or ''):lower() end
local function facts(kind) local s = store(); return s and s.db.facts[kind] or {} end
local function get(kind, key) local s = store(); return s and (s:get(kind, key)) end

TC.state = {craft = nil, offset = 0, dirty = false, asked = {}}
local S = TC.state

---------------------------------------------------------------------------------------------------
-- The data.

-- An item's facts for the page: the store's read first, else the client's instant answer (class, slot,
-- icon; never a guess, Q-ITEM-02). nil while the client knows nothing of it.
function TC.info(id)
    id = tonumber(id)
    if not id then return nil end
    local f = get('iteminfo', tostring(id))
    local _, _, _, equip, icon, class, sub = G.call('C_Item.GetItemInfoInstant', id)
    if class == nil then _, _, _, equip, icon, class, sub = G.call('GetItemInfoInstant', id) end
    if f then
        return {name = f.name, quality = f.quality, class = f.class, sub = f.sub, equip = f.equip, icon = icon, stored = true}
    end
    if class == nil then return nil end
    return {name = G.call('C_Item.GetItemNameByID', id), quality = G.call('C_Item.GetItemQualityByID', id),
        class = class, sub = sub, equip = equip ~= '' and equip or nil, icon = icon}
end

-- What a made item is: its slot for gear, else its kind.
function TC.groupOf(info)
    if not info then return 'Other' end
    if info.name and tostring(info.name):find('Armor Kit', 1, true) then return 'Armor kits' end
    local slot = info.equip and TC.SLOT[info.equip]
    if slot then return slot end
    local c, s = info.class, info.sub
    if c == 1 or c == 11 then return 'Bags' end
    if c == 0 then
        if s == 1 or s == 2 or s == 3 then return 'Potions and elixirs' end
        if s == 5 then return 'Food' end
        if s == 7 then return 'Bandages' end
        if s == 6 then return 'Armor kits' end
        return 'Consumables'
    end
    if c == 7 or c == 5 then return 'Reagents and parts' end
    if c == 6 then return 'Ammo' end
    if c == 2 then return 'Weapons' end
    return 'Other'
end

-- The Commerce Authority's vendors whose Favor prices are known: {npc, name, place, costs}.
function TC.vendors()
    local K = NS.Know
    local out = {}
    for _, npc in ipairs(U.keys(facts('favorCost'))) do
        local costs = get('favorCost', npc)
        local v = get('vendor', npc)
        local sub = v and type(v.place) == 'table' and v.place.sub
        if type(costs) == 'table' and v and sub and K and K.CAMP_PLACES[sub] then
            out[#out + 1] = {npc = npc, name = v.name, place = v.place, costs = costs}
        end
    end
    return out
end

-- Every recipe the profession windows have shown, by profession and lower-case name: {item (what it makes),
-- known = {chars}}; and who has each profession.
function TC.recipeIndex()
    local idx, crafters = {}, {}
    for _, char in ipairs(U.keys(facts('recipes'))) do
        local rec = get('recipes', char)
        for prof, book in pairs(type(rec) == 'table' and rec or {}) do
            if type(book) == 'table' then
                crafters[prof] = crafters[prof] or {}
                crafters[prof][char] = true
                idx[prof] = idx[prof] or {}
                for _, r in pairs(book) do
                    if type(r) == 'table' and r.name then
                        local e = idx[prof][lower(r.name)]
                        if not e then e = {known = {}}; idx[prof][lower(r.name)] = e end
                        e.item = e.item or r.item
                        if not e.rec and type(r.reagents) == 'table' and #r.reagents > 0 then e.rec = r end
                        if r.learned then e.known[char] = true end
                    end
                end
            end
        end
    end
    for _, char in ipairs(U.keys(facts('skills'))) do
        for prof, s in pairs(get('skills', char) or {}) do
            if type(s) == 'table' and (s.rank or 0) > 0 then crafters[prof] = crafters[prof] or {}; crafters[prof][char] = true end
        end
    end
    return idx, crafters
end

-- A character's name in a narrow column: his characters share their first name ("Corwin Bumblewit", "Corwin Tidwell"),
-- so the last name says who; otherwise the whole name.
function TC.nick(char)
    local name = short(char)
    local first, rest = tostring(name):match('^(%S+)%s+(.+)$')
    if not first then return name end
    for _, c in ipairs(U.keys(facts('identity'))) do
        local f = tostring(short(c)):match('^(%S+)%s')
        if f and f ~= first then return name end
    end
    return rest
end

local function names(set)
    local list = {}
    for c in pairs(set or {}) do list[#list + 1] = c end
    table.sort(list)
    for i, c in ipairs(list) do list[i] = TC.nick(c) end
    return list
end

-- Every Favor item, once (the cheapest vendor), filed by craft and group: {rows = {...}, byCraft = {[craft] =
-- {[group] = {rows}}}, counts = {[craft] = n}, missing = {[id] = true}}.
function TC.data()
    local idx, crafters = TC.recipeIndex()
    local C = NS.Crate
    local best = {}
    for _, v in ipairs(TC.vendors()) do
        for key, x in pairs(v.costs) do
            if type(x) == 'table' and tonumber(x.favor) then
                local cur = best[key]
                if not cur or x.favor < cur.favor or (x.favor == cur.favor and tostring(v.npc) < tostring(cur.npc)) then
                    best[key] = {item = key, favor = x.favor, recipe = x.recipe, npc = v.npc, vendor = v.name, place = v.place,
                        standing = C and C.standingFor and C.standingFor(v.costs, key) or nil}
                end
            end
        end
    end
    local out = {rows = {}, byCraft = {}, counts = {}, missing = {}, crafters = crafters}
    local unplaced, vendorCraft = {}, {}
    for _, key in ipairs(U.keys(best)) do
        local r = best[key]
        local id = U.itemId(key)
        r.id = id
        local info = TC.info(id)
        if not (info and info.stored) and id then out.missing[id] = true end
        r.name, r.quality, r.icon = info and info.name, info and info.quality, info and info.icon
        if info and info.class == 9 then
            r.recipe = true
            r.craft = TC.PROF_OF_SUB[info.sub or -1] or 'Other'
            local teaches = r.name and NS.Recipes and NS.Recipes.teaches(r.name) or (r.name and r.name:gsub('^[^:]+:%s*', ''))
            local e = teaches and idx[r.craft] and idx[r.craft][lower(teaches)]
            r.teaches = teaches
            if e then
                r.knownBy = e.known
                r.product = e.item
                r.rec = e.rec
                local pid = U.itemId(e.item)
                local pinfo = pid and TC.info(pid)
                if pid and not (pinfo and pinfo.stored) then out.missing[pid] = true end
                r.productName = pinfo and pinfo.name
                r.group = pinfo and TC.groupOf(pinfo) or 'Other'
            else
                r.group = r.name and 'Other' or 'Not loaded yet'
            end
            r.crafters = crafters[r.craft]
            vendorCraft[r.npc] = vendorCraft[r.npc] or {}
            vendorCraft[r.npc][r.craft] = (vendorCraft[r.npc][r.craft] or 0) + 1
        elseif info then
            r.craft = 'Other'
            r.group = TC.groupOf(info)
        else
            unplaced[#unplaced + 1] = r                      -- the client knows nothing of it yet
        end
        out.rows[#out.rows + 1] = r
    end
    -- Not loaded yet: under its vendor's own craft (most of a Favor vendor's patterns are one craft) until it comes.
    for _, r in ipairs(unplaced) do
        local top, n = 'Other', 0
        for craft, c in pairs(vendorCraft[r.npc] or {}) do
            if c > n or (c == n and craft < top) then top, n = craft, c end
        end
        r.craft, r.group = top, 'Not loaded yet'
    end
    for _, r in ipairs(out.rows) do
        local c = out.byCraft[r.craft] or {}
        out.byCraft[r.craft] = c
        c[r.group] = c[r.group] or {}
        table.insert(c[r.group], r)
        out.counts[r.craft] = (out.counts[r.craft] or 0) + 1
    end
    for _, groups in pairs(out.byCraft) do
        for _, list in pairs(groups) do
            table.sort(list, function(a, b)
                if a.favor ~= b.favor then return a.favor < b.favor end
                return tostring(a.name or a.item) < tostring(b.name or b.item)
            end)
        end
    end
    return out
end

-- The character playing against one row: {text, tone ('good', 'bad', 'soft', 'grey')}.
function TC.status(r, char)
    char = char or me()
    if r.knownBy and r.knownBy[char] then return 'Known', 'grey' end
    local fav = get('favor', char)
    if not (fav and fav.amount) then return 'Favor not read', 'grey' end
    if r.standing and fav.standing and fav.standing < r.standing then
        local C = NS.Crate
        return 'Needs ' .. tostring(C and C.STANDING_NAME[r.standing] or r.standing), 'bad'
    end
    if fav.amount >= r.favor then return 'Can buy', 'good' end
    return (r.favor - fav.amount) .. ' short', 'soft'
end

-- Who it is for: those who know it, else who has the craft.
function TC.who(r)
    local known = names(r.knownBy)
    if #known > 0 then return 'Known: ' .. table.concat(known, ', '), 'grey' end
    if not r.recipe or not r.name then return '', 'soft' end              -- not loaded: its craft is not known yet
    local can = names(r.crafters)
    if #can > 0 then return 'For ' .. table.concat(can, ', '), 'soft' end
    return 'No ' .. tostring(r.craft) .. ' here', 'grey'
end

function TC.standingText(r)
    local C = NS.Crate
    if not r.standing then return '' end
    return tostring(C and C.STANDING_NAME[r.standing] or r.standing)
end

-- The craft shown: his pick, else the first with items that the character playing has, else the first with items.
function TC.craft(d)
    if S.craft and (d.counts[S.craft] or 0) > 0 then return S.craft end
    local crafters = d.crafters or {}
    for _, c in ipairs(TC.ORDER) do
        if (d.counts[c] or 0) > 0 and crafters[c] and crafters[c][me()] then return c end
    end
    for _, c in ipairs(TC.ORDER) do if (d.counts[c] or 0) > 0 then return c end end
    return S.craft or TC.ORDER[1]
end

-- CRATE-19a: the gold a row's product earns: {text, tone}.
function TC.gold(r, ctx, gpf)
    local RC = NS.Recipes
    -- MONEY-28: an enchant is a service: what the channels asked for this week, and how many offered it
    if r.craft == 'Enchanting' and r.teaches and tostring(r.teaches):find('^Enchant ') and NS.Readers and NS.Readers.askSummary then
        local asked, offered = NS.Readers.askSummary(r.teaches)
        if asked == 0 and offered == 0 then return 'Not heard yet', 'grey' end
        return string.format('Asked %d, offered %d', asked, offered), asked > 0 and 'good' or 'soft'
    end
    if not (r.recipe and r.rec and RC and RC.favorProfit and ctx) then return '', 'grey' end
    local ok, p, why = pcall(RC.favorProfit, ctx, r.rec, r.favor, gpf)
    if not ok then return '', 'grey' end
    if not p then
        if why == 'binds on pickup' then return 'Binds: yours only', 'grey' end
        return 'No proof it sells', 'grey'
    end
    if p.day <= 0 then return 'Sells too slowly', 'grey' end
    return U.money(p.day) .. (p.payback and string.format(', %.0fd', p.payback) or ''), (p.payback and p.payback <= 30) and 'good' or 'soft'
end

-- The lines of one craft: a header a group, then its items, cheapest first.
function TC.lines(d, craft)
    local out = {}
    local ctx = NS.House and NS.House.ctx and select(2, pcall(NS.House.ctx)) or nil
    if type(ctx) ~= 'table' then ctx = nil end
    local gpf = ctx and NS.Recipes and NS.Recipes.goldPerFavor and NS.Recipes.goldPerFavor(ctx) or nil
    local groups = d.byCraft[craft] or {}
    for _, g in ipairs(TC.GROUPS) do
        local list = groups[g]
        if list and #list > 0 then
            out[#out + 1] = {kind = 'head', text = g, count = #list}
            for _, r in ipairs(list) do
                local status, tone = TC.status(r)
                local who, whoTone = TC.who(r)
                local gold, goldTone = TC.gold(r, ctx, gpf)
                out[#out + 1] = {kind = 'row', r = r,
                    text = r.name or ('Loading item ' .. tostring(r.id) .. '...'),
                    standing = TC.standingText(r), who = who, whoTone = whoTone, status = status, tone = tone,
                    gold = gold, goldTone = goldTone, favor = tostring(r.favor)}
            end
        end
    end
    return out
end

-- MONEY-28: his ad: the enchants he knows that were asked for this week, put in the chat box for him to send.
function TC.ad()
    local text = NS.Readers and NS.Readers.adText and NS.Readers.adText(me())
    if not text then
        G.say('No enchant you know was asked for in the channels this week.')
        return false
    end
    local open = rawget(_G, 'ChatFrame_OpenChat')
    if type(open) == 'function' then pcall(open, text) else G.say(text) end
    return true
end

-- The header: whose Favor and standing.
function TC.headerText()
    local fav = get('favor', me())
    local C = NS.Crate
    local who = short(me())
    if not (fav and fav.amount) then return who .. ': Merchant\'s Favor not read yet' end
    local st = fav.standing and C and C.STANDING_NAME[fav.standing]
    return string.format("%s: %d Merchant's Favor%s", who, fav.amount, st and (' · ' .. st) or '')
end

-- The page as text (tests, /af corners).
function TC.text(craft)
    local d = TC.data()
    craft = craft or TC.craft(d)
    local t = {TC.headerText(), 'Craft: ' .. tostring(craft)}
    if #d.rows == 0 then t[#t + 1] = TC.EMPTY end
    for _, l in ipairs(TC.lines(d, craft)) do
        if l.kind == 'head' then t[#t + 1] = '[' .. l.text .. ']'
        else t[#t + 1] = string.format('%s | %s | %s | %s | %s', l.text, l.standing, l.who, l.status, l.favor) end
    end
    return table.concat(t, '\n')
end
TC.EMPTY = 'Visit a Favor vendor at Three Corners to fill this list.'

-- Names not loaded are asked for, each once (Game/Readers.lua's path: the page redraws when they come).
function TC.ask(missing)
    local ask = {}
    for id in pairs(missing or {}) do
        if not S.asked[id] then S.asked[id] = true; ask[id] = true end
    end
    if next(ask) and NS.Readers and NS.Readers.ensureInfo then pcall(NS.Readers.ensureInfo, ask) end
end

---------------------------------------------------------------------------------------------------
-- The frame.

local W = {crafts = {}, rows = {}}
TC.widgets = W

local function look() return NS.Look end
local function tone(name)
    local L = look()
    if name == 'good' then return {0.45, 0.85, 0.45} end
    if name == 'bad' then return L.RED end
    if name == 'grey' then return L.GREY end
    return L.SOFT
end

function TC.build(parent)
    if W.frame then return W.frame end
    local L = look()
    local f = CreateFrame('Frame', nil, parent)
    f:SetAllPoints(parent)
    L.fill(f, L.BG)
    W.frame = f

    -- The header: the page's name, what it is, and whose Favor.
    W.title = L.words(f, 16, L.GOLD)
    W.title:SetPoint('TOPLEFT', 4, -4)
    W.title:SetText('Three Corners')
    W.sub = L.words(f, 11, L.SOFT)
    W.sub:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -3)
    W.sub:SetText("What the Commerce Authority sells for Merchant's Favor, by craft")
    W.favor = L.words(f, 13, L.WHITE, 'RIGHT')
    W.favor:SetPoint('TOPRIGHT', -6, -6)
    -- MONEY-28: his ad in the chat box (he presses Enter), on the Enchanting page
    W.ad = L.button(f, 120, 18, 'Write my ad', 11)
    W.ad:SetPoint('TOPRIGHT', -6, -20)
    W.ad:SetScript('OnClick', function() TC.ad() end)
    local rule = f:CreateTexture(nil, 'ARTWORK')
    rule:SetHeight(1)
    rule:SetPoint('TOPLEFT', 0, -40)
    rule:SetPoint('TOPRIGHT', 0, -40)
    rule:SetColorTexture(1, 0.82, 0, 0.25)

    -- The crafts, on the left.
    local left = CreateFrame('Frame', nil, f)
    left:SetPoint('TOPLEFT', 0, -48)
    left:SetPoint('BOTTOMLEFT', 0, 24)
    left:SetWidth(TC.LEFT_W)
    L.fill(left, L.PANEL)
    for i, craft in ipairs(TC.ORDER) do
        local b = L.button(left, TC.LEFT_W - 12, TC.CRAFT_H - 2, '', 12)
        b:SetPoint('TOPLEFT', 6, -6 - (i - 1) * TC.CRAFT_H)
        local label = L.words(b, 12, L.PLAIN.text)
        label:SetPoint('LEFT', 10, 0)
        label:SetText(craft)
        local count = L.words(b, 11, L.SOFT, 'RIGHT')
        count:SetPoint('RIGHT', -10, 0)
        b:SetScript('OnClick', function() TC.pick(craft) end)
        W.crafts[craft] = {b = b, label = label, count = count}
    end

    -- The items, on the right: column titles, then the lines.
    local right = CreateFrame('Frame', nil, f)
    right:SetPoint('TOPLEFT', TC.LEFT_W + 10, -48)
    right:SetPoint('BOTTOMRIGHT', 0, 24)
    right:EnableMouseWheel(true)
    right:SetScript('OnMouseWheel', function(_, delta) TC.scroll(-(delta or 0) * 3) end)
    W.right = right
    local heads = CreateFrame('Frame', nil, right)
    heads:SetHeight(18)
    heads:SetPoint('TOPLEFT', 0, 0)
    heads:SetPoint('TOPRIGHT', 0, 0)
    local item = L.words(heads, 11, L.GOLD)
    item:SetPoint('LEFT', 26, 0)
    item:SetText('Item')
    local x = 0
    for j = #TC.COLS, 1, -1 do
        local c = TC.COLS[j]
        local t = L.words(heads, 11, L.GOLD, 'RIGHT')
        t:SetPoint('RIGHT', heads, 'RIGHT', -x - 4, 0)
        t:SetWidth(c.w - 8)
        t:SetText(c.title)
        x = x + c.w
    end
    W.colsW = x
    for i = 1, TC.MAX_ROWS do
        local row = CreateFrame('Button', nil, right)
        row:SetHeight(TC.ROW_H)
        row:SetPoint('TOPLEFT', right, 'TOPLEFT', 0, -20 - (i - 1) * TC.ROW_H)
        row:SetPoint('TOPRIGHT', right, 'TOPRIGHT', 0, -20 - (i - 1) * TC.ROW_H)
        row:RegisterForClicks('LeftButtonUp')
        local zebra = row:CreateTexture(nil, 'BACKGROUND')
        zebra:SetAllPoints()
        zebra:SetColorTexture(1, 1, 1, 0.025)
        local hl = row:CreateTexture(nil, 'BORDER')
        hl:SetAllPoints()
        hl:SetColorTexture(L.LIT.bg[1], L.LIT.bg[2], L.LIT.bg[3], 0.30)
        hl:Hide()
        local line = row:CreateTexture(nil, 'ARTWORK')
        line:SetHeight(1)
        line:SetPoint('BOTTOMLEFT', 0, 1)
        line:SetPoint('BOTTOMRIGHT', 0, 1)
        line:SetColorTexture(1, 0.82, 0, 0.22)
        local icon = row:CreateTexture(nil, 'ARTWORK')
        icon:SetSize(16, 16)
        icon:SetPoint('LEFT', 6, 0)
        if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        local label = L.words(row, 12, L.WHITE)
        label:SetPoint('LEFT', 28, 0)
        label:SetPoint('RIGHT', row, 'RIGHT', -(x + 6), 0)
        local cols, cx = {}, 0
        for j = #TC.COLS, 1, -1 do
            local t = L.words(row, 11, L.SOFT, 'RIGHT')
            t:SetPoint('RIGHT', row, 'RIGHT', -cx - 4, 0)
            t:SetWidth(TC.COLS[j].w - 8)
            cols[j] = t
            cx = cx + TC.COLS[j].w
        end
        local w = {row = row, zebra = zebra, hl = hl, line = line, icon = icon, label = label, cols = cols}
        row:SetScript('OnEnter', function(self) if w.l and w.l.kind == 'row' then w.hl:Show(); TC.tip(self, w.l.r) end end)
        row:SetScript('OnLeave', function() w.hl:Hide(); if GameTooltip then GameTooltip:Hide() end end)
        row:SetScript('OnClick', function() if w.l and w.l.kind == 'row' then TC.click(w.l.r) end end)
        W.rows[i] = w
        row:Hide()
    end
    W.empty = L.words(right, 12, L.SOFT)
    W.empty:SetPoint('TOPLEFT', 26, -28)
    W.empty:SetText(TC.EMPTY)
    W.empty:Hide()

    -- The footer: how to use it, and what the numbers are.
    W.foot = L.words(f, 11, L.GREY)
    W.foot:SetPoint('BOTTOMLEFT', 4, 6)
    W.foot:SetPoint('BOTTOMRIGHT', -4, 6)
    W.foot:SetText('Hover: the item  ·  Alt-click: point the arrow at its vendor  ·  Prices as each vendor showed them; ' ..
        'standing guessed from the price tiers')
    f:SetScript('OnShow', function() TC.refresh() end)
    return f
end

function TC.pick(craft)
    if S.craft ~= craft then S.offset = 0 end
    S.craft = craft
    TC.refresh()
end

function TC.scroll(d)
    S.offset = math.max(0, (S.offset or 0) + (d or 0))
    TC.refresh()
end

-- The game's own tooltip of the item, and under it its price, its vendor, what it makes and who knows it.
function TC.tip(owner, r)
    local tip = GameTooltip
    if not (tip and r) then return end
    local L = look()
    tip:SetOwner(owner, 'ANCHOR_RIGHT')
    local ok = r.id and pcall(tip.SetHyperlink, tip, 'item:' .. r.id)
    if ok and (tip.NumLines and tip:NumLines() or 0) > 0 then tip:AddLine(' ')
    else tip:AddLine(tostring(r.name or U.itemName(r.id)), 1, 1, 1) end
    tip:AddLine(string.format("%d Merchant's Favor at %s", r.favor, tostring(r.vendor or 'its vendor')), L.GOLD[1], L.GOLD[2], L.GOLD[3])
    if r.standing then
        tip:AddLine('Asks ' .. TC.standingText(r) .. ' standing (guessed from its price)', L.SOFT[1], L.SOFT[2], L.SOFT[3], true)
    end
    if r.productName then tip:AddLine('Makes ' .. r.productName, L.SOFT[1], L.SOFT[2], L.SOFT[3], true) end
    local who = TC.who(r)
    if who ~= '' then tip:AddLine(who, L.SOFT[1], L.SOFT[2], L.SOFT[3], true) end
    local status = TC.status(r)
    tip:AddLine(short(me()) .. ': ' .. status, L.SOFT[1], L.SOFT[2], L.SOFT[3], true)
    tip:Show()
end

-- Alt-click points the arrow at its vendor (UI-38); Shift-click links it in chat, as the game's lists do.
function TC.click(r)
    if IsAltKeyDown and IsAltKeyDown() then
        if r.place and NS.Arrow and NS.Arrow.pin then
            pcall(NS.Arrow.pin, r.place, r.vendor, true)
            G.say(string.format("%s: %s sells it for %d Merchant's Favor.", tostring(r.name or U.itemName(r.id)),
                tostring(r.vendor), r.favor))
        end
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() and HandleModifiedItemClick and r.id then
        local _, link = G.call('C_Item.GetItemInfo', r.id)
        if link then pcall(HandleModifiedItemClick, link) end
    end
end

-- Drawn only while it can be seen (IsVisible follows the parents; the mock client has only IsShown).
local function visible(f)
    if not f then return false end
    if f.IsVisible then
        local v = f:IsVisible()
        if v ~= nil then return v and true or false end
    end
    return f:IsShown() and true or false
end
TC.visible = function() return visible(W.frame) end

function TC.refresh()
    if not visible(W.frame) then return end
    S.dirty = false
    local L = look()
    local d = TC.data()
    TC.ask(d.missing)
    local craft = TC.craft(d)
    S.shown = craft
    W.favor:SetText(TC.headerText())
    if W.ad then if craft == 'Enchanting' then W.ad:Show() else W.ad:Hide() end end
    for _, c in ipairs(TC.ORDER) do
        local w = W.crafts[c]
        local n = d.counts[c] or 0
        L.lit(w.b, c == craft)
        w.count:SetText(n > 0 and tostring(n) or '')
        L.tint(w.label, c == craft and L.LIT.text or (n > 0 and L.PLAIN.text or L.GREY))
        L.tint(w.count, c == craft and L.LIT.text or L.SOFT)
    end
    local all = TC.lines(d, craft)
    S.offset = math.min(S.offset or 0, math.max(0, #all - TC.MAX_ROWS))
    W.shown = {}
    for i, w in ipairs(W.rows) do
        local l = all[i + S.offset]
        w.l = l
        W.shown[i] = l
        if not l then
            w.row:Hide()
        elseif l.kind == 'head' then
            w.zebra:Hide(); w.line:Show(); w.icon:Hide(); w.hl:Hide()
            w.label:ClearAllPoints()
            w.label:SetPoint('LEFT', 4, 0)
            w.label:SetPoint('RIGHT', w.row, 'RIGHT', -(W.colsW + 6), 0)
            w.label:SetText(l.text .. '  (' .. l.count .. ')')
            L.tint(w.label, L.GOLD)
            for _, t in ipairs(w.cols) do t:SetText('') end
            w.row:Show()
        else
            local r = l.r
            w.line:Hide(); w.icon:Show()
            if (i + S.offset) % 2 == 0 then w.zebra:Show() else w.zebra:Hide() end
            w.icon:SetTexture(r.icon or TC.QUESTION)
            w.label:ClearAllPoints()
            w.label:SetPoint('LEFT', 28, 0)
            w.label:SetPoint('RIGHT', w.row, 'RIGHT', -(W.colsW + 6), 0)
            w.label:SetText(l.text)
            local known = r.knownBy and r.knownBy[me()]
            L.tint(w.label, (r.name and not known) and (L.QUALITY[r.quality or 1] or L.WHITE) or L.GREY)
            w.cols[1]:SetText(l.standing); L.tint(w.cols[1], L.SOFT)
            w.cols[2]:SetText(l.who); L.tint(w.cols[2], tone(l.whoTone))
            w.cols[3]:SetText(l.gold or ''); L.tint(w.cols[3], tone(l.goldTone or 'grey'))
            w.cols[4]:SetText(l.status); L.tint(w.cols[4], tone(l.tone))
            w.cols[5]:SetText(l.favor); L.tint(w.cols[5], l.tone == 'good' and tone('good') or L.GOLD)
            w.row:Show()
        end
    end
    if #d.rows == 0 then W.empty:Show() else W.empty:Hide() end
end

-- A fact the page shows changed: drawn again at the window's next tick (names come in batches).
TC.WATCH = {favorCost = true, favor = true, recipes = true, iteminfo = true, vendor = true, skills = true}
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind) if TC.WATCH[kind] then S.dirty = true end end)
end)
function TC.tick() if S.dirty then TC.refresh() end end

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'corners', title = 'Three Corners', order = 2.5,
    build = function(parent) return TC.build(parent) end,
    refresh = function() TC.refresh() end,
    tick = function() TC.tick() end})

-- /af corners opens it.
NS.UI = NS.UI or {}
NS.UI.commands = NS.UI.commands or {}
NS.UI.commands.corners = function() if NS.Window then NS.Window.show('corners') end end
