-- DungeonsTab: the big window's Dungeons page (RULES.md QUEST-10b; 11-23: "this is a SEPARATE module just for dungeons
-- where you select the dungeon and just hit 'go'"). On the left each dungeon of his side in reach with how far along it
-- is; on the right the one picked: its range and best level, its entrance, its runs, each quest and where it stands, its
-- bosses in the run's order with the quests each serves; Go (QUEST-10c) and Entrance (UI-44a). The page is a list of
-- lines (DT.lines, also the tests and /af dungeons); the frame only draws them.
local _, NS = ...
local G = NS.Game
local DT = {}
NS.DungeonsPage = DT

DT.ROW_H = 18
DT.MAX_ROWS = 24
DT.LEFT_W = 190
DT.ITEM_H = 34
DT.COLS = {{key = 'a', w = 70}, {key = 'b', w = 150}}

local S = {pick = nil, offset = 0, dirty = false}
DT.state = S
local W = {items = {}, rows = {}}
DT.widgets = W

local function look() return NS.Look end
local function run() return NS.DungeonRun end

function DT.data() return run() and run().board() or {} end

local KIND_TONE = {log = 'good', pick = 'gold', step = 'gold', level = 'grey', done = 'grey', closed = 'bad', inside = 'soft',
    item = 'soft', unknown = 'soft'}
local KIND_WORD = {log = 'in your log', pick = 'to pick up', step = 'a step first', level = 'later', done = 'done',
    closed = 'closed', inside = 'inside', item = 'from an item', unknown = 'the journal'}

-- The objectives a quest not in his log will ask for (QuestieDB's), to place it at a boss.
local function plainObjectives(q)
    local QD = NS.QData
    local out = {}
    for _, m in ipairs(q and q.k or {}) do local mob = QD.mob(m); out[#out + 1] = {kind = 'monster', name = mob and mob.n} end
    for _, it in ipairs(q and q.i or {}) do local item = QD.item(it); out[#out + 1] = {kind = 'item', name = item and item.n} end
    for _, kc in ipairs(q and q.kc or {}) do local c = QD.mob(kc[1]); out[#out + 1] = {kind = 'monster', name = c and c.n} end
    return out
end

-- The page for one board entry, as lines {text, a, b, tone, kind}.
function DT.lines(e)
    local out = {}
    local function head(text, a, b) out[#out + 1] = {kind = 'head', text = text, a = a, b = b} end
    local function row(text, a, b, tone) out[#out + 1] = {kind = 'row', text = text, a = a or '', b = b or '', tone = tone} end
    if not e then
        row('No dungeon of your side starts within ' .. tostring(NS.DData and NS.DData.AHEAD or 10) .. ' levels of you.', nil, nil, 'soft')
        return out
    end
    local d = e.d
    head(e.name .. ' · levels ' .. tostring(d.lo or '?') .. '-' .. tostring(d.hi or '?') .. ' · best at ' .. tostring(e.best))
    row('Entrance: ' .. tostring(d.loc or '?') .. ((d.ent and d.ent[4] and d.ent[4] ~= '') and (' (' .. d.ent[4] .. ')') or ''),
        nil, nil, 'soft')
    local R = run()
    local rr = R and R.runs()[e.name]
    row(e.runs > 0 and ('Run ' .. e.runs .. (e.runs == 1 and ' time' or ' times')) or 'Never run: every dungeon at least once',
        nil, nil, e.runs > 0 and 'soft' or 'gold')
    if e.runs > 0 and not (type(rr) == 'table' and rr.inside) and e.carried > 0 then                      -- QUEST-10f
        local open = 0
        for _, s in ipairs(e.states) do if s.kind == 'log' and not s.complete then open = open + 1 end end
        if open > 0 then row('Second run: ' .. open .. ' quest' .. (open == 1 and '' or 's') .. ' to finish', nil, nil, 'gold') end
    end
    local g = R and R.current()
    if g and g.name == e.name then
        row('Go: ' .. #(g.picks or {}) .. ' to pick up' .. (#(g.waits or {}) > 0 and (', ' .. #g.waits .. ' waiting for a level') or '')
            .. '. The To do leads; Stop ends it.', nil, nil, 'good')
    end
    head('Quests (' .. #e.states .. ')', 'level', 'where it stands')
    local order = {log = 1, pick = 2, step = 3, level = 4, inside = 5, item = 6, unknown = 7, closed = 8, done = 9}
    local list = {}
    for _, s in ipairs(e.states) do list[#list + 1] = s end
    table.sort(list, function(a, b)
        if order[a.kind] ~= order[b.kind] then return (order[a.kind] or 99) < (order[b.kind] or 99) end
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return tostring(a.title) < tostring(b.title)
    end)
    for _, s in ipairs(list) do
        local where = s.text
        if s.kind == 'pick' and s.giver and s.giver.place then
            local info = G.call('C_Map.GetMapInfo', s.giver.place.map)
            where = 'pick up · ' .. tostring(s.giver.name or '?') .. (type(info) == 'table' and info.name and (' · ' .. info.name) or '')
        end
        row(tostring(s.title) .. ': ' .. where, s.level and ('level ' .. s.level) or '', KIND_WORD[s.kind] or s.kind,
            KIND_TONE[s.kind])
    end
    -- QUEST-10e: the bosses in the run's order, with the quests each serves
    local DD = NS.DData
    local order2 = DD.runOrder(e.name, R and R.walked(e.name))
    local serves, onWay = {}, {}
    for _, s in ipairs(e.states) do
        if s.kind ~= 'done' and s.kind ~= 'closed' then
            local q = NS.QData.quest(s.id)
            local placed = false
            for _, o in ipairs(plainObjectives(q)) do
                local b = DD.bossOf(order2, q, o)
                if b then
                    serves[b.n] = serves[b.n] or {}
                    local has = false
                    for _, t in ipairs(serves[b.n]) do if t == s.title then has = true end end
                    if not has then table.insert(serves[b.n], s.title) end
                    placed = true
                end
            end
            if not placed and #plainObjectives(q) > 0 then onWay[#onWay + 1] = s.title end
        end
    end
    head('Bosses, in the order of the run' .. ((R and R.walked(e.name)) and ' (as you met them last time)' or ' (the journal\'s)'))
    if #onWay > 0 then row('On the way: ' .. table.concat(onWay, ', '), nil, nil, 'soft') end
    for _, b in ipairs(order2) do
        row(b.n .. '. ' .. b.name .. (b.rare and ' (rare)' or '') .. (serves[b.n] and (': ' .. table.concat(serves[b.n], ', ')) or ''),
            nil, nil, serves[b.n] and 'good' or nil)
    end
    return out
end

function DT.find(name)
    for _, e in ipairs(DT.data()) do if e.name == name then return e end end
end
-- The page as text (the tests, /af dungeons [name]).
function DT.text(name)
    local d = DT.data()
    local lines = {}
    if not name or name == '' then
        for _, e in ipairs(d) do
            lines[#lines + 1] = e.name .. '  ' .. tostring(e.d.lo) .. '-' .. tostring(e.d.hi) .. '  ' .. e.status
                .. (e.runs == 0 and '  (never run)' or '')
        end
        if #lines == 0 then return 'No dungeon of your side in reach.' end
        return table.concat(lines, '\n')
    end
    local e
    for _, x in ipairs(d) do if x.name:lower():find(name:lower(), 1, true) then e = x; break end end
    for _, l in ipairs(DT.lines(e)) do
        lines[#lines + 1] = (l.kind == 'head' and ('[' .. l.text .. ']') or l.text)
            .. ((l.a ~= nil and l.a ~= '') and ('  ' .. l.a) or '') .. ((l.b ~= nil and l.b ~= '') and ('  ' .. l.b) or '')
    end
    return table.concat(lines, '\n')
end

---------------------------------------------------------------------------------------------------
-- The frame.

local function tone(name)
    local L = look()
    if name == 'good' then return {0.45, 0.85, 0.45} end
    if name == 'bad' then return L.RED end
    if name == 'grey' then return L.GREY end
    if name == 'gold' then return L.GOLD end
    if name == 'soft' then return L.SOFT end
    return L.WHITE
end

function DT.build(parent)
    if W.frame then return W.frame end
    local L = look()
    local f = CreateFrame('Frame', nil, parent)
    f:SetAllPoints(parent)
    L.fill(f, L.BG)
    W.frame = f
    W.title = L.words(f, 16, L.GOLD)
    W.title:SetPoint('TOPLEFT', 4, -4)
    W.title:SetText('Dungeons')
    W.sub = L.words(f, 11, L.SOFT)
    W.sub:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -3)
    W.sub:SetText("Each dungeon's quests and where they stand: pick one and Go gathers them, earlier steps too")
    local rule = f:CreateTexture(nil, 'ARTWORK')
    rule:SetHeight(1)
    rule:SetPoint('TOPLEFT', 0, -40)
    rule:SetPoint('TOPRIGHT', 0, -40)
    rule:SetColorTexture(1, 0.82, 0, 0.25)
    W.go = L.button(f, 90, 22, 'Go', 12)
    W.go:SetPoint('TOPRIGHT', -4, -10)
    W.go:SetScript('OnClick', function() DT.goPressed() end)
    W.ent = L.button(f, 90, 22, 'Entrance', 12)
    W.ent:SetPoint('RIGHT', W.go, 'LEFT', -6, 0)
    W.ent:SetScript('OnClick', function() DT.entrancePressed() end)

    local left = CreateFrame('Frame', nil, f)
    left:SetPoint('TOPLEFT', 0, -48)
    left:SetPoint('BOTTOMLEFT', 0, 24)
    left:SetWidth(DT.LEFT_W)
    L.fill(left, L.PANEL)
    W.left = left

    local right = CreateFrame('Frame', nil, f)
    right:SetPoint('TOPLEFT', DT.LEFT_W + 10, -48)
    right:SetPoint('BOTTOMRIGHT', 0, 24)
    right:EnableMouseWheel(true)
    right:SetScript('OnMouseWheel', function(_, delta) DT.scroll(-(delta or 0) * 3) end)
    W.right = right
    local x = 0
    for j = #DT.COLS, 1, -1 do x = x + DT.COLS[j].w end
    for i = 1, DT.MAX_ROWS do
        local row = CreateFrame('Frame', nil, right)
        row:SetHeight(DT.ROW_H)
        row:SetPoint('TOPLEFT', right, 'TOPLEFT', 0, -(i - 1) * DT.ROW_H)
        row:SetPoint('TOPRIGHT', right, 'TOPRIGHT', 0, -(i - 1) * DT.ROW_H)
        local zebra = row:CreateTexture(nil, 'BACKGROUND')
        zebra:SetAllPoints()
        zebra:SetColorTexture(1, 1, 1, 0.025)
        local line = row:CreateTexture(nil, 'ARTWORK')
        line:SetHeight(1)
        line:SetPoint('BOTTOMLEFT', 0, 1)
        line:SetPoint('BOTTOMRIGHT', 0, 1)
        line:SetColorTexture(1, 0.82, 0, 0.22)
        local label = L.words(row, 12, L.WHITE)
        label:SetPoint('LEFT', 6, 0)
        label:SetPoint('RIGHT', row, 'RIGHT', -(x + 6), 0)
        local cols, cx = {}, 0
        for j = #DT.COLS, 1, -1 do
            local t = L.words(row, 11, L.SOFT, 'RIGHT')
            t:SetPoint('RIGHT', row, 'RIGHT', -cx - 4, 0)
            t:SetWidth(DT.COLS[j].w - 8)
            cols[j] = t
            cx = cx + DT.COLS[j].w
        end
        W.rows[i] = {row = row, zebra = zebra, line = line, label = label, cols = cols}
        row:Hide()
    end
    W.foot = L.words(f, 11, L.GREY)
    W.foot:SetPoint('BOTTOMLEFT', 4, 6)
    W.foot:SetPoint('BOTTOMRIGHT', -4, 6)
    W.foot:SetText("Green: in your log, a boss your quests need  ·  Gold: to pick up, a step first  ·  Red: closed to you  ·  "
        .. "From Forever's dungeon journal")
    f:SetScript('OnShow', function() DT.refresh() end)
    return f
end

function DT.pick(name)
    if S.pick ~= name then S.offset = 0 end
    S.pick = name
    DT.refresh()
end
function DT.scroll(d)
    S.offset = math.max(0, (S.offset or 0) + (d or 0))
    DT.refresh()
end
-- Go on the picked dungeon, or Stop when it is the one Go gathers.
function DT.goPressed()
    local R = run()
    if not (R and S.pick) then return end
    local g = R.current()
    if g and g.name == S.pick then R.go(nil) else R.go(S.pick) end
    DT.refresh()
end
function DT.entrancePressed()
    local e = S.pick and DT.find(S.pick)
    local ent = e and e.d and e.d.ent
    if not (ent and NS.Find and NS.Find.goDungeon) then return end
    local text = NS.Find.goDungeon({name = e.name, map = ent[1], x = ent[2] / 100, y = ent[3] / 100})
    if text then G.say(text) end
end

local function visible(f)
    if not f then return false end
    if f.IsVisible then
        local v = f:IsVisible()
        if v ~= nil then return v and true or false end
    end
    return f:IsShown() and true or false
end
DT.visible = function() return visible(W.frame) end

local function item(i)
    local L = look()
    local w = W.items[i]
    if w then return w end
    local b = L.button(W.left, DT.LEFT_W - 12, DT.ITEM_H - 2, '', 12)
    b:SetPoint('TOPLEFT', 6, -6 - (i - 1) * DT.ITEM_H)
    local label = L.words(b, 12, L.PLAIN.text)
    label:SetPoint('TOPLEFT', 10, -4)
    local sub = L.words(b, 11, L.SOFT)
    sub:SetPoint('TOPLEFT', label, 'BOTTOMLEFT', 0, -2)
    w = {b = b, label = label, sub = sub}
    b:SetScript('OnClick', function() if w.key then DT.pick(w.key) end end)
    W.items[i] = w
    return w
end

-- The default pick: Go's dungeon, else the first ready, else the first with anything left.
function DT.defaultPick(d)
    local R = run()
    local g = R and R.current()
    if g then for _, e in ipairs(d) do if e.name == g.name then return e end end end
    for _, e in ipairs(d) do if e.status == 'ready' then return e end end
    for _, e in ipairs(d) do if e.left > 0 then return e end end
    return d[1]
end

function DT.refresh()
    if not visible(W.frame) then return end
    S.dirty = false
    local L = look()
    local d = DT.data()
    local current
    for _, e in ipairs(d) do if e.name == S.pick then current = e end end
    current = current or DT.defaultPick(d)
    S.pick = current and current.name or nil
    local R = run()
    local g = R and R.current()
    local maxItems = math.floor(((W.left.GetHeight and W.left:GetHeight()) or 500) / DT.ITEM_H)
    local shown = 0
    for i, e in ipairs(d) do
        if i <= math.max(1, maxItems) then
            shown = i
            local w = item(i)
            w.key = e.name
            w.label:SetText(e.name)
            w.sub:SetText(tostring(e.d.lo) .. '-' .. tostring(e.d.hi) .. ' · ' .. e.status .. (e.runs == 0 and ' · never run' or '')
                .. ((g and g.name == e.name) and ' · Go' or ''))
            L.lit(w.b, w.key == S.pick)
            L.tint(w.label, w.key == S.pick and L.LIT.text or L.PLAIN.text)
            w.b:Show()
        end
    end
    for i = shown + 1, #W.items do W.items[i].b:Hide() end
    if W.go then
        W.go:SetText((g and current and g.name == current.name) and 'Stop' or 'Go')
        if current then W.go:Enable() else W.go:Disable() end
    end
    local all = DT.lines(current)
    S.offset = math.min(S.offset or 0, math.max(0, #all - DT.MAX_ROWS))
    for i, w in ipairs(W.rows) do
        local l = all[i + S.offset]
        if not l then
            w.row:Hide()
        else
            w.label:SetText(l.text)
            w.cols[1]:SetText(l.a or '')
            w.cols[2]:SetText(l.b or '')
            if l.kind == 'head' then
                w.zebra:Hide(); w.line:Show()
                L.tint(w.label, L.GOLD)
            else
                w.line:Hide()
                if (i + S.offset) % 2 == 0 then w.zebra:Show() else w.zebra:Hide() end
                L.tint(w.label, tone(l.tone))
            end
            w.row:Show()
        end
    end
end

-- A fact the page shows changed: drawn again at the window's next tick.
DT.WATCH = {quests = true, questsDone = true, dungeonGo = true, dungeonRuns = true, dungeonWalk = true, dungeonHere = true,
    identity = true}
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind) if DT.WATCH[kind] then S.dirty = true end end)
end)
function DT.tick() if S.dirty then DT.refresh() end end

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'dungeons', title = 'Dungeons', order = 2.85,
    build = function(parent) return DT.build(parent) end,
    refresh = function() DT.refresh() end,
    tick = function() DT.tick() end})

if NS.UI and NS.UI.commands then
    -- QUEST-10b: "/af dungeons" lists them; "/af dungeons dead" prints the Deadmines' page
    NS.UI.commands.dungeons = function(rest)
        for line in (DT.text(rest) .. '\n'):gmatch('([^\n]*)\n') do G.say(line) end
    end
    -- QUEST-10c: "/af go deadmines" (a name's start) gathers it; "/af go stop" ends it
    NS.UI.commands.go = function(rest)
        local R = run()
        rest = tostring(rest or ''):lower()
        if rest == '' or rest == 'stop' then if R then R.go(nil) end; return end
        for _, e in ipairs(DT.data()) do
            if e.name:lower():find(rest, 1, true) then if R then R.go(e.name) end; return end
        end
        G.say('No dungeon of your side in reach is called "' .. rest .. '": /af dungeons lists them.')
    end
end
