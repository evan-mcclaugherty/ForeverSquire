-- Beacon: the game's waypoint drawn as our own disc in the world (the over-head disc's, ROUTE-14d; was a crystal) (RULES.md ROUTE-20; 11-25: "can we do better? ... what
-- if we designed our own custom stuff? ... we could be in control of it all"; "3. yes, replace and remove"; "A1 but with
-- different colors like A2 for different things"). The game places one point in the world, its waypoint (or the quest it
-- tracks), and gives the frame it draws there (C_Navigation.GetFrame); ours is pinned to that frame, as Waypoint UI's
-- was, and the game's own marker is hidden while it shows. Over the disc the place's name and one short reason
-- (ROUTE-13b) and the yards, the yards under the words (11-26); off the screen it rides the edge with a chevron; within 40 yd it fades as he arrives.
local _, NS = ...
local G = NS.Game
local BC = {}
NS.Beacon = BC

BC.EVERY = 0.1              -- seconds between two looks (ours; the frame itself moves with the game's)
BC.FAR, BC.NEAR = 40, 10    -- yd: it fades from 40 down to 10 (ROUTE-20, ours)
BC.MIN_ALPHA = 0                -- ROUTE-20 (11-26): gone at 10 yd: the disc over the NPC's head takes over
BC.EDGE = 0.08              -- the share of the screen from an edge at which the game's frame counts as clamped (ours)
-- ROUTE-20 (11-26: "maybe we just replace it with the icon since we are already using them?"): the disc the NPCs wear
-- overhead (ROUTE-14d), no pole; its sizes
BC.DISC = 30                            -- px (ours; the over-head disc is 26)
BC.CRYSTAL_W, BC.CRYSTAL_H = BC.DISC, BC.DISC   -- what the screen's edge keeps clear (ROUTE-20d)
BC.NAME_PT, BC.REASON_PT, BC.DIST_PT = 14, 12, 11
local MASK = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'
local WHITE = 'Interface\\Buttons\\WHITE8X8'
local function circle(parent, layer, size)
    local t = parent:CreateTexture(nil, layer)
    t:SetSize(size, size)
    t:SetPoint('CENTER')
    t:SetTexture(WHITE)
    local m = parent.CreateMaskTexture and parent:CreateMaskTexture()
    if m and m.SetTexture and t.AddMaskTexture then
        m:SetTexture(MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(t)
        t:AddMaskTexture(m)
    end
    return t
end
-- ROUTE-24 (11-26: "i dn't like the arriving banner"): no banner on arriving; the beacon fades as he comes
local ICONS = 'Interface\\AddOns\\ArthasForever2\\UI\\Icons\\'

local W = {}
BC.widgets = W

local function words(parent, size, color)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size, 'OUTLINE')
    fs:SetJustifyH('CENTER')
    fs:SetWordWrap(false)
    if color then fs:SetTextColor(color[1], color[2], color[3], 1) end
    return fs
end

function BC.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', 'ArthasForever2Beacon', UIParent)
    f:SetSize(BC.CRYSTAL_W + 40, BC.CRYSTAL_H + 40)
    if f.SetFrameStrata then f:SetFrameStrata('BACKGROUND') end                    -- the game's windows stay over it
    if f.EnableMouse then f:EnableMouse(false) end
    W.frame = f
    -- ROUTE-20 (11-26: "maybe we just replace it with the icon since we are already using them?"): the over-head disc: a
    -- soft glow, a ring in the task's colour, a dark glass disc, the task's line icon
    W.head = CreateFrame('Frame', nil, f)
    W.head:SetSize(BC.DISC + 20, BC.DISC + 20)
    W.glow = circle(W.head, 'BACKGROUND', BC.DISC + 12)
    W.mark = circle(W.head, 'BORDER', BC.DISC)                                         -- the ring
    W.disc = circle(W.head, 'ARTWORK', BC.DISC - 4)
    W.disc:SetVertexColor(0.05, 0.065, 0.085, 0.92)
    W.icon = W.head:CreateTexture(nil, 'OVERLAY')
    W.icon:SetSize(math.floor(BC.DISC * 0.62), math.floor(BC.DISC * 0.62))
    W.icon:SetPoint('CENTER')
    W.chevron = W.head:CreateTexture(nil, 'OVERLAY')
    W.chevron:SetTexture(ICONS .. 'chevron')
    W.chevron:SetSize(14, 20)
    W.chevron:Hide()
    -- over the disc, top to bottom: the name, the reason, the yards (the yards under the words, 11-26)
    W.dist = words(W.head, BC.DIST_PT, {0.9, 0.92, 0.95})
    W.dist:SetPoint('BOTTOM', W.head, 'CENTER', 0, BC.CRYSTAL_H / 2 + 6)
    W.reason = words(W.head, BC.REASON_PT, {0.9, 0.92, 0.95})
    W.reason:SetPoint('BOTTOM', W.dist, 'TOP', 0, 2)
    W.name = words(W.head, BC.NAME_PT, {1, 1, 1})
    BC.headAt(BC.LAMP)
    BC.nameOver(true)
    -- a slow bob, as the over-head disc's
    local ag = W.head.CreateAnimationGroup and W.head:CreateAnimationGroup() or nil
    if ag and ag.CreateAnimation then
        local a = ag:CreateAnimation('Translation')
        if a then
            if a.SetOffset then a:SetOffset(0, 4) end
            if a.SetDuration then a:SetDuration(1.2) end
            if a.SetSmoothing then a:SetSmoothing('IN_OUT') end
        end
        if ag.SetLooping then ag:SetLooping('BOUNCE') end
        if ag.Play then ag:Play() end
    end
    f:Hide()
    -- its own looks, even while hidden (an OnUpdate runs only while shown)
    if C_Timer and C_Timer.NewTicker then
        W.ticker = C_Timer.NewTicker(BC.EVERY, function()
            local ok, err = pcall(BC.update)
            if not ok and not BC.errSaid then BC.errSaid = true; G.say('beacon failed: ' .. tostring(err)) end
        end)
    end
    return f
end

-- ROUTE-20d (11-26: "the marker, the text, yards should at least all be visisble and not just half off the screen"):
-- on the game's point, unless that cuts any of it at the screen's edge: then just inside the edge.
function BC.place(nav, sx, sy)
    local f = W.frame
    local w, h = tonumber((UIParent:GetWidth())) or 0, tonumber((UIParent:GetHeight())) or 0
    local cx, cy
    if sx and sy and w > 0 and h > 0 then
        local half = BC.CRYSTAL_W / 2 + 30                                            -- the chevron beside it
        for _, fs in ipairs({W.name, W.reason, W.dist}) do
            if fs:IsShown() then
                local t = tostring(fs:GetText() or '')
                half = math.max(half, (tonumber((fs:GetStringWidth())) or (#t * 8)) / 2 + 6)
            end
        end
        local headY = W.headY or 0
        local above = headY + BC.CRYSTAL_H / 2 + 6 + BC.DIST_PT + 4 + (W.reason:IsShown() and (BC.REASON_PT + 4) or 0)
            + BC.NAME_PT + 6
        local below = headY > 0 and 10 or (BC.CRYSTAL_H / 2 + 26)
        local x, y = sx * w, sy * h
        cx = math.max(half, math.min(w - half, x))
        cy = math.max(below, math.min(h - above, y))
        if math.abs(cx - x) < 1 and math.abs(cy - y) < 1 then cx, cy = nil, nil end
    end
    if cx then
        f:ClearAllPoints()
        f:SetPoint('CENTER', UIParent, 'BOTTOMLEFT', cx, cy)
        W.nav, W.at = nil, {cx, cy}
    elseif W.nav ~= nav then
        f:ClearAllPoints()
        f:SetPoint('CENTER', nav, 'CENTER', 0, 0)
        W.nav, W.at = nav, nil
    end
    BC.clamped = cx ~= nil
end

-- The disc's height over the place: on the place itself (no pole since 11-26), on the screen's edge too.
BC.LAMP = 0                     -- ROUTE-20 (11-26): no pole: the disc on the place itself
function BC.headAt(y)
    if W.headY == y then return end
    W.headY = y
    W.head:ClearAllPoints()
    W.head:SetPoint('CENTER', W.frame, 'CENTER', 0, y)
end

-- ROUTE-20f: whether our waypoint leads to an NPC (one the over-head discs mark: a stop at an NPC, the bank's or the
-- house's, a quest's giver), not to a place with nobody there.
function BC.npcStop()
    local A = NS.Arrow
    if not (A and A.pinIsOurs and A.pinIsOurs()) then return false end
    return A.npcRow(A.shown and A.shown.row)
end

-- The name sits over the reason, or over the yards while there is no reason.
function BC.nameOver(reason)
    if W.nameOn == reason then return end
    W.nameOn = reason
    W.name:ClearAllPoints()
    W.name:SetPoint('BOTTOM', reason and W.reason or W.dist, 'TOP', 0, 2)
end

-- Whether it is on: unless switched off in Settings (then the game's own marker shows as before).
function BC.on()
    local s = NS.store and NS.store:get('settings', 'account')
    return not (type(s) == 'table' and s.noBeacon)
end

-- The game's own marker, hidden while ours shows (Waypoint UI's way: its Show hooked), shown again after.
local function stf() return rawget(_G, 'SuperTrackedFrame') end
local function hideGame()
    local t = stf()
    if not t then return end
    if not BC.hooked and type(hooksecurefunc) == 'function' then
        BC.hooked = true
        pcall(hooksecurefunc, t, 'Show', function(self) if BC.active then self:Hide() end end)
        pcall(hooksecurefunc, t, 'SetShown', function(self, shown) if BC.active and shown then self:Hide() end end)
    end
    if t.IsShown and t:IsShown() then t:Hide() end
end
local function showGame(nav)
    local t = stf()
    if not t then return end
    if t.CheckInitializeNavigationFrame then pcall(t.CheckInitializeNavigationFrame, t) end
    if nav then t:Show() else t:Hide() end
end

-- ROUTE-20: the game makes its waypoint's frame only with its "show in-game navigation" setting on: on while ours shows.
function BC.navSetting()
    local v = G.call('C_CVar.GetCVar', 'showInGameNavigation') or G.call('GetCVar', 'showInGameNavigation')
    if tostring(v) == '0' then
        BC.cvarWas = '0'
        if C_CVar and C_CVar.SetCVar then pcall(C_CVar.SetCVar, 'showInGameNavigation', '1') else G.call('SetCVar', 'showInGameNavigation', '1') end
    end
end
G.on('PLAYER_LOGOUT', function()
    if BC.cvarWas then
        if C_CVar and C_CVar.SetCVar then pcall(C_CVar.SetCVar, 'showInGameNavigation', BC.cvarWas) end
    end
end)

function BC.hide()
    if W.frame then W.frame:Hide() end
    if BC.active then
        BC.active = false
        showGame(G.call('C_Navigation.GetFrame'))
    end
end

-- What it says and its colour: our waypoint's words (ROUTE-13b), a turn of the path (ROUTE-20b), Shortest Path's trip,
-- the tracked quest, or another addon's "Waypoint".
function BC.words(user, quest)
    local A, CP = NS.Arrow, NS.Compass
    local shown = A and A.shown or {}
    local kind = CP and CP.kind and CP.kind(shown.row, shown.guide) or 'quest'
    local wp = A and A.state and A.state.wp
    if user and wp and wp.name and A.pinIsOurs() then
        local name, reason = tostring(wp.name):match('^([^\n]*)\n?(.*)$')
        if wp.dest and shown.hop then                                                   -- ROUTE-20b: a turn on the way
            reason = string.format('Turn here · then %d yd', math.floor((shown.hop.tail or 0) + 0.5))
        end
        return name, reason ~= '' and reason or nil, kind
    end
    if user and shown.guide and shown.top and shown.top ~= '' then
        return tostring(shown.top), shown.bottom ~= '' and shown.bottom or nil, kind
    end
    if quest then
        local title = G.call('C_QuestLog.GetTitleForQuestID', quest)
        return title and tostring(title) or 'Quest', nil, 'quest'
    end
    return 'Waypoint', nil, 'quest'
end

-- Where the game's frame sits on the screen as a share of it (0..1 each way), or nil.
local function screenShare(nav)
    if not (nav and nav.GetCenter) then return nil end
    local x, y = nav:GetCenter()
    x, y = tonumber(x), tonumber(y)
    if not (x and y) then return nil end
    local s = (tonumber(nav.GetEffectiveScale and nav:GetEffectiveScale()) or 1)
        / (tonumber(UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1)
    local w, h = tonumber(UIParent:GetWidth()) or 0, tonumber(UIParent:GetHeight()) or 0
    if w <= 0 or h <= 0 then return nil end
    return x * s / w, y * s / h
end

function BC.update()
    local f = W.frame
    if not f then return end
    local nav = BC.on() and G.call('C_Navigation.GetFrame') or nil
    if BC.on() and not nav then BC.navSetting() end
    local inside = G.call('IsInInstance')
    local user = G.call('C_SuperTrack.IsSuperTrackingUserWaypoint') == true
    local quest = not user and tonumber(G.call('C_SuperTrack.GetSuperTrackedQuestID')) or nil
    if quest and quest <= 0 then quest = nil end
    if not nav or inside or not (user or quest) then BC.hide(); return end
    BC.active = true
    hideGame()
    -- ROUTE-20e (11-26: "it kind of floats or just slides"; "just running straight it goes clear across my screen"): a
    -- tracked quest's point slides along its area: neither ours nor the game's marker shows it
    if not user then
        f:Hide()
        BC.text, BC.questHidden = nil, quest
        return
    end
    BC.questHidden = nil
    -- ROUTE-20f (11-26: "if the next waypoint is like someone who already has a symbol for them like a vendor, npc ... we
    -- don't need ours as well"): an NPC's stop carries its disc overhead: no mark of ours (nor the game's)
    if BC.npcStop() then
        f:Hide()
        BC.text, BC.npcHidden = nil, true
        return
    end
    BC.npcHidden = nil
    local name, reason, kind = BC.words(user, quest)
    local CP = NS.Compass
    local c = (CP and CP.KIND_COLOR and CP.KIND_COLOR[kind]) or {1, 0.82, 0}
    W.mark:SetVertexColor(c[1], c[2], c[3], 1)
    W.glow:SetVertexColor(c[1], c[2], c[3], 0.22)
    -- the task's line icon (ROUTE-14d's): the arrow's row's, a pin for another addon's waypoint
    local A2 = NS.Arrow
    local row = A2 and A2.shown and A2.shown.row
    local glyph = (user and A2 and A2.pinIsOurs and A2.pinIsOurs() and row and NS.Plates and NS.Plates.glyphOf
        and NS.Plates.glyphOf(row.kind)) or 'g_pin'
    if BC.glyph ~= glyph then W.icon:SetTexture(ICONS .. glyph); BC.glyph = glyph end
    W.icon:SetVertexColor(c[1] + (1 - c[1]) * 0.55, c[2] + (1 - c[2]) * 0.55, c[3] + (1 - c[3]) * 0.55, 1)
    local d = tonumber(G.call('C_Navigation.GetDistance'))
    if d and G.secret(d) then d = nil end
    -- off the screen: the game keeps its frame on the edge; ours shows the chevron pointing on, its name short
    local sx, sy = screenShare(nav)
    local edge = sx and (sx < BC.EDGE or sx > 1 - BC.EDGE or sy < BC.EDGE or sy > 1 - BC.EDGE) or false
    BC.edge = edge
    if edge then
        local angle = math.atan2(sy - 0.5, sx - 0.5)
        if W.chevron.SetRotation then W.chevron:SetRotation(angle) end
        W.chevron:ClearAllPoints()
        W.chevron:SetPoint('CENTER', W.head, 'CENTER', math.cos(angle) * 24, math.sin(angle) * 24)
        W.chevron:SetVertexColor(c[1], c[2], c[3], 1)
        W.chevron:Show()
        W.reason:Hide()
        BC.headAt(0)
        BC.nameOver(false)
    else
        W.chevron:Hide()
        BC.headAt(BC.LAMP)
        if reason then W.reason:SetText(reason); W.reason:Show() else W.reason:Hide() end
        BC.nameOver(reason ~= nil)
    end
    W.name:SetText(name or '')
    W.dist:SetText(d and (math.floor(d + 0.5) .. ' yd') or '')
    BC.place(nav, sx, sy)                                                               -- ROUTE-20d
    BC.text = {name = name, reason = reason, kind = kind, dist = d}
    local a = 1
    if d and not edge then a = math.max(BC.MIN_ALPHA, math.min(1, (d - BC.NEAR) / (BC.FAR - BC.NEAR))) end
    f:SetAlpha(a)
    BC.alpha = a
    f:Show()
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function() pcall(BC.build) end)
