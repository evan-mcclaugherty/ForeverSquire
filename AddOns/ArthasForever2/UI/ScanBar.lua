-- ScanBar: the full scan's own small bar under the companion (AH-37): the scan's progress while it runs,
-- why a due scan waits, a Scan button when the game wants his click (Q-SEC-02), and the reload that
-- brings a scan's prices (AH-36: "the Sync button says which reload is due"). It writes the companion's
-- status line through NS.Companion.say. What it shows comes from NS.Scan.view(); it decides nothing.
-- At the auction house the big window may hide the companion (UI-15): the bar then sits under the big
-- window, or under the game's own auction window.
local _, NS = ...
local G = NS.Game
local B = {}
NS.ScanBar = B

B.WIDTH, B.HEIGHT = 312, 30
B.TICK = 0.5
B.SAY_EVERY = 45            -- the companion's status line clears after a minute (UI-13): said again while scanning
B.FRAME = 'ArthasForever2ScanBar'
B.RELOAD = 'ArthasForever2ScanReload'

local GOLD, SOFT, INK = {1, 0.82, 0}, {0.80, 0.83, 0.88}, {0.05, 0.06, 0.08}
local ACCENT, MUTED = {0.36, 0.70, 1.0}, {0.13, 0.145, 0.175}

local W = {}
B.widgets = W
local state = {saidAt = nil, said = nil}
B.state = state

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

local function tip(owner, text)
    local t = GameTooltip
    if not t or not text or text == '' then return end
    t:SetOwner(owner, 'ANCHOR_BOTTOM')
    t:ClearLines()
    t:SetText(text, 1, 1, 1, 1, true)
    t:Show()
end
local function untip() if GameTooltip then GameTooltip:Hide() end end

function B.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', B.FRAME, UIParent)
    f:SetSize(B.WIDTH, B.HEIGHT)
    -- UI-47a (11-18: a Plater nameplate's blue bar and "0" read through it as if part of it): above the nameplates,
    -- on a solid ground
    f:SetFrameStrata('HIGH')
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.03, 0.04, 0.06, 1)
    W.text = words(f, 11, SOFT)
    W.text:SetPoint('TOPLEFT', 6, -4)
    W.text:SetPoint('RIGHT', f, 'RIGHT', -6, 0)
    -- The bar itself (AH-37): a track and its fill.
    local track = f:CreateTexture(nil, 'ARTWORK')
    track:SetHeight(6)
    track:SetPoint('BOTTOMLEFT', 6, 5)
    track:SetPoint('BOTTOMRIGHT', -6, 5)
    track:SetColorTexture(MUTED[1], MUTED[2], MUTED[3], 1)
    W.track = track
    local fill = f:CreateTexture(nil, 'OVERLAY')
    fill:SetHeight(6)
    fill:SetPoint('BOTTOMLEFT', track, 'BOTTOMLEFT', 0, 0)
    fill:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    fill:SetWidth(1)
    W.fill = fill
    f:SetScript('OnEnter', function(self) tip(self, B.current and B.current.tip) end)
    f:SetScript('OnLeave', untip)

    -- The Scan button: his click asks the house (Q-SEC-02), shown only while the game wants it.
    local scan = CreateFrame('Button', nil, f)
    scan:SetSize(64, B.HEIGHT - 8)
    scan:SetPoint('RIGHT', -4, 0)
    local sbg = scan:CreateTexture(nil, 'BACKGROUND')
    sbg:SetAllPoints()
    sbg:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    local st = words(scan, 11, INK)
    st:SetPoint('CENTER')
    st:SetJustifyH('CENTER')
    st:SetText('Scan')
    scan:SetScript('OnClick', function() B.pressScan() end)
    scan:SetScript('OnEnter', function(self) tip(self, B.current and B.current.tip) end)
    scan:SetScript('OnLeave', untip)
    scan:Hide()
    W.scan = scan

    -- The reload (AH-36): only a secure button's own /reload may reload (Q-OTHER-20).
    local ok, r = pcall(CreateFrame, 'Button', B.RELOAD, f, 'SecureActionButtonTemplate')
    if not ok or not r then r = CreateFrame('Button', B.RELOAD, f) end
    r:SetAllPoints()
    local rbg = r:CreateTexture(nil, 'BACKGROUND')
    rbg:SetAllPoints()
    rbg:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)
    W.reloadText = words(r, 12, INK)
    W.reloadText:SetPoint('LEFT', 8, 0)
    W.reloadText:SetPoint('RIGHT', -8, 0)
    r:SetAttribute('type', 'macro')
    r:SetAttribute('macrotext', '/reload')
    r:RegisterForClicks('AnyUp', 'AnyDown')
    r:SetScript('OnEnter', function(self) tip(self, B.current and B.current.tip) end)
    r:SetScript('OnLeave', untip)
    r:Hide()
    W.reload = r

    f:Hide()
    W.frame = f
    return f
end

function B.pressScan()
    if not NS.Scan then return end
    local ok, why = NS.Scan.start('press')
    if not ok and why and why ~= 'blocked' then G.say(why) end
    B.update()
end

-- Under the companion (BUILD-E); under the big window or the game's auction window while those hide it.
function B.anchorFrame()
    local C = NS.Companion
    local comp = C and C.widgets and C.widgets.frame
    if comp and comp:IsShown() then return comp end
    local Win = NS.Window
    local win = Win and (Win.frame or (Win.widgets and Win.widgets.frame))
    if type(win) == 'table' and win.IsShown and win:IsShown() then return win end
    if AuctionHouseFrame and AuctionHouseFrame.IsShown and AuctionHouseFrame:IsShown() then return AuctionHouseFrame end
    return comp or UIParent
end

function B.place()
    local to = B.anchorFrame()
    if to == B.anchoredTo then return end
    B.anchoredTo = to
    W.frame:ClearAllPoints()
    if to == UIParent then W.frame:SetPoint('TOP', UIParent, 'TOP', 0, -120)
    else W.frame:SetPoint('TOPLEFT', to, 'BOTTOMLEFT', 4, -2) end
end

-- AH-37: the companion says it while the scan runs (its status line clears after a minute).
-- The scan's start says it (Game/Scan.lua); kept up while nothing else is said.
function B.sayStay()
    local C = NS.Companion
    if not (C and C.say and NS.Scan) then return end
    local t = G.clock()
    if state.saidAt and t - state.saidAt < B.SAY_EVERY then return end
    state.saidAt = t
    local cur = C.state and C.state.status
    if cur == nil or cur == '' or cur == NS.Scan.STAY then pcall(C.say, NS.Scan.STAY) end
end

function B.update()
    local v
    if NS.Scan and NS.Scan.view then
        local ok, x = pcall(NS.Scan.view)
        if ok then v = x end
    end
    B.current = v
    if not v and not W.frame then return end
    B.build()
    if v and v.kind == 'scanning' then B.sayStay() else state.saidAt = nil end
    local combat = G.inCombat()
    -- AH-37a: while the big window's button is the scan's bar, this one steps aside (the player, 11-16: "i like
    -- the big button showing the scan instead of the small one below it, we don't need 2")
    local Win = NS.Window
    local onButton = v and (v.kind == 'scanning' or v.kind == 'waiting') and Win and Win.isShown and Win.atHouse
        and Win.isShown() and Win.atHouse()
    -- a scan still waiting for the house's work: the big button shows that work, so this bar says it
    if onButton and v.kind == 'waiting' and Win.houseRow and Win.houseRow() then onButton = false end
    if not v or onButton then
        if not combat then W.frame:Hide() end                               -- a frame with a secure child: never in combat
        return
    end
    W.text:SetText(v.text or '')
    W.reloadText:SetText(v.text or '')
    local bar = v.kind == 'scanning'
    local width = W.track.GetWidth and W.track:GetWidth()
    if type(width) ~= 'number' or width <= 0 then width = B.WIDTH - 12 end
    W.fill:SetWidth(math.max(1, math.floor(width * math.min(1, math.max(0, v.frac or 0)))))
    if bar then W.track:Show(); W.fill:Show() else W.track:Hide(); W.fill:Hide() end
    if combat then return end
    B.place()
    if v.kind == 'reload' then W.reload:Show() else W.reload:Hide() end
    if v.kind == 'press' then W.scan:Show() else W.scan:Hide() end
    W.frame:Show()
end

G.on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(B.TICK, function() pcall(B.update) end) end
end)
G.on('PLAYER_REGEN_ENABLED', function() pcall(B.update) end)
