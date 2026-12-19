-- Window: the big window (UI-28: its pages are House, the house's work this visit or the next (UI/HouseTab.lua,
-- 11-16), Browse, where the auction house and the vendors are one list, Make Money and Settings). Our own look, the companion's and Settings' (dark, flat, gold words),
-- never Blizzard's frames. It opens by hand ("Open" on the companion, UI-17; /af) and by itself at the
-- auction house, where the companion steps aside (UI-15); a neutral house is not tracked at all, so it
-- never opens there (AH-63). While the house is open the window carries the big button (the companion's
-- row and words), since the companion is hidden then.
-- Tabs: NS.WindowTabs = {{key, title, order, build(parent), refresh()}} (docs/history/BUILD-E.md); read when the
-- window is first shown.
local _, NS = ...
local G, U = NS.Game, NS.U
local Win = {}
NS.Window = Win

NS.UI = NS.UI or {}
local UI = NS.UI
UI.commands = UI.commands or {}
NS.WindowTabs = NS.WindowTabs or {}

Win.FRAME = 'ArthasForever2Window'
Win.WIDTH, Win.HEIGHT = 860, 610
Win.TITLE_H, Win.HOUSE_H, Win.PAD = 30, 54, 10
Win.TICK = 0.5                -- seconds between looks at the house button's words (Q-UI-07: drawn only on a change)
Win.DEFAULT_POS = {'CENTER', 'CENTER', 0, 40}

---------------------------------------------------------------------------------------------------
-- The look, shared by the window's pages (Browse, Settings, Make Money may use it too).

local L = {}
NS.Look = L
L.GOLD, L.WHITE, L.SOFT, L.GREY = {1, 0.82, 0}, {1, 1, 1}, {0.80, 0.83, 0.88}, {0.50, 0.50, 0.50}
L.ACCENT, L.MUTED, L.INK, L.RED = {0.36, 0.70, 1.0}, {0.13, 0.145, 0.175}, {0.05, 0.06, 0.08}, {1, 0.35, 0.29}
L.BG = {0.055, 0.06, 0.075, 1}          -- UI-47a (11-18): solid: nameplates behind showed through as faint names
L.PANEL = {0.085, 0.092, 0.11, 1}
-- What is on is lit; what is off stays dark (the player, 11-16, the Settings page).
L.LIT = {bg = {0.62, 0.46, 0.12}, text = {1, 0.96, 0.82}}
L.DARK = {bg = {0.13, 0.145, 0.175}, text = {0.62, 0.64, 0.68}}
L.PLAIN = {bg = {0.13, 0.145, 0.175}, text = {0.9, 0.9, 0.92}}
-- Item quality colours (poor, common, uncommon, rare, epic, legendary).
L.QUALITY = {[0] = {0.62, 0.62, 0.62}, [1] = {1, 1, 1}, [2] = {0.12, 1, 0}, [3] = {0, 0.44, 0.87},
    [4] = {0.64, 0.21, 0.93}, [5] = {1, 0.5, 0}}

function L.words(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size or 12, '')
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    color = color or L.WHITE
    fs:SetTextColor(color[1], color[2], color[3], 1)
    fs:SetJustifyH(justify or 'LEFT')
    fs:SetWordWrap(false)
    return fs
end
function L.tint(fs, c) if fs and c then fs:SetTextColor(c[1], c[2], c[3], 1) end end

-- UI-44d (11-25: "just clicking on teh screen with a menu or something open closes the menu"): a menu closes on a mouse
-- press anywhere outside it; keep() names the frames that count as inside (its own panels, the button that opens it).
L.outside = {}
local function overFrame(f)
    if not (f and f.IsShown and f:IsShown()) then return false end
    if f.IsMouseOver then return f:IsMouseOver() and true or false end
    return false
end
function L.outsideClick()
    for f, e in pairs(L.outside) do
        if f.IsShown and f:IsShown() and not overFrame(f) then
            local inside = false
            for _, k in ipairs(e.keep and e.keep() or {}) do if overFrame(k) then inside = true end end
            if not inside then pcall(e.hide) end
        end
    end
end
function L.closeOnOutside(frame, hide, keep)
    if not frame then return end
    L.outside[frame] = {hide = hide or function() frame:Hide() end, keep = keep}
    if not L.outsideWatcher then
        local w = CreateFrame('Frame')
        L.outsideWatcher = w
        pcall(w.RegisterEvent, w, 'GLOBAL_MOUSE_DOWN')
        w:SetScript('OnEvent', function() pcall(L.outsideClick) end)
    end
end

function L.fill(frame, c, layer)
    local t = frame:CreateTexture(nil, layer or 'BACKGROUND')
    t:SetAllPoints()
    t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    return t
end

-- A small flat button; L.lit(b, on) lights it.
function L.button(parent, w, h, label, size)
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(w, h)
    local bg = L.fill(b, L.PLAIN.bg)
    local t = L.words(b, size or 11, L.PLAIN.text, 'CENTER')
    t:SetPoint('CENTER')
    t:SetText(label or '')
    rawset(b, 'afBg', bg)
    rawset(b, 'afText', t)
    return b, t, bg
end
function L.lit(b, on, plain)
    local look = plain and L.PLAIN or (on and L.LIT or L.DARK)
    local bg, t = rawget(b, 'afBg'), rawget(b, 'afText')
    if bg then bg:SetColorTexture(look.bg[1], look.bg[2], look.bg[3], 1) end
    if t then t:SetTextColor(look.text[1], look.text[2], look.text[3], 1) end
end

-- A box that is on or off (Q-UI-01: a lit square, never a check mark glyph).
function L.check(parent, label, onClick)
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(150, 16)
    local box = b:CreateTexture(nil, 'ARTWORK')
    box:SetSize(12, 12)
    box:SetPoint('LEFT', 0, 0)
    local t = L.words(b, 11, L.WHITE)
    t:SetPoint('LEFT', box, 'RIGHT', 6, 0)
    t:SetText(label or '')
    rawset(b, 'afBox', box)
    rawset(b, 'afText', t)
    b:SetScript('OnClick', function() if onClick then onClick() end end)
    L.setCheck(b, false)
    return b
end
function L.setCheck(b, on)
    rawset(b, 'afOn', on and true or false)
    local box = rawget(b, 'afBox')
    if box then
        local c = on and L.LIT.bg or L.DARK.bg
        box:SetColorTexture(c[1], c[2], c[3], 1)
    end
end
function L.isChecked(b) return rawget(b, 'afOn') == true end

-- A text box in the same look.
function L.edit(parent, w, h, name)
    local e = CreateFrame('EditBox', name, parent)
    e:SetSize(w, h)
    e:SetAutoFocus(false)
    e:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', 12, '')
    e:SetTextColor(1, 1, 1, 1)
    e:SetTextInsets(6, 6, 0, 0)
    L.fill(e, {0.02, 0.025, 0.035, 1})
    e:SetScript('OnEscapePressed', function(self) self:ClearFocus() end)
    return e
end

-- Prices line up (UI-30): right-aligned in their own column; counts are short (236k).
function L.short(n)
    if not n then return '' end
    if n >= 1e6 then return (string.format('%.1fM', n / 1e6):gsub('%.0M', 'M')) end
    if n >= 1e4 then return math.floor(n / 1000 + 0.5) .. 'k' end
    if n >= 1000 then return (string.format('%.1fk', n / 1000):gsub('%.0k', 'k')) end
    if n > 0 and n < 1 then return '<1' end
    return tostring(math.floor(n + 0.5))
end

---------------------------------------------------------------------------------------------------
-- Tabs.

local S = {tab = nil, built = {}, byHouse = false, moving = false, houseText = nil, houseState = nil}
Win.state = S
local W = {tabs = {}, content = {}}
Win.widgets = W

function Win.tabs()
    local list = {}
    for _, t in ipairs(NS.WindowTabs) do if type(t) == 'table' and t.key then list[#list + 1] = t end end
    table.sort(list, function(a, b)
        if (a.order or 99) ~= (b.order or 99) then return (a.order or 99) < (b.order or 99) end
        return tostring(a.key) < tostring(b.key)
    end)
    return list
end

local function tabOf(key)
    for _, t in ipairs(Win.tabs()) do if t.key == key then return t end end
end

local function own() return UI.settings and UI.settings('account').window or {} end

---------------------------------------------------------------------------------------------------
-- Building.

function Win.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', Win.FRAME, UIParent)
    f:SetSize(Win.WIDTH, Win.HEIGHT)
    f:SetFrameStrata('HIGH')
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    L.fill(f, L.BG)
    W.frame = f

    -- The title bar drags it and holds the tabs and Close.
    local bar = CreateFrame('Button', nil, f)
    bar:SetPoint('TOPLEFT', 0, 0)
    bar:SetPoint('TOPRIGHT', 0, 0)
    bar:SetHeight(Win.TITLE_H)
    bar:RegisterForDrag('LeftButton')
    bar:SetScript('OnDragStart', function() Win.startDrag() end)
    bar:SetScript('OnDragStop', function() Win.endDrag() end)
    local line = bar:CreateTexture(nil, 'ARTWORK')
    line:SetHeight(1)
    line:SetPoint('BOTTOMLEFT')
    line:SetPoint('BOTTOMRIGHT')
    line:SetColorTexture(1, 0.82, 0, 0.35)
    W.title = L.words(bar, 15, L.GOLD)
    W.title:SetPoint('LEFT', 12, 0)
    W.title:SetText('Arthas Forever')
    local close = L.button(bar, 60, 20, 'Close')
    close:SetPoint('RIGHT', -8, 0)
    close:SetScript('OnClick', function() Win.hide() end)
    W.bar, W.close = bar, close

    -- The house bar: the big button while the house is open (the companion steps aside there, UI-15).
    local house = CreateFrame('Frame', nil, f)
    house:SetPoint('BOTTOMLEFT', Win.PAD, Win.PAD)
    house:SetPoint('BOTTOMRIGHT', -Win.PAD, Win.PAD)
    house:SetHeight(Win.HOUSE_H - Win.PAD)
    local hb = CreateFrame('Button', nil, house)
    hb:SetHeight(28)
    hb:SetPoint('TOPLEFT', 0, 0)
    hb:SetPoint('TOPRIGHT', 0, 0)
    hb:RegisterForClicks('LeftButtonUp')
    W.houseBg = L.fill(hb, L.ACCENT)
    -- AH-37: the full scan's progress, filling the button from the left while it runs
    W.houseFill = hb:CreateTexture(nil, 'ARTWORK')
    W.houseFill:SetPoint('TOPLEFT', 0, 0)
    W.houseFill:SetPoint('BOTTOMLEFT', 0, 0)
    W.houseFill:SetWidth(1)
    W.houseFill:SetColorTexture(0.25, 0.42, 0.60, 1)
    W.houseFill:Hide()
    W.houseText = L.words(hb, 13, L.INK)
    W.houseText:SetPoint('LEFT', 10, 0)
    W.houseText:SetPoint('RIGHT', -10, 0)
    hb:SetScript('OnClick', function() Win.housePress() end)
    hb:SetScript('OnEnter', function(self)
        local row = Win.houseRow()
        if row and NS.Tip then NS.Tip.showRow(self, row) end
    end)
    hb:SetScript('OnLeave', function() if NS.Tip then NS.Tip.hide() end end)
    W.houseStatus = L.words(house, 11, L.SOFT)
    W.houseStatus:SetPoint('TOPLEFT', hb, 'BOTTOMLEFT', 2, -4)
    W.houseStatus:SetPoint('RIGHT', house, 'RIGHT', 0, 0)
    -- AH-38: the status line is a few words; the whole sentence shows on the mouse
    local tipArea = CreateFrame('Frame', nil, house)
    tipArea:SetPoint('TOPLEFT', W.houseStatus, 'TOPLEFT', 0, 2)
    tipArea:SetPoint('BOTTOMRIGHT', W.houseStatus, 'BOTTOMRIGHT', 0, -2)
    tipArea:EnableMouse(true)
    tipArea:SetScript('OnEnter', function(self) Win.showStatusTip(self) end)
    tipArea:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
    W.houseStatusTip = tipArea
    W.house, W.houseButton = house, hb
    house:Hide()

    -- Escape closes it (Q-UI-05); the companion comes back when it closes (UI-17).
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, Win.FRAME) end
    f:SetScript('OnHide', function() Win.onHide() end)

    -- The tabs, read now (docs/history/BUILD-E.md).
    -- They share the bar between the title and Close: 106 px each while they fit (ours), narrower past six.
    local list = Win.tabs()
    local x = 150
    local step = math.min(106, math.floor((Win.WIDTH - x - 76) / math.max(1, #list)))
    if step < 106 then x = 130; step = math.min(106, math.floor((Win.WIDTH - x - 76) / math.max(1, #list))) end
    for _, t in ipairs(list) do
        local b, text = L.button(bar, step - 6, 20, t.title or t.key, 12)
        b:SetPoint('LEFT', x, 0)
        x = x + step
        local key = t.key
        b:SetScript('OnClick', function() Win.select(key) end)
        W.tabs[key] = b
        rawset(b, 'afTextFs', text)
    end
    f:Hide()
    Win.layout()
    return f
end

-- Q-SEC-13: the Settings page holds a secure button ("Send debug"), which makes the window protected
-- once that page is drawn: then it may not show, hide or move in combat. Such a change waits for the
-- fight's end.
function Win.locked()
    if not (W.frame and G.inCombat()) then return false end
    local ok, protected = pcall(W.frame.IsProtected, W.frame)
    return ok and protected and true or false
end

-- Where the pages sit: under the title bar, over the house bar when it shows.
function Win.layout()
    if not W.frame then return end
    if Win.locked() then S.layoutPending = true; return end
    S.layoutPending = false
    local atHouse = Win.atHouse()
    for _, c in pairs(W.content) do
        c:ClearAllPoints()
        c:SetPoint('TOPLEFT', W.frame, 'TOPLEFT', Win.PAD, -(Win.TITLE_H + 6))
        c:SetPoint('BOTTOMRIGHT', W.frame, 'BOTTOMRIGHT', -Win.PAD, atHouse and Win.HOUSE_H or Win.PAD)
    end
    if atHouse then W.house:Show() else W.house:Hide() end
    S.layoutHouse = atHouse
end

-- A tab's page, made once (its build draws into it).
local function content(key)
    if W.content[key] then return W.content[key] end
    local t = tabOf(key)
    if not t then return nil end
    local c = CreateFrame('Frame', nil, W.frame)
    if c.SetClipsChildren then c:SetClipsChildren(true) end
    W.content[key] = c
    Win.layout()
    if type(t.build) == 'function' then
        local ok, err = pcall(t.build, c)
        if not ok then G.say('the ' .. tostring(t.title or key) .. ' page could not be drawn: ' .. tostring(err)) end
    end
    S.built[key] = true
    return c
end
Win.content = content

function Win.select(key)
    Win.build()
    if Win.locked() then return end                 -- pages show and hide only out of combat (Q-SEC-13)
    if not tabOf(key) then key = (Win.tabs()[1] or {}).key end
    if not key then return end
    S.tab = key
    for k, c in pairs(W.content) do if k ~= key then c:Hide() end end
    local c = content(key)
    if c then c:Show() end
    for k, b in pairs(W.tabs) do L.lit(b, k == key) end
    Win.refreshTab()
end

function Win.current() return S.tab end
function Win.isShown() return W.frame ~= nil and W.frame:IsShown() and true or false end

---------------------------------------------------------------------------------------------------
-- Showing and hiding.

function Win.restorePosition()
    if not W.frame then return end
    W.frame:ClearAllPoints()
    local ah = rawget(_G, 'AuctionHouseFrame')
    if S.byHouse and type(ah) == 'table' then
        W.frame:SetPoint('TOPLEFT', ah, 'TOPRIGHT', 8, 0)              -- beside the game's house window
        return
    end
    local p = own().pos
    if type(p) ~= 'table' or not p[1] then p = Win.DEFAULT_POS end
    W.frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
end

-- key: the tab to show (else the last one, else the first).
function Win.show(key, byHouse)
    Win.build()
    if Win.locked() then S.pending = {show = true, key = key, byHouse = byHouse}; return end
    if byHouse ~= nil then S.byHouse = byHouse and true or false end
    Win.restorePosition()
    Win.layout()
    W.frame:Show()
    Win.select(key or S.tab or (Win.tabs()[1] or {}).key)
    Win.drawHouse(true)
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end   -- it steps aside (UI-15)
end

-- The frame's OnHide says it too (Escape, Q-UI-05); saying it twice is harmless.
function Win.hide()
    if Win.locked() then S.pending = {show = false}; return end
    if W.frame then W.frame:Hide() end
    Win.onHide()
end

-- A change asked for in combat, done when the fight ends (Q-SEC-13).
G.on('PLAYER_REGEN_ENABLED', function()
    local p = S.pending
    S.pending = nil
    if p and p.show then Win.show(p.key, p.byHouse) elseif p then Win.hide() end
    if S.layoutPending then Win.layout() end
end)
G.on('PLAYER_REGEN_DISABLED', function() if S.moving then pcall(Win.endDrag) end end)   -- Q-SEC-14

function Win.onHide()
    S.byHouse = false
    if NS.FindMenu and NS.FindMenu.hide then pcall(NS.FindMenu.hide) end
    if NS.Companion and NS.Companion.windowClosed then pcall(NS.Companion.windowClosed) end   -- UI-17
end

function Win.toggle(key)
    if Win.isShown() and (not key or key == S.tab) then Win.hide() else Win.show(key) end
end

-- Moving: by the title bar, kept for all characters (as the companion's place is).
function Win.startDrag()
    if not W.frame or G.inCombat() then return end
    W.frame:StartMoving()
    S.moving = true
end
function Win.endDrag()
    if not (S.moving and W.frame) or Win.locked() then return end
    S.moving = false
    W.frame:StopMovingOrSizing()
    local ok, point, _, rel, x, y = pcall(W.frame.GetPoint, W.frame, 1)
    if ok and point and not S.byHouse and UI.setSetting then
        UI.setSetting('account', 'window', {pos = {point, rel or point, x or 0, y or 0}})
    end
end

---------------------------------------------------------------------------------------------------
-- The house bar: the companion's button row, its words from the actions (NS.Act.label), pressed
-- through the companion (NS.Companion.press), so the house works the same with the companion hidden.

function Win.atHouse()
    return NS.House ~= nil and NS.House.open == true and not NS.House.neutral
end

-- At the house the button presses only the house's own rows, the House tab's next one (the player, 11-16: the
-- companion's other rows, a vendor's buy, had shown here); the rest waits for the companion.
function Win.houseRow()
    local HT = NS.HouseTab
    if HT and HT.current then
        if HT.rows then pcall(HT.rows) end
        return HT.current()
    end
    local C = NS.Companion
    return C and C.buttonRow and C.buttonRow() or nil
end

local function call(fn, ...)
    if type(fn) ~= 'function' then return nil end
    local r = {pcall(fn, ...)}
    if not r[1] then return nil end
    return unpack(r, 2, table.maxn(r))
end

-- AH-37: the house's full scan, running or about to start (NS.Scan.view), else nil.
function Win.scanNow()
    local Sc = NS.Scan
    if not (Sc and Sc.view) then return nil end
    local ok, v = pcall(Sc.view)
    if not ok or type(v) ~= 'table' then return nil end
    if v.kind == 'scanning' or v.kind == 'waiting' then return v end
    return nil
end

-- AH-37a: while the full scan runs, the big button is its progress bar and says to stay; with the house's
-- work done and a scan about to start, it says to stay too. "Close it" only once nothing is left (the player,
-- 11-16: "i had no idea it was scanning the auction house or to wait for it to scan, didn't get a
-- progress bar at all, and so i left the auction house").
function Win.houseLabel()
    local sv = Win.scanNow()
    if sv and sv.kind == 'scanning' then
        -- the small bar's numbers too (11-16: "i like to know the numbers of the smaller one, put those
        -- numbers on the big button as well"): "the house is sending its list, 0:06 of about 0:39"
        local detail = tostring(sv.text or ''):gsub('^Scan:%s*', '')
        return string.format('Scanning the house: %d%%%s · stay: closing it stops the scan',
            math.floor(math.max(0, math.min(1, sv.frac or 0)) * 100), detail ~= '' and (' · ' .. detail) or ''), 'scan', sv.frac or 0
    end
    local row = Win.houseRow()
    if not row then
        if sv then return 'Stay: the scan of the house starts in a moment (about a minute)', 'busy' end
        -- AH-27: never "done" while its checks still run (11-17: "Done at the house" over "4 left")
        local H = NS.House
        local st = H and H.status and H.status()
        if st and st.text and (st.checking or 0) > 0 then return st.text, 'busy' end
        return 'Done at the house: close it to go on with your list', 'grey'
    end
    local text, state
    if NS.Act and NS.Act.label then text, state = call(NS.Act.label, row) end
    return text or row.title, state or 'ready'
end

function Win.drawHouse(force)
    if not W.frame then return end
    local atHouse = Win.atHouse()
    if atHouse ~= S.layoutHouse then Win.layout() end
    if not atHouse then return end
    local text, state, frac = Win.houseLabel()
    if W.houseFill then
        if state == 'scan' then
            local width = W.houseButton.GetWidth and W.houseButton:GetWidth()
            if type(width) ~= 'number' or width <= 0 then width = 300 end
            W.houseFill:SetWidth(math.max(1, math.floor(width * math.max(0, math.min(1, frac or 0)))))
            W.houseFill:Show()
        else
            W.houseFill:Hide()
        end
    end
    if force or text ~= S.houseText or state ~= S.houseState then
        S.houseText, S.houseState = text, state
        W.houseText:SetText(text or '')
        if state == 'scan' then                                                -- AH-37: the bar fills under the words
            W.houseBg:SetColorTexture(L.MUTED[1], L.MUTED[2], L.MUTED[3], 1); L.tint(W.houseText, L.WHITE)
        elseif state == 'ready' then
            W.houseBg:SetColorTexture(L.ACCENT[1], L.ACCENT[2], L.ACCENT[3], 1); L.tint(W.houseText, L.INK)
        elseif state == 'busy' then
            W.houseBg:SetColorTexture(0.25, 0.42, 0.60, 1); L.tint(W.houseText, L.WHITE)
        else
            W.houseBg:SetColorTexture(L.MUTED[1], L.MUTED[2], L.MUTED[3], 0.9); L.tint(W.houseText, L.SOFT)
        end
    end
    local C = NS.Companion
    local cs = C and C.state or {}
    -- the companion's status line, cleared a minute after it was said (UI-13) as the companion does
    local status = cs.status and (G.clock() - (cs.statusAt or 0) < (C.STATUS_SECONDS or 60)) and cs.status or ''
    if status ~= S.houseStatusText then
        S.houseStatusText = status
        W.houseStatus:SetText(Win.shortStatus(status))                    -- AH-38: short, the sentence on the mouse
    end
end

-- AH-38 (11-15: "bottom message of the auction house is just too long"): the house's status line holds a
-- few words: a sentence that fits stays whole; a longer one keeps its first clause (to a ';' or a full
-- stop) when that fits, else its words up to the room, with "...". The whole sentence is its tooltip.
Win.STATUS_MAX = 60           -- letters the line shows (ours)
function Win.shortStatus(text)
    text = tostring(text or '')
    if #text <= Win.STATUS_MAX then return text end
    local cut = text:find('[;%.] ')
    if cut and cut - 1 >= 8 and cut - 1 <= Win.STATUS_MAX then return text:sub(1, cut - 1) end
    local room = Win.STATUS_MAX - 3
    local head = text:sub(1, room)
    local space = head:match('^.*()%s')
    if space and space > 8 then head = head:sub(1, space - 1) end
    return (head:gsub('[%s,:;%-]+$', '')) .. '...'
end

function Win.statusFull() return S.houseStatusText or '' end

function Win.showStatusTip(owner)
    local full = Win.statusFull()
    local tip = GameTooltip
    if not tip or full == '' then return end
    tip:SetOwner(owner, 'ANCHOR_TOP')
    tip:ClearLines()
    tip:SetText(full, 1, 1, 1, 1, true)
    tip:Show()
end

function Win.housePress()
    local C = NS.Companion
    local row = Win.houseRow()
    if not (C and row) then
        if C and C.say then C.say('Nothing to press here.') end
        Win.drawHouse(true)
        return
    end
    -- A bag item or a spell needs the companion's secure button (UI-09); this one is a plain button.
    if NS.Tip and NS.Tip.secureOf and NS.Tip.secureOf(row) then
        C.say('This one needs the companion\'s button: it comes back when the house closes.')
    else
        C.press(row, false)
    end
    Win.drawHouse(true)
end

---------------------------------------------------------------------------------------------------
-- Redrawing: the page shown, when the plan or the errands change (docs/history/BUILD-E.md: refresh).

function Win.refreshTab()
    if not Win.isShown() then return end
    local t = tabOf(S.tab)
    if t and S.built[t.key] and type(t.refresh) == 'function' then
        local ok, err = pcall(t.refresh)
        if not ok and not S.reported then S.reported = true; G.say('window: ' .. tostring(err)) end
    end
end
function Win.refresh()
    Win.refreshTab()
    Win.drawHouse()
end

function Win.tick()
    if not Win.isShown() then return end
    Win.drawHouse()
    local t = tabOf(S.tab)
    if t and S.built[t.key] and type(t.tick) == 'function' then pcall(t.tick) end
end

if NS.Sched and NS.Sched.onErrands then
    NS.Sched.onErrands(function() if Win.isShown() then Win.refresh() end end)
end

-- The house: open by itself and step the companion aside (UI-15); never at a neutral house (AH-63).
-- It closes with the house when the house opened it.
G.on('AUCTION_HOUSE_SHOW', function()
    if NS.House and NS.House.isNeutral and NS.House.isNeutral() then return end
    if Win.isShown() then
        Win.layout()
        Win.select('house')
        Win.drawHouse(true)
        return
    end
    Win.show('house', true)
end)
G.on('AUCTION_HOUSE_CLOSED', function()
    if not W.frame then return end
    if S.byHouse and Win.isShown() then Win.hide() return end
    Win.layout()
end)

G.on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(Win.TICK, function() pcall(Win.tick) end) end
end)

---------------------------------------------------------------------------------------------------
-- Settings is a page of the window (it states who does what, UI-31; Settings.lua draws it).

table.insert(NS.WindowTabs, {key = 'settings', title = 'Settings', order = 3,
    build = function(parent) NS.SettingsPage.build(parent) end,
    refresh = function() NS.SettingsPage.redraw() end})

-- /af alone opens it (docs/history/REDESIGN.md round 7, item 5: "anywhere else, from a minimap button or /af").
UI.commands[''] = function() Win.toggle() end
UI.commands.window = function(rest)
    rest = (rest or ''):lower()
    Win.show(rest ~= '' and rest or nil)
end
UI.HELP = (UI.HELP or '') .. ', /af (the big window), /af find <kind>'
