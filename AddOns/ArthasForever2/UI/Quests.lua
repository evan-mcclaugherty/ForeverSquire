-- Quests: the big window's Quest planner (QUEST-07f, 11-24, "the rest of Q3 ... the Quest planner tab"). The router's
-- picks on the map he is on with their numbers and reasons, what it skips and why (a finale's guard too, QUEST-17b),
-- the quests to let go (QUEST-15a), the dungeons ready (QUEST-09), the stories he has begun, and the measured numbers
-- underneath (QUEST-17e). The page is a list of lines (QP.lines, also the tests and /af quests); the frame only draws.
local _, NS = ...
local G, U = NS.Game, NS.U
local QP = {}
NS.QuestsPage = QP

QP.ROW_H = 18
QP.MAX_ROWS = 26
QP.COLS = {{key = 'a', w = 90}, {key = 'b', w = 70}}

local S = {offset = 0, dirty = false}
QP.state = S
local W = {rows = {}}
QP.widgets = W

local function look() return NS.Look end
local function route() return NS.store and NS.store:get('questRoute', G.charKey()) end
local function mapName(map)
    local info = map and G.call('C_Map.GetMapInfo', map)
    return type(info) == 'table' and info.name or (map and ('map ' .. tostring(map))) or 'this map'
end
local function modeName(m) return m == 'story' and 'Story' or (m == 'speed' and 'Speed' or 'Auto') end
local function perMin(r) return r and r.rate and (r.rate .. ' a min') or '' end
local function mins(r) return r and r.mins and (r.mins .. ' min') or '' end

-- JOURNEY-01..03: the whole level's plan, each step done, crossed off (and why) or to do, the next one marked.
function QP.planLines()
    local out = {}
    local function add(text, a, b, tone, kind) out[#out + 1] = {text = text, a = a, b = b, tone = tone, kind = kind} end
    local LP = NS.LevelPlan
    local p = LP and LP.get and LP.get()
    if not p then return out end
    local st = LP.status(p)
    if not st then return out end
    add(string.format('Level %d to %d plan: %d steps', p.level, p.level + (tonumber(p.levels) or 1), st.total),
        tostring(p.planned or 0) .. ' XP planned', 'about ' .. tostring(p.mins or 0) .. ' min', nil, 'head')
    add(string.format('%d done, %d crossed off, %d to do. Made %s; it changes only at your next level, on Replan, or when '
        .. 'you leave it and say so.', st.done, st.crossed, st.total - st.done - st.crossed,
        p.why == 'replan' and 'on your Replan' or (p.why == 'off' and 'when you left the old one' or 'when the level began')),
        nil, nil, 'soft')
    local words = {pick = 'Pick up', obj = 'Do', turn = 'Turn in', learn = 'Learn'}                  -- JOURNEY-16
    for _, e in ipairs(st.steps) do
        local s = e.s
        local text = string.format('%d. %s %s', e.n, words[s.kind] or tostring(s.kind), tostring(s.title))
            .. ((s.kind == 'pick' and s.giver) and (' \194\183 ' .. tostring(s.giver)) or '')
            .. (s.ahead and (' (for level ' .. tostring(s.ahead) .. ')') or '')                              -- JOURNEY-11
        if e.state == 'done' then add(text, 'done', nil, 'soft')
        elseif e.state == 'crossed' then add(text, 'crossed off', tostring(e.why or ''), 'soft')
        elseif e.state == 'background' then add(text, 'in the background', nil, 'soft')                   -- JOURNEY-15
        elseif e.state == 'waits' then add(text, 'waits for your ' .. tostring(e.why or 'level'), nil, 'soft')   -- JOURNEY-11
        elseif st.first and e.n == st.first.n then add(text, 'next', s.xp and (tostring(s.xp) .. ' XP') or nil, 'gold')
        else add(text, nil, s.xp and (tostring(s.xp) .. ' XP') or nil) end
    end
    -- JOURNEY-01b: the last levels' plans against the minutes they took
    local log = LP.logLines and LP.logLines() or {}
    if #log > 0 then
        add('Last levels: planned against real', nil, nil, nil, 'head')
        for i = 1, math.min(5, #log) do add(log[i], nil, nil, 'soft') end
    end
    return out
end

-- JOURNEY-04 (11-27: "we have budgets for crafting, training, etc.... and we never leat that money go"): the gold each
-- budget holds now, as the planner held it (Core/Planner.lua: training first, then the 150 push), and what is free.
function QP.budgetLines()
    local out = {}
    local plan, key = NS.plan, G.charKey()
    if type(plan) ~= 'table' or not key then return out end
    local money = U and U.money or function(c) return tostring(c) end
    local training = plan.reserved and plan.reserved[key] or 0
    local push = plan.pushHold and plan.pushHold[key] or 0
    local ball = plan.moneyBall and plan.moneyBall[key]
    local parts = {'Training ' .. money(training) .. ' held'}
    if push > 0 then parts[#parts + 1] = 'Crafting (the 150 push) ' .. money(push) .. ' held' end
    if ball then parts[#parts + 1] = 'free for flips, gear and crafts ' .. money(ball) end
    out[1] = {text = 'Budgets', kind = 'head'}
    out[2] = {text = table.concat(parts, ' \194\183 ') .. '. Held gold is never spent on anything else.', tone = 'soft'}
    return out
end

function QP.lines()
    local out = {}
    local function add(text, a, b, tone, kind) out[#out + 1] = {text = text, a = a, b = b, tone = tone, kind = kind} end
    for _, l in ipairs(QP.planLines()) do out[#out + 1] = l end                             -- JOURNEY-01
    for _, l in ipairs(QP.budgetLines()) do out[#out + 1] = l end                           -- JOURNEY-04
    local r = route()
    if type(r) ~= 'table' then
        add('The router has not weighed this map yet: it does when you come to a map, level, or your quest log changes.',
            nil, nil, 'soft')
        return out
    end
    add(mapName(r.map) .. ' · level ' .. tostring(r.level) .. ' · ' .. modeName(r.mode) .. ' mode', 'XP a minute', 'minutes',
        nil, 'head')
    add('The middle of the map: ' .. tostring(r.median or 0) .. ' XP a minute. A quest at half of it or better is taken; '
        .. 'every story step in story mode, every dungeon quest.', nil, nil, 'soft')

    if type(r.session) == 'table' then                                                    -- QUEST-12a
        add('Session: ' .. tostring(r.session.left) .. ' of ' .. tostring(r.session.minutes) .. ' minutes left; the picks take '
            .. tostring(r.session.used) .. ', then ' .. tostring(r.session.inn and r.session.inn.name or 'an inn') .. ' ('
            .. tostring(r.session.innMin) .. ' min)', nil, nil, 'gold')
    end
    add('Taken (' .. #(r.take or {}) .. ')', nil, nil, nil, 'head')
    for _, t in ipairs(r.take or {}) do
        local why = (t.why ~= 'worth it' and ('  (' .. tostring(t.why) .. ')') or '')
            .. ((t.rested or 0) > 0 and ('  +' .. tostring(t.rested) .. ' rested') or '')                 -- QUEST-12c
        local tone = (t.why == 'story step' and 'gold') or (tostring(t.why):find('^dungeon') and 'good')
            or ((tostring(t.why):find('^profession') or tostring(t.why):find('^reputation')) and 'gold') or nil   -- QUEST-14
        add(tostring(t.title) .. (t.elite and ' (elite)' or '') .. ' · ' .. tostring(t.giver or '?') .. why
            .. ((t.kxp or 0) > 0 and ('  [' .. tostring(t.qxp) .. ' + ' .. tostring(t.kxp) .. ' from kills]') or ''), perMin(t), mins(t), tone)
    end

    local g = r.guard
    if type(g) == 'table' then
        add('Story finale: ' .. tostring(g.title), 'level ' .. tostring(g.level), nil, nil, 'head')
        add('You would reach level ' .. tostring(g.projected) .. ' before it; its experience is full up to level '
            .. tostring(g.limit) .. ((g.held or 0) > 0 and (' · ' .. g.held .. ' side quest' .. (g.held == 1 and '' or 's')
            .. ' held back for it') or ''), nil, nil, (g.projected or 0) > (g.limit or 0) and 'bad' or 'good')
    end

    if #(r.drop or {}) > 0 then
        add('To let go (' .. #r.drop .. ')', nil, nil, nil, 'head')
        for _, d in ipairs(r.drop) do add('Abandon ' .. tostring(d.title) .. ': ' .. tostring(d.why), perMin(d), nil, 'bad') end
    end

    add('Skipped (' .. #(r.skip or {}) .. ')', nil, nil, nil, 'head')
    for _, s in ipairs(r.skip or {}) do
        local held = tostring(s.why):find('^would outgrow')
        add(tostring(s.title) .. ' — ' .. tostring(s.why), perMin(s), mins(s), held and 'gold' or 'grey')
    end

    local nx = NS.store and NS.store:get('questNext', G.charKey())                -- QUEST-07g
    if type(nx) == 'table' and type(nx.maps) == 'table' and #nx.maps > 0 then
        add('Where to quest next (this map: ' .. tostring(nx.here or 0) .. ' XP an hour)', 'XP an hour', 'trip', nil, 'head')
        for i, m in ipairs(nx.maps) do
            add(tostring(m.name) .. ': ' .. tostring(m.quests) .. ' quests, from ' .. tostring(m.giver),
                tostring(m.perHour), tostring(m.trip) .. ' min' .. (m.guessed and '?' or ''),
                (i == 1 and (m.perHour or 0) > (tonumber(nx.here) or 0)) and 'good' or nil)
        end
    end

    for _, l in ipairs(QP.partnerLines()) do out[#out + 1] = l end              -- QUEST-13f

    if #(r.ready or {}) > 0 then
        add('Dungeons ready', 'quests', 'best at', nil, 'head')
        for _, d in ipairs(r.ready) do add(tostring(d.name), tostring(d.carried), 'level ' .. tostring(d.best), 'good') end
    end

    local D = NS.QuestsDone
    local begun = {}
    for _, st in ipairs(D and D.storyProgress and D.storyProgress() or {}) do
        if not st.finished then begun[#begun + 1] = st end
    end
    if #begun > 0 then
        add('Stories begun', 'steps', nil, nil, 'head')
        for _, st in ipairs(begun) do
            add(tostring(st.zone) .. ': ' .. tostring(st.finale) .. (st.new and "  (Forever's own)" or ''),
                st.done .. ' of ' .. st.steps, nil, st.new and 'good' or nil)
        end
    end

    -- QUEST-11: the pantry
    local pan = NS.store and NS.store:get('pantry', G.charKey())
    if type(pan) == 'table' then
        add('Pantry: quest items for the next levels' .. (pan.goldHour and (' (worth: your farming at '
            .. NS.U.money(pan.goldHour) .. ' an hour)') or ''), 'count', 'most each', nil, 'head')
        if #(pan.items or {}) == 0 then add(pan.why or 'Nothing to lay up yet', nil, nil, 'soft') end
        for i, e in ipairs(pan.items or {}) do
            if i > 12 then add('... and ' .. (#pan.items - 12) .. ' more', nil, nil, 'soft'); break end
            local it = NS.QData and NS.QData.item(e.item)
            add(tostring(it and it.n or e.item) .. ' for ' .. tostring(e.title) .. ' (level ' .. tostring(e.level) .. ')',
                tostring(e.count), NS.U.money(e.maxEach))
        end
    end

    -- QUEST-12b: who to play next, by rested pool
    local RS = NS.Rested
    local rl = RS and RS.list and RS.list() or {}
    if #rl > 0 then
        add('Who to play next (rested, a share of a bar)', 'rested', 'level', nil, 'head')
        for i, e in ipairs(rl) do
            if i > 8 then break end
            add(RS.short(e.char) .. (e.char == G.charKey() and '  (playing)' or '') .. (e.measured and '' or '  (as at logout)'),
                string.format('%.2f', e.share), tostring(e.level or ''), i == 1 and 'good' or nil)
        end
    end

    -- QUEST-17c: the story ledger, account-wide
    local P = NS.Pace
    local lg = D and D.ledger and D.ledger(tonumber(G.call('UnitLevel', 'player')) or 1, P and P.fullWindow and P.fullWindow() or 0)
    if lg then
        add('Story ledger: ' .. lg.finished .. ' of ' .. lg.total .. ' stories finished on your characters', nil, nil, nil, 'head')
        if #lg.left > 0 then
            add('Outgrown here, nobody has finished them: left for your next character', 'finale', nil, 'soft')
            for i, st in ipairs(lg.left) do
                if i > 12 then add('... and ' .. (#lg.left - 12) .. ' more', nil, nil, 'soft'); break end
                add(tostring(st.zone) .. ': ' .. tostring(st.finale) .. (st.new and "  (Forever's own)" or ''),
                    'level ' .. tostring(st.level), nil, st.new and 'good' or nil)
            end
        end
    end

    add('Measured', nil, nil, nil, 'head')
    local window = P and P.fullWindow and P.fullWindow() or 0
    add('Quest experience is full up to ' .. window .. ' level' .. (window == 1 and '' or 's')
        .. ' above a quest (your turn-ins on every character; 0 until measured)', nil, nil, 'soft')
    local lvl = tonumber(G.call('UnitLevel', 'player')) or 1
    local gaps = 0
    for _, s in pairs(P and P.killTable and P.killTable() or {}) do
        if math.abs(s.lv - lvl) <= (P.KILL_LEVELS or 2) and s.k >= (P.PACE_MIN or 5) then gaps = gaps + 1 end
    end
    add('Experience a kill (the rested bonus out) known near your level at ' .. gaps .. ' level gap' .. (gaps == 1 and '' or 's')
        .. '; kill times at your own pace where five kills are known', nil, nil, 'soft')
    return out
end

-- The page as text (the tests, /af quests).
-- QUEST-13f: the partner: who, the link's age, the gap and who catches up, the quests shared and to share, the adventure.
function QP.partnerLines()
    local out = {}
    local function add(text, a, b, tone, kind) out[#out + 1] = {text = text, a = a, b = b, tone = tone, kind = kind} end
    local s = NS.store
    local p = s and s:get('partner', G.charKey())
    local pp = s and s:get('partnerPlan', G.charKey())
    if type(p) ~= 'table' or not p.name then return out end
    local age = math.max(0, math.floor(G.now() - (p.at or G.now())))
    add('Partner: ' .. tostring(p.name), 'level ' .. tostring(p.level or '?'), age < 60 and 'just now' or (math.floor(age / 60) .. ' min ago'),
        nil, 'head')
    if type(pp) ~= 'table' then
        add('Comparing your logs...', nil, nil, 'soft')
        return out
    end
    local gap = string.format('%.1f', math.abs(tonumber(pp.gap) or 0))
    local words = {together = 'Together: less than a level apart', behind = 'You catch up: ' .. gap .. ' levels behind',
        ahead = tostring(p.name) .. ' catches up: ' .. gap .. ' levels behind you; your quests wait',
        far = 'Too far apart to quest together: ' .. gap .. ' levels'}
    add(words[pp.mode] or tostring(pp.mode), nil, nil, pp.mode == 'together' and 'good' or 'gold')
    local QD = NS.QData
    local shared = {}
    for id in pairs(pp.shared or {}) do
        local q = QD and QD.quest(tonumber(id))
        shared[#shared + 1] = q and q.n or tostring(id)
    end
    table.sort(shared)
    if #shared > 0 then add('In both logs (' .. #shared .. '): ' .. table.concat(shared, ', '), nil, nil, 'good') end
    for _, sh in ipairs(pp.share or {}) do add('To share: ' .. tostring(sh.title), nil, nil, 'gold') end
    for _, th in ipairs(pp.theirs or {}) do add(tostring(p.name) .. ' has ' .. tostring(th.title) .. ': pick it up at '
        .. tostring(th.giver or 'its giver'), nil, nil, 'gold') end
    local adv = pp.adventure
    if type(adv) == 'table' and adv.name then
        add('Adventure: ' .. tostring(adv.name) .. ' · ' .. tostring(adv.quests) .. ' quests for you both'
            .. (adv.new and ', new to you both' or ''), tostring(adv.perHour) .. ' an hour', 'here ' .. tostring(adv.here or 0),
            (adv.perHour or 0) > (adv.here or 0) * 1.15 and 'good' or 'soft')
    end
    return out
end

function QP.text()
    local lines = {}
    for _, l in ipairs(QP.lines()) do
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

function QP.build(parent)
    if W.frame then return W.frame end
    local L = look()
    local f = CreateFrame('Frame', nil, parent)
    f:SetAllPoints(parent)
    L.fill(f, L.BG)
    W.frame = f
    W.title = L.words(f, 16, L.GOLD)
    W.title:SetPoint('TOPLEFT', 4, -4)
    W.title:SetText('Quests')
    W.sub = L.words(f, 11, L.SOFT)
    W.sub:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -3)
    W.sub:SetText("The quest router on this map: what it takes, what it skips and why, on your own measured pace")
    local rule = f:CreateTexture(nil, 'ARTWORK')
    rule:SetHeight(1)
    rule:SetPoint('TOPLEFT', 0, -40)
    rule:SetPoint('TOPRIGHT', 0, -40)
    rule:SetColorTexture(1, 0.82, 0, 0.25)
    local list = CreateFrame('Frame', nil, f)
    list:SetPoint('TOPLEFT', 0, -48)
    list:SetPoint('BOTTOMRIGHT', 0, 24)
    list:EnableMouseWheel(true)
    list:SetScript('OnMouseWheel', function(_, delta) QP.scroll(-(delta or 0) * 3) end)
    W.list = list
    local x = 0
    for j = #QP.COLS, 1, -1 do x = x + QP.COLS[j].w end
    for i = 1, QP.MAX_ROWS do
        local row = CreateFrame('Frame', nil, list)
        row:SetHeight(QP.ROW_H)
        row:SetPoint('TOPLEFT', list, 'TOPLEFT', 0, -(i - 1) * QP.ROW_H)
        row:SetPoint('TOPRIGHT', list, 'TOPRIGHT', 0, -(i - 1) * QP.ROW_H)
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
        for j = #QP.COLS, 1, -1 do
            local t = L.words(row, 11, L.SOFT, 'RIGHT')
            t:SetPoint('RIGHT', row, 'RIGHT', -cx - 4, 0)
            t:SetWidth(QP.COLS[j].w - 8)
            cols[j] = t
            cx = cx + QP.COLS[j].w
        end
        W.rows[i] = {row = row, zebra = zebra, line = line, label = label, cols = cols}
        row:Hide()
    end
    W.foot = L.words(f, 11, L.GREY)
    W.foot:SetPoint('BOTTOMLEFT', 4, 6)
    W.foot:SetPoint('BOTTOMRIGHT', -4, 6)
    W.foot:SetText('Gold: a story step, or a side quest held back for its finale  ·  Green: a dungeon quest, a dungeon ready  ·  '
        .. 'Red: a quest to let go')
    f:SetScript('OnShow', function() QP.refresh() end)
    return f
end

function QP.scroll(d)
    S.offset = math.max(0, (S.offset or 0) + (d or 0))
    QP.refresh()
end

local function visible(f)
    if not f then return false end
    if f.IsVisible then
        local v = f:IsVisible()
        if v ~= nil then return v and true or false end
    end
    return f:IsShown() and true or false
end
QP.visible = function() return visible(W.frame) end

function QP.refresh()
    if not visible(W.frame) then return end
    S.dirty = false
    local L = look()
    local all = QP.lines()
    S.offset = math.min(S.offset or 0, math.max(0, #all - QP.MAX_ROWS))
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
QP.WATCH = {questRoute = true, quests = true, questsDone = true, questNext = true, partner = true, partnerPlan = true}
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind) if QP.WATCH[kind] then S.dirty = true end end)
end)
function QP.tick() if S.dirty then QP.refresh() end end

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'quests', title = 'Quests', order = 2.8,
    build = function(parent) return QP.build(parent) end,
    refresh = function() QP.refresh() end,
    tick = function() QP.tick() end})

if NS.UI and NS.UI.commands then
    -- QUEST-12a: "/af session 30" fits the route to 30 minutes; "/af session off" ends it
    NS.UI.commands.session = function(rest)
        local R = NS.QuestRoute
        local n = tonumber((tostring(rest or ''):match('(%d+)')))
        if tostring(rest or ''):lower():find('off', 1, true) then
            R.startSession(nil); G.say('Session ended: the route is yours to the end again.')
        elseif n and n > 0 then
            R.startSession(n); G.say('Session: ' .. n .. ' minutes. The route keeps what fits and ends you at an inn.')
        else
            local left, minutes = R.sessionLeft()
            G.say(left and string.format('Session: %d of %d minutes left. /af session off ends it.', math.max(0, math.floor(left)), minutes)
                or 'No session. /af session 30 fits the route to 30 minutes.')
        end
    end
    -- QUEST-13f: "/af partner"
    NS.UI.commands.partner = function()
        local lines = QP.partnerLines()
        if #lines == 0 then
            G.say('No partner: in a party with another copy of the addon, partner mode starts by itself.')
            return
        end
        for _, l in ipairs(lines) do G.say(l.text .. ((l.a and l.a ~= '') and ('  ' .. l.a) or '') .. ((l.b and l.b ~= '') and ('  ' .. l.b) or '')) end
    end
    NS.UI.commands.quests = function()
        for line in (QP.text() .. '\n'):gmatch('([^\n]*)\n') do G.say(line) end
    end
end
