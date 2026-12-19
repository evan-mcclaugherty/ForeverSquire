-- ForeverSquire UI: the Make Money board (squire/spec/farming.md; ArthasForever2's MONEY-29 board, FARM-01, 13, 27).
-- What Farming offers, best first: what the plans need farmed (each with its ways, FARM-27's picker) and the spots for
-- gold (measured where measured, else the data's estimate, marked so). A click picks (FARM-13: the pick leads); Stop
-- ends the session and the pick (FARM-04a). It shows only what Farming answers and sends only picks and Stop.
local _, FS = ...
local B = FS.module('Money board', {
    job = 'The Make Money board: what to farm for your plans and for gold, best first; a click picks it.',
})
B.ROWS = 16
B.WIDTH = 460
local ROW = 30
local ui = FS.game.ui
local W = {}

local function line(r)
    local parts = {}
    if r.zone then
        local p = r.place
        parts[#parts + 1] = tostring(r.zone) .. ((p and p.x) and string.format(' %d, %d', math.floor(p.x + 0.5), math.floor(p.y + 0.5)) or '')
    end
    if r.trip then parts[#parts + 1] = r.trip < 1 and 'here' or (math.ceil(r.trip) .. ' min away') end
    if r.tooHigh then parts[#parts + 1] = 'over your level' end
    if r.far then parts[#parts + 1] = "the other side's land" end
    return table.concat(parts, '  ·  ')
end

local function fmt(c)
    c = math.floor(c or 0)
    local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds', s) end
    return c .. 'c'
end

-- The rows: the plans' items with their best ways first (up to 2 ways each), then the spots for gold.
function B.rows(data)
    local out = {}
    for _, w in ipairs(data.wants or {}) do
        out[#out + 1] = {head = string.format('For your plans: %d %s%s', w.count, tostring(w.name),
            w.forChar and (' (for ' .. tostring(w.forChar) .. ')') or '')}
        if #(w.ways or {}) == 0 then out[#out + 1] = {text = 'No spot known for it in your range yet.', sub = ''} end
        for i, way in ipairs(w.ways or {}) do
            if i > 2 then break end
            local n = way.perHour or 0
            out[#out + 1] = {text = way.text, sub = (n >= 10 and tostring(math.floor(n + 0.5)) or string.format('%.1f', n))
                .. ' an hour  ·  ' .. line(way), pick = {'item', w.item, i}}
        end
    end
    if #(data.spots or {}) > 0 then out[#out + 1] = {head = 'For gold, best first'} end
    for _, r in ipairs(data.spots or {}) do
        out[#out + 1] = {text = r.label, sub = string.format('%s an hour%s  ·  %s', fmt(r.perHour),
            r.estimate and ' (estimate)' or (r.measured == 'session' and ' (your sessions)' or ' (your loot)'), line(r)),
            pick = {'spot', r.key}, picked = data.pick and data.pick.key == r.key or nil}
    end
    -- FARM-26: what the cook makes to sell (sales our scans saw), made in a city on his press
    if #(data.cooks or {}) > 0 then out[#out + 1] = {head = 'Cook to sell'} end
    for _, c in ipairs(data.cooks or {}) do
        out[#out + 1] = {text = string.format('Cook %d %s', c.batch or 0, tostring(c.name)),
            sub = string.format('about %s profit a craft  ·  sells %.1f a day  ·  %s', fmt(c.profit), c.perDay or 0,
                (c.make or 0) >= 1 and ('you can make ' .. c.make .. ' now') or 'its parts are not in your bags or bank')}
    end
    return out
end

function B.draw()
    if not (W.frame and W.frame:IsShown()) then return end
    local data = FS.ask('Farming', 'board') or {}
    local p = data.pick
    W.status:SetText(data.session and (tostring(data.session.words) .. '  ·  ' .. tostring(data.session.why))
        or (p and ('Picked: ' .. tostring(p.label)) or 'Nothing picked: a click below picks a spot or an item to farm.'))
    W.rowsShown = B.rows(data)
    for i, r in ipairs(W.rows) do
        local e = W.rowsShown[i]
        if e then
            r.top:SetText(e.head or ((e.picked and '> ' or '') .. tostring(e.text)))
            if e.head then r.top:SetTextColor(1, 0.82, 0.2) else r.top:SetTextColor(1, 1, 1) end
            r.sub:SetText(e.sub or '')
            r.entry = e
            r:Show()
        else
            r.entry = nil
            r:Hide()
        end
    end
end

local function build()
    local f = ui.window(ui.frame('ForeverSquireMoneyBoard'))
    f:SetSize(B.WIDTH, 70 + B.ROWS * ROW)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 40)
    f:SetFrameStrata('DIALOG')
    f:EnableMouse(true)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.05, 0.07, 0.96)
    local title = ui.text(f, 'title')
    title:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -8)
    title:SetText('Make Money')
    W.status = ui.text(f, 'small', B.WIDTH - 20, 1)
    W.status:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -30)
    W.rows = {}
    for i = 1, B.ROWS do
        local r = ui.button(f)
        r:SetSize(B.WIDTH - 16, ROW - 2)
        r:SetPoint('TOPLEFT', f, 'TOPLEFT', 8, -48 - (i - 1) * ROW)
        -- 11-28: one line each inside the row, the full words on the hover
        r.top = ui.text(r, 'normal', B.WIDTH - 28, 1)
        r.top:SetPoint('TOPLEFT', r, 'TOPLEFT', 4, -2)
        r.sub = ui.text(r, 'grey', B.WIDTH - 28, 1)
        r.sub:SetPoint('TOPLEFT', r.top, 'BOTTOMLEFT', 0, -2)
        r:SetScript('OnEnter', function(self)
            local e = self.entry
            if e and not e.head then ui.tooltip(self, tostring(e.text), {e.sub ~= '' and e.sub or nil}) end
        end)
        r:SetScript('OnLeave', function() ui.hideTooltip() end)
        r:SetScript('OnClick', function(self)
            local e = self.entry
            if e and e.pick then
                B:announce('pick', e.pick[1], e.pick[2], e.pick[3])
                B.draw()
            end
        end)
        r:Hide()
        W.rows[i] = r
    end
    local function button(label, x, fn)
        local b = ui.button(f)
        b:SetSize(80, 20)
        b:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', x, 6)
        b.text = ui.text(b, 'small')
        b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
        b.text:SetText(label)
        b:SetScript('OnClick', fn)
        return b
    end
    W.close = button('Close', -8, function() f:Hide() end)
    W.stop = button('Stop farming', -96, function() B:announce('stop'); B.draw() end)
    W.plan = button('Plan a run', -184, function() B:announce('plan') end)              -- FARM-31
    f:Hide()
    W.frame = f
end

function B.toggle()
    if not W.frame then return end
    if W.frame:IsShown() then W.frame:Hide() else W.frame:Show(); B.draw() end
end

B:listen('Core.ready', build)
B:listen('Farming.openBoard', function() if W.frame then W.frame:Show(); B.draw() end end)
B:listen('Farming.board', B.draw)
B:listen('Companion.money', B.toggle)                 -- a Companion button for it, when its owner adds one
B:listen('Big window.money', function() if W.frame then W.frame:Show(); B.draw() end end)   -- its Make money page
B:slash('fsmoney', B.toggle)
B:answer('rows', function() return W.rowsShown end)
