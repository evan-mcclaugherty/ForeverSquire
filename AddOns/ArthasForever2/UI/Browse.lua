-- Browse: the big window's first page (UI-28: the auction house's searchable usual prices and the
-- vendors in one list), like the game's Browse Auctions window in our own look. A category tree on the
-- left with a Places section under it (places, trainers and vendors by kind, the full list with
-- distances, a click pins; UI-32: the trainer picker by profession); a search box; a Filter dropdown
-- (level range, usable only, rarity, Auction house and Vendors); columns Price, Name, Level and Sells,
-- a click on a header sorting and again reversing. One row per item: the price is the cheaper of the
-- house's usual (DATA-03) and a vendor's, tagged; prices line up in their column, counts are short
-- (UI-30). A click shows its details: the usual and today's cheapest, who holds it, the plan's
-- sentence (UI-05) and its vendors nearest first, a click pinning one. Alt-click pins its nearest
-- vendor, else the nearest house (UI-38).
-- The items come from Data/Items.lua (VMaNGOS, read once, when first needed), the client's item cache
-- (Forever's own items: the iteminfo facts and the game's answers) and the house's feed.
local _, NS = ...
local G, U = NS.Game, NS.U
local B = {}
NS.Browse = B

B.ROWS, B.ROW_H = 15, 18
B.MENU_ROWS, B.MENU_H, B.MENU_W = 27, 16, 196
B.DEBOUNCE = 0.25           -- seconds of quiet typing before the list follows (Q-UI-07)
B.DETAIL_VENDORS = 5
B.ASK_BATCH = 20            -- unknown items asked of the client a second (as the readers ask for crates)
B.DAY = 24 * 60 * 60

---------------------------------------------------------------------------------------------------
-- The state: what he picked. Kept here, never on a frame (Q-UI-03).

local S = {
    node = nil, mode = 'items', placeKind = nil, placeArg = nil,
    text = '', minLevel = nil, maxLevel = nil, usable = false,
    rarity = {[0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true},
    ah = true, vendors = true, sort = 'price', desc = false, offset = 0, menuOffset = 0,
    selected = nil, results = nil, sig = nil, places = nil, expanded = {},
}
B.state = S
local W = {rows = {}, menu = {}, vendorLines = {}, detail = {}}
B.widgets = W

---------------------------------------------------------------------------------------------------
-- The item list (Data/Items.lua), read once into columns: a few tables of numbers and names, not a
-- table an item (memory, and no garbage when a list is filtered).

local IT = {n = 0, loaded = false}
B.items = IT

function B.loadItems()
    if IT.loaded then return IT end
    IT.loaded = true
    IT.id, IT.q, IT.ilvl, IT.req, IT.cls, IT.sub, IT.equip, IT.sell, IT.bound, IT.name, IT.lname, IT.at =
        {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
    local d = NS.ItemData
    local slots = d and d.SLOTS or {}
    local n = 0
    if d and type(d.rows) == 'string' then
        for id, q, il, rq, c, sb, inv, sell, fl, name in d.rows:gmatch('(%d+);(%d+);(%d+);(%d+);(%d+);(%d+);(%d+);(%d+);(%d+);([^\n]+)') do
            n = n + 1
            local i = tonumber(id)
            IT.id[n], IT.q[n], IT.ilvl[n], IT.req[n] = i, tonumber(q), tonumber(il), tonumber(rq)
            IT.cls[n], IT.sub[n], IT.equip[n], IT.sell[n] = tonumber(c), tonumber(sb), slots[tonumber(inv)] or false, tonumber(sell)
            IT.bound[n] = fl == '1'
            IT.name[n], IT.lname[n] = name, name:lower()
            IT.at[i] = n
        end
    end
    IT.n, IT.base = n, n
    return IT
end

-- An item's kind from the item list (the finder asks for vendors' stock it has no live info for).
function B.itemKind(id)
    B.loadItems()
    local i = IT.at[tonumber(id) or -1]
    if i then return IT.cls[i], IT.sub[i] end
end

-- The game's own kind of an item (Q-ITEM-01: C_Item first): its class, subclass and slot from the
-- client's item table, without loading the item. nil when the client has no answer.
local instant
local function gameKind(id)
    instant = instant or (C_Item and C_Item.GetItemInfoInstant) or false
    if not instant then return nil end
    local ok, iid, _, _, equip, _, cls, sub = pcall(instant, id)
    if ok and iid and cls then return cls, sub, equip ~= '' and equip or false end
end

-- Items the client teaches us (Forever's own ids past VMaNGOS's, or anything missing): from the
-- iteminfo facts, else asked of the client and kept for the session only (Q-ITEM-02: never a
-- placeholder stored).
local asked, known = {}, {}
B.known = known

local function addItem(id, info)
    local i = IT.at[id]
    if not i then
        IT.n = IT.n + 1
        i = IT.n
        IT.id[i], IT.at[id] = id, i
    end
    IT.name[i] = info.name
    IT.lname[i] = tostring(info.name or ''):lower()
    IT.q[i], IT.ilvl[i], IT.req[i] = info.quality or IT.q[i] or 1, info.ilvl or IT.ilvl[i] or 0, info.req or IT.req[i] or 0
    if info.class then IT.cls[i], IT.sub[i] = info.class, info.sub or 0 end
    if info.equip ~= nil then IT.equip[i] = info.equip or false end
    IT.equip[i] = IT.equip[i] or false
    IT.sell[i] = info.sell or IT.sell[i] or 0
    if info.bind ~= nil then IT.bound[i] = info.bind == 1 or info.bind == 4 end
    IT.bound[i] = IT.bound[i] or false
    return i
end

-- Ask the client about an item; one it has not cached is asked for (unless `peek`), and joins the list
-- when its answer comes.
function B.ask(id, peek)
    if known[id] or asked[id] then return end
    local name, _, q, ilvl, req, _, _, _, equip, _, sell, cls, sub, bind = nil
    if C_Item and C_Item.GetItemInfo then
        local ok, a, _, c, d, e, _, _, _, i, _, k, l, m, n2 = pcall(C_Item.GetItemInfo, id)
        if ok then name, q, ilvl, req, equip, sell, cls, sub, bind = a, c, d, e, i, k, l, m, n2 end
    end
    if name then
        known[id] = {name = name, quality = q, ilvl = ilvl, req = req, equip = equip ~= '' and equip or false,
            sell = sell, class = cls, sub = sub, bind = bind}
        if IT.loaded then addItem(id, known[id]) end
        return true
    end
    if peek then return false end
    asked[id] = true
    G.call('C_Item.RequestLoadItemDataByID', id)
end

G.on('GET_ITEM_INFO_RECEIVED', function(_, id)
    id = tonumber(id)
    if id and asked[id] then
        asked[id] = nil
        if B.ask(id) then S.sig = nil end              -- Q-ITEM-03: only the ids asked here
    end
end)

-- The whole list: the item list, the live facts over it, and the feed's items it lacks.
local universeRev
function B.universe()
    B.loadItems()
    local s = NS.store
    local rev = s and s:kindRev('iteminfo') or 0
    if IT.ready and universeRev == rev then return IT end
    if not IT.ready then
        -- The game's own kinds over the item list's (it files Linen Cloth under Cloth, 1.12 did not).
        for i = 1, IT.base do
            local cls, sub, equip = gameKind(IT.id[i])
            if cls then IT.cls[i], IT.sub[i] = cls, sub or 0; if equip ~= nil then IT.equip[i] = equip end end
        end
        -- The feed's items: a roll key ("727:12759") counts for its item.
        local feed = s and s.refs and s.refs.prices and s.refs.prices.data or {}
        IT.feedIds = {}
        for key in pairs(feed) do
            local id = U.itemId(key)
            if id then IT.feedIds[id] = true end
        end
        -- and the items the house has checked (DATA-02: its answers are prices too)
        local market = G.market and G.market()
        for rk in pairs(s and s.db.facts.houseCheck or {}) do
            local m, key = tostring(rk):match('^(.*)|([^|]+)$')
            local id = m == market and U.itemId(key)
            if id then IT.feedIds[id] = true end
        end
        -- the client's cached answers now; the rest are asked a few a second (B.askAll)
        for id in pairs(IT.feedIds) do
            if not IT.at[id] then
                if known[id] then addItem(id, known[id]) else B.ask(id, true) end
            end
        end
        IT.ready = true
    end
    for key, rec in pairs(s and s.db.facts.iteminfo or {}) do
        local id = tonumber(key)
        local v = rec.v
        if id and type(v) == 'table' and v.name then
            local i = IT.at[id]
            if not i or i > IT.base or not IT.seen then addItem(id, v) end
        end
    end
    IT.seen = true
    universeRev = rev
    return IT
end

---------------------------------------------------------------------------------------------------
-- Prices: the house's usual (DATA-03: the 7-day low, else the reference) and a vendor's.

local function feed() local s = NS.store; return s and s.refs and s.refs.prices and s.refs.prices.data or {} end

-- {usual, perDay} from the feed for an item id (a plain key, else its cheapest roll).
local rollUsual
function B.house(id)
    local p = feed()[tostring(id)]
    local function usual(r) local v = r and (r.low7 or r.ref); return v and v > 0 and v or nil end
    local function perDay(r) return r and r.v and r.v >= 0 and (r.v / 100 * 24) or nil end
    if p then return usual(p), perDay(p) end
    if not rollUsual then
        rollUsual = {}
        for key, r in pairs(feed()) do
            local i = U.itemId(key)
            local v = usual(r)
            if i and v and tostring(i) ~= key and (not rollUsual[i] or v < rollUsual[i][1]) then rollUsual[i] = {v, perDay(r)} end
        end
    end
    local r = rollUsual[id]
    if r then return r[1], r[2] end
    return nil, nil
end

-- His continent, nil when unknown (in an instance, Q-MAP-01).
local function myContinent()
    local p = NS.Pos and NS.Pos.read()
    return p and p.continent
end

-- Whether a guide vendor of the item stands on his continent (DATA-12: a guide vendor's price counts
-- only there). Asked once per item and continent.
local continentOk = {}
local function guideHere(id, cont)
    if cont == nil then return true end
    local key = id .. ':' .. tostring(cont)
    if continentOk[key] ~= nil then return continentOk[key] end
    local s = NS.store
    local list = s and s.refs and s.refs['guide.sells'] and s.refs['guide.sells'].data[id]
    local ok = false
    for _, seller in ipairs(list or {}) do
        local p = NS.Find and NS.Find.locate(seller.place) or seller.place
        if p and (p.continent == nil or p.continent == cont) then ok = true; break end
    end
    continentOk[key] = ok
    return ok
end

-- The cheapest price a vendor asks for one: a live capture (any he met), else the guide's on his
-- continent (DATA-12). Unlimited stock first. Returns the price and whether it was seen live.
function B.vendor(id)
    local s = NS.store
    if not s then return nil end
    local key = tostring(id)
    local best, bestLimited
    for _, npc in ipairs(s:get('sells', key) or {}) do
        local v = s:get('vendor', npc)
        local it = v and v.items and v.items[key]
        if it and not it.favor and it.price and it.price > 0 then
            if it.limited then bestLimited = math.min(bestLimited or it.price, it.price)
            else best = math.min(best or it.price, it.price) end
        end
    end
    if best or bestLimited then return best or bestLimited, true end
    local g = NS.GuideData and NS.GuideData.prices and NS.GuideData.prices[id]
    if g and g[1] and g[1] > 0 then
        local list = s.refs and s.refs['guide.sells'] and s.refs['guide.sells'].data[id]
        if list and #list > 0 and guideHere(id, myContinent()) then
            return math.floor(g[1] / math.max(1, g[2] or 1)), false
        end
    end
    return nil
end

-- The row's price, its tag and how fast it sells: the cheaper of the house's usual and a vendor's.
function B.priceOf(i)
    local id = IT.id[i]
    local house, perDay = nil, nil
    if not IT.bound[i] then house, perDay = B.house(id) end
    local vendor = B.vendor(id)
    if house and vendor then return math.min(house, vendor), 'Both', perDay, house, vendor end
    if vendor then return vendor, 'Vendor', perDay, house, vendor end
    if house then return house, 'AH', perDay, house, vendor end
    return nil, nil, perDay, house, vendor
end

---------------------------------------------------------------------------------------------------
-- The category tree: the live client's classes (Weapons 2, Armor 4, Containers 1, Consumables 0, Trade
-- Goods 7, Projectile 6, Quiver 11, Recipe 9, Reagent 5, Miscellaneous 15).

local function slotsOf(...) local t = {}; for _, v in ipairs({...}) do t[v] = true end; return t end
local SLOT = {
    Head = slotsOf('INVTYPE_HEAD'), Shoulder = slotsOf('INVTYPE_SHOULDER'), Chest = slotsOf('INVTYPE_CHEST', 'INVTYPE_ROBE'),
    Wrist = slotsOf('INVTYPE_WRIST'), Hands = slotsOf('INVTYPE_HAND'), Waist = slotsOf('INVTYPE_WAIST'),
    Legs = slotsOf('INVTYPE_LEGS'), Feet = slotsOf('INVTYPE_FEET'), Back = slotsOf('INVTYPE_CLOAK'),
    Neck = slotsOf('INVTYPE_NECK'), Finger = slotsOf('INVTYPE_FINGER'), Trinket = slotsOf('INVTYPE_TRINKET'),
    ['Held In Off-hand'] = slotsOf('INVTYPE_HOLDABLE'), Shirt = slotsOf('INVTYPE_BODY'), Tabard = slotsOf('INVTYPE_TABARD'),
}
local ARMOR_SLOTS = {'Head', 'Shoulder', 'Chest', 'Wrist', 'Hands', 'Waist', 'Legs', 'Feet'}

local function node(text, cls, sub, children, slots)
    return {text = text, cls = cls, sub = sub, children = children, slots = slots}
end
local function subs(cls, list)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = node(e[1], cls, e[2]) end
    return out
end
local function armorType(text, sub, extra)
    local kids = {}
    for _, s in ipairs(ARMOR_SLOTS) do kids[#kids + 1] = node(s, 4, sub, nil, SLOT[s]) end
    for _, s in ipairs(extra or {}) do kids[#kids + 1] = node(s, 4, sub, nil, SLOT[s]) end
    return node(text, 4, sub, kids)
end

B.TREE = {
    node('Weapons', 2, nil, subs(2, {{'One-Handed Axes', 0}, {'Two-Handed Axes', 1}, {'Bows', 2}, {'Guns', 3},
        {'One-Handed Maces', 4}, {'Two-Handed Maces', 5}, {'Polearms', 6}, {'One-Handed Swords', 7}, {'Two-Handed Swords', 8},
        {'Staves', 10}, {'Fist Weapons', 13}, {'Miscellaneous', 14}, {'Daggers', 15}, {'Thrown', 16}, {'Crossbows', 18},
        {'Wands', 19}, {'Fishing Poles', 20}})),
    node('Armor', 4, nil, {
        node('Miscellaneous', 4, 0, {node('Neck', 4, 0, nil, SLOT.Neck), node('Finger', 4, 0, nil, SLOT.Finger),
            node('Trinket', 4, 0, nil, SLOT.Trinket), node('Held In Off-hand', 4, 0, nil, SLOT['Held In Off-hand']),
            node('Shirt', 4, 0, nil, SLOT.Shirt), node('Tabard', 4, 0, nil, SLOT.Tabard)}),
        armorType('Cloth', 1, {'Back'}), armorType('Leather', 2), armorType('Mail', 3), armorType('Plate', 4),
        node('Shields', 4, 6), node('Librams', 4, 7), node('Idols', 4, 8), node('Totems', 4, 9)}),
    node('Containers', 1, nil, subs(1, {{'Bag', 0}, {'Soul Bag', 1}, {'Herb Bag', 2}, {'Enchanting Bag', 3},
        {'Engineering Bag', 4}})),
    node('Consumables', 0, nil, subs(0, {{'Food & Drink', 5}, {'Potion', 1}, {'Elixir', 2}, {'Flask', 3}, {'Scroll', 4},
        {'Item Enhancement', 6}, {'Bandage', 7}, {'Other', 8}})),
    node('Trade Goods', 7, nil, subs(7, {{'Cloth', 5}, {'Leather', 6}, {'Metal & Stone', 7}, {'Cooking', 8}, {'Herb', 9},
        {'Elemental', 10}, {'Enchanting', 12}, {'Parts', 1}, {'Explosives', 2}, {'Devices', 3}, {'Other', 11}})),
    node('Ammo', 6, nil, subs(6, {{'Arrows', 2}, {'Bullets', 3}})),
    node('Quivers', 11, nil, subs(11, {{'Quiver', 2}, {'Ammo Pouch', 3}})),
    node('Recipes', 9, nil, subs(9, {{'Book', 0}, {'Leatherworking', 1}, {'Tailoring', 2}, {'Engineering', 3},
        {'Blacksmithing', 4}, {'Cooking', 5}, {'Alchemy', 6}, {'First Aid', 7}, {'Enchanting', 8}, {'Fishing', 9}})),
    node('Reagents', 5, nil),
    node('Miscellaneous', 15, nil),
}
-- "Other" in Consumables and Trade Goods takes the old catch-all subclass 0 too.
B.TREE[4].children[8].alsoSub = 0
B.TREE[5].children[11].alsoSub = 0

-- Keys: the path of indices ("2.4.1"), so a pick survives a redraw.
local function keyTree(list, prefix)
    for i, n in ipairs(list) do
        n.key = prefix .. i
        if n.children then keyTree(n.children, n.key .. '.') end
    end
end
keyTree(B.TREE, '')

-- The Places section (UI-32: a trainer picker by profession; a click pins): the finder's kinds.
function B.placesTree(class)
    local F = NS.Find
    if not F then return {} end
    local places, trainers, vendors = {}, {}, {}
    for _, e in ipairs(F.PLACES) do places[#places + 1] = {text = e.title, place = e.key, key = 'p:' .. e.key} end
    for _, e in ipairs(F.TRAINERS) do
        if F.forClass(e, class) then
            if e.pick then
                local profs = {}
                for _, p in ipairs(F.PROFESSIONS) do profs[#profs + 1] = {text = p, place = 'profession', arg = p, key = 'p:prof:' .. p} end
                trainers[#trainers + 1] = {text = 'Profession trainers', key = 'p:profs', children = profs}
            else
                trainers[#trainers + 1] = {text = e.title, place = e.key, key = 'p:' .. e.key}
            end
        end
    end
    for _, e in ipairs(F.VENDORS) do
        if F.forClass(e, class) then vendors[#vendors + 1] = {text = e.title, place = e.key, key = 'p:v:' .. e.key} end
    end
    return {
        {text = 'Places', key = 'p:places', children = places, head = true},
        {text = 'Trainers', key = 'p:trainers', children = trainers, head = true},
        {text = 'Vendors', key = 'p:vendors', children = vendors, head = true},
    }
end

-- The lines of the left menu as it stands: {node, depth}.
function B.menuLines()
    local out = {}
    local function walk(list, depth)
        for _, n in ipairs(list) do
            out[#out + 1] = {node = n, depth = depth}
            if n.children and S.expanded[n.key] then walk(n.children, depth + 1) end
        end
    end
    walk(B.TREE, 0)
    out[#out + 1] = {node = {text = 'Places', key = 'places-head', label = true}, depth = 0}
    walk(B.placesTree(select(2, G.call('UnitClass', 'player'))), 0)
    return out
end

local function findNode(key, list)
    for _, n in ipairs(list or B.TREE) do
        if n.key == key then return n end
        local c = n.children and findNode(key, n.children)
        if c then return c end
    end
end

---------------------------------------------------------------------------------------------------
-- The query: the item list's indices that pass the filters, sorted.

local function myClassLevel()
    local _, class = G.call('UnitClass', 'player')
    return class, G.call('UnitLevel', 'player') or 1
end

-- Usable only: the character playing can wear it (GEAR-05's canWear: its armor and its weapons).
function B.usable(i, class, level)
    local cls = IT.cls[i]
    if cls ~= 2 and cls ~= 4 then return true end
    local Gear = NS.Gear
    if not (Gear and Gear.canWear) then return true end
    return Gear.canWear(class, level, {class = cls, sub = IT.sub[i], equip = IT.equip[i] or nil})
end

local function inNode(i, n)
    if not n then return true end
    if n.cls ~= nil and IT.cls[i] ~= n.cls then return false end
    if n.sub ~= nil and IT.sub[i] ~= n.sub and not (n.alsoSub ~= nil and IT.sub[i] == n.alsoSub) then return false end
    if n.slots and not n.slots[IT.equip[i] or ''] then return false end
    return true
end

function B.signature()
    local s = NS.store
    local r = {}
    for q = 0, 5 do r[#r + 1] = S.rarity[q] and '1' or '0' end
    return table.concat({tostring(S.node), S.text:lower(), tostring(S.minLevel), tostring(S.maxLevel), tostring(S.usable),
        table.concat(r), tostring(S.ah), tostring(S.vendors), S.sort, tostring(S.desc), tostring(IT.n),
        s and s:kindRev('sells') or 0, s and s:kindRev('vendor') or 0, tostring(myContinent())}, '|')
end

-- Run the filters and the sort; cached until something it reads changes (Q-UI-07).
function B.query(force)
    B.universe()
    local sig = B.signature()
    if S.results and S.sig == sig and not force then return S.results end
    local n = S.node and findNode(S.node) or nil
    local needle = S.text ~= '' and S.text:lower() or nil
    local class, level = myClassLevel()
    local out, price, tag, day = {}, {}, {}, {}
    for i = 1, IT.n do
        local ok = IT.name[i] ~= nil and S.rarity[IT.q[i] or 1] and inNode(i, n)
        if ok and needle then ok = IT.lname[i]:find(needle, 1, true) ~= nil end
        if ok and S.minLevel then ok = (IT.req[i] or 0) >= S.minLevel end
        if ok and S.maxLevel then ok = (IT.req[i] or 0) <= S.maxLevel end
        if ok and S.usable then ok = B.usable(i, class, level) end
        if ok then
            local p, t, d, _, vendor = B.priceOf(i)
            -- Auction house: what the house can hold (never a bound item); Vendors: what a vendor sells.
            ok = (S.ah and not IT.bound[i]) or (S.vendors and vendor ~= nil)
            if ok then out[#out + 1] = i; price[i], tag[i], day[i] = p or false, t or false, d or false end
        end
    end
    local key, desc = S.sort, S.desc
    local function less(a, b)
        local x, y
        if key == 'name' then x, y = IT.lname[a], IT.lname[b]
        elseif key == 'level' then x, y = IT.req[a] or 0, IT.req[b] or 0
        elseif key == 'sells' then x, y = day[a] or nil, day[b] or nil
        else x, y = price[a] or nil, price[b] or nil end
        if x == nil and y ~= nil then return false end           -- unknown last, either way round
        if y == nil and x ~= nil then return true end
        if x ~= nil and x ~= y then if desc then return x > y end return x < y end
        if IT.lname[a] ~= IT.lname[b] then return IT.lname[a] < IT.lname[b] end
        return IT.id[a] < IT.id[b]
    end
    table.sort(out, less)
    S.results, S.sig = {list = out, price = price, tag = tag, day = day}, sig
    S.offset = math.min(S.offset, math.max(0, #out - B.ROWS))
    return S.results
end

-- A row's columns as text: price (with its tag), name, level, sells.
function B.rowText(i)
    local r = S.results
    local p = r and r.price[i] or nil
    local priceText = p and U.money(p) or '-'
    -- under a copper each (ammo, 11-16: Heavy Shot read 0c): the price of 100
    if p and p > 0 and p < 1 then priceText = U.money(p * 100) .. '/100' end
    local d = r and r.day[i] or nil
    local req = IT.req[i] or 0
    return priceText, (r and r.tag[i]) or '', IT.name[i] or ('item ' .. tostring(IT.id[i])),
        req > 0 and tostring(req) or '1', d and (NS.Look.short(d) .. '/day') or ''
end

---------------------------------------------------------------------------------------------------
-- An item's details.

local function holdersText(key)
    local Tip = NS.Tip
    local out = {}
    for _, x in ipairs(Tip and Tip.holders and Tip.holders(key) or {}) do
        local parts = {}
        for _, place in ipairs({'bags', 'bank', 'mail'}) do
            if (x[place] or 0) > 0 then parts[#parts + 1] = x[place] .. ' ' .. place end
        end
        out[#out + 1] = NS.Planner.short(x.char) .. ' ' .. table.concat(parts, ', ')
    end
    return out
end

-- Its vendors, nearest first: live captures, then the guide (DATA-09), the guide's spots corrected
-- (DATA-11). {name, place, dist, price, favor, src, text}.
function B.sellers(id)
    local s, F = NS.store, NS.Find
    local key, out, seen = tostring(id), {}, {}
    if not s then return out end
    for _, npc in ipairs(s:get('sells', key) or {}) do
        local v = s:get('vendor', npc)
        local it = v and v.items and v.items[key]
        if it and v.place then
            seen[npc] = true
            out[#out + 1] = {npc = npc, name = v.name, place = v.place, price = it.price, favor = it.favor, limited = it.limited, src = 'live'}
        end
    end
    local g = s.refs and s.refs['guide.sells'] and s.refs['guide.sells'].data[id]
    local gp = NS.GuideData and NS.GuideData.prices and NS.GuideData.prices[id]
    for _, sl in ipairs(g or {}) do
        if not seen[sl.npc] then
            local place = F and F.npcPlace(sl.npc) or sl.place
            if place then
                out[#out + 1] = {npc = sl.npc, name = sl.name, place = place, limited = sl.limited, src = 'guide',
                    price = gp and math.floor(gp[1] / math.max(1, gp[2] or 1)) or nil}
            end
        end
    end
    local here = NS.Pos and NS.Pos.read() or {}
    for _, v in ipairs(out) do
        v.place = F and F.locate(v.place) or v.place
        v.dist = NS.Pos and NS.Pos.distance(here, v.place)
        v.far = v.dist == nil and v.place and v.place.wx ~= nil and here.wx ~= nil or nil
    end
    table.sort(out, function(a, b)
        if (a.dist ~= nil) ~= (b.dist ~= nil) then return a.dist ~= nil end
        if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return out
end

local function ago(sec)
    if sec < 90 then return 'just now' end
    if sec < 90 * 60 then return math.floor(sec / 60 + 0.5) .. ' min ago' end
    return math.floor(sec / 3600 + 0.5) .. ' h ago'
end

-- {lines = {{text, color}}, vendors = {...}} for an item id.
function B.details(id)
    local L = NS.Look
    local out = {}
    local function add(text, color) out[#out + 1] = {text = text, color = color or L.WHITE} end
    B.universe()
    local i = IT.at[id]
    local key = tostring(id)
    local name = i and IT.name[i] or ('item ' .. key)
    add(name, L.QUALITY[i and IT.q[i] or 1] or L.WHITE)
    -- The house: the usual (DATA-03) and today's cheapest (its own check, DATA-02).
    local usual, perDay = B.house(id)
    if i and IT.bound[i] then add('The house cannot take it (bound)', L.GREY)
    elseif usual then
        add('Usual at the house: ' .. U.money(usual) .. (perDay and ('  (sells ' .. L.short(perDay) .. ' a day)') or ''), L.SOFT)
    else add('No house price yet', L.GREY) end
    local s = NS.store
    local market = G.market and G.market()
    local check = s and market and s:get('houseCheck', market .. '|' .. key)
    if check and check.at and (s:now() - check.at) <= B.DAY then
        add('Today\'s cheapest: ' .. (check.low and U.money(check.low) or 'none listed') .. ', checked ' .. ago(s:now() - check.at), L.SOFT)
    elseif not (i and IT.bound[i]) then
        add('Not checked at the house today', L.GREY)
    end
    local vendor, live = B.vendor(id)
    if vendor then add('A vendor sells it for ' .. U.money(vendor) .. (live and '' or ' (the guide\'s price)'), L.SOFT) end
    local pays = i and IT.sell[i] or 0
    if pays > 0 then add('A vendor pays ' .. U.money(pays), L.SOFT) end
    -- Who holds it (every character).
    local held = holdersText(key)
    add(#held > 0 and ('Held: ' .. table.concat(held, '; ')) or 'Nobody holds it', #held > 0 and L.SOFT or L.GREY)
    -- The plan's sentence, the tooltip's own (UI-05), and what the plans still want of it.
    if NS.Tip and NS.Tip.itemLines then
        local ok, lines = pcall(NS.Tip.itemLines, key, 1)
        for _, l in ipairs(ok and lines or {}) do
            local t = tostring(l.text or '')
            if t:find('^Plan:') or t:find('^Needs:') or t:find('^Soulbound') then add(t, l.color) end
        end
    end
    return {lines = out, vendors = B.sellers(id)}
end

function B.vendorText(v)
    local F = NS.Find
    local where = v.dist and F and F.distanceText(v) or (v.far and 'Across the sea') or (v.place and v.place.zone) or ''
    local price = v.favor and "Merchant's Favor" or (v.price and U.money(v.price)) or ''
    return string.format('%s  %s  %s', tostring(v.name or '?'), where, price)
end

-- A click on a vendor pins it (the arrow and the map pin, his own pin: UI-25).
function B.pinVendor(v)
    if not v then return end
    local text
    if NS.Find then text = NS.Find.pin({name = v.name, place = v.place, dist = v.dist, far = v.far, npc = v.npc}) end
    if text and NS.Companion and NS.Companion.say then NS.Companion.say(text) end
    B.say(text)
    return text
end

---------------------------------------------------------------------------------------------------
-- Picking.

function B.selectNode(key)
    local n = findNode(key)
    if not n then
        -- a Places line
        local function walk(list)
            for _, m in ipairs(list) do
                if m.key == key then return m end
                local c = m.children and walk(m.children)
                if c then return c end
            end
        end
        n = walk(B.placesTree(select(2, G.call('UnitClass', 'player'))))
    end
    if not n then return end
    if n.children then S.expanded[n.key] = not S.expanded[n.key] or nil end
    if n.place then
        S.mode, S.placeKind, S.placeArg, S.node = 'places', n.place, n.arg, n.key
        S.places, S.offset = nil, 0
    elseif n.cls ~= nil then
        -- a category; a second click on a picked leaf drops it (every item again)
        S.mode, S.node = 'items', (S.node == n.key and not n.children) and nil or n.key
        S.offset = 0
    end
    B.draw()
end

function B.setText(text)
    S.text = tostring(text or '')
    S.mode = 'items'
    S.offset = 0
end

function B.sortBy(key)
    if S.mode == 'places' then return end                   -- places stay nearest first
    if S.sort == key then S.desc = not S.desc else S.sort, S.desc = key, false end
    B.draw()
end

function B.selectItem(id)
    S.selected = id
    S.detailPlan = nil
    B.drawDetails()
end

-- Alt-click (UI-38): its nearest vendor, else who holds it and the nearest house (the tooltip's own).
function B.point(id)
    if NS.Tip and NS.Tip.point then return NS.Tip.point('item:' .. tostring(id)) end
end

-- The places list (UI-32): the finder's list of a kind, nearest first.
function B.placeRows()
    if not S.places and NS.Find then S.places = NS.Find.list(S.placeKind, S.placeArg) end
    return S.places or {}
end

-- A place's columns: its distance (short, UI-30), minutes, and where it stands.
function B.placeText(c)
    local F, A = NS.Find, NS.Arrow
    local where = F and F.whereText(c.place) or ''
    local real = NS.Route and c.place and NS.Route.minutes(c.place) or nil      -- ROUTE-06: real travel time
    local function mins(m) return m < 1 and '<1 min' or (math.floor(m + 0.5) .. ' min') end
    if c.dist then
        local m = real or c.dist / (A and A.YARDS_PER_SEC or 7) / 60
        return NS.Look.short(c.dist) .. ' yd', mins(m), where or ''
    end
    return c.far and 'Over the sea' or '?', real and mins(real) or '', where or ''
end

function B.pinPlace(c)
    if not (c and NS.Find) then return end
    local text = NS.Find.pin(c, NS.Find.title(S.placeKind, S.placeArg))
    if text and NS.Companion and NS.Companion.say then NS.Companion.say(text) end
    B.say(text)
    return text
end

---------------------------------------------------------------------------------------------------
-- The frames.

function B.say(text)
    if W.status then W.status:SetText(text or '') end
end

local function header(parent, text, w, justify, key)
    local L = NS.Look
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(w, 18)
    local t = L.words(b, 11, L.GOLD, justify)
    t:SetAllPoints()
    t:SetText(text)
    if key then b:SetScript('OnClick', function() B.sortBy(key) end) end
    return b, t
end

function B.build(parent)
    local L = NS.Look
    W.parent = parent
    -- The left menu: categories, then Places.
    local menu = CreateFrame('Frame', nil, parent)
    menu:SetPoint('TOPLEFT', 0, 0)
    menu:SetPoint('BOTTOMLEFT', 0, 0)
    menu:SetWidth(B.MENU_W)
    L.fill(menu, L.PANEL)
    menu:EnableMouseWheel(true)
    menu:SetScript('OnMouseWheel', function(_, d) B.scrollMenu((d or 0) > 0 and -3 or 3) end)
    for i = 1, B.MENU_ROWS do
        local r = CreateFrame('Button', nil, menu)
        r:SetSize(B.MENU_W - 8, B.MENU_H)
        r:SetPoint('TOPLEFT', 4, -4 - (i - 1) * B.MENU_H)
        local hl = L.fill(r, {L.ACCENT[1], L.ACCENT[2], L.ACCENT[3], 0.18})
        hl:Hide()
        local t = L.words(r, 11, L.WHITE)
        t:SetPoint('LEFT', 4, 0)
        t:SetPoint('RIGHT', -2, 0)
        r:SetScript('OnClick', function() local m = W.menu[i].line; if m then B.selectNode(m.node.key) end end)
        r:EnableMouseWheel(true)
        r:SetScript('OnMouseWheel', function(_, d) B.scrollMenu((d or 0) > 0 and -3 or 3) end)
        W.menu[i] = {frame = r, text = t, hl = hl, line = false}
    end

    -- The right side.
    local right = CreateFrame('Frame', nil, parent)
    right:SetPoint('TOPLEFT', menu, 'TOPRIGHT', 10, 0)
    right:SetPoint('BOTTOMRIGHT', 0, 0)
    W.right = right
    local search = L.edit(right, 240, 22, 'ArthasForever2BrowseSearch')
    search:SetPoint('TOPLEFT', 0, 0)
    search:SetScript('OnTextChanged', function(self, user)
        if user == false then return end
        B.setText(self:GetText())
        B.later()
    end)
    search:SetScript('OnEnterPressed', function(self) self:ClearFocus(); B.setText(self:GetText()); B.draw() end)
    W.search = search
    local hint = L.words(search, 11, L.GREY)
    hint:SetPoint('LEFT', 8, 0)
    hint:SetText('Search')
    W.hint = hint
    local filter = L.button(right, 70, 22, 'Filter')
    filter:SetPoint('LEFT', search, 'RIGHT', 8, 0)
    filter:SetScript('OnClick', function() B.toggleFilter() end)
    W.filterButton = filter
    W.count = L.words(right, 11, L.SOFT, 'RIGHT')
    W.count:SetPoint('TOPRIGHT', 0, -4)
    W.count:SetPoint('LEFT', filter, 'RIGHT', 10, 0)

    -- The column heads (UI-30: prices in their own column, right-aligned).
    local heads = CreateFrame('Frame', nil, right)
    heads:SetPoint('TOPLEFT', search, 'BOTTOMLEFT', 0, -6)
    heads:SetPoint('RIGHT', right, 'RIGHT', 0, 0)
    heads:SetHeight(18)
    W.heads = {}
    local x = 0
    for _, c in ipairs({{'Price', 104, 'RIGHT', 'price'}, {'', 50, 'LEFT'}, {'Name', 290, 'LEFT', 'name'},
            {'Level', 50, 'RIGHT', 'level'}, {'Sells', 80, 'RIGHT', 'sells'}}) do
        local b, t = header(heads, c[1], c[2], c[3], c[4])
        b:SetPoint('LEFT', x, 0)
        x = x + c[2] + 6
        W.heads[#W.heads + 1] = {frame = b, text = t, key = c[4], label = c[1]}
    end

    -- The rows.
    local list = CreateFrame('Frame', nil, right)
    list:SetPoint('TOPLEFT', heads, 'BOTTOMLEFT', 0, -2)
    list:SetPoint('RIGHT', right, 'RIGHT', 0, 0)
    list:SetHeight(B.ROWS * B.ROW_H)
    list:EnableMouseWheel(true)
    list:SetScript('OnMouseWheel', function(_, d) B.scroll((d or 0) > 0 and -3 or 3) end)
    W.list = list
    for i = 1, B.ROWS do
        local r = CreateFrame('Button', nil, list)
        r:SetHeight(B.ROW_H)
        r:SetPoint('TOPLEFT', 0, -(i - 1) * B.ROW_H)
        r:SetPoint('RIGHT', list, 'RIGHT', 0, 0)
        r:RegisterForClicks('LeftButtonUp', 'RightButtonUp')
        local hl = L.fill(r, {L.ACCENT[1], L.ACCENT[2], L.ACCENT[3], 0.16})
        hl:Hide()
        local cols, cx = {}, 0
        for j, c in ipairs({{104, 'RIGHT'}, {50, 'LEFT'}, {290, 'LEFT'}, {50, 'RIGHT'}, {80, 'RIGHT'}}) do
            local t = L.words(r, j == 3 and 12 or 11, j == 2 and L.SOFT or L.WHITE, c[2])
            t:SetPoint('LEFT', cx, 0)
            t:SetWidth(c[1])
            cx = cx + c[1] + 6
            cols[j] = t
        end
        r:SetScript('OnClick', function() B.clickRow(i) end)
        r:SetScript('OnEnter', function(self) B.hoverRow(self, i) end)
        r:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
        r:EnableMouseWheel(true)
        r:SetScript('OnMouseWheel', function(_, d) B.scroll((d or 0) > 0 and -3 or 3) end)
        W.rows[i] = {frame = r, cols = cols, hl = hl, item = false, place = false}
    end
    W.more = L.words(right, 11, L.SOFT)
    W.more:SetPoint('TOPLEFT', list, 'BOTTOMLEFT', 0, -2)

    -- The details: words on the left, its vendors on the right (a click pins one).
    local det = CreateFrame('Frame', nil, right)
    det:SetPoint('TOPLEFT', list, 'BOTTOMLEFT', 0, -20)
    det:SetPoint('BOTTOMRIGHT', right, 'BOTTOMRIGHT', 0, 16)
    L.fill(det, L.PANEL)
    W.details = det
    for i = 1, 8 do
        local t = L.words(det, i == 1 and 13 or 11, L.WHITE)
        t:SetPoint('TOPLEFT', 8, -6 - (i - 1) * 15)
        t:SetWidth(330)
        W.detail[i] = t
    end
    local vh = L.words(det, 11, L.GOLD)
    vh:SetPoint('TOPLEFT', 350, -6)
    vh:SetText('Vendors, nearest first')
    W.vendorHead = vh
    for i = 1, B.DETAIL_VENDORS do
        local b = CreateFrame('Button', nil, det)
        b:SetSize(270, 15)
        b:SetPoint('TOPLEFT', 350, -6 - i * 15)
        local t = L.words(b, 11, L.WHITE)
        t:SetAllPoints()
        b:SetScript('OnClick', function() B.pinVendor(W.vendorLines[i].v) end)
        W.vendorLines[i] = {frame = b, text = t, v = false}
    end
    W.status = L.words(right, 11, L.SOFT)
    W.status:SetPoint('BOTTOMLEFT', 0, 0)
    W.status:SetPoint('RIGHT', right, 'RIGHT', 0, 0)

    B.buildFilter(right)
    B.draw()
    pcall(B.askAll)
end

-- The Filter dropdown: level range, usable only, rarity, Auction house and Vendors.
function B.buildFilter(right)
    local L = NS.Look
    local p = CreateFrame('Frame', nil, right)
    p:SetSize(220, 230)
    p:SetPoint('TOPLEFT', W.filterButton, 'BOTTOMLEFT', 0, -2)
    p:SetFrameLevel((right.GetFrameLevel and right:GetFrameLevel() or 1) + 20)
    L.fill(p, {0.04, 0.045, 0.06, 0.98})
    p:EnableMouse(true)
    local lt = L.words(p, 11, L.GOLD)
    lt:SetPoint('TOPLEFT', 10, -10)
    lt:SetText('Level')
    local lo = L.edit(p, 40, 18)
    lo:SetPoint('LEFT', lt, 'RIGHT', 10, 0)
    if lo.SetNumeric then lo:SetNumeric(true) end
    local to = L.words(p, 11, L.SOFT)
    to:SetPoint('LEFT', lo, 'RIGHT', 6, 0)
    to:SetText('to')
    local hi = L.edit(p, 40, 18)
    hi:SetPoint('LEFT', to, 'RIGHT', 6, 0)
    if hi.SetNumeric then hi:SetNumeric(true) end
    local function levels()
        B.setLevels(tonumber(lo:GetText() or ''), tonumber(hi:GetText() or ''))
        B.later()
    end
    lo:SetScript('OnTextChanged', function(_, user) if user ~= false then levels() end end)
    hi:SetScript('OnTextChanged', function(_, user) if user ~= false then levels() end end)
    W.levelLo, W.levelHi = lo, hi
    local y = -34
    local function check(label, get, set)
        local b = L.check(p, label, function() set(not get()); B.drawFilter(); B.draw() end)
        b:SetPoint('TOPLEFT', 10, y)
        y = y - 20
        return b
    end
    W.checks = {}
    W.checks.usable = check('Usable only', function() return S.usable end, function(v) S.usable = v end)
    local names = {[0] = 'Poor', 'Common', 'Uncommon', 'Rare', 'Epic'}
    for q = 0, 4 do
        W.checks['q' .. q] = check(names[q], function() return S.rarity[q] end, function(v) S.rarity[q] = v or nil end)
    end
    W.checks.ah = check('Auction house', function() return S.ah end, function(v) S.ah = v end)
    W.checks.vendors = check('Vendors', function() return S.vendors end, function(v) S.vendors = v end)
    local reset = L.button(p, 70, 18, 'Reset')
    reset:SetPoint('BOTTOMRIGHT', -10, 8)
    reset:SetScript('OnClick', function() B.resetFilter() end)
    W.filter = p
    p:Hide()
    B.drawFilter()
end

function B.setLevels(lo, hi)
    S.minLevel, S.maxLevel = lo, hi
    S.offset = 0
end

function B.resetFilter()
    S.minLevel, S.maxLevel, S.usable, S.ah, S.vendors = nil, nil, false, true, true
    for q = 0, 5 do S.rarity[q] = true end
    if W.levelLo then W.levelLo:SetText(''); W.levelHi:SetText('') end
    B.drawFilter()
    B.draw()
end

function B.toggleFilter()
    if not W.filter then return end
    if W.filter:IsShown() then W.filter:Hide() else W.filter:Show(); B.drawFilter() end
end

function B.drawFilter()
    if not W.checks then return end
    local L = NS.Look
    L.setCheck(W.checks.usable, S.usable)
    for q = 0, 4 do L.setCheck(W.checks['q' .. q], S.rarity[q]) end
    L.setCheck(W.checks.ah, S.ah)
    L.setCheck(W.checks.vendors, S.vendors)
    local on = S.usable or S.minLevel or S.maxLevel or not S.ah or not S.vendors
    for q = 0, 4 do if not S.rarity[q] then on = true end end
    L.lit(W.filterButton, on and true or false, not on)
end

-- Typing waits a moment before the list follows (Q-UI-07).
function B.later()
    S.laterAt = G.clock()
    local at = S.laterAt
    if C_Timer and C_Timer.After then
        C_Timer.After(B.DEBOUNCE, function() if S.laterAt == at then B.draw() end end)
    else
        B.draw()
    end
end

function B.scroll(d)
    local total = S.mode == 'places' and #B.placeRows() or #(B.query().list)
    S.offset = math.max(0, math.min(S.offset + (d or 0), total - B.ROWS))
    B.drawRows()
end
function B.scrollMenu(d)
    local total = #B.menuLines()
    S.menuOffset = math.max(0, math.min(S.menuOffset + (d or 0), total - B.MENU_ROWS))
    B.drawMenu()
end

function B.clickRow(i)
    local w = W.rows[i]
    if w.place then B.pinPlace(w.place); return end
    if not w.item then return end
    local id = IT.id[w.item]
    if IsAltKeyDown and IsAltKeyDown() then B.point(id); return end
    B.selectItem(id)
    B.drawRows()
end

-- The game's own item tooltip on a row (and the addon's lines under it, UI-33).
function B.hoverRow(frame, i)
    local w = W.rows[i]
    local tip = GameTooltip
    if not (tip and w.item) then return end
    tip:SetOwner(frame, 'ANCHOR_RIGHT')
    local ok = tip.SetItemByID and pcall(tip.SetItemByID, tip, IT.id[w.item])
    if not ok then tip:SetText(IT.name[w.item] or '') end
    tip:Show()
end

function B.focusSearch()
    if W.search then W.search:SetFocus() end
end

---------------------------------------------------------------------------------------------------
-- Drawing.

function B.drawMenu()
    if not W.menu[1] then return end
    local L = NS.Look
    local lines = B.menuLines()
    S.menuOffset = math.max(0, math.min(S.menuOffset, #lines - B.MENU_ROWS))
    for i, w in ipairs(W.menu) do
        local m = lines[S.menuOffset + i]
        w.line = m or false
        if m then
            local n = m.node
            local mark = n.children and (S.expanded[n.key] and '- ' or '+ ') or '  '
            w.text:SetText(string.rep('   ', m.depth) .. (n.label and '' or mark) .. n.text)
            if n.label or n.head then L.tint(w.text, L.GOLD)
            elseif S.node == n.key then L.tint(w.text, L.ACCENT)
            else L.tint(w.text, L.WHITE) end
            if S.node == n.key then w.hl:Show() else w.hl:Hide() end
            w.frame:Show()
        else
            w.text:SetText('')
            w.hl:Hide()
        end
    end
end

-- The column heads: the sorted one in gold words saying which way round.
local SORT_WORDS = {price = {'low', 'high'}, name = {'A-Z', 'Z-A'}, level = {'low', 'high'}, sells = {'slow', 'fast'}}
function B.drawHeads()
    local L = NS.Look
    local labels = S.mode == 'places' and {'Distance', '', 'Name and place (nearest first)', '', 'Minutes'} or nil
    for j, h in ipairs(W.heads) do
        if labels then
            h.text:SetText(labels[j])
            L.tint(h.text, L.GOLD)
        else
            local text = h.label
            if h.key and h.key == S.sort then
                local w = SORT_WORDS[h.key] or {'', ''}
                text = text .. ' (' .. (S.desc and w[2] or w[1]) .. ')'
                L.tint(h.text, L.ACCENT)
            else
                L.tint(h.text, L.GOLD)
            end
            h.text:SetText(text)
        end
    end
end

function B.drawRows()
    if not W.rows[1] then return end
    local L = NS.Look
    B.drawHeads()
    if S.mode == 'places' then
        local rows = B.placeRows()
        S.offset = math.max(0, math.min(S.offset, #rows - B.ROWS))
        for i, w in ipairs(W.rows) do
            local c = rows[S.offset + i]
            w.item, w.place = false, c or false
            local cols = w.cols
            if c then
                local yards, mins, where = B.placeText(c)
                cols[1]:SetText(yards); cols[2]:SetText('')
                cols[3]:SetText(tostring(c.name or '') .. (where ~= '' and ('  ' .. where) or ''))
                L.tint(cols[3], c.src == 'live' and L.WHITE or L.SOFT)
                cols[4]:SetText('')
                cols[5]:SetText(mins)
            else
                for _, t in ipairs(cols) do t:SetText('') end
            end
            w.hl:Hide()
        end
        W.count:SetText(#rows .. (#rows == 1 and ' place' or ' places'))
        W.more:SetText(#rows == 0 and 'None known yet.' or (#rows > B.ROWS and ((S.offset + 1) .. '-'
            .. math.min(#rows, S.offset + B.ROWS) .. ' of ' .. #rows .. ': scroll for more') or ''))
        return
    end
    local r = B.query()
    local list = r.list
    for i, w in ipairs(W.rows) do
        local idx = list[S.offset + i]
        w.item, w.place = idx or false, false
        local cols = w.cols
        if idx then
            local price, tag, name, level, sells = B.rowText(idx)
            cols[1]:SetText(price); cols[2]:SetText(tag); cols[3]:SetText(name); cols[4]:SetText(level); cols[5]:SetText(sells)
            L.tint(cols[3], L.QUALITY[IT.q[idx] or 1] or L.WHITE)
            if IT.id[idx] == S.selected then w.hl:Show() else w.hl:Hide() end
        else
            for _, t in ipairs(cols) do t:SetText('') end
            w.hl:Hide()
        end
    end
    W.count:SetText(#list .. (#list == 1 and ' item' or ' items'))
    local more = ''
    if not S.ah and not S.vendors then more = 'Tick Auction house or Vendors under Filter.'
    elseif #list == 0 then more = 'Nothing matches.'
    elseif #list > B.ROWS then more = (S.offset + 1) .. '-' .. math.min(#list, S.offset + B.ROWS) .. ' of ' .. #list .. ': scroll for more' end
    W.more:SetText(more)
end

function B.drawDetails()
    if not W.detail[1] then return end
    local L = NS.Look
    local d = S.selected and S.mode == 'items' and B.details(S.selected) or nil
    S.detailPlan = NS.plan
    for i, t in ipairs(W.detail) do
        local l = d and d.lines[i]
        t:SetText(l and l.text or (i == 1 and not d and 'Click an item for its details.' or ''))
        L.tint(t, l and l.color or L.SOFT)
    end
    local vendors = d and d.vendors or {}
    if d then W.vendorHead:SetText(#vendors > 0 and 'Vendors, nearest first (a click pins one)' or 'No vendor sells it')
    else W.vendorHead:SetText('') end
    for i, w in ipairs(W.vendorLines) do
        local v = vendors[i]
        w.v = v or false
        w.text:SetText(v and B.vendorText(v) or '')
        L.tint(w.text, v and (v.src == 'live' and L.WHITE or L.SOFT) or L.SOFT)
    end
end

function B.draw()
    if not W.parent then return end
    if W.hint then if S.text ~= '' then W.hint:Hide() else W.hint:Show() end end
    B.drawMenu()
    B.drawRows()
    B.drawDetails()
end

-- When the plan or the errands change: the details (who holds it, the plan's sentence) and the rows'
-- prices; the list itself only when what it reads changed.
function B.refresh()
    if not W.parent then return end
    if S.mode == 'places' then S.places = nil end
    B.drawRows()
    if NS.plan ~= S.detailPlan then B.drawDetails() end
end

-- Each half second while shown: the places' distances, once he has moved (Q-UI-07: nothing redrawn
-- while he stands still).
function B.tick()
    if S.mode ~= 'places' or not W.parent then return end
    local p = NS.Pos and NS.Pos.read() or {}
    local last = S.tickAt
    if last and p.wx and last.wx and math.abs(p.wx - last.wx) + math.abs(p.wy - last.wy) < 5 then return end
    S.tickAt = {wx = p.wx, wy = p.wy}
    S.places = nil
    B.drawRows()
end

-- Open at Browse with the search box ready ("An item..." in the Find menu).
function B.open(text)
    if NS.Window then NS.Window.show('browse') end
    if text then
        B.setText(text)
        if W.search then W.search:SetText(text) end
    end
    S.mode = 'items'
    B.draw()
    B.focusSearch()
end

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'browse', title = 'Browse', order = 1, build = B.build, refresh = B.refresh, tick = B.tick})

-- Unknown items (Forever's own, in the feed) are asked of the client a few a second once Browse is
-- first opened, so a search by name finds them.
function B.askAll()
    B.universe()
    local list = {}
    for id in pairs(IT.feedIds or {}) do if not IT.at[id] and not known[id] then list[#list + 1] = id end end
    table.sort(list)
    local i = 0
    local function batch()
        for _ = 1, B.ASK_BATCH do
            i = i + 1
            local id = list[i]
            if not id then S.sig = nil; return end
            B.ask(id)
        end
        if C_Timer and C_Timer.After then C_Timer.After(1, batch) end
    end
    batch()
end
