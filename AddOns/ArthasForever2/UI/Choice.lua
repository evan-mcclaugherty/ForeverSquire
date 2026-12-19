-- Choice: a small question with two answers, near the top of the screen (RULES.md QUEST-26h; 11-25: "for non spell
-- learning levels, can you just ask me or give me the option to stop questing if i want to just keep going?").
-- CH.ask(title, text, {label, fn}, {label, fn}, seconds): no answer in `seconds` takes the first. A click outside
-- leaves it open (it is a question, not a menu).
local _, NS = ...
local G = NS.Game
local CH = {}
NS.Choice = CH

local W = {}
CH.widgets = W
CH.WIDTH, CH.HEIGHT = 400, 112

function CH.build()
    if W.frame then return W.frame end
    local L = NS.Look
    local f = CreateFrame('Frame', 'ArthasForever2Choice', UIParent)
    f:SetSize(CH.WIDTH, CH.HEIGHT)
    f:SetPoint('TOP', UIParent, 'TOP', 0, -160)
    if f.SetFrameStrata then f:SetFrameStrata('DIALOG') end
    f:EnableMouse(true)
    L.fill(f, L.BG)
    local edge = f:CreateTexture(nil, 'BORDER')
    edge:SetColorTexture(L.GOLD[1], L.GOLD[2], L.GOLD[3], 0.8)
    edge:SetPoint('TOPLEFT'); edge:SetPoint('TOPRIGHT'); edge:SetHeight(2)
    W.title = L.words(f, 14, L.GOLD)
    W.title:SetPoint('TOPLEFT', 14, -12)
    W.text = L.words(f, 12, L.WHITE)
    W.text:SetPoint('TOPLEFT', 14, -34)
    W.text:SetPoint('RIGHT', f, 'RIGHT', -14, 0)
    if W.text.SetWordWrap then W.text:SetWordWrap(true) end
    W.a = L.button(f, 160, 24, '', 12)
    W.a:SetPoint('BOTTOMRIGHT', f, 'BOTTOM', -6, 12)
    W.a:SetScript('OnClick', function() CH.answer(1) end)
    W.b = L.button(f, 160, 24, '', 12)
    W.b:SetPoint('BOTTOMLEFT', f, 'BOTTOM', 6, 12)
    W.b:SetScript('OnClick', function() CH.answer(2) end)
    W.frame = f
    f:Hide()
    return f
end

local token = 0
function CH.ask(title, text, a, b, seconds)
    CH.build()
    token = token + 1
    local mine = token
    W.answers = {a, b}
    W.title:SetText(tostring(title or ''))
    W.text:SetText(tostring(text or ''))
    local at = rawget(W.a, 'afText'); if at then at:SetText(tostring(a and a[1] or 'Yes')) end
    local bt = rawget(W.b, 'afText'); if bt then bt:SetText(tostring(b and b[1] or 'No')) end
    W.frame:Show()
    if seconds and C_Timer and C_Timer.After then
        C_Timer.After(seconds, function() if token == mine and CH.shown() then CH.answer(1) end end)
    end
    return mine
end
function CH.answer(i)
    local list = W.answers or {}
    W.answers = nil
    if W.frame then W.frame:Hide() end
    local a = list[i]
    if a and type(a[2]) == 'function' then
        local ok, err = pcall(a[2])
        if not ok then G.say('the answer failed: ' .. tostring(err)) end
    end
end
function CH.shown() return W.frame ~= nil and W.frame:IsShown() and true or false end
