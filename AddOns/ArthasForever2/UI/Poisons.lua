-- Poisons: the chooser the poison row's press opens (and /af poisons).
-- FIELD-08: a popup hand by hand, main hand then off hand, last time's pick marked. Skip leaves that
-- hand bare until the next town; "Later" closes it; pressed in combat, it asks after the fight.
-- FIELD-09 (ours): after a choice the next hand is asked 5 s later, or half a second after the cast
-- ends (Q-SPELL-11: about 3 s, ended by UNIT_SPELLCAST_SUCCEEDED, _FAILED or _INTERRUPTED).
-- Q-SEC-18: a poison goes on a weapon only through a secure macro button ("/use <poison>" then
-- "/use 16" or 17), one a poison held. Q-SEC-13: the buttons' attributes, and showing or hiding the
-- frame that holds them, only out of combat.
local _, NS = ...
local G = NS.Game
local P = {}
NS.Poisons = P

P.ROWS, P.W, P.H = 8, 300, 30
P.WAIT = 5                  -- FIELD-09 (ours): seconds before the next hand, longer than the 3 s cast
P.AFTER_CAST = 0.5          -- Q-SPELL-11: the cast's end, then this
P.FRAME = 'ArthasForever2Poisons'

local INK, WHITE, SOFT = {0.05, 0.06, 0.08}, {1, 1, 1}, {0.80, 0.83, 0.88}
local FLASH, LAST, PLAIN = {1, 0.45, 0.08}, {0.20, 0.35, 0.50}, {0.13, 0.145, 0.175}

-- Everything it remembers lives here, never on a frame (Q-UI-03).
local S = {hand = nil, choices = {}, wait = nil, afterCombat = false, hideAfterCombat = false, downAt = nil}
P.state = S
local W = {buttons = {}}
P.widgets = W

local function inCombat() return G.inCombat() end
local function words(parent, size, color)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size, '')
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetTextColor(color[1], color[2], color[3], 1)
    fs:SetJustifyH('LEFT')
    fs:SetWordWrap(false)
    return fs
end
local function fill(parent, c, a)
    local t = parent:CreateTexture(nil, 'BACKGROUND')
    t:SetAllPoints()
    t:SetColorTexture(c[1], c[2], c[3], a or 1)
    return t
end

-- Set an attribute only when its value changes (Q-SEC-11), never in combat (Q-SEC-13).
local function attr(b, k, v)
    if b:GetAttribute(k) ~= v then b:SetAttribute(k, v) end
end

function P.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', P.FRAME, UIParent)
    f:SetSize(P.W, 60 + P.ROWS * (P.H + 4) + 44)
    f:SetPoint('CENTER', UIParent, 'CENTER', 0, 140)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    fill(f, {0.055, 0.06, 0.075}, 0.96)
    local edge = f:CreateTexture(nil, 'BORDER')                 -- the poison row's orange (FIELD-05)
    edge:SetPoint('TOPLEFT', 0, 0)
    edge:SetPoint('TOPRIGHT', 0, 0)
    edge:SetHeight(3)
    edge:SetColorTexture(FLASH[1], FLASH[2], FLASH[3], 1)
    W.title = words(f, 14, WHITE)
    W.title:SetPoint('TOPLEFT', 12, -12)
    W.title:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    W.hint = words(f, 11, SOFT)
    W.hint:SetPoint('TOPLEFT', W.title, 'BOTTOMLEFT', 0, -4)
    W.hint:SetPoint('RIGHT', f, 'RIGHT', -12, 0)
    for i = 1, P.ROWS do
        local ok, b = pcall(CreateFrame, 'Button', P.FRAME .. 'Choice' .. i, f, 'SecureActionButtonTemplate')
        if not (ok and b) then b = CreateFrame('Button', P.FRAME .. 'Choice' .. i, f) end
        b:SetSize(P.W - 24, P.H)
        b:SetPoint('TOPLEFT', f, 'TOPLEFT', 12, -54 - (i - 1) * (P.H + 4))
        b:RegisterForClicks('AnyUp', 'AnyDown')                 -- Q-SEC-15
        local w = {button = b, bg = fill(b, PLAIN)}
        w.icon = b:CreateTexture(nil, 'ARTWORK')
        w.icon:SetSize(24, 24)
        w.icon:SetPoint('LEFT', 4, 0)
        w.count = words(b, 12, SOFT)
        w.count:SetPoint('RIGHT', b, 'RIGHT', -8, 0)
        w.count:SetJustifyH('RIGHT')
        w.label = words(b, 13, WHITE)
        w.label:SetPoint('LEFT', w.icon, 'RIGHT', 8, 0)
        w.label:SetPoint('RIGHT', w.count, 'LEFT', -8, 0)
        local hl = b:CreateTexture(nil, 'HIGHLIGHT')
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        b:SetScript('PreClick', function(self, _, down) NS.Game.secureGate(self, down) end)   -- Q-SEC-15b: one click acts
        b:SetScript('PostClick', function(_, _, down) P.chosen(i, down) end)
        W.buttons[i] = w
    end
    local function plain(text, point, x, fn)
        local b = CreateFrame('Button', nil, f)
        b:SetSize((P.W - 30) / 2, 26)
        b:SetPoint(point, x, 10)
        fill(b, PLAIN)
        local t = words(b, 12, SOFT)
        t:SetPoint('CENTER')
        t:SetJustifyH('CENTER')
        t:SetText(text)
        b:SetScript('OnClick', fn)
        return b, t
    end
    W.skip, W.skipText = plain('Skip', 'BOTTOMLEFT', 12, function() P.skip() end)
    W.later = plain('Later', 'BOTTOMRIGHT', -12, function() P.close() end)
    f:Hide()
    W.frame = f
    return f
end

function P.isShown() return W.frame and W.frame:IsShown() and true or false end

local function hide()
    S.hand, S.choices = nil, {}
    if not W.frame then return end
    if inCombat() then S.hideAfterCombat = true; return end    -- Q-SEC-13: it holds secure buttons
    S.hideAfterCombat = false
    W.frame:Hide()
end

-- The row's press and /af poisons. In a fight nothing on screen may change: it asks after (FIELD-08).
function P.open()
    if inCombat() then
        S.afterCombat = true
        return 'nothing', 'Poisons go on after this fight: the game does not let them be chosen during one.'
    end
    P.build()
    return P.step()
end

-- The next hand: the first bare one (main hand first) not skipped; none left closes it.
function P.step()
    if inCombat() then S.afterCombat = true; return 'nothing' end     -- Q-SEC-13
    S.wait = nil
    if not W.frame then P.build() end
    local hand = NS.Field.bare()[1]
    if not hand then
        hide()
        return 'nothing', 'Your weapons carry poison.'
    end
    local held = NS.Field.held()
    if #held == 0 then
        hide()
        return 'nothing', 'No poison in your bags: made on your next visit to a town.'      -- FIELD-10
    end
    S.hand = hand
    S.choices = {}
    W.title:SetText('Your ' .. hand.word .. ': which poison?')
    W.hint:SetText('Click one to put it on. Skip leaves this hand bare until the next town.')
    local last = NS.Field.last(hand.hand)
    for i, w in ipairs(W.buttons) do
        local p = held[i]
        local b = w.button
        if p then
            S.choices[i] = {item = p.item, name = p.name}
            -- Q-SEC-18: the poison used, then the hand's slot (the name; its id when not loaded yet)
            attr(b, 'type', 'macro')
            attr(b, 'macrotext', string.format('/use %s\n/use %d', p.name or ('item:' .. p.id), hand.slot))
            w.icon:SetTexture(p.icon)
            local marked = p.item == last
            w.label:SetText(tostring(p.name or p.item) .. (marked and '   last time' or ''))
            w.count:SetText(tostring(p.count))
            local c = marked and LAST or PLAIN
            w.bg:SetColorTexture(c[1], c[2], c[3], 1)
            b:Show()
        else
            attr(b, 'type', nil)
            attr(b, 'macrotext', nil)
            b:Hide()
        end
    end
    W.skipText:SetText('Skip the ' .. hand.word)
    S.hideAfterCombat = false
    W.frame:Show()
    return 'shown'
end

-- A poison picked: its macro has run (the secure click acts before PostClick). Remembered for the
-- hand; the next hand once the cast ends, else after P.WAIT (FIELD-09, Q-SPELL-11).
function P.chosen(i, down)
    local t = G.clock()
    if down then S.downAt = t
    elseif S.downAt and t - S.downAt < 2 then S.downAt = nil; return end   -- Q-SEC-15: one press acts once
    local c, hand = S.choices[i], S.hand
    if not (c and hand) then return end
    NS.Field.setLast(hand.hand, c.item)
    S.wait = {hand = hand.hand, at = t}
    W.title:SetText('Putting ' .. tostring(c.name or c.item) .. ' on your ' .. hand.word .. '...')
    C_Timer.After(P.WAIT, function()
        if S.wait and S.wait.at == t then pcall(P.step) end
    end)
end

function P.castEnded()
    local wait = S.wait
    if not wait then return end
    C_Timer.After(P.AFTER_CAST, function()
        if S.wait ~= wait then return end
        pcall(NS.Field.read)                                         -- the hand as it is now (FIELD-07)
        pcall(P.step)
    end)
end

-- Skip: this hand stays bare until the next town (FIELD-08), and the next hand is asked.
function P.skip()
    local hand = S.hand
    if not hand then return end
    NS.Field.skip(hand.hand)
    P.step()
end

-- Later: closed; the row stays, and its press opens it again.
function P.close()
    S.wait, S.afterCombat = nil, false
    hide()
end

for _, e in ipairs({'UNIT_SPELLCAST_SUCCEEDED', 'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED'}) do
    G.on(e, function(_, unit) if unit == 'player' then P.castEnded() end end)
end
G.on('PLAYER_REGEN_ENABLED', function()
    if S.afterCombat then
        S.afterCombat = false
        P.open()                                                     -- pressed in the fight: asked now
    elseif S.hideAfterCombat then
        hide()
    end
end)
