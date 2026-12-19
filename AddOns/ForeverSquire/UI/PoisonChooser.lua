-- ForeverSquire UI: the poison chooser (squire/spec/characters.md, FIELD-08, 09; ArthasForever2's UI/Poisons.lua).
-- Shows what the Rogue module's `Rogue.chooser` says: the hand asked, every poison he holds for it (last time's pick
-- marked), Skip and Later. Each poison is one of the adapter's secure buttons ('Poison 1'..), armed by the Rogue module
-- with its macro (Q-SEC-18); this window only places and dresses them, and sends Skip and Later back. It holds secure
-- buttons, so it shows, hides and changes only out of a fight (Q-SEC-13).
local _, FS = ...
local P = FS.module('Poison chooser', {
    job = 'The window that asks which poison goes on each hand, hand by hand.',
})
local ui = FS.game.ui
P.ROWS, P.W, P.H = 8, 300, 26
local W = {buttons = {}}
local LAST, PLAIN, FLASH = {0.20, 0.35, 0.50}, {0.13, 0.145, 0.175}, {1, 0.45, 0.08}

local function build()
    if W.frame then return end
    local f = ui.frame('ForeverSquirePoisons')
    f:SetSize(P.W, 60 + P.ROWS * (P.H + 4) + 40)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 140)
    f:SetFrameStrata('DIALOG')
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.055, 0.06, 0.075, 0.96)
    local edge = ui.texture(f, 'BORDER')                           -- the poison row's orange (FIELD-05)
    edge:SetPoint('TOPLEFT', f, 'TOPLEFT', 0, 0)
    edge:SetPoint('TOPRIGHT', f, 'TOPRIGHT', 0, 0)
    edge:SetHeight(3)
    edge:SetColorTexture(FLASH[1], FLASH[2], FLASH[3], 1)
    W.title = ui.text(f, 'normal', P.W - 24, 1)
    W.title:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, -12)
    W.hint = ui.text(f, 'small', P.W - 24, 2)
    W.hint:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -4)
    for i = 1, P.ROWS do
        local b = ui.secure('Poison ' .. i)
        b:SetParent(f)
        b:SetSize(P.W - 24, P.H)
        b:ClearAllPoints()
        b:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, -54 - (i - 1) * (P.H + 4))
        local w = {button = b, face = ui.texture(b)}
        w.face:SetAllPoints()
        w.face:SetColorTexture(PLAIN[1], PLAIN[2], PLAIN[3], 1)
        w.count = ui.text(b, 'small')
        w.count:SetPoint('RIGHT', b, 'RIGHT', -8, 0)
        w.label = ui.text(b, 'normal', P.W - 90, 1)
        w.label:SetPoint('LEFT', b, 'LEFT', 8, 0)
        b:Hide()
        W.buttons[i] = w
    end
    local function plain(label, point, x, event)
        local b = ui.button(f)
        b:SetSize((P.W - 30) / 2, 24)
        b:SetPoint(point, f, point, x, 10)
        local face = ui.texture(b)
        face:SetAllPoints()
        face:SetColorTexture(PLAIN[1], PLAIN[2], PLAIN[3], 1)
        b.text = ui.text(b, 'small')
        b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
        b.text:SetText(label)
        b:SetScript('OnClick', function() P:announce(event) end)
        return b
    end
    W.skip = plain('Skip', 'BOTTOMLEFT', 12, 'skip')
    W.later = plain('Later', 'BOTTOMRIGHT', -12, 'later')
    f:Hide()
    W.frame = f
end

-- What the Rogue module says: nothing closes it.
function P.draw(v)
    if not W.frame then return end
    if not v then W.frame:Hide(); return end
    if v.putting then
        W.title:SetText('Putting ' .. tostring(v.putting) .. ' on your ' .. tostring(v.word) .. '...')
    else
        W.title:SetText('Your ' .. tostring(v.word) .. ': which poison?')
    end
    W.hint:SetText('Click one to put it on. Skip leaves this hand bare until the next town.')
    for i, w in ipairs(W.buttons) do
        local c = v.choices and v.choices[i]
        if c then
            w.label:SetText(tostring(c.name) .. (c.last and '   last time' or ''))
            w.count:SetText(tostring(c.count or ''))
            local col = c.last and LAST or PLAIN
            w.face:SetColorTexture(col[1], col[2], col[3], 1)
            w.button:Show()
        else
            w.button:Hide()
        end
    end
    W.skip.text:SetText('Skip the ' .. tostring(v.word))
    W.frame:Show()
end

P:listen('Core.ready', function() ui.whenCalm(P, build) end)
P:listen('Rogue.chooser', function(v) ui.whenCalm(P, function() build(); P.draw(v) end) end)
P:answer('shown', function() return W.frame ~= nil and W.frame:IsShown() == true end)
P:answer('lines', function()
    if not (W.frame and W.frame:IsShown()) then return nil end
    local out = {W.title:GetText()}
    for _, w in ipairs(W.buttons) do if w.button:IsShown() then out[#out + 1] = w.label:GetText() end end
    return out
end)
