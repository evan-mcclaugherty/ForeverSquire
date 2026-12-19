-- ForeverSquire UI: the dead weight window (squire/spec/items.md, BANK-23a; ArthasForever2's UI/Popups.lua P.dead).
-- Once each time the bank opens, what nothing can use or sell (Bags' list), each line with his three choices: Destroy
-- (one stack a click), Leave it (never asked again; Undo), Later (asked at the next bank visit; Undo). A line never moves
-- or vanishes on a click: it greys in place, saying what was done. Hovering a line shows the game's own tooltip of the
-- item and why it is listed. It only shows what Bags announces and sends his clicks back.
local _, FS = ...
local P = FS.module('Dead panel', {
    job = 'Shows the dead weight at the bank and sends his choice for each: destroy, leave it, later.',
})
P.ROWS, P.WIDTH, P.ROW_H = 10, 460, 22
local ui = FS.game.ui
local W = {rows = {}}
local view = {entries = {}, done = {}, states = {}}
local offset = 0
local GREY, INK = {0.5, 0.5, 0.5}, {1, 1, 1}

local function colour(t, c) if t.SetTextColor then t:SetTextColor(c[1], c[2], c[3]) end end

-- A line's words: the item, how many, where, and what was done to it.
function P.lineText(e, state)
    local where = {}
    for _, st in ipairs(e.stacks or {}) do where[st.place] = true end
    local at = (where.bank and where.bags) and 'bags and bank' or (where.bank and 'bank' or 'bags')
    return string.format('%s%s (%s)%s', tostring(e.name), (e.count or 1) > 1 and (' x' .. e.count) or '', at,
        state and ('  - ' .. tostring(view.states[state] or state)) or '')
end

local function button(parent, w, label)
    local b = ui.button(parent)
    b:SetSize(w, 18)
    b.bg = ui.texture(b)
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0.16, 0.2, 0.26, 0.95)
    b.text = ui.text(b, 'small')
    b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
    b.text:SetText(label)
    return b
end

local function build()
    local f = ui.window(ui.frame('ForeverSquireDeadWeight'))
    f:SetSize(P.WIDTH, 58 + P.ROWS * P.ROW_H + 40)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 120)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) self:StartMoving() end)
    f:SetScript('OnDragStop', function(self) self:StopMovingOrSizing() end)
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.96)
    W.title = ui.text(f, 'normal', P.WIDTH - 24, 1)
    W.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, -12)
    W.title:SetText('Nothing can use or sell these')
    W.hint = ui.text(f, 'small', P.WIDTH - 24, 2)
    W.hint:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, -30)
    W.hint:SetText('No vendor buys them and the house cannot sell them. Your choice for each:')
    for i = 1, P.ROWS do
        local r = ui.button(f)
        r:SetSize(P.WIDTH - 24, P.ROW_H - 2)
        r:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, -52 - (i - 1) * P.ROW_H)
        if r.EnableMouseWheel then r:EnableMouseWheel(true) end
        r:SetScript('OnMouseWheel', function(_, d) P.scroll((d or 0) > 0 and -1 or 1) end)
        local later = button(r, 52, 'Later')
        later:SetPoint('RIGHT', r, 'RIGHT', 0, 0)
        local leave = button(r, 64, 'Leave it')
        leave:SetPoint('RIGHT', later, 'LEFT', -4, 0)
        local kill = button(r, 60, 'Destroy')
        kill:SetPoint('RIGHT', leave, 'LEFT', -4, 0)
        local label = ui.text(r, 'small', P.WIDTH - 24 - 190, 1)
        label:SetPoint('LEFT', r, 'LEFT', 2, 0)
        local w = {frame = r, label = label, kill = kill, leave = leave, later = later}
        -- his click is the destroy's click (Q-SEC-08): the announcement reaches Bags inside it
        kill:SetScript('OnClick', function() if w.entry then P:announce('destroy', w.entry.item) end end)
        leave:SetScript('OnClick', function() if w.entry then P:announce('leave', w.entry.item) end end)
        later:SetScript('OnClick', function() if w.entry then P:announce('later', w.entry.item) end end)
        r:SetScript('OnEnter', function(self)
            local e = w.entry
            if not e then return end
            local id = FS.game.itemId(e.item)
            ui.itemTooltip(self, e.link or (id and ('item:' .. id)), {tostring(e.why)})
        end)
        r:SetScript('OnLeave', function() ui.hideTooltip() end)
        W.rows[i] = w
    end
    local close = button(f, 120, 'Close')
    close:SetSize(120, 24)
    close:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -12, 10)
    close:SetScript('OnClick', function() P:announce('close') end)
    f:Hide()
    W.frame = f
end

function P.draw()
    if not W.frame then return end
    local entries = view.entries or {}
    offset = math.max(0, math.min(offset, #entries - P.ROWS))
    for i, w in ipairs(W.rows) do
        local e = entries[offset + i]
        w.entry = e
        if not e then
            w.frame:Hide()
        else
            local state = (view.done or {})[e.item]
            w.label:SetText(P.lineText(e, state))
            colour(w.label, (state and state ~= 'destroying') and GREY or INK)
            w.leave.text:SetText(state == 'left' and 'Undo' or 'Leave it')
            w.later.text:SetText(state == 'later' and 'Undo' or 'Later')
            if state == 'destroyed' or state == 'destroying' then w.leave:Hide(); w.later:Hide() else w.leave:Show(); w.later:Show() end
            if state == 'destroyed' or state == 'left' or state == 'later' then w.kill:Hide() else w.kill:Show() end
            w.frame:Show()
        end
    end
end

function P.scroll(d)
    offset = math.max(0, offset + (d or 0))
    P.draw()
end

P:listen('Core.ready', build)
P:listen('Bags.dead', function(v)
    if not W.frame or type(v) ~= 'table' then return end
    local fresh = view.entries ~= v.entries
    view = v
    if fresh then offset = 0 end
    P.draw()
    W.frame:Show()
end)
P:listen('Bags.deadHide', function() if W.frame then W.frame:Hide() end end)
P:answer('debug', function() return {shown = W.frame ~= nil and W.frame:IsShown(), lines = #(view.entries or {})} end)
