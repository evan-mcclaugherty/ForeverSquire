-- Find: the companion's Find menu (docs/history/REDESIGN.md step E): one click points the arrow and the map pin at the
-- nearest one (Game/Find.lua finds it). Places: mailbox, bank, his faction's auction house, repair,
-- flight master, innkeeper. Trainers: his class trainer, a profession (picked from a list), weapon
-- master, and for hunters the pet trainer and the stable master. Vendors: food and drink, ammo (hunters),
-- poison supplies (rogues), class reagents, trade supplies, fishing supplies, weapons, armor, bags and
-- the Merchant's Favor vendor. "Dungeons & Raids ›" opens a panel of every dungeon and raid (UI-44a). "An item..."
-- opens Browse with the search box ready.
local _, NS = ...
local G = NS.Game
local FM = {}
NS.FindMenu = FM

NS.UI = NS.UI or {}
local UI = NS.UI
UI.commands = UI.commands or {}

FM.FRAME = 'ArthasForever2FindMenu'
FM.WIDTH, FM.LINE_H, FM.MAX = 176, 16, 34

local W = {lines = {}, subLines = {}, rankLines = {}}
FM.RANK_W = 300            -- UI-14c: the ranks' panel, wide enough for "Expert (to 225): train at 125 (you are 116)"
FM.RANK_LINES = 5
FM.widgets = W

-- The menu's lines for a class: {text, kind, arg, head, pick, item}.
function FM.entries(class)
    local F = NS.Find
    local out = {}
    local function head(text) out[#out + 1] = {text = text, head = true} end
    out[#out + 1] = {text = 'Stop pointing', stop = true}          -- UI-39
    head('Places')
    -- UI-44c (11-25: "i need just 'nearest sell junk' on the Find menu ... a Party Member that pops up with the names")
    out[#out + 1] = {text = 'Nearest vendor: sell junk', kind = 'anyvendor'}
    if F.partnerUnit and F.partnerUnit() then out[#out + 1] = {text = 'Your partner', partner = true} end   -- UI-14d
    if #FM.party() > 0 then out[#out + 1] = {text = 'Party member', party = true, more = true} end
    out[#out + 1] = {text = 'Quest givers near me', kind = 'questgiver'}       -- QUEST-06f
    for _, e in ipairs(F.PLACES) do out[#out + 1] = {text = e.title, kind = e.key} end
    head('Trainers')
    for _, e in ipairs(F.TRAINERS) do
        if F.forClass(e, class) then out[#out + 1] = {text = e.title .. (e.pick and '...' or ''), kind = e.key, pick = e.pick} end
    end
    head('Vendors')
    for _, e in ipairs(F.VENDORS) do
        if F.forClass(e, class) and e.key ~= 'anyvendor' then out[#out + 1] = {text = e.title, kind = e.key} end   -- UI-44c: on top
    end
    out[#out + 1] = {text = 'Dungeons & Raids', dungeons = true, more = true}   -- UI-44a
    out[#out + 1] = {text = 'An item...', item = true}
    out[#out + 1] = {text = 'A name...', name = true}                   -- UI-44
    return out
end

-- UI-44c: his party's members, {unit, name}.
function FM.party()
    local out = {}
    for i = 1, 4 do
        local u = 'party' .. i
        if G.call('UnitExists', u) then
            local name = G.call('UnitName', u)
            if type(name) == 'string' and name ~= '' then out[#out + 1] = {unit = u, name = name} end
        end
    end
    return out
end

-- The professions to pick from: his own first (the skills read), then the rest.
function FM.professions()
    local F = NS.Find
    local mine = NS.store and NS.store:get('skills', G.charKey()) or {}
    local first, rest = {}, {}
    for _, p in ipairs(F.PROFESSIONS) do
        if mine[p] then first[#first + 1] = p else rest[#rest + 1] = p end
    end
    for _, p in ipairs(rest) do first[#first + 1] = p end
    return first, #first - #rest
end

---------------------------------------------------------------------------------------------------
-- The frames: our own look (NS.Look, the window's).

local function line(parent, i, onClick)
    local L = NS.Look
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(FM.WIDTH - 8, FM.LINE_H)
    b:SetPoint('TOPLEFT', 4, -4 - (i - 1) * FM.LINE_H)
    local hl = L.fill(b, {L.ACCENT[1], L.ACCENT[2], L.ACCENT[3], 0.18}, 'BACKGROUND')
    hl:Hide()
    local t = L.words(b, 11, L.WHITE)
    t:SetPoint('LEFT', 6, 0)
    t:SetPoint('RIGHT', -14, 0)
    local more = L.words(b, 13, L.GOLD, 'RIGHT')                     -- UI-44a: "›", a panel opens beside it
    more:SetPoint('RIGHT', -4, 0)
    more:SetText('›')
    more:Hide()
    b:SetScript('OnClick', onClick)
    b:SetScript('OnEnter', function() hl:Show() end)
    b:SetScript('OnLeave', function() hl:Hide() end)
    return {frame = b, text = t, hl = hl, more = more, entry = false}
end

-- UI-44e (11-25: "maybe just have the option 'An item...' as already inside a text box ... as soon as you click in it
-- the 'An item...' goes away and you type"; "3. F1"): search first. A box, chips under it, and below either what
-- matches (typed) or the tiles (empty); a category opens its list in place.
FM.PANEL_W = 300
FM.CHIP_W = math.floor((FM.PANEL_W - 16 - 3 * 4) / 4)
FM.TILE_W = math.floor((FM.PANEL_W - 16 - 6) / 2)
FM.TILE_H = 36
FM.SEARCH_NAMES = 8         -- people listed for a search (ours)
FM.SEARCH_ITEMS = 8         -- UI-44f: items listed under All (ours)
FM.SEARCH_ONE = 20          -- UI-44f: lines of one kind under its own chip (ours)
FM.ITEM_HEX = {[0] = '9d9d9d', 'ffffff', '1eff00', '0070dd', 'a335ee', 'ff8000'}
FM.HINT = 'An item, a name or a place...'
FM.FILTERS = {{'all', 'All'}, {'items', 'Items'}, {'names', 'Names'}, {'places', 'Places'}}
FM.CATEGORIES = {
    {head = 'Places', text = 'Places', sub = 'Mailbox, bank, house, inn...'},
    {head = 'Trainers', text = 'Trainers', sub = 'Class, professions, weapons'},
    {head = 'Vendors', text = 'Vendors', sub = 'Food, reagents, bags...'},
    {dungeons = true, text = 'Dungeons & Raids', sub = 'By level, with entrances'},
}

function FM.build()
    if W.frame then return W.frame end
    local L = NS.Look
    local f = CreateFrame('Frame', FM.FRAME, UIParent)
    f:SetSize(FM.PANEL_W, 40)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    L.fill(f, {0.04, 0.045, 0.06, 0.97})
    local edge = f:CreateTexture(nil, 'BORDER')
    edge:SetColorTexture(1, 0.82, 0, 0.6)
    edge:SetPoint('TOPLEFT'); edge:SetPoint('TOPRIGHT'); edge:SetHeight(1)
    -- the box: its words go once he clicks into it; it never takes his keys by itself
    local box = L.edit(f, FM.PANEL_W - 16, 24)
    local hint = L.words(box, 12, L.GREY)
    hint:SetPoint('LEFT', 8, 0)
    hint:SetText(FM.HINT)
    local function showHint() if (box:GetText() or '') == '' and not (box.HasFocus and box:HasFocus()) then hint:Show() else hint:Hide() end end
    box:SetScript('OnEditFocusGained', function() hint:Hide() end)
    box:SetScript('OnEditFocusLost', function() showHint() end)
    box:SetScript('OnTextChanged', function(self)
        W.query = self:GetText() or ''
        if W.query ~= '' then hint:Hide() end
        FM.draw()
    end)
    box:SetScript('OnEnterPressed', function(self)
        local first                                                       -- UI-44f: the first that leads somewhere
        for _, r in ipairs(W.results or {}) do if r.click then first = r; break end end
        if first then first.click() else self:ClearFocus() end
    end)
    box:SetScript('OnEscapePressed', function(self)
        self:ClearFocus()
        if (self:GetText() or '') == '' then FM.hide() else self:SetText('') end
    end)
    W.box, W.boxHint, W.showHint = box, hint, showHint
    -- the chips
    W.chips = {}
    local cw = FM.CHIP_W
    for i, c in ipairs(FM.FILTERS) do
        local b = L.button(f, cw, 18, c[2], 11)
        b:SetScript('OnClick', function() W.filter = c[1]; FM.draw() end)
        W.chips[i] = {button = b, key = c[1]}
    end
    -- the tiles, two a row
    W.tiles = {}
    -- the lines: a category's, the results, the party's names, "Stop pointing"
    for i = 1, FM.MAX do
        W.lines[i] = line(f, i, function()
            local w = W.lines[i]
            if w.onClick then w.onClick() else FM.click(w.entry) end
        end)
        W.lines[i].frame:SetWidth(FM.PANEL_W - 16)
        W.lines[i].frame:Hide()
    end
    -- The professions (and his party's names), beside the menu.
    local sub = CreateFrame('Frame', nil, f)
    sub:SetSize(FM.WIDTH - 20, 40)
    L.fill(sub, {0.04, 0.045, 0.06, 0.97})
    for i = 1, #NS.Find.PROFESSIONS do
        W.subLines[i] = line(sub, i, function()
            local e = W.subLines[i].entry
            if type(e) == 'table' and e.unit then FM.pickParty(e) else FM.pickProfession(e) end     -- UI-44c
        end)
    end
    sub:Hide()
    -- UI-14c: a profession's ranks, beside the profession picked
    local ranks = CreateFrame('Frame', nil, f)
    ranks:SetSize(FM.RANK_W, 40)
    L.fill(ranks, {0.04, 0.045, 0.06, 0.97})
    for i = 1, FM.RANK_LINES do
        W.rankLines[i] = line(ranks, i, function() FM.pickRank(W.rankLines[i].entry) end)
        W.rankLines[i].frame:SetWidth(FM.RANK_W - 8)
    end
    ranks:Hide()
    W.frame, W.sub, W.ranks = f, sub, ranks
    f:Hide()
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, FM.FRAME) end   -- Q-UI-05
    -- UI-44d: a click anywhere outside it (its panels and its own button aside) closes it
    L.closeOnOutside(f, FM.hide, function() return {W.sub, W.ranks, W.names, W.dng, W.anchor} end)
    return f
end

local function tileAt(i)
    local t = W.tiles[i]
    if t then return t end
    local L = NS.Look
    local b = CreateFrame('Button', nil, W.frame)
    b:SetSize(FM.TILE_W, FM.TILE_H)
    local bg = L.fill(b, {0.09, 0.1, 0.13, 1})
    local hl = L.fill(b, {1, 0.82, 0, 0.12}, 'ARTWORK')
    hl:Hide()
    local title = L.words(b, 12, L.WHITE)
    title:SetPoint('TOPLEFT', 8, -5)
    title:SetPoint('RIGHT', b, 'RIGHT', -6, 0)
    local sub = L.words(b, 10, L.SOFT)
    sub:SetPoint('TOPLEFT', 8, -20)
    sub:SetPoint('RIGHT', b, 'RIGHT', -6, 0)
    b:SetScript('OnEnter', function() hl:Show() end)
    b:SetScript('OnLeave', function() hl:Hide() end)
    b:SetScript('OnClick', function(self) local tt = W.tiles[i]; if tt.onClick then tt.onClick(self) end end)
    t = {button = b, bg = bg, title = title, sub = sub}
    W.tiles[i] = t
    return t
end

-- The entries of one category (FM.entries' lines under that head; the search box does items and names).
function FM.category(head)
    local _, class = G.call('UnitClass', 'player')
    local out, inside = {}, false
    for _, e in ipairs(FM.entries(class)) do
        if e.head then inside = e.text == head
        elseif inside and not (e.item or e.name or e.dungeons or e.stop) then out[#out + 1] = e end
    end
    return out
end

-- UI-44f (11-26: "it should have like Items: and a list of bulleted or indented items that fit the search. as well as
-- Names: with its own list"): where a word starts (true), inside a word (false), or not at all (nil).
function FM.wordStart(lname, q)
    local at = lname:find(q, 1, true)
    if not at then return nil end
    return at == 1 or lname:find(' ' .. q, 1, true) ~= nil
end
-- The items of that name (Browse's list): those where a word starts with it, else those with it inside a word; one a
-- name, the shorter names first. {id, name, quality}, and how many there are in all.
function FM.items(ql)
    local B = NS.Browse
    if not (B and B.universe) then return {}, 0 end
    local ok, IT = pcall(B.universe)
    if not (ok and type(IT) == 'table') then return {}, 0 end
    local starts, inside, seen = {}, {}, {}
    for i = 1, IT.n or 0 do
        local ln = IT.lname[i]
        if ln and not seen[ln] then
            local w = FM.wordStart(ln, ql)
            if w ~= nil then
                seen[ln] = true
                if w then starts[#starts + 1] = i else inside[#inside + 1] = i end
            end
        end
    end
    local list = #starts > 0 and starts or inside
    table.sort(list, function(a, b)
        if #IT.lname[a] ~= #IT.lname[b] then return #IT.lname[a] < #IT.lname[b] end
        return IT.lname[a] < IT.lname[b]
    end)
    local out = {}
    for k, i in ipairs(list) do
        if k > FM.SEARCH_ONE then break end
        out[k] = {id = IT.id[i], name = IT.name[i], q = IT.q[i] or 1}
    end
    return out, #list
end

-- UI-44e, UI-44f: what a search finds, each kind under its heading: places and services by name, items of that name,
-- people by name (nearest first).
function FM.results(q, filter)
    local L = NS.Look
    local out = {}
    local ql = tostring(q or ''):lower()
    if ql == '' then return out end
    filter = filter or 'all'
    local one = filter ~= 'all'
    local function head(text) out[#out + 1] = {text = text, color = L.GREY, kind = 'head'} end
    if filter == 'all' or filter == 'places' then
        local _, class = G.call('UnitClass', 'player')
        local found = {}
        for _, e in ipairs(FM.entries(class)) do
            if not (e.head or e.stop or e.item or e.name) and tostring(e.text):lower():find(ql, 1, true) then
                found[#found + 1] = e
            end
        end
        if #found > 0 then head('Places') end
        for _, e in ipairs(found) do
            out[#out + 1] = {text = '   ' .. e.text, color = L.WHITE, click = function() FM.click(e) end, kind = 'place'}
        end
    end
    if (filter == 'all' or filter == 'items') and #ql >= (NS.Find.NAME_MIN or 2) then
        local items, total = FM.items(ql)
        local cap = one and FM.SEARCH_ONE or FM.SEARCH_ITEMS
        if #items > 0 or one then head('Items') end                                   -- an empty kind only on its chip
        if #items == 0 and one then out[#out + 1] = {text = '   none of that name', color = L.GREY, kind = 'none'} end
        for k, it in ipairs(items) do
            if k > cap then break end
            local hex = FM.ITEM_HEX[it.q] or 'ffffff'
            out[#out + 1] = {text = '   |cff' .. hex .. tostring(it.name) .. '|r', color = L.WHITE, kind = 'item', id = it.id,
                click = function() FM.showSellers(it.id, it.name) end}                   -- UI-44g
        end
        if total > cap then
            out[#out + 1] = {text = '   All ' .. total .. ' in Browse ›', color = L.ACCENT, kind = 'browse',
                click = function() FM.hide(); if NS.Browse and NS.Browse.open then NS.Browse.open(q) end end}
        end
    end
    if (filter == 'all' or filter == 'names') and #ql >= (NS.Find.NAME_MIN or 2) then
        local found = NS.Find.byName(q) or {}
        local anyStart = false
        for _, c in ipairs(found) do if c.starts then anyStart = true; break end end
        local cap = one and FM.SEARCH_ONE or FM.SEARCH_NAMES
        if #found > 0 or one then head('Names') end
        local n = 0
        for _, c in ipairs(found) do
            if not anyStart or c.starts then
                n = n + 1
                if n > cap then break end
                out[#out + 1] = {text = string.format('   %s  |cff9fb1c8%s|r', tostring(c.name), NS.Find.distanceText(c)),
                    color = c.src == 'live' and L.WHITE or L.SOFT, click = function() FM.pickName(c) end, kind = 'name'}
            end
        end
        if n == 0 and one then out[#out + 1] = {text = '   nobody of that name', color = L.GREY, kind = 'none'} end
    end
    return out
end

function FM.draw()
    local L = NS.Look
    local f = W.frame
    local y = -8
    W.box:ClearAllPoints(); W.box:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, y)
    y = y - 30
    W.filter = W.filter or 'all'
    for i, c in ipairs(W.chips) do
        c.button:ClearAllPoints()
        c.button:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + (i - 1) * (FM.CHIP_W + 4), y)
        L.lit(c.button, W.filter == c.key)
    end
    y = y - 26
    for _, t in ipairs(W.tiles) do t.button:Hide() end
    for _, w in ipairs(W.lines) do w.frame:Hide(); w.onClick = nil; w.entry = false end
    local ti, li, col = 0, 0, 0
    local function tile(title, sub, onClick, lit)
        ti = ti + 1
        local t = tileAt(ti)
        t.title:SetText(title)
        t.sub:SetText(sub or '')
        L.tint(t.title, lit and L.GOLD or L.WHITE)
        t.onClick = onClick
        t.button:ClearAllPoints()
        t.button:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + col * (FM.TILE_W + 6), y)
        t.button:Show()
        col = col + 1
        if col == 2 then col = 0; y = y - FM.TILE_H - 6 end
    end
    local function endRow() if col ~= 0 then col = 0; y = y - FM.TILE_H - 6 end end
    local function lineAt(text, color, onClick, more, entry)
        li = li + 1
        local w = W.lines[li]
        if not w then return end
        w.text:SetText(text)
        L.tint(w.text, color or L.WHITE)
        w.onClick, w.entry = onClick, entry or false
        if w.more then if more then w.more:Show() else w.more:Hide() end end
        w.frame:ClearAllPoints()
        w.frame:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, y)
        w.frame:Show()
        y = y - FM.LINE_H
    end
    local q = W.query or ''
    W.results = nil
    if q ~= '' then
        W.results = FM.results(q, W.filter)
        for _, r in ipairs(W.results) do lineAt(r.text, r.color, r.click) end
        if #W.results == 0 then lineAt('Nothing found for "' .. q .. '"', L.GREY) end
    elseif W.cat then
        lineAt('‹ All', L.ACCENT, function() W.cat = nil; FM.draw() end)
        for _, e in ipairs(FM.category(W.cat)) do
            lineAt('  ' .. e.text, L.WHITE, nil, e.more, e)
        end
    else
        -- the quick ones
        local c = NS.Find.nearest and NS.Find.nearest('anyvendor') or nil
        tile('Nearest vendor: sell junk', c and (tostring(c.name) .. ' · ' .. NS.Find.distanceText(c)) or 'none known near you',
            function() FM.click({kind = 'anyvendor'}) end)
        local party = FM.party()
        if #party > 0 then
            tile('Party member ›', #party .. (#party == 1 and ' in your group' or ' in your group'),
                function() W.partyOpen = not W.partyOpen; FM.draw() end, W.partyOpen)
        end
        endRow()
        if W.partyOpen and #party > 0 then
            for _, m in ipairs(party) do lineAt('  ' .. tostring(m.name), L.WHITE, function() FM.pickParty(m) end) end
            y = y - 4
        end
        for _, cat in ipairs(FM.CATEGORIES) do
            tile(cat.text .. ' ›', cat.sub, function(btn)
                if cat.dungeons then return FM.showDungeons(btn) end
                W.cat = cat.head
                FM.draw()
            end)
        end
        endRow()
    end
    y = y - 2
    lineAt('Stop pointing', L.SOFT, function() FM.click({stop = true}) end)
    f:SetHeight(-y + 6)
    if W.sub then W.sub:Hide() end
    if W.ranks then W.ranks:Hide() end
end

function FM.show(anchor)
    FM.build()
    W.anchor = anchor
    W.query, W.cat, W.partyOpen = '', nil, nil
    if W.box then W.box:SetText(''); if W.box.ClearFocus then W.box:ClearFocus() end end
    if W.showHint then W.showHint() end
    FM.draw()
    W.frame:ClearAllPoints()
    if anchor then W.frame:SetPoint('TOPRIGHT', anchor, 'BOTTOMRIGHT', 0, -2)
    else W.frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 0) end
    W.frame:Show()
end
function FM.hide()
    if W.box and W.box.ClearFocus then W.box:ClearFocus() end
    if W.frame then W.frame:Hide() end
    if W.sub then W.sub:Hide() end
    if W.ranks then W.ranks:Hide() end
    if W.names then W.names:Hide() end
    if W.dng then W.dng:Hide() end
end
function FM.isShown() return W.frame ~= nil and W.frame:IsShown() and true or false end
function FM.toggle(anchor) if FM.isShown() then FM.hide() else FM.show(anchor) end end

-- The profession list, beside the line that opened it.
function FM.showProfessions(owner)
    local L = NS.Look
    if W.dng then W.dng:Hide() end
    local list, mine = FM.professions()
    for i, w in ipairs(W.subLines) do
        local p = list[i]
        w.entry = p or false
        w.text:SetText(p or '')
        L.tint(w.text, i <= mine and L.WHITE or L.SOFT)
        if p then w.frame:Show() else w.frame:Hide() end
    end
    W.sub:SetHeight(8 + #list * FM.LINE_H)
    W.sub:ClearAllPoints()
    W.sub:SetPoint('TOPLEFT', owner or W.frame, 'TOPRIGHT', 4, 0)
    W.sub:Show()
end

-- UI-44c: his party's names beside the line that opened it; a click leads to that one.
function FM.showParty(owner)
    local L = NS.Look
    if W.dng then W.dng:Hide() end
    local list = FM.party()
    for i, w in ipairs(W.subLines) do
        local p = list[i]
        w.entry = p or false
        w.text:SetText(p and p.name or '')
        L.tint(w.text, L.WHITE)
        if p then w.frame:Show() else w.frame:Hide() end
    end
    W.sub:SetHeight(8 + math.max(1, #list) * FM.LINE_H)
    W.sub:ClearAllPoints()
    W.sub:SetPoint('TOPLEFT', owner or W.frame, 'TOPRIGHT', 4, 0)
    W.sub:Show()
end
function FM.pickParty(e)
    FM.hide()
    return NS.Find.goUnit(e.unit, e.name)
end

-- A click: the nearest one pinned and said (Game/Find.lua); the menu closes.
function FM.click(e)
    if not e or e.head then return end
    if e.stop then
        FM.hide()
        local had = NS.Arrow and NS.Arrow.unpin and NS.Arrow.unpin()
        local say = NS.Companion and NS.Companion.say or G.say
        say(had and 'Stopped pointing there.' or 'Nothing is pinned.')
        return
    end
    if e.pick then
        local owner
        for _, w in ipairs(W.lines) do if w.entry == e then owner = w.frame end end
        FM.showProfessions(owner)
        return
    end
    if e.name then return FM.showNames() end
    if e.partner then FM.hide(); return NS.Find.goPartner() end                -- UI-14d
    if e.party then                                                             -- UI-44c
        local owner
        for _, w in ipairs(W.lines) do if w.entry == e then owner = w.frame end end
        return FM.showParty(owner)
    end
    if e.dungeons then
        local owner
        for _, w in ipairs(W.lines) do if w.entry == e then owner = w.frame end end
        return FM.showDungeons(owner)
    end
    FM.hide()
    if e.item then
        if NS.Browse and NS.Browse.open then NS.Browse.open() end
        return
    end
    return NS.Find.go(e.kind)
end

-- UI-44: a name typed, the NPCs that match beside the menu, nearest first; a click (or Enter, the first)
-- points the arrow at one.
FM.NAME_LINES = 12
function FM.buildNames()
    if W.names then return W.names end
    local L = NS.Look
    local f = CreateFrame('Frame', nil, W.frame or UIParent)
    f:SetSize(FM.WIDTH + 90, 40)
    f:SetFrameStrata('DIALOG')
    L.fill(f, {0.04, 0.045, 0.06, 0.97})
    local box = L.edit(f, FM.WIDTH + 82, 20)
    box:SetPoint('TOPLEFT', 4, -4)
    local hint = L.words(box, 11, L.GREY)
    hint:SetPoint('LEFT', 8, 0)
    hint:SetText('Type a name')
    box:SetScript('OnTextChanged', function(self)
        if self:GetText() == '' then hint:Show() else hint:Hide() end
        FM.drawNames()
    end)
    box:SetScript('OnEnterPressed', function(self)
        local first = W.nameLines[1] and W.nameLines[1].entry
        if first then FM.pickName(first) else self:ClearFocus() end
    end)
    box:SetScript('OnEscapePressed', function(self) self:ClearFocus(); FM.hide() end)
    W.nameBox, W.nameLines = box, {}
    for i = 1, FM.NAME_LINES do
        local ln = line(f, i, function() FM.pickName(W.nameLines[i].entry) end)
        ln.frame:SetWidth(FM.WIDTH + 82)
        ln.frame:ClearAllPoints()
        ln.frame:SetPoint('TOPLEFT', 4, -28 - (i - 1) * FM.LINE_H)
        ln.frame:Hide()
        W.nameLines[i] = ln
    end
    W.names = f
    f:Hide()
    return f
end

-- UI-44g (11-27: "i now searched for rune of teleportion ... came back with nothing pointed to"): an item's sellers,
-- nearest first by the straight line (Game/Find.lua F.decorate never asks Shortest Path), in the names panel.
function FM.sellerList(id)
    local Tip, F = NS.Tip, NS.Find
    if not (Tip and Tip.sellers and F and F.decorate) then return {} end
    local here = NS.Pos and NS.Pos.read() or {}
    local out = {}
    for _, s in ipairs(Tip.sellers(NS.U.itemKey and NS.U.itemKey('item:' .. tostring(id)) or tostring(id)) or {}) do
        if s.place then
            out[#out + 1] = F.decorate({name = s.name, place = s.place, npc = s.npc, src = s.price and 'live' or 'guide'}, here, false)
        end
    end
    table.sort(out, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        if a.key ~= b.key then return a.key < b.key end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end
function FM.showSellers(id, name)
    local list = FM.sellerList(id)
    if #list == 0 then                                                   -- none known: the lookup's own answer
        FM.hide()
        if NS.Tip and NS.Tip.point then NS.Tip.point('item:' .. tostring(id)) end
        return
    end
    FM.buildNames()
    if W.sub then W.sub:Hide() end
    if W.dng then W.dng:Hide() end
    W.names:ClearAllPoints()
    W.names:SetPoint('TOPRIGHT', W.frame, 'TOPLEFT', -4, 0)
    W.names:Show()
    W.sellers = {id = id, name = name, list = list}
    W.nameBox:SetText('')
    W.nameBox:ClearFocus()
    FM.drawNames()
end

function FM.showNames()
    W.sellers = nil
    FM.buildNames()
    if W.sub then W.sub:Hide() end
    if W.dng then W.dng:Hide() end
    W.names:ClearAllPoints()
    W.names:SetPoint('TOPRIGHT', W.frame, 'TOPLEFT', -4, 0)
    W.names:Show()
    W.nameBox:SetText('')
    W.nameBox:SetFocus()
    FM.drawNames()
end

function FM.drawNames()
    if not W.names then return end
    local L = NS.Look
    local typedNow = W.nameBox:GetText() or ''
    if W.sellers and typedNow ~= '' then W.sellers = nil end                     -- typing: back to names
    local list = W.sellers and W.sellers.list or NS.Find.byName(typedNow)
    for i, w in ipairs(W.nameLines) do
        local c = list[i]
        w.entry = c or false
        if c then
            w.text:SetText(string.format('%s  |cff9fb1c8%s|r', tostring(c.name), NS.Find.distanceText(c)))
            L.tint(w.text, c.src == 'live' and L.WHITE or L.SOFT)
            w.frame:Show()
        else
            w.frame:Hide()
        end
    end
    local typed = #(W.nameBox:GetText() or '') >= NS.Find.NAME_MIN
    if typed and #list == 0 then
        local w = W.nameLines[1]
        w.entry = false
        w.text:SetText('Nobody of that name is known')
        L.tint(w.text, L.GREY)
        w.frame:Show()
    end
    W.names:SetHeight(32 + math.max(0, math.max(#list, (typed and #list == 0) and 1 or 0)) * FM.LINE_H)
end

function FM.pickName(c)
    if not c then return end
    FM.hide()
    return NS.Find.goName(c)
end

---------------------------------------------------------------------------------------------------
-- UI-44a (11-18: "make it cool like have Dungeons as option with like an little right pointing arrow and if you click on
-- it another pop up with the dungeons and raids come up organized and structured in a cool way"): a panel beside the
-- menu, in columns by level bracket with the raids last. Each line: the name ("New" for Forever's own), its level range
-- coloured for him, its minutes away; on hover where it is; a click leads to its entrance (Game/Find.lua F.goDungeon).
FM.DCOL_W, FM.DLINE_H, FM.DHEAD_H, FM.DLINES, FM.DCOLS_MIN = 250, 16, 46, 80, 12
FM.FIT_COLOR = {fits = {0.25, 0.82, 0.42}, soon = {1, 0.82, 0}, above = {1, 0.35, 0.29}, past = {0.55, 0.55, 0.55}}

local function hex(c) return string.format('%02x%02x%02x', math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)) end

-- How far an entrance is, in a few words: Shortest Path's minutes when it answered, else the straight line at a run.
function FM.dungeonMinutes(d)
    local D = NS.Dungeons
    local place = D and D.place(d)
    if not place then return 'not known' end
    local m = NS.Route and NS.Route.minutes and NS.Route.minutes(place) or nil
    if not m then
        local dist = NS.Pos and NS.Pos.distance(NS.Pos.read(), place)
        if not dist then return 'far' end
        m = dist / ((NS.Arrow and NS.Arrow.YARDS_PER_SEC) or 7) / 60
    end
    if m < 1 then return '<1 min' end
    return math.floor(m + 0.5) .. ' min'
end

function FM.buildDungeons()
    if W.dng then return W.dng end
    local L = NS.Look
    local f = CreateFrame('Frame', 'ArthasForever2DungeonsPanel', W.frame or UIParent)
    f:SetSize(FM.DCOL_W * 3 + 16, 200)
    f:SetFrameStrata('DIALOG')
    f:EnableMouse(true)
    L.fill(f, {0.04, 0.045, 0.06, 0.97})
    local bar = L.fill(f, {L.GOLD[1], L.GOLD[2], L.GOLD[3], 0.55}, 'BORDER')    -- a gold rule under the title
    bar:ClearAllPoints()
    bar:SetPoint('TOPLEFT', 8, -FM.DHEAD_H + 6)
    bar:SetPoint('TOPRIGHT', -8, -FM.DHEAD_H + 6)
    bar:SetHeight(1)
    local title = L.words(f, 14, L.GOLD)
    title:SetPoint('TOPLEFT', 10, -8)
    title:SetText('Dungeons & Raids')
    local sub = L.words(f, 10, L.SOFT)
    sub:SetPoint('TOPLEFT', 10, -26)
    local legend = L.words(f, 10, L.SOFT, 'RIGHT')
    legend:SetPoint('TOPRIGHT', -10, -26)
    W.dngTitle, W.dngSub, W.dngLegend, W.dLines = title, sub, legend, {}
    for i = 1, FM.DLINES do
        local b = CreateFrame('Button', nil, f)
        b:SetSize(FM.DCOL_W - 8, FM.DLINE_H)
        local hl = L.fill(b, {L.ACCENT[1], L.ACCENT[2], L.ACCENT[3], 0.18}, 'BACKGROUND')
        hl:Hide()
        local left = L.words(b, 11, L.WHITE)
        left:SetPoint('LEFT', 4, 0)
        left:SetPoint('RIGHT', -96, 0)
        local right = L.words(b, 10, L.SOFT, 'RIGHT')
        right:SetPoint('RIGHT', -4, 0)
        local ln = {frame = b, hl = hl, left = left, right = right, entry = false}
        b:SetScript('OnClick', function() FM.pickDungeon(ln.entry) end)
        b:SetScript('OnEnter', function() if ln.entry and not ln.head then hl:Show(); FM.dungeonTip(b, ln.entry) end end)
        b:SetScript('OnLeave', function() hl:Hide(); if GameTooltip then GameTooltip:Hide() end end)
        b:Hide()
        W.dLines[i] = ln
    end
    -- the minutes come in as Shortest Path answers: looked at again once a second while it shows
    local since = 0
    f:SetScript('OnUpdate', function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 1 then since = 0; pcall(FM.drawDungeons) end
    end)
    f:Hide()
    W.dng = f
    -- DUNGEON-01b: picking for Go to a Dungeon, it closes by itself on a click elsewhere (Find's own closes it with Find)
    L.closeOnOutside(f, function() if W.dngMode == 'go' then f:Hide() end end, function() return {W.dngOwner} end)
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2DungeonsPanel') end   -- Escape
    return f
end

-- The panel's lines in columns: a section (its title, then its dungeons) never split, a column at most `per` lines.
function FM.dungeonLayout(sections)
    local total = 0
    for _, s in ipairs(sections) do total = total + 1 + #s.entries end
    local per = math.max(FM.DCOLS_MIN, math.ceil(total / 3))
    local out, col, row = {}, 1, 0
    for _, s in ipairs(sections) do
        local need = 1 + #s.entries
        if row > 0 and row + need > per then col, row = col + 1, 0 end
        out[#out + 1] = {col = col, row = row, head = true, section = s}
        row = row + 1
        for _, d in ipairs(s.entries) do
            out[#out + 1] = {col = col, row = row, entry = d}
            row = row + 1
        end
        row = row + 0.5                                                     -- a little air between sections
    end
    local rows = 0
    for _, e in ipairs(out) do rows = math.max(rows, e.row + 1) end
    return out, col, rows
end

function FM.drawDungeons()
    if not (W.dng and W.dng:IsShown()) then return end
    local L, D = NS.Look, NS.Dungeons
    local side = NS.Find and NS.Find.side and NS.Find.side() or nil
    local level = G.call('UnitLevel', 'player') or 1
    local sections = D.sections(side)
    local go = W.dngMode == 'go'
    if go then                                                              -- DUNGEON-01b: the trip's own lines first
        local acts = {}
        local trip = NS.DungeonRun and NS.DungeonRun.trip and NS.DungeonRun.trip()
        if trip then acts[#acts + 1] = {name = 'Stop going to ' .. tostring(trip.name), action = 'stop', trip = trip.name} end
        acts[#acts + 1] = {name = 'Another one (every quest item to the bank)', action = 'another'}
        table.insert(sections, 1, {title = 'Your trip', actions = true, entries = acts})
    end
    local cells, cols, rows = FM.dungeonLayout(sections)
    W.dngTitle:SetText(go and 'Go to a Dungeon' or 'Dungeons & Raids')
    W.dngSub:SetText(go and string.format('Level %d · a pick gets you ready, then leads to its entrance', level)
        or string.format('Level %d · %s', level,
        D.source() == 'OneForAll' and "Forever's list, from OneForAll" or 'the classic dungeons (OneForAll adds Forever\'s own)'))
    local C = FM.FIT_COLOR
    W.dngLegend:SetText(string.format('|cff%sfits|r  |cff%ssoon|r  |cff%shigher|r  |cff%soutgrown|r',
        hex(C.fits), hex(C.soon), hex(C.above), hex(C.past)))
    for i, ln in ipairs(W.dLines) do
        local c = cells[i]
        ln.entry, ln.head = false, nil
        if c then
            ln.frame:ClearAllPoints()
            ln.frame:SetPoint('TOPLEFT', W.dng, 'TOPLEFT', 8 + (c.col - 1) * FM.DCOL_W, -FM.DHEAD_H - c.row * FM.DLINE_H)
            ln.hl:Hide()
            if c.head then
                ln.head = true
                ln.left:SetText(c.section.title)
                L.tint(ln.left, L.GOLD)
                ln.right:SetText((c.section.raid or c.section.actions) and ''
                    or (#c.section.entries .. (#c.section.entries == 1 and ' dungeon' or ' dungeons')))
                L.tint(ln.right, L.GREY)
            elseif c.entry.action then                                       -- DUNGEON-01b: stop, or another one
                ln.entry = c.entry
                ln.left:SetText(c.entry.name)
                L.tint(ln.left, L.WHITE)
                ln.right:SetText('')
            else
                local d = c.entry
                ln.entry = d
                local name = (d.short and #d.name > 24) and d.short or d.name
                if d.new then name = name .. ' |cff5cb3ffNew|r' end
                ln.left:SetText(name)
                L.tint(ln.left, D.place(d) and L.WHITE or L.GREY)
                local fit = D.fit(d, level)
                local col = fit and C[fit] or L.SOFT
                ln.right:SetText(string.format('|cff%s%s|r  |cff9fb1c8%s|r', hex(col), D.levelText(d):gsub(' · %d+ players', ''),
                    FM.dungeonMinutes(d)))
                L.tint(ln.right, L.SOFT)
            end
            ln.frame:Show()
        else
            ln.frame:Hide()
        end
    end
    W.dng:SetSize(16 + math.max(1, cols) * FM.DCOL_W, FM.DHEAD_H + rows * FM.DLINE_H + 10)
end

-- mode 'go' (DUNGEON-01b): picked for Go to a Dungeon, beside the rail, on its own; else Find's panel beside its menu.
function FM.showDungeons(owner, mode)
    FM.buildDungeons()
    W.dngMode = mode == 'go' and 'go' or 'find'
    W.dngOwner = owner
    if W.dng.SetParent then W.dng:SetParent(W.dngMode == 'go' and UIParent or (W.frame or UIParent)) end
    if W.dng.SetFrameStrata then W.dng:SetFrameStrata('DIALOG') end
    if W.sub then W.sub:Hide() end
    if W.ranks then W.ranks:Hide() end
    if W.names then W.names:Hide() end
    W.dng:ClearAllPoints()
    W.dng:SetPoint('TOPLEFT', owner or W.frame, 'TOPRIGHT', 4, 0)
    W.dng:Show()
    FM.drawDungeons()
end

function FM.dungeonsShown(mode)
    return W.dng ~= nil and W.dng:IsShown() and (mode == nil or W.dngMode == mode) or false
end
function FM.hideDungeons() if W.dng then W.dng:Hide() end end

-- Its hover: where it is, its levels, a raid's size and opening, Forever's new, an entrance not checked yet.
function FM.dungeonTip(owner, d)
    local tip = GameTooltip
    if not (tip and d) or d.action then return end
    local D = NS.Dungeons
    tip:SetOwner(owner, 'ANCHOR_RIGHT')
    tip:AddLine(d.name, 1, 0.82, 0)
    tip:AddLine((d.raid and 'Raid' or 'Dungeon') .. ', levels ' .. D.levelText(d), 1, 1, 1)
    if d.status then tip:AddLine(d.status, 1, 0.82, 0) end
    if d.new then tip:AddLine('New in Forever', 0.36, 0.70, 1) end
    local place = D.place(d)
    if place then
        tip:AddLine(string.format('Entrance: %s (%.0f, %.0f), %s', tostring(d.zone), d.x * 100, d.y * 100,
            FM.dungeonMinutes(d)), 0.8, 0.83, 0.88)
        if d.how then tip:AddLine(d.how, 0.8, 0.83, 0.88, true) end                -- UI-44c: the journal's words
        if d.unverified then tip:AddLine('Entrance not checked in game yet', 0.5, 0.5, 0.5) end
        tip:AddLine(W.dngMode == 'go' and 'Click: get ready for it, then go' or 'Click to go there', 0.36, 0.70, 1)
    else
        tip:AddLine('Its entrance is not known yet' .. (d.zone and (' (' .. d.zone .. ')') or ''), 0.5, 0.5, 0.5)
        if W.dngMode == 'go' then tip:AddLine('Click: get ready for it', 0.36, 0.70, 1) end
    end
    tip:Show()
end

function FM.pickDungeon(d)
    if W.dngMode == 'go' then                                               -- DUNGEON-01b: getting ready for it
        if not d then return end
        W.dng:Hide()
        if d.action ~= 'stop' and NS.Route and NS.Route.release then NS.Route.release() end   -- ROUTE-21: his pick
        local C = NS.Companion
        if d.action == 'stop' then
            if NS.DungeonRun and NS.DungeonRun.endTrip then
                NS.DungeonRun.endTrip('No more trip to ' .. tostring(d.trip) .. ': your quests lead again.')
            end
            if C and C.refresh then C.refresh() end
        elseif C and C.startDungeon then
            C.startDungeon(d.action ~= 'another' and d or nil)
        end
        return true
    end
    if not d or not (NS.Dungeons and NS.Dungeons.place(d)) then return end
    FM.hide()
    return NS.Find.goDungeon(d)
end

-- UI-14c (11-23: "put the NUMBER you can go and train at a mimimum as another expanding window to click on which numberr
-- you want to train"): a profession picked opens its ranks beside it: the nearest trainer of it first, then each rank
-- with the skill it is trained at (learned, now, or the number it waits for); a click leads to the nearest who teaches
-- that rank, or for a book or a quest (Cooking, First Aid, Fishing) to whoever gives it.
function FM.rankEntries(p)
    local out = {{text = 'Nearest ' .. p .. ' trainer', nearest = true, prof = p}}
    local F = NS.Find
    for _, e in ipairs((F.ranks and F.ranks(p)) or {}) do
        out[#out + 1] = {text = e.text, prof = p, word = e.word, learned = e.learned, ready = e.ready}
    end
    return out
end
function FM.pickProfession(p)
    if not p then return end
    local owner
    for _, w in ipairs(W.subLines) do if w.entry == p then owner = w.frame end end
    return FM.showRanks(p, owner)
end
function FM.showRanks(p, owner)
    local L = NS.Look
    FM.build()
    local list = FM.rankEntries(p)
    for i, w in ipairs(W.rankLines) do
        local e = list[i]
        w.entry = e or false
        if e then
            w.text:SetText(e.text)
            L.tint(w.text, e.learned and L.SOFT or (e.ready and L.GOLD or (e.nearest and L.ACCENT or L.WHITE)))
            w.frame:Show()
        else
            w.frame:Hide()
        end
    end
    W.ranks:SetHeight(8 + math.min(#list, FM.RANK_LINES) * FM.LINE_H)
    W.ranks:ClearAllPoints()
    W.ranks:SetPoint('TOPLEFT', owner or W.sub or W.frame, 'TOPRIGHT', 4, 0)
    W.ranks:Show()
end
function FM.pickRank(e)
    if not e then return end
    if e.learned then
        local say = NS.Companion and NS.Companion.say or G.say
        say(e.word .. ' ' .. e.prof .. ' is learned already.')
        return
    end
    FM.hide()
    if e.nearest then return NS.Find.go('profession', e.prof) end
    return NS.Find.goRank(e.prof, e.word)
end

---------------------------------------------------------------------------------------------------
-- /af find <kind> [profession]: the same from a macro (mailbox, bank, house, repair, flight, inn,
-- class, profession <name>, weaponmaster, pet, stable, food, ammo, poison, reagent, trade, fishing,
-- weapons, armor, bags, favor).

UI.commands.find = function(rest)
    local kind, arg = tostring(rest or ''):match('^(%S*)%s*(.-)$')
    kind = (kind or ''):lower()
    if kind == '' then FM.toggle(); return end
    if kind == 'name' then                                                 -- /af find name <who>: the first match
        local c = NS.Find.byName(arg)[1]
        local text = NS.Find.goName(c)
        if text then G.say(text) end
        return
    end
    if kind == 'profession' and arg ~= '' then
        for _, p in ipairs(NS.Find.PROFESSIONS) do if p:lower() == arg:lower() then arg = p end end
    end
    local text = NS.Find.go(kind, arg ~= '' and arg or nil)
    if text then G.say(text) end
end
