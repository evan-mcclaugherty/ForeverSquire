-- Professions: the big window's Professions page (PROF-68, 11-20, the overhaul: "the Professions tab ... then switch
-- the planner over"; "if so build it"). Each profession a character levels, its route stretch by stretch to the
-- profession's end (Rules/Routes.lua, the plan's own: PROF-62), how far along, the lessons and patterns on the way,
-- the materials the rest takes against what the characters hold and where the rest comes from, the gold still to spend
-- (to 150 apart, PROF-65), the patterns hunted at the house (PROF-69), and what blocks it, in red.
-- The page is a list of lines (PR.lines, also the tests and /af professions); the frame only draws them.
local _, NS = ...
local G, U = NS.Game, NS.U
local PR = {}
NS.ProfessionsPage = PR

PR.ROW_H = 18
PR.MAX_ROWS = 24
PR.LEFT_W = 190
PR.PROF_H = 34
PR.MATERIALS = 12            -- materials shown a profession, the most gold first (ours)
PR.COLS = {{key = 'a', w = 120, title = ''}, {key = 'b', w = 110, title = ''}}

local S = {prof = nil, offset = 0, dirty = false}
PR.state = S
local W = {profs = {}, rows = {}}
PR.widgets = W

local function short(char) return NS.Planner and NS.Planner.short(char) or tostring(char) end
local function money(c) return U.money(math.floor(math.max(0, tonumber(c) or 0))) end
local function look() return NS.Look end
local function ctxFor(char)
    if NS.Farming and NS.Farming.ctx then return NS.Farming.ctx(char) end
    return nil
end

-- Who levels what: each crafted profession's levelers (PROF-02, PROF-02a), the cook, and First Aid where switched on.
function PR.jobs()
    local store = NS.store
    if not store then return {} end
    local acct = store:get('settings', 'account') or {}
    local out, seen = {}, {}
    local function add(prof, char)
        if not (prof and char) or seen[prof .. '|' .. char] then return end
        seen[prof .. '|' .. char] = true
        out[#out + 1] = {prof = prof, char = char}
    end
    for prof, who in pairs(type(acct.levelers) == 'table' and acct.levelers or {}) do add(prof, who) end
    for prof, set in pairs(type(acct.alsoLevel) == 'table' and acct.alsoLevel or {}) do
        for c in pairs(type(set) == 'table' and set or {}) do add(prof, c) end
    end
    if acct.cook then add('Cooking', acct.cook) end
    for c, v in pairs(store.db.facts.settings or {}) do
        local s = type(v) == 'table' and v.v
        if type(s) == 'table' and s.firstAid == true then add('First Aid', c) end
    end
    table.sort(out, function(a, b)
        -- PROF-04f: the crafts, then Cooking, Fishing, First Aid
        local rank = NS.Prof and NS.Prof.profRank or function(p) return NS.Prof and NS.Prof.CRAFTS[p] and 1 or 2 end
        local pa, pb = rank(a.prof), rank(b.prof)
        if pa ~= pb then return pa < pb end
        if a.prof ~= b.prof then return a.prof < b.prof end
        return a.char < b.char
    end)
    return out
end

-- One profession's route, its hunted patterns and its context: {prof, char, skill, route, patterns, gathering}.
function PR.entry(job)
    local RT = NS.Routes
    local ctx = ctxFor(job.char)
    if not (RT and ctx) then return {prof = job.prof, char = job.char, missing = true} end
    local sk = ctx.view:get('skills', job.char)
    local skill = type(sk) == 'table' and type(sk[job.prof]) == 'table' and sk[job.prof].rank or nil
    local e = {prof = job.prof, char = job.char, skill = skill, ctx = ctx}
    if NS.Prof and NS.Prof.GATHERING and NS.Prof.GATHERING[job.prof] or job.prof == 'Fishing' then
        e.gathering = true
        return e
    end
    if not RT.recipes(job.prof)[1] then e.noData = true; return e end
    -- MONEY-02e: the 150 push's craft on its up-front route (PROF-70); the others' wait for it
    local Push = NS.Push
    local okT, t = pcall(function() return Push and Push.target(ctx) end)
    if okT and t then
        e.pushText = string.format("%s's %s", short(t.char), Push.craftsText(t))
        e.push = Push.isPushCraft(ctx, job.char, job.prof)
        e.paused = not e.push
    end
    local ok, r = pcall(function()
        if NS.Prof and NS.Prof.routeOf then return NS.Prof.routeOf(ctx, job.prof, job.char) end
        return RT.cached(ctx, job.prof, job.char, RT.GOAL)
    end)
    e.route = ok and r or nil
    e.err = not ok and tostring(r) or nil
    local okP, pv = pcall(RT.patternValues, ctx, job.prof, job.char)
    e.patterns = okP and pv or {}
    return e
end

local function colours(set)
    local out = {}
    for _, c in ipairs({'orange', 'yellow', 'green'}) do if set and set[c] then out[#out + 1] = c end end
    return table.concat(out, '/')
end

-- The page's lines for one profession: {kind = 'head'|'row', text, a, b, tone}.
function PR.lines(e)
    local out = {}
    local function head(text) out[#out + 1] = {kind = 'head', text = text} end
    local function row(text, a, b, tone) out[#out + 1] = {kind = 'row', text = text, a = a or '', b = b or '', tone = tone} end
    if not e then return out end
    if e.missing then row('Nothing read yet: log in once and open the profession window.', '', '', 'grey'); return out end
    if e.gathering then
        row(string.format('%s levels %s by %s (no route of crafts).', short(e.char), e.prof,
            e.prof == 'Fishing' and 'fishing' or 'gathering'), '', '', 'grey')
        return out
    end
    if e.noData then row("Forever's recipe list has nothing for " .. e.prof .. '.', '', '', 'grey'); return out end
    if e.err then row('The route could not be worked out: ' .. e.err, '', '', 'bad'); return out end
    local r = e.route
    if not r then return out end
    head(string.format('%s · %s %s → %d', e.prof, short(e.char), tostring(r.from or '?'), r.to or 300))
    if e.push then
        row('The 150 push: ranked by the gold it takes up front', '', '', 'gold')
        row('Gold up front to 150 (what is held counted free)', money(r.pocketTo150), '', 'gold')
        if (r.gatherTo150 or 0) > 0 then row('  of it, could be gathered or farmed', money(r.gatherTo150), '', 'soft') end
    elseif e.paused then
        row('Waits for the 150 push: ' .. tostring(e.pushText) .. ' comes first', '', '', 'grey')
    end
    -- PROF-61a: what his crafts give a craft, once measured (the legacy points' extra skill-ups show here)
    do
        local RT = NS.Routes
        local parts = {}
        for _, col in ipairs({'orange', 'yellow', 'green'}) do
            local k, m = RT.correction(e.ctx, e.prof, col)
            if m and (m.n or 0) >= RT.MEASURED then
                parts[#parts + 1] = string.format('%s %.2f a craft (%d)', col, (m.ups or 0) / math.max(1e-9, m.n),
                    math.floor((m.n or 0) + 0.5))
            end
        end
        if #parts > 0 then row('Points your crafts give: ' .. table.concat(parts, ', '), '', '', 'soft') end
    end
    if (r.from or 0) < 150 then row('Parts and lessons to 150', money(r.spendTo150), '', 'gold') end
    row('Parts and lessons to ' .. tostring(r.to or 300), money(r.spend), '', 'gold')
    row('Back from sales his scans confirmed', money(r.back), '', 'soft')
    -- the stretches, with the lessons and patterns learned on the way and the rank trainings
    head('The route')
    local li, ti = 1, 1
    for _, sg in ipairs(r.segments or {}) do
        while r.trainings and r.trainings[ti] and r.trainings[ti].at <= sg.from do
            local tr = r.trainings[ti]
            row(string.format('At %d: train %s %s (level %d)', tr.at, tr.word, e.prof, tr.level), '', '', 'soft')
            ti = ti + 1
        end
        while r.learns and r.learns[li] and r.learns[li].at <= sg.from do
            local l = r.learns[li]
            row('  Learn ' .. l.name, l.how == 'trainer' and 'trainer' or (l.how == 'vendor' and 'vendor pattern' or l.how),
                money(l.fee), 'soft')
            li = li + 1
        end
        row(string.format('%d–%d  %s', sg.from, sg.to, sg.recipe), string.format('%d crafts · %s', math.ceil(sg.crafts - 1e-6),
            colours(sg.colours)), money(sg.gold), (sg.colours and sg.colours.green and not sg.colours.yellow
            and not sg.colours.orange) and 'bad' or nil)
    end
    for _, b in ipairs(r.blockers or {}) do
        if (b.at or 0) > 0 then row('Stuck at ' .. b.at .. ': ' .. tostring(b.why), '', '', 'bad') end
    end
    -- the materials the rest takes, the most gold first
    local items = {}
    for item, s in pairs(r.sources or {}) do items[#items + 1] = {item = item, s = s} end
    table.sort(items, function(a, b)
        local ga, gb = a.s.need * (a.s.cost or 0), b.s.need * (b.s.cost or 0)
        if ga ~= gb then return ga > gb end
        return tostring(a.item) < tostring(b.item)
    end)
    if #items > 0 then
        head('Materials the rest takes')
        for i = 1, math.min(#items, PR.MATERIALS) do
            local x = items[i]
            local name = e.ctx and e.ctx:name(x.item) or tostring(x.item)
            local where = ({house = 'the house', vendor = 'a vendor', gather = 'gathered', held = 'held only',
                make = 'made'})[x.s.how] or tostring(x.s.how)
            row(string.format('%s: %d (held %d)', tostring(name), x.s.need, x.s.held), where,
                x.s.cost and (money(x.s.cost) .. ' each') or '', x.s.short and x.s.short > 0 and 'bad' or nil)
        end
        if #items > PR.MATERIALS then row(string.format('and %d more', #items - PR.MATERIALS), '', '', 'grey') end
    end
    for _, b in ipairs(r.blockers or {}) do
        if (b.at or 0) == 0 then row(tostring(b.why), '', '', 'bad') end
    end
    -- PROF-69: the patterns hunted at the house
    if e.patterns and #e.patterns > 0 then
        head('Patterns hunted at the house')
        for _, v in ipairs(e.patterns) do
            local why = v.unblocks and 'past a stuck stretch' or (v.greenOnly and 'instead of green' or ('saves ' .. money(v.save)))
            local usual = e.ctx and e.ctx:usual(v.item)
            row(string.format('%s (at %d)', v.name, v.at), why, usual and ('usually ' .. money(usual)) or 'not seen',
                (v.unblocks or v.greenOnly) and 'good' or nil)
        end
    end
    return out
end

function PR.data()
    local out = {}
    for _, job in ipairs(PR.jobs()) do out[#out + 1] = PR.entry(job) end
    return out
end

function PR.key(e) return e.prof .. '|' .. e.char end

-- The page as text (the tests, /af professions).
function PR.text(key)
    local d = PR.data()
    local lines = {}
    for _, e in ipairs(d) do
        if not key or PR.key(e) == key or e.prof == key then
            for _, l in ipairs(PR.lines(e)) do
                lines[#lines + 1] = (l.kind == 'head' and ('[' .. l.text .. ']') or l.text)
                    .. ((l.a ~= nil and l.a ~= '') and ('  ' .. l.a) or '') .. ((l.b ~= nil and l.b ~= '') and ('  ' .. l.b) or '')
            end
        end
    end
    if #lines == 0 then return 'No profession is leveled: switch one on in Settings.' end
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

function PR.build(parent)
    if W.frame then return W.frame end
    local L = look()
    local f = CreateFrame('Frame', nil, parent)
    f:SetAllPoints(parent)
    L.fill(f, L.BG)
    W.frame = f
    W.title = L.words(f, 16, L.GOLD)
    W.title:SetPoint('TOPLEFT', 4, -4)
    W.title:SetText('Professions')
    W.sub = L.words(f, 11, L.SOFT)
    W.sub:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -3)
    W.sub:SetText("Each profession's route to 300: the cheapest point at each skill, from Forever's own recipe list")
    local rule = f:CreateTexture(nil, 'ARTWORK')
    rule:SetHeight(1)
    rule:SetPoint('TOPLEFT', 0, -40)
    rule:SetPoint('TOPRIGHT', 0, -40)
    rule:SetColorTexture(1, 0.82, 0, 0.25)

    local left = CreateFrame('Frame', nil, f)
    left:SetPoint('TOPLEFT', 0, -48)
    left:SetPoint('BOTTOMLEFT', 0, 24)
    left:SetWidth(PR.LEFT_W)
    L.fill(left, L.PANEL)
    W.left = left

    local right = CreateFrame('Frame', nil, f)
    right:SetPoint('TOPLEFT', PR.LEFT_W + 10, -48)
    right:SetPoint('BOTTOMRIGHT', 0, 24)
    right:EnableMouseWheel(true)
    right:SetScript('OnMouseWheel', function(_, delta) PR.scroll(-(delta or 0) * 3) end)
    W.right = right
    local x = 0
    for j = #PR.COLS, 1, -1 do x = x + PR.COLS[j].w end
    W.colsW = x
    for i = 1, PR.MAX_ROWS do
        local row = CreateFrame('Frame', nil, right)
        row:SetHeight(PR.ROW_H)
        row:SetPoint('TOPLEFT', right, 'TOPLEFT', 0, -(i - 1) * PR.ROW_H)
        row:SetPoint('TOPRIGHT', right, 'TOPRIGHT', 0, -(i - 1) * PR.ROW_H)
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
        for j = #PR.COLS, 1, -1 do
            local t = L.words(row, 11, L.SOFT, 'RIGHT')
            t:SetPoint('RIGHT', row, 'RIGHT', -cx - 4, 0)
            t:SetWidth(PR.COLS[j].w - 8)
            cols[j] = t
            cx = cx + PR.COLS[j].w
        end
        W.rows[i] = {row = row, zebra = zebra, line = line, label = label, cols = cols}
        row:Hide()
    end
    W.empty = L.words(right, 12, L.SOFT)
    W.empty:SetPoint('TOPLEFT', 6, -8)
    W.empty:SetText('No profession is leveled: switch one on in Settings.')
    W.empty:Hide()
    W.foot = L.words(f, 11, L.GREY)
    W.foot:SetPoint('BOTTOMLEFT', 4, 6)
    W.foot:SetPoint('BOTTOMRIGHT', -4, 6)
    W.foot:SetText('Red: a green-only stretch, or what blocks the route  ·  Green: a pattern that would carry it further  ·  '
        .. 'Worked out again as skills, recipes and prices change')
    f:SetScript('OnShow', function() PR.refresh() end)
    return f
end

function PR.pick(key)
    if S.prof ~= key then S.offset = 0 end
    S.prof = key
    PR.refresh()
end

function PR.scroll(d)
    S.offset = math.max(0, (S.offset or 0) + (d or 0))
    PR.refresh()
end

local function visible(f)
    if not f then return false end
    if f.IsVisible then
        local v = f:IsVisible()
        if v ~= nil then return v and true or false end
    end
    return f:IsShown() and true or false
end
PR.visible = function() return visible(W.frame) end

-- The left list: a button a profession (its name, who, and the skill now), made as needed.
local function profButton(i)
    local L = look()
    local w = W.profs[i]
    if w then return w end
    local b = L.button(W.left, PR.LEFT_W - 12, PR.PROF_H - 2, '', 12)
    b:SetPoint('TOPLEFT', 6, -6 - (i - 1) * PR.PROF_H)
    local label = L.words(b, 12, L.PLAIN.text)
    label:SetPoint('TOPLEFT', 10, -4)
    local sub = L.words(b, 11, L.SOFT)
    sub:SetPoint('TOPLEFT', label, 'BOTTOMLEFT', 0, -2)
    w = {b = b, label = label, sub = sub}
    b:SetScript('OnClick', function() if w.key then PR.pick(w.key) end end)
    W.profs[i] = w
    return w
end

function PR.refresh()
    if not visible(W.frame) then return end
    S.dirty = false
    local L = look()
    local d = PR.data()
    local current
    for _, e in ipairs(d) do if PR.key(e) == S.prof then current = e end end
    current = current or d[1]
    S.prof = current and PR.key(current) or nil
    for i, e in ipairs(d) do
        local w = profButton(i)
        w.key = PR.key(e)
        w.label:SetText(e.prof)
        w.sub:SetText(short(e.char) .. (e.skill and (' · ' .. e.skill) or ''))
        L.lit(w.b, w.key == S.prof)
        L.tint(w.label, w.key == S.prof and L.LIT.text or L.PLAIN.text)
        w.b:Show()
    end
    for i = #d + 1, #W.profs do W.profs[i].b:Hide() end
    local all = PR.lines(current)
    S.offset = math.min(S.offset or 0, math.max(0, #all - PR.MAX_ROWS))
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
                L.tint(w.cols[1], l.tone == 'bad' and L.RED or L.SOFT)
                L.tint(w.cols[2], l.tone == 'bad' and L.RED or L.SOFT)
            end
            w.row:Show()
        end
    end
    if #d == 0 then W.empty:Show() else W.empty:Hide() end
end

-- A fact the page shows changed: drawn again at the window's next tick.
PR.WATCH = {skills = true, recipes = true, settings = true, bags = true, bank = true}
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind) if PR.WATCH[kind] then S.dirty = true end end)
end)
function PR.tick() if S.dirty then PR.refresh() end end

NS.WindowTabs = NS.WindowTabs or {}
table.insert(NS.WindowTabs, {key = 'professions', title = 'Professions', order = 2.7,
    build = function(parent) return PR.build(parent) end,
    refresh = function() PR.refresh() end,
    tick = function() PR.tick() end})

if NS.UI and NS.UI.commands then
    NS.UI.commands.professions = function(rest)
        for line in (PR.text(rest ~= '' and rest or nil) .. '\n'):gmatch('([^\n]*)\n') do G.say(line) end
    end
end
