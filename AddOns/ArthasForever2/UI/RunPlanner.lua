-- RunPlanner: the gathering run planner's window (FARM-31, FARM-32, FARM-34, FARM-36; 11-20: "1. run planner"). The
-- three questions, each answered already (a click changes one, the runs follow at once), then up to 3 runs, best
-- first, each with a Go; the runs he kept first, with what they really brought; "Keep this run" on the run under way.
-- Opened by "Plan a run" on the Make Money page, by a herb or ore "Gather N X" row's press (that item ticked), and by
-- FARM-35's "Plan the next run" row. The suggestions are Rules/RunPlan.lua's; the lines are RPL.lines (tests too).
local _, NS = ...
local G, U = NS.Game, NS.U
local RPL = {}
NS.RunPlanner = RPL

RPL.FRAME = 'ArthasForever2RunPlanner'
RPL.WIDTH, RPL.HEIGHT = 470, 520
RPL.CARD_H = 74
RPL.KEPT_MAX = 3
RPL.NEED_MAX = 6
local W = {cards = {}, kept = {}, q = {}, needs = {}}
RPL.widgets = W
local S = {goal = 'mix', kinds = 'both', minutes = 30, ticked = nil, runs = {}}
RPL.state = S

local function me() return G.charKey() end
local function money(c) return U.money(math.floor(math.max(0, tonumber(c) or 0))) end
local function db() return NS.store and NS.store.db or {} end
local function ctx() return NS.Farming and NS.Farming.ctx() end

-- The plans' items this character gathers (FARM-01's needs that a herb or ore of his gives).
function RPL.needs()
    local c = ctx()
    if not (c and NS.plan and NS.Farm and NS.RunPlan) then return {} end
    local ok, list = pcall(NS.Farm.needs, NS.plan, me(), c, NS.Farming.records())
    local q = NS.RunPlan.questions(c, ok and list or {})
    return q.needs, q
end

-- The ticked needs (all of them until he unticks one).
function RPL.tickedNeeds(needs)
    local out = {}
    for _, e in ipairs(needs or {}) do
        if S.ticked == nil or S.ticked[tostring(e.item)] then out[#out + 1] = e end
    end
    return out
end

local function freeSlots()
    local bags = NS.store and NS.store:get('bags', me())
    if bags and NS.Bag and NS.Bag.freeSlots then
        local ok, n = pcall(NS.Bag.freeSlots, bags)
        if ok then return n end
    end
    return nil
end

-- The options the core is asked with, from where he stands.
function RPL.opts(needs)
    local c = ctx()
    local R = NS.Route
    return {goal = S.goal, kinds = S.kinds, minutes = S.minutes, needs = RPL.tickedNeeds(needs),
        here = NS.Pos and NS.Pos.read() or nil, locate = NS.Arrow and NS.Arrow.locate or nil,
        faction = c and c:me().faction, travel = R and R.minutes or nil,
        extraSpots = R and R.gmSpots or nil, circuits = db().circuits, freeSlots = freeSlots()}
end

function RPL.compute()
    local c = ctx()
    if not (c and NS.RunPlan) then S.runs = {}; return S.runs end
    local needs = RPL.needs()
    S.needList = needs
    local ok, runs = pcall(NS.RunPlan.runs, c, RPL.opts(needs))
    S.runs = ok and runs or {}
    S.err = not ok and tostring(runs) or nil
    return S.runs
end

-- A run in lines: where and how long, what the time brings, the mobs and what else is there.
function RPL.lines(run, c)
    c = c or ctx()
    local function name(item) return c and c:name(item) or tostring(item) end
    local trip = (run.trip or 0) < 1 and 'here' or (math.floor(run.trip + 0.5) .. ' min away')
    local spots = {}
    for _, n in ipairs(run.nodes or {}) do spots[#spots + 1] = string.format('%s %d', n, run.spots[n] or 0) end
    local l1 = string.format('%s · %s · lap %d min · %s', run.zone, trip, math.floor(run.lap + 0.5), table.concat(spots, ', '))
    local bring = {}
    for _, e in ipairs(run.plan or {}) do
        bring[#bring + 1] = string.format('%s %d%s', name(e.item), math.floor(e.n + 0.5), e.done and ' ✓' or (' of ' .. e.need))
    end
    for prof, s in pairs(run.skillTo or {}) do
        if s.to > s.from then bring[#bring + 1] = string.format('%s %d → %d', prof, s.from, s.to) end
    end
    bring[#bring + 1] = 'about ' .. money(run.gold)
    local l2 = string.format('In %d min%s: %s', run.minutes, (run.trip or 0) >= 1 and (' (' .. math.floor(run.runMinutes + 0.5)
        .. ' there)') or '', table.concat(bring, ' · '))
    local l3parts = {}
    if run.mobs then l3parts[#l3parts + 1] = string.format('Mobs %d-%d (you %d)', run.mobs[1], run.mobs[2], run.level or 0) end
    l3parts[#l3parts + 1] = run.measured and string.format('from your %d laps', run.measuredLaps or 0) or 'estimated'
    if run.bagsFull then l3parts[#l3parts + 1] = string.format('bags: %d free for about %d stacks', run.freeSlots or 0, run.slots or 0) end
    local l3 = table.concat(l3parts, ' · ')
    local extra = {}
    if c and NS.RunPlan then
        local okW, there = pcall(NS.RunPlan.whileThere, c, run, {needs = RPL.tickedNeeds(S.needList),
            locate = NS.Arrow and NS.Arrow.locate or nil})
        for i, e in ipairs(okW and there or {}) do if i <= 3 then extra[#extra + 1] = e.text end end
        local okB, other = pcall(NS.RunPlan.betterGatherer, c, run)
        if okB and other then extra[#extra + 1] = NS.Planner.short(other) .. ' is set to gather ' .. name(run.plan[1].item) end
    end
    return {l1, l2, l3, #extra > 0 and ('While there: ' .. table.concat(extra, '; ')) or nil}
end

---------------------------------------------------------------------------------------------------
-- Starting a run (FARM-32): the farm pick of it, the trip there (Shortest Path when far: ROUTE-12), then its circuit
-- (Game/Route.lua: the run's nodes in its area); the farm panel counts its first plan item down (FARM-28).

function RPL.go(run)
    local FG = NS.Farming
    if not (FG and FG.pickRun and run) then return false end
    FG.pickRun(run)
    RPL.hide()
    local pick = FG.picked()
    local GP = NS.GatherPick
    local place = pick and GP and GP.placeOf and GP.placeOf(pick) or run.place
    if place and GP and GP.go then GP.go(place, pick and pick.label or run.zone) end
    local say = NS.Companion and NS.Companion.say or G.say
    local lines = RPL.lines(run)
    say('Run: ' .. tostring(lines[1]) .. '. ' .. tostring(lines[2]) .. '.')
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return true
end

-- FARM-36: the run under way kept by name (its zone and kinds), with what the session brought an hour so far.
function RPL.keep()
    local FG = NS.Farming
    local pick = FG and FG.picked()
    if not (pick and pick.kind == 'run' and pick.run) then return false end
    local s = FG.sofar and FG.sofar()
    local perHour = s and s.minutes and s.minutes >= 3 and math.floor((s.worth + s.coin) * 60 / s.minutes) or nil
    local d = db()
    d.keptRuns = type(d.keptRuns) == 'table' and d.keptRuns or {}
    local name = string.format('%s (%s)', tostring(pick.run.zone), ({both = 'herbs and ore', herb = 'herbs', mine = 'ore'})[pick.run.kinds or 'both'] or '')
    d.keptRuns[name] = {run = pick.run, perHour = perHour, at = G.now(), char = me()}
    local say = NS.Companion and NS.Companion.say or G.say
    say('Kept: ' .. name .. (perHour and (', about ' .. money(perHour) .. ' an hour so far') or '') .. '.')
    RPL.refresh()
    return true
end

---------------------------------------------------------------------------------------------------
-- The frame.

local QUESTIONS = {
    {key = 'goal', title = 'What for', options = {{'mix', 'A bit of everything'}, {'needs', 'Plan items'}, {'skill', 'Skill'}, {'gold', 'Gold'}}},
    {key = 'kinds', title = 'Gather', options = {{'both', 'Herbs and ore'}, {'herb', 'Herbs'}, {'mine', 'Ore'}}},
    {key = 'minutes', title = 'How long', options = {{15, '15 min'}, {30, '30 min'}, {60, '60 min'}}},
}

function RPL.build()
    if W.frame then return W.frame end
    local L = NS.Look
    local f = CreateFrame('Frame', RPL.FRAME, UIParent)
    f:SetSize(RPL.WIDTH, RPL.HEIGHT)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) self:StartMoving() end)
    f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
    L.fill(f, L.BG)
    W.title = L.words(f, 14, L.GOLD)
    W.title:SetPoint('TOPLEFT', 10, -8)
    W.title:SetText('Plan a run')
    W.sub = L.words(f, 11, L.SOFT)
    W.sub:SetPoint('TOPLEFT', 10, -26)
    W.sub:SetPoint('RIGHT', f, 'RIGHT', -10, 0)
    local y = -46
    for qi, q in ipairs(QUESTIONS) do
        local label = L.words(f, 11, L.GOLD)
        label:SetPoint('TOPLEFT', 10, y - 4)
        label:SetText(q.title)
        local row = {label = label, buttons = {}}
        local x = 80
        for oi, o in ipairs(q.options) do
            local w = (qi == 1) and ({118, 78, 52, 48})[oi] or 96
            local b = L.button(f, w, 20, o[2], 11)
            b:SetPoint('TOPLEFT', x, y)
            local value = o[1]
            b:SetScript('OnClick', function() S[q.key] = value; RPL.refresh(true) end)
            row.buttons[#row.buttons + 1] = {b = b, value = value}
            x = x + w + 4
        end
        if q.key == 'minutes' then
            row.note = L.words(f, 11, L.SOFT)
            row.note:SetPoint('TOPLEFT', x + 6, y - 4)
        end
        if q.key == 'kinds' then W.kindsY = y end
        W.q[q.key] = row
        y = y - 26
    end
    -- the plan items to tick (FARM-31: ticked from To do's gather asks)
    W.needLabel = L.words(f, 11, L.GOLD)
    W.needLabel:SetPoint('TOPLEFT', 10, y - 4)
    W.needLabel:SetText('Items')
    for i = 1, RPL.NEED_MAX do
        local b = L.button(f, 120, 20, '', 10)
        b:SetPoint('TOPLEFT', 80 + ((i - 1) % 3) * 124, y - math.floor((i - 1) / 3) * 24)
        b:SetScript('OnClick', function() RPL.tick(i) end)
        W.needs[i] = b
        b:Hide()
    end
    W.needsY = y
    y = y - 52
    W.cardsY = y
    for i = 1, RPL.TOP_SHOWN or 3 do
        local card = CreateFrame('Frame', nil, f)
        card:SetHeight(RPL.CARD_H)
        card:SetPoint('TOPLEFT', 8, y - (i - 1) * (RPL.CARD_H + 4))
        card:SetPoint('RIGHT', f, 'RIGHT', -8, 0)
        L.fill(card, L.PANEL)
        local lines = {}
        for k = 1, 4 do
            local t = L.words(card, k == 1 and 12 or 11, k == 1 and L.WHITE or L.SOFT)
            t:SetPoint('TOPLEFT', 8, -4 - (k - 1) * 16)
            t:SetPoint('RIGHT', card, 'RIGHT', -64, 0)
            lines[k] = t
        end
        local go = L.button(card, 50, 22, 'Go', 12)
        go:SetPoint('RIGHT', -6, 0)
        local idx = i
        go:SetScript('OnClick', function() RPL.go(S.runs[idx]) end)
        W.cards[i] = {frame = card, lines = lines, go = go}
        card:Hide()
    end
    W.empty = L.words(f, 12, L.SOFT)
    W.empty:SetPoint('TOPLEFT', 12, y - 8)
    W.empty:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    W.empty:SetWordWrap(true)
    W.empty:Hide()
    local ky = y - 3 * (RPL.CARD_H + 4) - 4
    W.keptLabel = L.words(f, 11, L.GOLD)
    W.keptLabel:SetPoint('TOPLEFT', 10, ky)
    W.keptLabel:SetText('Runs you kept')
    for i = 1, RPL.KEPT_MAX do
        local t = L.words(f, 11, L.SOFT)
        t:SetPoint('TOPLEFT', 12, ky - 16 - (i - 1) * 20)
        t:SetPoint('RIGHT', f, 'RIGHT', -70, 0)
        local b = L.button(f, 50, 18, 'Go', 11)
        b:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -10, ky - 14 - (i - 1) * 20)
        local idx = i
        b:SetScript('OnClick', function() local k = S.kept and S.kept[idx]; if k then RPL.go(k.run) end end)
        W.kept[i] = {text = t, go = b}
        t:Hide(); b:Hide()
    end
    W.keep = L.button(f, 130, 20, 'Keep this run', 11)
    W.keep:SetPoint('BOTTOMLEFT', 8, 8)
    W.keep:SetScript('OnClick', function() RPL.keep() end)
    W.close = L.button(f, 80, 20, 'Close', 11)
    W.close:SetPoint('BOTTOMRIGHT', -8, 8)
    W.close:SetScript('OnClick', function() RPL.hide() end)
    W.frame = f
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, RPL.FRAME) end
    f:Hide()
    return f
end

function RPL.tick(i)
    local e = S.needList and S.needList[i]
    if not e then return end
    if S.ticked == nil then
        S.ticked = {}
        for _, x in ipairs(S.needList) do S.ticked[tostring(x.item)] = true end
    end
    local k = tostring(e.item)
    S.ticked[k] = not S.ticked[k] or nil
    RPL.refresh(true)
end

-- Opened with the defaults each time (FARM-31), or with one item ticked (a gather row's) and the goal on the plans'
-- items; a character with one gathering skill gathers that (11-20: "where is 'Gather'?": the row stays, its one answer lit).
function RPL.show(item)
    RPL.build()
    S.ticked, S.goal, S.kinds, S.minutes = nil, 'mix', 'both', 30
    if item then S.ticked = {[tostring(U.itemId(item) or item)] = true}; S.goal = 'needs' end
    local c = ctx()
    local q = c and NS.RunPlan and select(2, RPL.needs())
    if q and not q.kinds then S.kinds = q.who.rank.herb and 'herb' or (q.who.rank.mine and 'mine' or 'both') end
    W.frame:ClearAllPoints()
    W.frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 40)
    W.frame:Show()
    RPL.refresh(true)
    return true
end
function RPL.hide() if W.frame then W.frame:Hide() end end
function RPL.isShown() return W.frame ~= nil and W.frame:IsShown() and true or false end

function RPL.refresh(recompute)
    if not (W.frame and W.frame:IsShown()) then return end
    local L = NS.Look
    if recompute or not S.runs then RPL.compute() end
    local needs, q = S.needList or {}, select(2, RPL.needs())
    W.sub:SetText('Each answered already: a click changes it. A run starts with Go: the trip there, then its circuit.')
    local rank = q and q.who and q.who.rank or {}
    local both = rank.herb ~= nil and rank.mine ~= nil
    for key, row in pairs(W.q) do
        for _, e in ipairs(row.buttons) do
            local shown = true
            if key == 'kinds' then
                -- the gathering he has: all three with both skills; else only his one, named with its rank
                if both then shown = true
                elseif e.value == 'herb' then shown = rank.herb ~= nil
                elseif e.value == 'mine' then shown = rank.mine ~= nil
                else shown = false end
                local t = rawget(e.b, 'afText')
                if t then
                    local text = ({both = 'Herbs and ore', herb = 'Herbs', mine = 'Ore'})[e.value]
                    if not both and e.value == 'herb' and rank.herb then text = 'Herbs (Herbalism ' .. rank.herb .. ')' end
                    if not both and e.value == 'mine' and rank.mine then text = 'Ore (Mining ' .. rank.mine .. ')' end
                    t:SetText(text)
                end
                if not both and shown then e.b:SetWidth(150) else e.b:SetWidth(96) end
            end
            if shown then e.b:Show() else e.b:Hide() end
            L.lit(e.b, S[key] == e.value)
        end
    end
    -- with only one, its button stands first in the row
    if not both then
        local kept = {}
        for _, e in ipairs(W.q.kinds.buttons) do if e.b:IsShown() then kept[#kept + 1] = e end end
        if kept[1] then kept[1].b:ClearAllPoints(); kept[1].b:SetPoint('TOPLEFT', W.frame, 'TOPLEFT', 80, W.kindsY) end
    else
        local x = 80
        for _, e in ipairs(W.q.kinds.buttons) do e.b:ClearAllPoints(); e.b:SetPoint('TOPLEFT', W.frame, 'TOPLEFT', x, W.kindsY); x = x + 100 end
    end
    local free = freeSlots()
    if W.q.minutes.note then W.q.minutes.note:SetText(free and ('bags: ' .. free .. ' free') or '') end
    for i, b in ipairs(W.needs) do
        local e = needs[i]
        if e then
            local on = S.ticked == nil or S.ticked[tostring(e.item)]
            rawget(b, 'afText'):SetText(string.format('%d %s', e.count, tostring(ctx() and ctx():name(e.item) or e.item)))
            L.lit(b, on and true or false)
            b:Show()
        else
            b:Hide()
        end
    end
    if #needs == 0 then W.needLabel:Hide() else W.needLabel:Show() end
    for i, card in ipairs(W.cards) do
        local run = S.runs[i]
        if run then
            local lines = RPL.lines(run)
            for k, t in ipairs(card.lines) do t:SetText(lines[k] or '') end
            card.frame:Show()
        else
            card.frame:Hide()
        end
    end
    if #S.runs == 0 then
        local why = 'No run for that: no herb or ore of your skill in a zone in reach gives it. Try another goal.'
        if not (rank.herb or rank.mine) then
            why = 'You gather no herbs or ore: the planner is for Herbalism and Mining.'
        elseif S.goal == 'needs' and #needs == 0 then
            why = 'Your plans ask for nothing you gather right now: pick "A bit of everything", "Skill" or "Gold".'
        end
        W.empty:SetText(S.err and ('The planner failed: ' .. S.err) or why)
        W.empty:Show()
    else
        W.empty:Hide()
    end
    S.kept = NS.RunPlan and NS.RunPlan.kept(db().keptRuns) or {}
    for i, k in ipairs(W.kept) do
        local e = S.kept[i]
        if e then
            k.text:SetText(string.format('%s%s', e.name, e.perHour and (' · about ' .. money(e.perHour) .. ' an hour') or ''))
            k.text:Show(); k.go:Show()
        else
            k.text:Hide(); k.go:Hide()
        end
    end
    if #S.kept == 0 then W.keptLabel:Hide() else W.keptLabel:Show() end
    local FG = NS.Farming
    local pick = FG and FG.picked and FG.picked()
    if pick and pick.kind == 'run' then W.keep:Show() else W.keep:Hide() end
end

-- FARM-35's row: its press opens the planner.
if NS.Act and NS.Act.kind then
    NS.Act.kind('runplan', {label = function(row) return row.title, 'ready' end,
        press = function() RPL.show(); return 'shown' end})
end

NS.UI = NS.UI or {}
NS.UI.commands = NS.UI.commands or {}
NS.UI.commands.run = function() RPL.show() end
