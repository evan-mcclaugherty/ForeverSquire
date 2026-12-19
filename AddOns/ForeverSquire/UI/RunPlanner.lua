-- ForeverSquire UI: the run planner's window (squire/spec/farming.md; ArthasForever2's UI/RunPlanner.lua: FARM-31, 32, 34,
-- 36). The three questions, each answered already (a click changes one and the runs follow), the plan items to tick, up
-- to 3 runs best first each with its Go, the runs he kept with theirs, and "Keep this run" while a run is under way. It
-- shows only what the Run planner answers (`view`) and sends only his choices; it is opened by the planner.
local _, FS = ...
local W = FS.module('Run window', {
    job = "The run planner's window: the three questions, the runs found, Go and Keep.",
})
W.WIDTH, W.HEIGHT = 480, 540
W.CARD_H, W.NEEDS, W.KEPT = 74, 6, 3
local ui = FS.game.ui
local V = {cards = {}, kept = {}, q = {}, needs = {}}
W.widgets = V

local QUESTIONS = {
    {key = 'goal', title = 'What for', options = {{'mix', 'A bit of all'}, {'needs', 'Plan items'}, {'skill', 'Skill'},
                                                 {'gold', 'Gold'}, {'kills', 'Gold + kills'}}},
    {key = 'kinds', title = 'Gather', options = {{'both', 'Herbs and ore'}, {'herb', 'Herbs'}, {'mine', 'Ore'}}},
    {key = 'minutes', title = 'How long', options = {{15, '15 min'}, {30, '30 min'}, {60, '60 min'}}},
}
local GOLD, WHITE, SOFT = {1, 0.82, 0.2}, {1, 1, 1}, {0.7, 0.7, 0.7}

local function colour(t, c) if t and t.SetTextColor then t:SetTextColor(c[1], c[2], c[3]) end end
local function button(parent, w, h, label, font)
    local b = ui.button(parent)
    b:SetSize(w, h)
    local bg = ui.texture(b)
    bg:SetAllPoints()
    bg:SetColorTexture(0.16, 0.2, 0.26, 1)
    b.bg = bg
    b.text = ui.text(b, font or 'small', w - 6, 1)
    b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
    b.text:SetText(label)
    return b
end
local function lit(b, on)
    if b.bg then
        if on then b.bg:SetColorTexture(0.44, 0.36, 0.08, 1) else b.bg:SetColorTexture(0.16, 0.2, 0.26, 1) end
    end
    colour(b.text, on and GOLD or WHITE)
end

local function build()
    local f = ui.window(ui.frame('ForeverSquireRunPlanner'))
    f:SetSize(W.WIDTH, W.HEIGHT)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 40)
    f:SetFrameStrata('DIALOG')
    f:EnableMouse(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.05, 0.07, 1)            -- 11-29: solid; the board behind showed through
    local title = ui.text(f, 'title', W.WIDTH - 20, 1)
    title:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -8)
    title:SetText('Plan a run')
    V.sub = ui.text(f, 'small', W.WIDTH - 20, 1)
    V.sub:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -28)
    V.sub:SetText('Each answered already: a click changes it. Go starts the run: the trip there, then its spots.')
    local y = -46
    for _, q in ipairs(QUESTIONS) do
        local label = ui.text(f, 'small', 66, 1)
        label:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, y - 4)
        label:SetText(q.title)
        colour(label, GOLD)
        local row = {label = label, buttons = {}}
        local x = 80
        for i, o in ipairs(q.options) do
            local w = (q.key == 'goal') and ({84, 72, 44, 40, 96})[i] or 100
            local b = button(f, w, 20, o[2])
            b:SetPoint('TOPLEFT', f, 'TOPLEFT', x, y)
            local value = o[1]
            b:SetScript('OnClick', function() W:announce('set', q.key, value) end)
            row.buttons[#row.buttons + 1] = {b = b, value = value, x = x}
            x = x + w + 4
        end
        if q.key == 'minutes' then
            row.note = ui.text(f, 'grey', 110, 1)
            row.note:SetPoint('TOPLEFT', f, 'TOPLEFT', x + 6, y - 4)
        end
        V.q[q.key] = row
        row.y = y
        y = y - 26
    end
    V.needLabel = ui.text(f, 'small', 66, 1)
    V.needLabel:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, y - 4)
    V.needLabel:SetText('Items')
    colour(V.needLabel, GOLD)
    for i = 1, W.NEEDS do
        local b = button(f, 124, 20, '', 'small')
        b:SetPoint('TOPLEFT', f, 'TOPLEFT', 80 + ((i - 1) % 3) * 128, y - math.floor((i - 1) / 3) * 24)
        b:SetScript('OnClick', function(self) if self.item then W:announce('tick', self.item) end end)
        b:Hide()
        V.needs[i] = b
    end
    y = y - 52
    for i = 1, 3 do
        local card = ui.frame(nil, f)
        card:SetSize(W.WIDTH - 16, W.CARD_H)
        card:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, y - (i - 1) * (W.CARD_H + 4))
        local cbg = ui.texture(card)
        cbg:SetAllPoints()
        cbg:SetColorTexture(0.09, 0.11, 0.15, 1)
        local lines = {}
        for k = 1, 4 do
            local t = ui.text(card, k == 1 and 'normal' or 'small', W.WIDTH - 90, 1)
            t:SetPoint('TOPLEFT', card, 'TOPLEFT', 8, -4 - (k - 1) * 16)
            lines[k] = t
        end
        local go = button(card, 50, 22, 'Go', 'normal')
        go:SetPoint('RIGHT', card, 'RIGHT', -6, 0)
        local idx = i
        go:SetScript('OnClick', function() W:announce('go', idx); f:Hide() end)
        card:SetScript('OnEnter', function(self)
            local e = self.run
            if e and e.lines then ui.tooltip(self, tostring(e.lines[1]), {e.lines[2], e.lines[3], e.lines[4]}) end
        end)
        card:SetScript('OnLeave', function() ui.hideTooltip() end)
        card:Hide()
        V.cards[i] = {frame = card, lines = lines, go = go}
    end
    V.empty = ui.text(f, 'normal', W.WIDTH - 24, 3)
    V.empty:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, y - 8)
    V.empty:Hide()
    local ky = y - 3 * (W.CARD_H + 4) - 4
    V.keptLabel = ui.text(f, 'small', 200, 1)
    V.keptLabel:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, ky)
    V.keptLabel:SetText('Runs you kept')
    colour(V.keptLabel, GOLD)
    for i = 1, W.KEPT do
        local t = ui.text(f, 'small', W.WIDTH - 90, 1)
        t:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, ky - 16 - (i - 1) * 20)
        local b = button(f, 50, 18, 'Go')
        b:SetPoint('TOPRIGHT', f, 'TOPRIGHT', -10, ky - 14 - (i - 1) * 20)
        local idx = i
        b:SetScript('OnClick', function() W:announce('goKept', idx); f:Hide() end)
        t:Hide(); b:Hide()
        V.kept[i] = {text = t, go = b}
    end
    V.keep = button(f, 130, 20, 'Keep this run')
    V.keep:SetPoint('BOTTOMLEFT', f, 'BOTTOMLEFT', 8, 8)
    V.keep:SetScript('OnClick', function() W:announce('keep') end)
    V.close = button(f, 80, 20, 'Close')
    V.close:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -8, 8)
    V.close:SetScript('OnClick', function() f:Hide() end)
    f:Hide()
    V.frame = f
end

function W.draw()
    if not (V.frame and V.frame:IsShown()) then return end
    local v = FS.ask('Run planner', 'view') or {}
    local rank = v.rank or {}
    for key, row in pairs(V.q) do
        local x = 80
        for _, e in ipairs(row.buttons) do
            local shown = true
            if key == 'kinds' and not v.both then
                -- the gathering he has: with one skill only its own button, named with its rank (11-20: "where is 'Gather'?")
                shown = (e.value == 'herb' and rank.herb ~= nil) or (e.value == 'mine' and rank.mine ~= nil)
                if shown then
                    e.b.text:SetText(e.value == 'herb' and ('Herbs (Herbalism ' .. tostring(rank.herb) .. ')')
                        or ('Ore (Mining ' .. tostring(rank.mine) .. ')'))
                    e.b:SetWidth(160)
                end
            end
            if shown then
                e.b:ClearAllPoints()
                e.b:SetPoint('TOPLEFT', V.frame, 'TOPLEFT', key == 'kinds' and x or e.x, row.y)
                if key == 'kinds' then x = x + 104 end
                e.b:Show()
            else
                e.b:Hide()
            end
            lit(e.b, v[key] == e.value)
        end
    end
    if V.q.minutes.note then V.q.minutes.note:SetText(v.free and ('bags: ' .. v.free .. ' free') or '') end
    local needs = v.needs or {}
    for i, b in ipairs(V.needs) do
        local e = needs[i]
        if e then
            b.item = e.item
            b.text:SetText(string.format('%d %s', e.count or 0, tostring(e.name)))
            lit(b, e.on)
            b:Show()
        else
            b.item = nil
            b:Hide()
        end
    end
    if #needs == 0 then V.needLabel:Hide() else V.needLabel:Show() end
    local runs = v.runs or {}
    for i, card in ipairs(V.cards) do
        local run = (not v.working) and runs[i] or nil
        card.frame.run = run
        if run then
            for k, t in ipairs(card.lines) do t:SetText(run.lines and run.lines[k] or '') end
            card.frame:Show()
        else
            card.frame:Hide()
        end
    end
    if v.working then
        V.empty:SetText('Working out the runs...')
        V.empty:Show()
    elseif v.empty then
        V.empty:SetText(v.empty)
        V.empty:Show()
    else
        V.empty:Hide()
    end
    local kept = v.kept or {}
    for i, k in ipairs(V.kept) do
        local e = kept[i]
        if e then k.text:SetText(e.line or e.name); k.text:Show(); k.go:Show() else k.text:Hide(); k.go:Hide() end
    end
    if #kept == 0 then V.keptLabel:Hide() else V.keptLabel:Show() end
    if v.running then V.keep:Show() else V.keep:Hide() end
end

W:listen('Core.ready', build)
W:listen('Run planner.open', function()
    if not V.frame then return end
    V.frame:Show()
    W:announce('shown')
    W.draw()
end)
W:listen('Run planner.runs', W.draw)
W:listen('Farming.board', W.draw)
W:answer('shown', function() return V.frame ~= nil and V.frame:IsShown() end)
