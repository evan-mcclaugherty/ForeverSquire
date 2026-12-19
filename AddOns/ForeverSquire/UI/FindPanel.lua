-- ForeverSquire UI: the Find panel (squire/spec/director.md, part 3). A box to type in and the results under it. It
-- sends what is typed and what is clicked to Find, and shows what Find announces. The box never takes the keys by
-- itself (UI-44e): it reads "An item, a name or a place…" until he clicks into it. Opened by the Companion's Find.
-- 11-28, his first session ("there's nothing in find"): the box had no field of its own to see and nothing said what
-- to do, so the window looked empty. The box now has its field and words, and the empty list says what to type.
-- UI-44e (11-25, "3. F1", search first): empty, it shows tiles: "Nearest vendor: sell junk" with its name and distance,
-- "Party member ›" in a group (its names open below it), and Places ›, Trainers ›, Vendors ›, Dungeons & Raids ›; a
-- category opens its list in place ("‹ All" goes back), a profession its ranks (UI-14c); "Stop pointing" at the foot.
local _, FS = ...
local P = FS.module('Find panel', {
    job = 'The search box and its results.',
})
P.ROWS = 12
P.WIDTH = 320
P.HINT = 'An item, a name or a place\226\128\166'
P.EMPTY = 'Type two letters or more: places, people and items show here. Or pick:'
P.TILE_H = 36
P.LINE_H = 16
P.PER_COL = 22               -- a list longer than this is laid out in two columns, the panel twice as wide
P.CATEGORIES = {
    {text = 'Places', sub = 'Mailbox, bank, house, inn\226\128\166', cat = 'Places'},
    {text = 'Trainers', sub = 'Class, professions, weapons', cat = 'Trainers'},
    {text = 'Vendors', sub = 'Food, reagents, bags\226\128\166', cat = 'Vendors'},
    {text = 'Dungeons & Raids', sub = 'By level, with entrances', cat = 'Dungeons'},
}
P.FIT = {fits = {0.25, 0.82, 0.42}, soon = {1, 0.82, 0}, higher = {1, 0.35, 0.29}, outgrown = {0.55, 0.55, 0.55}}
local MORE = ' \226\128\186'
local BACK = '\226\128\185 '

local ui = FS.game.ui
local W = {tiles = {}, lines = {}}
local ROW_H = 18
local view = {}              -- what the empty search shows: {cat, prof, partyOpen}

local function build()
    local f = ui.window(ui.frame('ForeverSquireFind'))
    W.frame = f
    f:SetSize(P.WIDTH, 56 + P.ROWS * ROW_H)
    f:SetPoint('TOPRIGHT', ui.root(), 'TOPRIGHT', -360, -160)
    f:EnableMouse(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.94)
    W.title = ui.text(f, 'normal', P.WIDTH - 60, 1)
    W.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -6)
    W.title:SetText('Find')
    W.close = ui.button(f)
    W.close:SetSize(40, 16)
    W.close:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -6, -4)
    W.close.text = ui.text(W.close, 'small')
    W.close.text:SetPoint('RIGHT', W.close, 'RIGHT', 0, 0)
    W.close.text:SetText('Close')
    W.close:SetScript('OnClick', function() f:Hide() end)
    local box = ui.editBox(f, P.HINT)
    box:SetSize(P.WIDTH - 16, 22)
    box:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -26)
    box:SetMaxLetters(40)
    box:SetScript('OnTextChanged', function(self, user)
        ui.hintCheck(self)
        if user then P:announce('search', self:GetText()) end
    end)
    box:SetScript('OnEnterPressed', function(self) P:announce('pick', 1); self:ClearFocus() end)
    box:SetScript('OnEscapePressed', function(self) self:ClearFocus(); f:Hide() end)
    W.box = box
    -- UI-44f: the box lets go of his keys whenever Find closes (Close, a pick, a click outside, the Find button again)
    f:SetScript('OnHide', function() if box.ClearFocus then box:ClearFocus() end; ui.hintCheck(box) end)
    -- what the empty list says
    W.note = ui.text(f, 'grey', P.WIDTH - 20, 2)
    W.note:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -54)
    W.note:SetText(P.EMPTY)
    W.rows = {}
    for i = 1, P.ROWS do
        local r = ui.button(f)
        r:SetSize(P.WIDTH - 16, ROW_H)
        r:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -52 - (i - 1) * ROW_H)
        r.text = ui.text(r, 'small', P.WIDTH - 20, 1)
        r.text:SetPoint('LEFT', r, 'LEFT', 2, 0)
        r.index = i
        r:SetScript('OnClick', function(self) P:announce('pick', self.index) end)
        r:SetScript('OnEnter', function(self) if self.words then ui.tooltip(self, self.words, {}) end end)
        r:SetScript('OnLeave', function() ui.hideTooltip() end)
        r:Hide()
        W.rows[i] = r
    end
    f:Hide()
end

------------------------------------------------------------------------------------------- tiles and lines
local function tileAt(i)
    local t = W.tiles[i]
    if t then return t end
    local w = math.floor((P.WIDTH - 16 - 6) / 2)
    local b = ui.button(W.frame)
    b:SetSize(w, P.TILE_H)
    local bg = ui.texture(b)
    bg:SetAllPoints()
    bg:SetColorTexture(0.09, 0.11, 0.15, 1)
    b.title = ui.text(b, 'small', w - 12, 1)
    b.title:SetPoint('TOPLEFT', b, 'TOPLEFT', 6, -5)
    b.sub = ui.text(b, 'grey', w - 12, 1)
    b.sub:SetPoint('TOPLEFT', b, 'TOPLEFT', 6, -20)
    b.tile = i
    b:SetScript('OnClick', function(self) if self.onClick then self.onClick() end end)
    b:SetScript('OnEnter', function(self) if self.tip then ui.tooltip(self, self.title:GetText(), self.tip) end end)
    b:SetScript('OnLeave', function() ui.hideTooltip() end)
    W.tiles[i] = b
    return b
end
local function lineAt(i)
    local l = W.lines[i]
    if l then return l end
    local b = ui.button(W.frame)
    b:SetSize(P.WIDTH - 16, P.LINE_H)
    b.text = ui.text(b, 'small', P.WIDTH - 22, 1)
    b.text:SetPoint('LEFT', b, 'LEFT', 4, 0)
    b.line = i
    b:SetScript('OnClick', function(self) if self.onClick then self.onClick() end end)
    b:SetScript('OnEnter', function(self) if self.tip then ui.tooltip(self, self.text:GetText(), self.tip) end end)
    b:SetScript('OnLeave', function() ui.hideTooltip() end)
    W.lines[i] = b
    return b
end

local mapNames
local function where(r)
    if not (r and r.place) then return 'no place known' end
    local yd = FS.ask('Travel', 'yards', r.place)
    if yd then return math.floor(yd + 0.5) .. ' yd' end
    mapNames = mapNames or FS.ask('Quest data', 'mapNames') or {}
    return mapNames[r.place.map] or 'far'
end

-- The empty search's view: {lines = {{text, color, onClick, tip, more}}, tiles = {{title, sub, onClick, tip}}, back}.
local function partyNames()
    local t = FS.ask('Find', 'tiles') or {}
    return t
end
function P.emptyView()
    local out = {tiles = {}, lines = {}}
    local function line(text, color, onClick, tip) out.lines[#out.lines + 1] = {text = text, color = color, onClick = onClick, tip = tip} end
    if view.cat == 'Trainers' and view.prof then
        out.back = {text = BACK .. 'Professions', onClick = function() view.prof = nil; view.profs = true; P.draw() end}
        for _, e in ipairs(FS.ask('Find', 'ranks', view.prof) or {}) do
            local color = e.learned and {0.55, 0.55, 0.55} or (e.ready and {1, 0.82, 0}) or (e.nearest and {0.44, 0.76, 0.8}) or nil
            local prof, word = view.prof, e.word
            line(e.text, color, function() P:announce('rank', prof, word) end, e.special and e.special.why and {e.special.why} or nil)
        end
        return out
    end
    if view.cat == 'Trainers' and view.profs then
        out.back = {text = BACK .. 'Trainers', onClick = function() view.profs = nil; P.draw() end}
        local list, mine = FS.ask('Find', 'professions')
        for i, p in ipairs(list or {}) do
            line(p .. MORE, i <= (mine or 0) and nil or {0.7, 0.72, 0.76}, function() view.prof = p; P.draw() end)
        end
        return out
    end
    if view.cat == 'Dungeons' then
        out.back = {text = BACK .. 'All', onClick = function() view.cat = nil; P.draw() end}
        local list = FS.ask('Find', 'lookup', 'dungeons', true) or {}
        table.sort(list, function(a, b)
            if (a.lo or 0) ~= (b.lo or 0) then return (a.lo or 0) < (b.lo or 0) end
            return tostring(a.name) < tostring(b.name)
        end)
        for _, r in ipairs(list) do
            line(r.words, P.FIT[r.fit or ''], function() P:announce('choose', r, 'dungeons') end, r.why and {r.why} or nil)
        end
        if #list == 0 then line('No dungeon entrance is known yet.', {0.55, 0.55, 0.55}) end
        return out
    end
    if view.cat then
        out.back = {text = BACK .. 'All', onClick = function() view.cat = nil; P.draw() end}
        for _, e in ipairs(FS.ask('Find', 'category', view.cat) or {}) do
            if e.professions then
                line(e.text .. MORE, nil, function() view.profs = true; P.draw() end)
            else
                local words = e.words
                line(e.text, nil, function() P:announce('go', words) end)
            end
        end
        return out
    end
    local t = partyNames()
    local v = t.vendor
    out.tiles[#out.tiles + 1] = {title = 'Nearest vendor: sell junk',
        sub = v and (tostring(v.name) .. ' \194\183 ' .. where(v)) or 'none known near you',
        onClick = function() if v then P:announce('choose', v, 'sell junk') else P:announce('go', 'sell junk') end end}
    local party = t.party or {}
    if #party > 0 then
        out.tiles[#out.tiles + 1] = {title = 'Party member' .. MORE, lit = view.partyOpen,
            sub = #party .. (#party == 1 and ' in your group' or ' in your group'),
            onClick = function() view.partyOpen = not view.partyOpen; P.draw() end}
    end
    out.partyLines = {}
    if view.partyOpen then
        for _, r in ipairs(party) do
            out.partyLines[#out.partyLines + 1] = {text = '  ' .. tostring(r.words), onClick = function() P:announce('choose', r, 'party member') end}
        end
    end
    out.cats = {}
    for _, c in ipairs(P.CATEGORIES) do
        local cat = c.cat
        out.cats[#out.cats + 1] = {title = c.text .. MORE, sub = c.sub, onClick = function() view.cat = cat; view.profs, view.prof = nil, nil; P.draw() end}
    end
    return out
end

------------------------------------------------------------------------------------------------------ drawing
local function hideAll()
    for _, t in ipairs(W.tiles) do t:Hide() end
    for _, l in ipairs(W.lines) do l:Hide(); l.onClick = nil; l.tip = nil end
end

local function drawEmpty()
    local f = W.frame
    local v = P.emptyView()
    local y = 54
    W.note:ClearAllPoints()
    W.note:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -y)
    W.note:Show()
    y = y + ui.textHeight(W.note, 12) + 6
    local ti, li, col = 0, 0, 0
    local tw = math.floor((P.WIDTH - 16 - 6) / 2)
    local function tile(e)
        ti = ti + 1
        local t = tileAt(ti)
        t.title:SetText(e.title)
        if e.lit then t.title:SetTextColor(1, 0.82, 0) else t.title:SetTextColor(1, 1, 1) end
        t.sub:SetText(e.sub or '')
        t.onClick, t.tip = e.onClick, e.tip
        t:ClearAllPoints()
        t:SetPoint('TOPLEFT', f, 'TOPLEFT', 8 + col * (tw + 6), -y)
        t:Show()
        col = col + 1
        if col == 2 then col = 0; y = y + P.TILE_H + 6 end
    end
    local function endRow() if col ~= 0 then col = 0; y = y + P.TILE_H + 6 end end
    local function line(e, x, top, w)
        li = li + 1
        local l = lineAt(li)
        l:SetWidth(w or (P.WIDTH - 16))
        l.text:SetWidth((w or (P.WIDTH - 16)) - 6)
        l.text:SetText(e.text)
        local c = e.color or {0.92, 0.92, 0.94}
        l.text:SetTextColor(c[1], c[2], c[3])
        l.onClick, l.tip = e.onClick, e.tip
        l:ClearAllPoints()
        l:SetPoint('TOPLEFT', f, 'TOPLEFT', x or 8, -(top or y))
        l:Show()
        if not top then y = y + P.LINE_H end
    end
    local width = P.WIDTH
    if v.back then
        line({text = v.back.text, color = {0.44, 0.76, 0.8}, onClick = v.back.onClick})
        y = y + 2
        local n = #v.lines
        if n > P.PER_COL then                                        -- two columns, the panel twice as wide
            width = P.WIDTH * 2
            local per = math.ceil(n / 2)
            for i, e in ipairs(v.lines) do
                local c = math.floor((i - 1) / per)
                line(e, 8 + c * P.WIDTH, y + ((i - 1) % per) * P.LINE_H, P.WIDTH - 16)
            end
            y = y + per * P.LINE_H
        else
            for _, e in ipairs(v.lines) do line(e) end
        end
    else
        for _, e in ipairs(v.tiles) do tile(e) end
        endRow()
        for _, e in ipairs(v.partyLines or {}) do line(e) end
        if #(v.partyLines or {}) > 0 then y = y + 4 end
        for _, e in ipairs(v.cats or {}) do tile(e) end
        endRow()
    end
    y = y + 4
    line({text = 'Stop pointing', color = {0.7, 0.72, 0.76}, onClick = function() P:announce('stop') end})
    f:SetSize(width, y + 8)
end

local function show(results, words)
    if not W.frame then return end
    hideAll()
    local n = 0
    for i, r in ipairs(W.rows) do
        local res = results and results[i]
        if res then
            n = i
            r.words = res.words or res.name or '?'
            r.text:SetText(r.words)
            r:Show()
        else
            r.words = nil
            r:Hide()
        end
    end
    words = tostring(words or '')
    if n > 0 then
        W.note:Hide()
        W.frame:SetSize(P.WIDTH, 56 + P.ROWS * ROW_H)
    elseif #words >= 2 then
        W.note:ClearAllPoints()
        W.note:SetPoint('TOPLEFT', W.frame, 'TOPLEFT', 10, -54)
        W.note:SetText('Nothing found for "' .. words .. '".')
        W.note:Show()
        W.frame:SetSize(P.WIDTH, 56 + P.ROWS * ROW_H)
    else
        W.note:SetText(P.EMPTY)
        drawEmpty()
    end
end
function P.draw()
    local results, words = FS.ask('Find', 'results')
    if (W.box and (W.box:GetText() or '') == '') then results, words = {}, '' end
    show(results, words)
end

P:listen('Core.ready', function() build() end)
P:listen('Companion.find', function()
    if not W.frame then return end
    if W.frame:IsShown() then
        W.frame:Hide()
    else
        view = {}
        P.draw()
        W.frame:Show()
        -- UI-44f (11-29: "put the cursor in the search box when i hit find so i can just start typing immediately"):
        -- opened, the box has his keys at once; Escape, Enter or closing Find lets go of them
        if W.box.SetFocus then W.box:SetFocus() end
        ui.hintCheck(W.box)
    end
end)
P:listen('Find.results', function(results, words) if W.frame then show(results, words) end end)
P:listen('Find.picked', function() if W.frame then W.frame:Hide() end end)
P:listen('Find.browse', function() if W.frame then W.frame:Hide() end end)          -- UI-28c: Browse takes it from here
P:answer('view', function() return P.emptyView() end)
