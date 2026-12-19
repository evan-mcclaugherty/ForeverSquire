-- Forever Together: find each other in a party (the player, 2026-11-08: "We have a hard time finding and
-- location each other all the time... draw a line on the screen connecting us").
--
-- A short arrow on the ground at your feet points to each party member, its colour by how far
-- apart you are, the name and distance at its tip (0.3.0; The player, trying 0.2.0's line to her feet:
-- "direction is right but definitely depends on where the camera is pointed and the camera
-- angle... maybe we just have a short arrow line at our feet instead... about half the length of
-- the first version, make the arrow a lot smaller just a little thing"). The long line to their
-- feet stays as a choice. Addons cannot ask where a spot in the world is on the screen, and on
-- this client the friendly name plates are closed to them, so the ground is drawn the way the
-- camera sees it: the camera hangs behind you at its zoom, tilted down by its pitch, with its
-- field of view, and each ground point is projected through it. Near your feet that is close
-- whatever the tilt; far off it is not, since the game gives addons the saved tilt, not the live
-- one, and not the camera's turn at all (the way the character faces stands in for it).
-- Their portrait, ringed in their class colour, sits on the minimap (on its rim when they are
-- beyond it) and the world map. Thickness, opacity, colour, length and the distance it hides
-- within are under Options, AddOns. (0.3.0 could point TomTom's arrow at them; The player, 2026-11-08:
-- "we don't need tom tom anymore with this new arrow", so 0.3.2 leaves TomTom's arrow alone.) Inside dungeons and raids the game hides
-- positions from addons, so it goes quiet there.
local ADDON, NS = ...
NS = NS or {}
local T = {}
NS.T = T
_G.ForeverTogether = T

T.VERSION = '0.3.4'
do
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if get then local ok, v = pcall(get, ADDON, 'Version'); if ok and type(v) == 'string' and v ~= '' then T.VERSION = v end end
end

BINDING_HEADER_FOREVERTOGETHER = 'Forever Together'
BINDING_NAME_FOREVERTOGETHER_TOGGLE = 'Show or hide the arrow'

-- hideWithin: yards; this close, nothing is drawn (the player, 2026-11-08: "set the distance where it
-- just doesn't show anything if we are in a certain yards of eachother... 40 yards for now").
-- pinHideWithin: yards; this close, the minimap portrait steps aside ("its big and perfect but it
-- overlaps my arrow and i can't see which direction i'm going... 20 yards and give it its own
-- option").
T.DEFAULTS = {line = true, pins = true, style = 'arrow', thick = 2, alpha = 0.45, color = 'stages', length = 43, label = true, hideWithin = 40, pinHideWithin = 20}
T.UNITS = {'party1', 'party2', 'party3', 'party4'}
T.READ_EVERY = 0.15          -- seconds between position reads (the arrow itself is redrawn every frame)
T.WORLD_EVERY = 0.5          -- the world map pin moves at most this often
T.SEND_EVERY, T.BEAT = 1, 5  -- our position to the party: at most once a second while moving, else every 5 s
T.HEARD_FOR = 6              -- a position the party told us is good for this long
T.CLOSE = 3                  -- yards: nearer than this, nothing drawn
-- The camera, when the game does not say: these put the player's feet and Lenna's, 11 yd apart, where
-- his screenshot of 2026-11-08 has them (zoom 15, pitch 33.4, field of view 90 across).
T.EYE = 2.1                  -- yards from your feet up to the point the camera looks at
T.ZOOM, T.PITCH, T.FOV = 15, 30, 90
T.NEAR = 1                   -- yards in front of the camera: nearer is cut off
-- The arrow: it starts a little out from your feet; its head is two short strokes.
T.GAP, T.HEAD, T.HEAD_ANGLE = 12, 6, 0.55
-- Colour by distance, far to near.
T.STAGES = {
    {upto = 15, name = 'together', color = {0.45, 1, 0.5}},
    {upto = 40, name = 'near', color = {1, 0.9, 0.35}},
    {upto = 100, name = 'close', color = {1, 0.6, 0.25}},
    {upto = math.huge, name = 'far', color = {1, 0.35, 0.35}},
}
-- The colours to choose from in the options, after "by distance" and "their class colour".
T.PALETTE = {
    {key = 'white', name = 'White', color = {1, 1, 1}},
    {key = 'blue', name = 'Sky blue', color = {0.45, 0.75, 1}},
    {key = 'gold', name = 'Gold', color = {1, 0.82, 0.25}},
    {key = 'green', name = 'Green', color = {0.45, 1, 0.5}},
    {key = 'purple', name = 'Purple', color = {0.75, 0.5, 1}},
    {key = 'pink', name = 'Pink', color = {1, 0.5, 0.8}},
}
T.HALO = 0.27                -- the halo's opacity against the line's
T.LABEL_ALPHA = 0.8
T.PREFIX = 'FTogether'
T.MASK = 'Interface\\CharacterFrame\\TempPortraitAlphaMask'
T.CLASS_ICONS = 'Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES'

local db
local function say(text) print('|cff66ccffForever Together|r: ' .. text) end
T.say = say
local function now() return GetTime() end
local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
local setCVar = (C_CVar and C_CVar.SetCVar) or SetCVar
local function cvar(name) if not getCVar then return nil end; local ok, v = pcall(getCVar, name); if ok then return v end end

function T.stage(dist)
    for _, s in ipairs(T.STAGES) do if (dist or 0) < s.upto then return s end end
    return T.STAGES[#T.STAGES]
end
function T.paletteColor(key)
    for _, p in ipairs(T.PALETTE) do if p.key == key then return p.color end end
end
-- The colour a member's arrow is drawn in, by the setting.
function T.colorFor(m)
    if db.color == 'class' then return {m.r or 1, m.g or 1, m.b or 1} end
    local fixed = T.paletteColor(db.color)
    if fixed then return fixed end
    return T.stage(m.dist).color
end

-- Positions. UnitPosition gives north, west, height, instance: the map library TomTom carries
-- reads it so (its y is the first value, its x the second, west growing). 0.1.0 had the two
-- the other way round and its arrow came out mirrored (the player's screenshot, 2026-11-08).
-- GetPlayerFacing turns the same way: 0 is north, a quarter turn left is west.
local function gamePos(unit)
    if not UnitPosition then return end
    local ok, n, w, _, inst = pcall(UnitPosition, unit)
    if ok and type(n) == 'number' and type(w) == 'number' then return inst, n, w end
end
T.gamePos = gamePos
T.heard = {}
function T.nameOf(unit)
    if GetUnitName then return GetUnitName(unit, true) end
    return (UnitName(unit))
end
function T.position(unit)
    local inst, n, w = gamePos(unit)
    if n then return inst, n, w, 'game' end
    local name = T.nameOf(unit)
    local h = name and T.heard[name]
    if h and now() - h.t <= T.HEARD_FOR then return h.inst, h.n, h.w, 'heard' end
end

-- The layer the arrows are drawn on: the whole screen, under every window, never in the way of
-- the mouse.
T.layer = CreateFrame('Frame', 'ForeverTogetherLayer', UIParent)
T.layer:SetAllPoints(UIParent)
T.layer:SetFrameStrata('BACKGROUND')
if T.layer.EnableMouse then T.layer:EnableMouse(false) end

-- The camera as the game has it now: how far back, how far tilted down, how wide.
function T.camera()
    local W, H = T.layer:GetWidth(), T.layer:GetHeight()
    local pad = cvar('GamePadEnable') == '1'
    local zoom = GetCameraZoom and tonumber(GetCameraZoom())
    if not zoom then zoom = tonumber(cvar(pad and 'GamepadCameraSavedDistance' or 'cameraSavedDistance')) or T.ZOOM end
    local pitch = tonumber(cvar(pad and 'GamepadCameraSavedPitch' or 'cameraSavedPitch')) or T.PITCH
    local fov = tonumber(cvar('cameraFov')) or T.FOV
    if fov < 30 or fov > 150 then fov = T.FOV end
    local p = math.rad(math.max(-30, math.min(88, pitch)))
    return {D = math.max(0.5, zoom), sp = math.sin(p), cp = math.cos(p), f = (W / 2) / math.tan(math.rad(fov) / 2),
            h = T.EYE, cx = W / 2, cy = H / 2, W = W, H = H, zoom = zoom, pitch = pitch, fov = fov}
end
-- How far in front of the camera a ground point is (right x, ahead y, in yards from your feet).
local function depth(c, y) return y * c.cp + c.D + c.h * c.sp end
-- Where a ground point lands on the screen.
function T.project(c, x, y)
    local vy, vz = y + c.D * c.cp, -c.h - c.D * c.sp
    local d = vy * c.cp - vz * c.sp
    local up = vy * c.sp + vz * c.cp
    return c.cx + c.f * x / d, c.cy + c.f * up / d
end
-- The part of a screen segment inside the screen (Liang-Barsky), or nil.
local function clip(x1, y1, x2, y2, W, H)
    local t0, t1 = 0, 1
    local dx, dy = x2 - x1, y2 - y1
    local edges = {{-dx, x1}, {dx, W - x1}, {-dy, y1}, {dy, H - y1}}
    for _, e in ipairs(edges) do
        local p, q = e[1], e[2]
        if p == 0 then
            if q < 0 then return nil end
        else
            local r = q / p
            if p < 0 then if r > t1 then return nil elseif r > t0 then t0 = r end
            else if r < t0 then return nil elseif r < t1 then t1 = r end end
        end
    end
    return x1 + dx * t0, y1 + dy * t0, x1 + dx * t1, y1 + dy * t1, t1 >= 1
end
T.clip = clip

-- A stroke: a thin line in a fainter, wider halo, as thick and as faint as the settings say.
local function newStroke(parent)
    local s = {shown = false}
    s.halo = parent:CreateLine(nil, 'BACKGROUND')
    s.core = parent:CreateLine(nil, 'ARTWORK')
    for _, l in ipairs({s.halo, s.core}) do l:SetColorTexture(1, 1, 1, 1); l:Hide() end
    return s
end
local function drawStroke(s, x1, y1, x2, y2, color)
    local thick, alpha = db.thick or T.DEFAULTS.thick, db.alpha or T.DEFAULTS.alpha
    s.halo:SetThickness(thick * 3); s.core:SetThickness(thick)
    for _, pair in ipairs({{s.halo, alpha * T.HALO}, {s.core, alpha}}) do
        local l = pair[1]
        l:SetStartPoint('BOTTOMLEFT', T.layer, x1, y1); l:SetEndPoint('BOTTOMLEFT', T.layer, x2, y2)
        l:SetColorTexture(color[1], color[2], color[3], 1); l:SetAlpha(pair[2]); l:Show()
    end
    s.shown = true
end
local function hideStroke(s)
    if not s.shown then return end
    s.halo:Hide(); s.core:Hide(); s.shown = false
end

-- A round portrait in a ring of the class colour, for the minimap and the world map.
local function round(frame, tex)
    if frame.CreateMaskTexture and tex.AddMaskTexture then
        local m = frame:CreateMaskTexture()
        m:SetTexture(T.MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(tex)
        tex:AddMaskTexture(m)
    elseif tex.SetMask then
        tex:SetMask(T.MASK)
    end
end
local function newPin(m, size)
    local f = CreateFrame('Button', nil, UIParent)
    f:SetSize(size, size)
    f.ring = f:CreateTexture(nil, 'BACKGROUND')
    f.ring:SetAllPoints(f)
    f.ring:SetColorTexture(1, 1, 1, 1)
    round(f, f.ring)
    f.pic = f:CreateTexture(nil, 'ARTWORK')
    f.pic:SetPoint('TOPLEFT', f, 'TOPLEFT', 2, -2)
    f.pic:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', -2, 2)
    round(f, f.pic)
    f.member = m
    f:SetScript('OnEnter', function(self)
        if not GameTooltip then return end
        local mm = self.member
        GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
        GameTooltip:SetText(mm.name or '?', mm.r or 1, mm.g or 1, mm.b or 1)
        if mm.dist then GameTooltip:AddLine(string.format('%d yd', math.floor(mm.dist + 0.5)), 1, 1, 1) end
        GameTooltip:Show()
    end)
    f:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
    f:Hide()
    return f
end

T.members = {}
for i, unit in ipairs(T.UNITS) do
    local m = {unit = unit}
    m.line = newStroke(T.layer)
    m.head = {newStroke(T.layer), newStroke(T.layer)}
    m.label = T.layer:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
    m.label:SetAlpha(T.LABEL_ALPHA)
    m.label:Hide()
    m.mini = newPin(m, 20)
    m.world = newPin(m, 24)
    T.members[i] = m
end

-- Who each party slot is, and their colour and face.
local function paintPin(f, unit, class)
    if UnitIsVisible and UnitIsVisible(unit) and SetPortraitTexture then
        f.pic:SetTexCoord(0, 1, 0, 1)
        SetPortraitTexture(f.pic, unit)
        f.face = true
    elseif not f.face then
        local c = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
        if c then f.pic:SetTexture(T.CLASS_ICONS); f.pic:SetTexCoord(c[1], c[2], c[3], c[4]) end
    end
    f.ring:SetColorTexture(f.member.r, f.member.g, f.member.b, 1)
end
function T.paint(m)
    local unit = m.unit
    if not UnitExists(unit) then m.guid = nil; return end
    local guid = UnitGUID and UnitGUID(unit) or T.nameOf(unit)
    if guid ~= m.guid then m.guid = guid; m.mini.face = nil; m.world.face = nil end
    m.name = UnitName(unit)
    local _, class = UnitClass(unit)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    m.r, m.g, m.b = c and c.r or 0.6, c and c.g or 0.8, c and c.b or 1
    paintPin(m.mini, unit, class)
    paintPin(m.world, unit, class)
end

-- The map pins, through the map library TomTom and GatherMate2 carry (HereBeDragons).
function T.pins()
    if not LibStub then return end
    local P = LibStub('HereBeDragons-Pins-2.0', true)
    local H = LibStub('HereBeDragons-2.0', true)
    if P and H then return P, H end
end
local function pinPos(m, H)
    if gamePos(m.unit) then
        local x, y, inst = H:GetUnitWorldPosition(m.unit)
        if x and y and inst then return x, y, inst end
    end
    if m.src == 'heard' and m.n then return m.w, m.n, m.inst end   -- the library's x is west, y north
end
function T.unpin(m, P)
    if not m.pinned then return end
    P = P or T.pins()
    if P then P:RemoveMinimapIcon(T, m.mini); P:RemoveWorldMapIcon(T, m.world) end
    m.mini:Hide(); m.world:Hide()
    m.pinned, m.miniOn, m.worldAt, m.worldX, m.worldY = nil, nil, nil, nil, nil
end
function T.updatePins(m)
    local P, H = T.pins()
    if not P then return end
    local x, y, inst
    if db.pins and UnitExists(m.unit) then x, y, inst = pinPos(m, H) end
    if not x then T.unpin(m, P); return end
    -- Close by, the minimap portrait would sit on your own arrow; it steps aside.
    if m.dist and m.dist < (db.pinHideWithin or 0) then
        if m.miniOn then P:RemoveMinimapIcon(T, m.mini); m.mini:Hide(); m.miniOn = nil end
    else
        P:AddMinimapIconWorld(T, m.mini, inst, x, y, true)
        m.miniOn = true
    end
    m.pinned = true
    -- The world map's pin is taken off and put back to move (putting it back alone adds a second).
    local mapOpen = WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()
    local moved = not m.worldX or math.abs(x - m.worldX) + math.abs(y - m.worldY) > 1 or m.worldInst ~= inst
    if moved and (mapOpen or not m.worldAt) and now() - (m.worldAt or -100) >= T.WORLD_EVERY then
        P:RemoveWorldMapIcon(T, m.world)
        P:AddWorldMapIconWorld(T, m.world, inst, x, y, HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2)
        m.worldAt, m.worldX, m.worldY, m.worldInst = now(), x, y, inst
    end
end

-- Our own position to the party, for a copy whose game does not say where we are. P2: north
-- first (0.1.0 sent P with the two swapped; those are not read).
local function channel()
    if IsInRaid and IsInRaid() then return 'RAID' end
    if IsInGroup and IsInGroup() then return 'PARTY' end
end
function T.send()
    local ch = channel()
    if not ch or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local inst, n, w = gamePos('player')
    if not n then return end
    local t, last = now(), T.sent
    if last then
        local moved = math.abs(n - last.n) + math.abs(w - last.w) >= 1 or inst ~= last.inst
        if t - last.t < (moved and T.SEND_EVERY or T.BEAT) then return end
    end
    pcall(C_ChatInfo.SendAddonMessage, T.PREFIX, string.format('P2:%d:%.1f:%.1f', tonumber(inst) or 0, n, w), ch)
    T.sent = {t = t, inst = inst, n = n, w = w}
end
function T.hear(prefix, text, _, sender)
    if prefix ~= T.PREFIX or type(text) ~= 'string' or not sender then return end
    local name = Ambiguate and Ambiguate(sender, 'none') or sender
    if name == UnitName('player') then return end
    local inst, n, w = text:match('^P2:(%-?%d+):(%-?[%d%.]+):(%-?[%d%.]+)$')
    if not inst then return end
    T.heard[name] = {t = now(), inst = tonumber(inst), n = tonumber(n), w = tonumber(w)}
end

-- Each read: where we are, where each of them is, how far and which way.
function T.read()
    local mi, mn, mw = gamePos('player')
    for _, m in ipairs(T.members) do
        local unit = m.unit
        m.dist, m.bearing, m.src = nil, nil, nil
        if UnitExists(unit) and (not UnitIsConnected or UnitIsConnected(unit)) then
            if not m.guid or not m.mini.face and UnitIsVisible and UnitIsVisible(unit) then T.paint(m) end
            local inst, n, w, src = T.position(unit)
            m.inst, m.n, m.w, m.src = inst, n, w, src
            if mn and n and inst == mi then
                local dn, dw = n - mn, w - mw
                m.dist = math.sqrt(dn * dn + dw * dw)
                m.bearing = math.atan2(dw, dn)
            end
        else
            m.inst, m.n, m.w = nil, nil, nil
        end
        T.updatePins(m)
    end
    T.send()
end

-- Where they stand around your feet: yards to your right and ahead, as you face.
function T.ground(m, facing)
    local rel = m.bearing - facing
    return -m.dist * math.sin(rel), m.dist * math.cos(rel)
end

function T.hideAll(m)
    hideStroke(m.line); hideStroke(m.head[1]); hideStroke(m.head[2]); m.label:Hide(); m.mode = nil
end
local function showLabel(m, x, y, color)
    if not db.label then m.label:Hide(); return end
    m.label:ClearAllPoints()
    m.label:SetPoint('CENTER', T.layer, 'BOTTOMLEFT', x, y)
    m.label:SetText(string.format('%s  %d yd', m.name or '?', math.floor(m.dist + 0.5)))
    m.label:SetTextColor(color[1], color[2], color[3])
    m.label:Show()
end

-- The short arrow: from just out of your feet toward them, lying on the ground, its head two
-- small strokes. Near your feet the ground is drawn as a straight squash of the screen (the
-- camera's tilt shortens what runs ahead), so the arrow is as long across as the setting says.
function T.drawArrow(m, c, facing, color)
    local ax, ay = T.project(c, 0, 0)
    local across = T.project(c, 1, 0) - ax                 -- screen units a yard across at your feet
    local _, ahead = T.project(c, 0, 1)
    local squash = (ahead - ay) / across
    local rel = m.bearing - facing
    local gx, gy = -math.sin(rel), math.cos(rel)
    local function at(x, y, len) return ax + x * len, ay + y * squash * len end
    local r0, r1 = T.GAP, T.GAP + (db.length or T.DEFAULTS.length)
    local x1, y1 = at(gx, gy, r0)
    local x2, y2 = at(gx, gy, r1)
    drawStroke(m.line, x1, y1, x2, y2, color)
    for k, side in ipairs({1, -1}) do
        local a = side * T.HEAD_ANGLE
        local bx, by = -gx, -gy
        local hx, hy = bx * math.cos(a) - by * math.sin(a), bx * math.sin(a) + by * math.cos(a)
        drawStroke(m.head[k], x2, y2, x2 + hx * T.HEAD, y2 + hy * squash * T.HEAD, color)
    end
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0 then showLabel(m, x2 + dx / len * 14, y2 + dy / len * 14, color) end
    m.mode, m.onScreen = 'arrow', true
end

-- The long line: on the ground from your feet to theirs, cut where it passes the camera and at
-- the screen's edge, the distance where they stand or where it leaves the screen.
function T.drawLine(m, c, facing, color)
    hideStroke(m.head[1]); hideStroke(m.head[2])
    local gx, gy = T.ground(m, facing)
    local d0, d1 = depth(c, 0), depth(c, gy)
    if d0 < T.NEAR then T.hideAll(m); return end
    if d1 < T.NEAR then
        local t = (T.NEAR - d0) / (d1 - d0)
        gx, gy = gx * t, gy * t
    end
    local ax, ay = T.project(c, 0, 0)
    local bx, by = T.project(c, gx, gy)
    local x1, y1, x2, y2, whole = clip(ax, ay, bx, by, c.W, c.H)
    if not x1 then T.hideAll(m); return end
    drawStroke(m.line, x1, y1, x2, y2, color)
    local lx, ly = x2, y2 + 10
    if not whole then
        local len = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
        if len > 0 then lx, ly = x2 - (x2 - x1) / len * 30, y2 - (y2 - y1) / len * 30 + 8 end
    end
    showLabel(m, lx, ly, color)
    m.mode, m.onScreen = 'line', whole
end

function T.draw(m, c, facing)
    local within = math.max(T.CLOSE, db.hideWithin or 0)
    if not db.line or not UnitExists(m.unit) or not (facing and m.dist and m.bearing) or m.dist < within then T.hideAll(m); return end
    local color = T.colorFor(m)
    m.stageName = T.stage(m.dist).name
    if db.style == 'line' then T.drawLine(m, c, facing, color) else T.drawArrow(m, c, facing, color) end
end

-- The driver runs only in a party; it has no parent, so hiding the interface (Alt+Z) does not
-- stop the map pins.
T.driver = CreateFrame('Frame')
T.driver:Hide()
T.since = 0
function T.step(elapsed)
    T.since = T.since + elapsed
    if T.since >= T.READ_EVERY then T.since = 0; T.read() end
    local facing = GetPlayerFacing and GetPlayerFacing()
    local c = T.camera()
    for _, m in ipairs(T.members) do T.draw(m, c, facing) end
end
T.driver:SetScript('OnUpdate', function(_, elapsed) T.step(elapsed or 0) end)

-- 0.1.0 turned friendly name plates on for its line; they go back as they were.
function T.restorePlates()
    if not db or not db.platesWere or not setCVar then return end
    if InCombatLockdown and InCombatLockdown() then T.platesLater = true; return end
    pcall(setCVar, 'nameplateShowFriends', db.platesWere)
    db.platesWere, db.plates, T.platesLater = nil, nil, nil
end

function T.refresh()
    if not db then return end
    local grouped = channel() ~= nil
    for _, m in ipairs(T.members) do
        if grouped then T.paint(m) end
        if not grouped or not UnitExists(m.unit) then T.hideAll(m); T.unpin(m) end
        if not db.line then T.hideAll(m) end
        if not db.pins then T.unpin(m) end
    end
    if grouped and (db.line or db.pins) then
        if not T.driver:IsShown() then T.since = T.READ_EVERY; T.driver:Show() end
    else
        T.driver:Hide()
    end
    if T.panel and T.panel.sync and T.panel:IsShown() then T.panel.sync() end
end
-- A setting changed from the options or a command.
function T.set(key, value)
    db[key] = value
    T.refresh()
end

function T.toggle()
    if not db then return end
    T.set('line', not db.line)
    say(db.line and 'the arrow is on.' or 'the arrow is off.')
end

-- The options page: Options, AddOns, Forever Together. Built from plain widgets, so it does not
-- lean on templates that move between game versions.
local function label(parent, text, font)
    local fs = parent:CreateFontString(nil, 'ARTWORK', font or 'GameFontHighlight')
    fs:SetText(text)
    fs:SetJustifyH('LEFT')
    return fs
end
local function checkbox(panel, text, get, set)
    local b = CreateFrame('CheckButton', nil, panel)
    b:SetSize(24, 24)
    b:SetNormalTexture('Interface\\Buttons\\UI-CheckBox-Up')
    b:SetPushedTexture('Interface\\Buttons\\UI-CheckBox-Down')
    b:SetHighlightTexture('Interface\\Buttons\\UI-CheckBox-Highlight', 'ADD')
    b:SetCheckedTexture('Interface\\Buttons\\UI-CheckBox-Check')
    b.text = label(b, text)
    b.text:SetPoint('LEFT', b, 'RIGHT', 4, 0)
    b:SetScript('OnClick', function(self) set(self:GetChecked() and true or false) end)
    b.sync = function() b:SetChecked(get() and true or false) end
    return b
end
local function slider(panel, text, lo, hi, step, fmt, get, set)
    local s = CreateFrame('Slider', nil, panel)
    s:SetOrientation('HORIZONTAL')
    s:SetSize(240, 16)
    s:SetThumbTexture('Interface\\Buttons\\UI-SliderBar-Button-Horizontal')
    local track = s:CreateTexture(nil, 'BACKGROUND')
    track:SetColorTexture(0.25, 0.25, 0.3, 0.9)
    track:SetPoint('LEFT', s, 'LEFT', 0, 0); track:SetPoint('RIGHT', s, 'RIGHT', 0, 0); track:SetHeight(6)
    s:SetMinMaxValues(lo, hi)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s.title = label(s, text)
    s.title:SetPoint('BOTTOMLEFT', s, 'TOPLEFT', 0, 4)
    s.value = label(s, '', 'GameFontNormal')
    s.value:SetPoint('LEFT', s, 'RIGHT', 10, 0)
    s.syncing = false
    s:SetScript('OnValueChanged', function(self, v)
        v = math.floor(v / step + 0.5) * step
        self.value:SetText(string.format(fmt, v))
        if not self.syncing then set(v) end
    end)
    s:EnableMouseWheel(true)
    s:SetScript('OnMouseWheel', function(self, delta)
        local v = math.max(lo, math.min(hi, (self:GetValue() or lo) + delta * step))
        self:SetValue(v)
    end)
    s.sync = function() s.syncing = true; s:SetValue(get()); s.value:SetText(string.format(fmt, get())); s.syncing = false end
    return s
end
local function swatch(panel, key, name, colors, onPick)
    local b = CreateFrame('Button', nil, panel)
    b:SetSize(26, 26)
    b.border = b:CreateTexture(nil, 'BACKGROUND'); b.border:SetAllPoints(b); b.border:SetColorTexture(0.15, 0.15, 0.15, 1)
    local n = #colors
    for i, col in ipairs(colors) do
        local t = b:CreateTexture(nil, 'ARTWORK')
        t:SetColorTexture(col[1], col[2], col[3], 1)
        t:SetPoint('TOPLEFT', b, 'TOPLEFT', 3 + (i - 1) * 20 / n, -3)
        t:SetSize(20 / n, 20)
    end
    b.key, b.name = key, name
    b:SetScript('OnClick', function() onPick(key) end)
    b:SetScript('OnEnter', function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, 'ANCHOR_TOP'); GameTooltip:SetText(name); GameTooltip:Show()
    end)
    b:SetScript('OnLeave', function() if GameTooltip then GameTooltip:Hide() end end)
    return b
end
function T.buildOptions()
    if T.panel then return T.panel end
    local panel = CreateFrame('Frame', 'ForeverTogetherOptions')
    panel.name = 'Forever Together'
    panel:Hide()                                           -- the options window shows it
    local widgets = {}
    local function sync() for _, w in ipairs(widgets) do w.sync() end end
    panel.sync = sync
    panel:SetScript('OnShow', sync)
    local title = label(panel, 'Forever Together', 'GameFontNormalLarge')
    title:SetPoint('TOPLEFT', panel, 'TOPLEFT', 16, -16)
    local sub = label(panel, 'Find each other in a party. ' .. T.VERSION, 'GameFontHighlightSmall')
    sub:SetPoint('TOPLEFT', title, 'BOTTOMLEFT', 0, -6)
    local y = -70
    local function place(w, x, gap) w:SetPoint('TOPLEFT', panel, 'TOPLEFT', x or 16, y); y = y - (gap or 30) end

    local show = checkbox(panel, 'Show the way to my party', function() return db.line end, function(v) T.set('line', v) end)
    place(show); widgets[#widgets + 1] = show
    local arrow = checkbox(panel, 'A short arrow at my feet', function() return db.style ~= 'line' end, function() T.set('style', 'arrow'); sync() end)
    place(arrow, 40); widgets[#widgets + 1] = arrow
    local line = checkbox(panel, 'A line on the ground to them (it can fall short when the camera tilts)', function() return db.style == 'line' end, function() T.set('style', 'line'); sync() end)
    place(line, 40, 50); widgets[#widgets + 1] = line
    panel.show, panel.arrow, panel.line = show, arrow, line

    local hide = slider(panel, 'Hide it when we are within (yards)', 0, 100, 5, '%d yd', function() return db.hideWithin end, function(v) T.set('hideWithin', v) end)
    place(hide, 20, 50); widgets[#widgets + 1] = hide
    panel.hide = hide
    local length = slider(panel, 'Arrow length', 15, 120, 1, '%d', function() return db.length end, function(v) T.set('length', v) end)
    place(length, 20, 50); widgets[#widgets + 1] = length
    local thick = slider(panel, 'Thickness', 1, 8, 0.5, '%.1f', function() return db.thick end, function(v) T.set('thick', v) end)
    place(thick, 20, 50); widgets[#widgets + 1] = thick
    local alpha = slider(panel, 'Opacity', 10, 100, 5, '%d%%', function() return math.floor(db.alpha * 100 + 0.5) end, function(v) T.set('alpha', v / 100) end)
    place(alpha, 20, 44); widgets[#widgets + 1] = alpha
    panel.length, panel.thick, panel.alpha = length, thick, alpha

    local colorTitle = label(panel, 'Colour')
    place(colorTitle, 20, 22)
    panel.swatches = {}
    local function pick(key) T.set('color', key); sync() end
    local choices = {{key = 'stages', name = 'By distance: red far, orange, yellow, green together', colors = {}},
                     {key = 'class', name = 'Their class colour', colors = {{0.96, 0.55, 0.73}, {0.25, 0.78, 0.92}, {0.67, 0.83, 0.45}}}}
    for i = #T.STAGES, 1, -1 do table.insert(choices[1].colors, T.STAGES[i].color) end
    for _, p in ipairs(T.PALETTE) do choices[#choices + 1] = {key = p.key, name = p.name, colors = {p.color}} end
    for i, ch in ipairs(choices) do
        local b = swatch(panel, ch.key, ch.name, ch.colors, pick)
        b:SetPoint('TOPLEFT', panel, 'TOPLEFT', 20 + (i - 1) * 34, y)
        b.sync = function()
            local on = db.color == ch.key
            b.border:SetColorTexture(on and 1 or 0.15, on and 0.9 or 0.15, on and 0.4 or 0.15, 1)
        end
        panel.swatches[ch.key] = b
        widgets[#widgets + 1] = b
    end
    y = y - 40

    local names = checkbox(panel, 'Show their name and distance', function() return db.label end, function(v) T.set('label', v) end)
    place(names); widgets[#widgets + 1] = names
    local pins = checkbox(panel, 'Their portrait on the minimap and the world map (needs TomTom or GatherMate2)', function() return db.pins end, function(v) T.set('pins', v) end)
    place(pins, nil, 50); widgets[#widgets + 1] = pins
    local pinHide = slider(panel, 'Hide the minimap portrait when we are within (yards)', 0, 100, 5, '%d yd', function() return db.pinHideWithin end, function(v) T.set('pinHideWithin', v) end)
    place(pinHide, 20, 44); widgets[#widgets + 1] = pinHide
    panel.pinHide = pinHide
    panel.names, panel.pins = names, pins

    local help = label(panel, '/together turns the arrow on or off, /together options opens this.\nA key for the arrow is under Key Bindings, AddOns.', 'GameFontHighlightSmall')
    place(help)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, panel, panel.name)
        if ok and category then pcall(Settings.RegisterAddOnCategory, category); T.category = category end
    elseif InterfaceOptions_AddCategory then
        pcall(InterfaceOptions_AddCategory, panel)
    end
    T.panel = panel
    sync()
    return panel
end
function T.openOptions()
    T.buildOptions()
    if Settings and Settings.OpenToCategory and T.category then
        local id = (T.category.GetID and T.category:GetID()) or T.category.ID
        if pcall(Settings.OpenToCategory, id) then return end
    end
    if InterfaceOptionsFrame_OpenToCategory then pcall(InterfaceOptionsFrame_OpenToCategory, T.panel); return end
    say('the options are under Options, AddOns, Forever Together.')
end

-- What the addon sees, for a report when something looks wrong.
function T.check()
    local c = T.camera()
    local facing = GetPlayerFacing and GetPlayerFacing()
    say(string.format('%s. Camera %.1f yd back, tilted %.0f, %.0f wide; facing %s; map library %s.', T.VERSION, c.zoom, c.pitch, c.fov,
        facing and string.format('%.0f', math.deg(facing)) or 'unknown (a dungeon?)', T.pins() and 'yes' or 'no (TomTom off?)'))
    local any = false
    for _, m in ipairs(T.members) do
        if UnitExists(m.unit) then
            any = true
            local where = 'position unknown (another zone, or a dungeon)'
            if m.dist and facing then
                local gx, gy = T.ground(m, facing)
                where = string.format('%d yd, %.0f right and %.0f ahead (%s)', math.floor(m.dist + 0.5), gx, gy, m.src == 'heard' and 'told by their copy' or 'from the game')
                if m.mode == 'line' then where = where .. (m.onScreen and ', on screen' or ', off screen') end
            end
            say(string.format('%s: %s.', UnitName(m.unit) or m.unit, where))
        end
    end
    if not any then say('no one in your party.') end
end
function T.command(msg)
    local word = ((msg or ''):lower():match('^%s*(%S*)')) or ''
    if word == '' or word == 'line' or word == 'arrow' then T.toggle()
    elseif word == 'map' or word == 'pins' then
        T.set('pins', not db.pins)
        say(db.pins and 'portraits on the minimap and the world map are on.' or 'portraits on the maps are off.')
        if db.pins and not T.pins() then say('the map portraits need TomTom or GatherMate2 turned on (they carry the map library).') end
    elseif word == 'options' or word == 'settings' or word == 'config' then T.openOptions()
    elseif word == 'check' then T.check()
    else
        say('/together turns the arrow on or off; /together options for thickness, opacity, colour, length and the distance it hides within; /together map the portraits on the maps; /together check says what it sees. A key for the arrow is under Key Bindings, AddOns.')
    end
end
SLASH_FOREVERTOGETHER1 = '/together'
-- Never assign the game's SlashCmdList itself: writing that global taints it, and every macro's slash
-- command (a raid marker's SetRaidTarget) was then blocked and blamed on this addon (the player, 2026-11-17,
-- BugSack: "AddOn 'ForeverTogether' tried to call the protected function 'SetRaidTarget()'", 0.3.4).
SlashCmdList.FOREVERTOGETHER = function(msg) T.command(msg) end

T.events = CreateFrame('Frame')
for _, e in ipairs({'ADDON_LOADED', 'PLAYER_LOGIN', 'PLAYER_ENTERING_WORLD', 'GROUP_ROSTER_UPDATE', 'UNIT_PORTRAIT_UPDATE', 'PLAYER_REGEN_ENABLED', 'CHAT_MSG_ADDON'}) do
    pcall(T.events.RegisterEvent, T.events, e)
end
T.events:SetScript('OnEvent', function(_, event, a1, ...)
    if event == 'ADDON_LOADED' then
        if a1 ~= ADDON then return end
        ForeverTogetherDB = ForeverTogetherDB or {}
        db = ForeverTogetherDB
        for k, v in pairs(T.DEFAULTS) do if db[k] == nil then db[k] = v end end
        T.db = db
        T.buildOptions()
    elseif event == 'PLAYER_LOGIN' then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, T.PREFIX) end
        if db and db.pins and not T.pins() then say('the map portraits need TomTom or GatherMate2 turned on (they carry the map library).') end
        T.restorePlates()
        T.refresh()
    elseif event == 'CHAT_MSG_ADDON' then
        T.hear(a1, ...)
    elseif event == 'UNIT_PORTRAIT_UPDATE' then
        for _, m in ipairs(T.members) do if m.unit == a1 then m.mini.face, m.world.face = nil, nil; T.paint(m) end end
    elseif event == 'PLAYER_REGEN_ENABLED' then
        if T.platesLater then T.restorePlates() end
    else
        T.refresh()
    end
end)
