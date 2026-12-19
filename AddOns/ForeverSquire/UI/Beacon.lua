-- ForeverSquire UI: the Beacon (squire/spec/travel.md; ArthasForever2's UI/Beacon.lua, RULES.md ROUTE-20, ROUTE-24).
-- The game's waypoint drawn as our own disc in the world (11-25: "what if we designed our own custom stuff?"; "3. yes,
-- replace and remove"; 11-26: "maybe we just replace it with the icon since we are already using them?"): the game
-- places one point in the world and gives the frame it draws there (C_Navigation); ours rides on that frame, and the
-- game's own marker is hidden while ours shows. A disc in the task's colour with its line icon (ROUTE-14d's), over it
-- the place's name, what is done there and the yards; off the screen it rides the edge with a chevron (ROUTE-20d);
-- from 40 yd it fades, gone at 10 yd (ROUTE-24: no arrival banner). Our pin is only ever where nobody stands
-- (Trips, Q-MAP-08), so an NPC's stop has the disc over its head instead (ROUTE-20f). A tracked quest's point slides
-- along its area: neither ours nor the game's marker shows it (ROUTE-20e). It draws on the waypoint's changes, the
-- Director's list and while he moves, turns or looks around: nothing runs while he stands still.
local _, FS = ...
local B = FS.module('Beacon', {
    job = "Draws the game's waypoint as our own disc in the task's colour, fading as you arrive.",
    saved = {version = 1, limit = 2000},
})
B.FAR, B.NEAR = 40, 10          -- yd: it fades from 40 down to 10 (ROUTE-20, ours)
B.EDGE = 0.08                   -- the share of the screen from an edge at which the game's frame counts as clamped (ours)
B.DISC = 30                     -- px (ours; the over-head disc is 26)
B.NAME_PT, B.REASON_PT, B.DIST_PT = 14, 12, 11

local ui = FS.game.ui
local game = FS.game
local W = {}
local active = false            -- the game's marker is hidden for ours
local said = {}                 -- what it shows (Send debug, the tests)

local function on() return FS.setting('Wayfinding', 'beacon') ~= false end

local function build()
    local f = ui.frame('ForeverSquireBeacon')
    f:SetSize(B.DISC + 40, B.DISC + 40)
    if f.SetFrameStrata then f:SetFrameStrata('BACKGROUND') end                     -- the game's windows stay over it
    f:EnableMouse(false)
    W.frame = f
    W.head = ui.frame(nil, f)
    W.head:SetSize(B.DISC + 20, B.DISC + 20)
    W.head:SetPoint('CENTER', f, 'CENTER', 0, 0)
    W.glow = ui.circle(W.head, 'BACKGROUND', B.DISC + 12)
    W.ring = ui.circle(W.head, 'BORDER', B.DISC)
    W.disc = ui.circle(W.head, 'ARTWORK', B.DISC - 4, {0.05, 0.065, 0.085}, 0.92)
    W.icon = ui.picture(W.head, 'OVERLAY', nil, math.floor(B.DISC * 0.62))
    W.icon:SetPoint('CENTER')
    W.chevron = ui.picture(W.head, 'OVERLAY', 'chevron', 14, 20)
    W.chevron:Hide()
    W.chevron.keptShown = false
    -- over the disc, top to bottom: the name, the reason, the yards (the yards under the words, 11-26)
    W.dist = ui.words(W.head, B.DIST_PT, {0.9, 0.92, 0.95})
    W.dist:SetPoint('BOTTOM', W.head, 'CENTER', 0, B.DISC / 2 + 6)
    W.reason = ui.words(W.head, B.REASON_PT, {0.9, 0.92, 0.95})
    W.reason:SetPoint('BOTTOM', W.dist, 'TOP', 0, 2)
    W.name = ui.words(W.head, B.NAME_PT, {1, 1, 1})
    W.name:SetPoint('BOTTOM', W.reason, 'TOP', 0, 2)
    local bob = ui.bob(W.head, 4, 1.2)
    if bob and bob.Play then bob:Play() end
    f:Hide()
    f.keptShown = false
end

-- OTHER-11l (12-02, his watcher design; the compass gone, UI-56c, the beacon leads): the screen is touched only where
-- something changed (each frame he moved, it said its colours, icon, words, anchors and fade again, ~15 calls a frame,
-- and the game lays a frame out again for each)
local function setText(fs, s)
    if fs.keptText ~= s then fs:SetText(s); fs.keptText = s end
end
local function setColor(t, r, g, b, a)
    if t.kr ~= r or t.kg ~= g or t.kb ~= b or t.ka ~= a then
        t:SetVertexColor(r, g, b, a)
        t.kr, t.kg, t.kb, t.ka = r, g, b, a
    end
end
local function setShown(w, on)
    if w.keptShown ~= on then
        if on then w:Show() else w:Hide() end
        w.keptShown = on
    end
end

local function hide()
    if W.frame then setShown(W.frame, false) end
    said = {}
    if active then
        active = false
        game.hideGameMarker(false)
    end
end

-- The name sits over the reason, or over the yards while there is no reason.
local function nameOver(reason)
    if W.nameOn == reason then return end
    W.nameOn = reason
    W.name:ClearAllPoints()
    W.name:SetPoint('BOTTOM', reason and W.reason or W.dist, 'TOP', 0, 2)
end

-- ROUTE-20d (11-26: "the marker, the text, yards should at least all be visisble and not just half off the screen"):
-- on the game's point, unless that cuts any of it at the screen's edge: then just inside the edge. Well inside the
-- screen it rides the game's frame, anchored once (OTHER-11l).
B.INSIDE = 300                  -- px from the screen's sides (120 from top and bottom) where nothing can be cut (ours)
local function anchor(f, nav, cx, cy)
    if cx then
        cx, cy = math.floor(cx + 0.5), math.floor(cy + 0.5)
        if W.anchorNav == false and W.ax == cx and W.ay == cy then return end
        f:ClearAllPoints()
        f:SetPoint('CENTER', ui.root(), 'BOTTOMLEFT', cx, cy)
        W.anchorNav, W.ax, W.ay = false, cx, cy
    else
        if W.anchorNav == nav then return end
        f:ClearAllPoints()
        f:SetPoint('CENTER', nav, 'CENTER', 0, 0)
        W.anchorNav = nav
    end
end
local function place(nav, sx, sy)
    local f = W.frame
    local w, h = ui.screenSize()
    local cx, cy
    if sx and sy and w > 0 and h > 0 then
        local x, y = sx * w, sy * h
        if not (x > B.INSIDE and x < w - B.INSIDE and y > 120 and y < h - 120) then
            local half = B.DISC / 2 + 30
            for _, fs in ipairs({W.name, W.reason, W.dist}) do
                if fs.keptShown ~= false then
                    local t = tostring(fs.keptText or '')
                    half = math.max(half, (tonumber((fs:GetStringWidth())) or (#t * 8)) / 2 + 6)
                end
            end
            local above = B.DISC / 2 + 6 + B.DIST_PT + 4 + (W.reason.keptShown and (B.REASON_PT + 4) or 0) + B.NAME_PT + 6
            local below = B.DISC / 2 + 26
            cx = math.max(half, math.min(w - half, x))
            cy = math.max(below, math.min(h - above, y))
            if math.abs(cx - x) < 1 and math.abs(cy - y) < 1 then cx, cy = nil, nil end
        end
    end
    anchor(f, nav, cx, cy)
    return cx ~= nil
end

-- What it says: our pin's row's place (its name, else the row's words) in its task's look, else another's "Waypoint".
-- ROUTE-20p (12-16, Brightwell in Duskwood, the beacon's "Black Ravager / Black Ravager 0/7 · [25] Ira's Dagger / 470 yd"
-- under the HUD's "Black Ravager 2/7 · Ira's Dagger": "don't need both, maybe the marker can just show the name and
-- yards"): the name and the yards only; what is done there is the HUD's and the To do's (ROUTE-20's short reason was).
local function words()
    local pin = FS.ask('Trips', 'pin')
    if pin then
        local look = FS.ask('Wayfinding', 'look', pin) or {}
        return (pin.place and pin.place.name) or pin.words, nil, look
    end
    return 'Waypoint', nil, FS.ask('Wayfinding', 'look', nil) or {}
end

function B.update()
    if not W.frame then return end
    if not on() then hide(); return end
    local user, quest = game.waypointTracked()
    if not (user or quest) or game.inInstance() then hide(); return end
    local nav = game.navFrame()
    if not nav then game.navOn(B:saved()); nav = game.navFrame() end
    if not nav then hide(); return end
    active = true
    game.hideGameMarker(true)
    if not user then                                                                    -- ROUTE-20e
        setShown(W.frame, false)
        said = {quest = quest}
        return
    end
    local name, reason, look = words()
    local c = look.color or {1, 0.82, 0}
    local light = look.light or c
    setColor(W.ring, c[1], c[2], c[3], 1)
    setColor(W.glow, c[1], c[2], c[3], 0.22)
    local glyph = look.glyph or 'g_pin'
    if W.glyph ~= glyph then W.icon:SetTexture(game.icon(glyph)); W.glyph = glyph end
    setColor(W.icon, light[1], light[2], light[3], 1)
    local d = game.navYards()
    local sx, sy = ui.share(nav)
    local edge = sx and (sx < B.EDGE or sx > 1 - B.EDGE or sy < B.EDGE or sy > 1 - B.EDGE) or false
    if edge then
        local angle = math.floor(math.atan2(sy - 0.5, sx - 0.5) * 50 + 0.5) / 50
        if W.chevAngle ~= angle then
            W.chevron:SetRotation(angle)
            W.chevron:ClearAllPoints()
            W.chevron:SetPoint('CENTER', W.head, 'CENTER', math.cos(angle) * 24, math.sin(angle) * 24)
            W.chevAngle = angle
        end
        setColor(W.chevron, c[1], c[2], c[3], 1)
        setShown(W.chevron, true)
        setShown(W.reason, false)
        nameOver(false)
    else
        setShown(W.chevron, false)
        W.chevAngle = nil
        if reason then setText(W.reason, reason); setShown(W.reason, true) else setShown(W.reason, false) end
        nameOver(reason ~= nil)
    end
    setText(W.name, name or '')
    setText(W.dist, d and (math.floor(d + 0.5) .. ' yd') or '')
    local clamped = place(nav, sx, sy)
    local a = 1
    if d and not edge then a = math.max(0, math.min(1, (d - B.NEAR) / (B.FAR - B.NEAR))) end
    a = math.floor(a * 50 + 0.5) / 50
    if W.alpha ~= a then W.frame:SetAlpha(a); W.alpha = a end
    setShown(W.frame, true)
    said = {name = name, reason = reason, kind = look.kind, glyph = look.glyph, yards = d, alpha = a, edge = edge,
            clamped = clamped}
end

local drive = FS.wayMotion(B, function() B.update() end, function() return active end)

B:listen('Core.ready', function() build(); B.update() end)
for _, e in ipairs({'USER_WAYPOINT_UPDATED', 'SUPER_TRACKING_CHANGED', 'Trips.pinned', 'Director.list', 'Travel.moved',
                    'PLAYER_ENTERING_WORLD'}) do
    B:listen(e, function() B.update(); if active then drive() end end)
end
B:listen('Core.settingChanged', function(name) if name == 'Wayfinding' then B.update() end end)
B:listen('PLAYER_LOGOUT', function() game.navBack(B:saved()) end)                   -- his navigation setting put back
B.def.off = function() hide() end

B:answer('debug', function()
    local out = {active = active, shown = W.frame ~= nil and W.frame:IsShown() or false}
    for k, v in pairs(said) do out[k] = v end
    return out
end)
