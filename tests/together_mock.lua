-- A small WoW client for Forever Together's tests (Lua 5.1): frames, textures, lines, font
-- strings, units with world positions, name plates, CVars, addon messages, and a stand-in for the
-- map library (HereBeDragons) that records where pins go.
local M = {}
M.clock = 100
M.frames = {}
M.events = {}
M.printed = {}
M.cvars = {nameplateShowFriends = '0', cameraFov = '90', GamePadEnable = '1', GamepadCameraSavedPitch = '33.44', cameraSavedPitch = '27', GamepadCameraSavedDistance = '15', cameraSavedDistance = '22.5'}
M.zoom = 15                 -- GetCameraZoom
M.cvarSets = {}
M.combat = false
M.instance = false
M.facing = 0
M.grouped = false
M.realm = 'Normal'
M.meta = {}
M.plates = {}
M.sent = {}
M.prefixes = {}
M.mini, M.world, M.worldLive = {}, {}, {}
M.worldAdds = 0
M.units = {player = {name = 'Corwin', class = 'DRUID', guid = 'Player-1-0001', inst = 0, n = 0, w = 0, visible = true}}

-- Regions: frames, textures, lines, font strings, masks.
local R = {}
R.__index = R
local function region(kind, parent)
    return setmetatable({kind = kind, parent = parent, shown = true, scripts = {}, points = {}, alpha = 1, w = 0, h = 0, scale = 1, masks = {}}, R)
end
function R:Show() self.shown = true end
function R:Hide() self.shown = false end
function R:SetShown(v) self.shown = v and true or false end
function R:IsShown() return self.shown end
function R:IsVisible()
    if not self.shown then return false end
    if self.parent then return self.parent:IsVisible() end
    return true
end
function R:SetPoint(...) self.points[#self.points + 1] = {...} end
function R:ClearAllPoints() self.points = {}; self.allPoints = nil end
function R:SetAllPoints(rel) self.allPoints = rel or self.parent end
function R:SetSize(w, h) self.w, self.h = w, h end
function R:SetWidth(w) self.w = w end
function R:SetHeight(h) self.h = h end
function R:GetWidth() if self.w and self.w > 0 then return self.w end; if self.allPoints then return self.allPoints:GetWidth() end; return 0 end
function R:GetHeight() if self.h and self.h > 0 then return self.h end; if self.allPoints then return self.allPoints:GetHeight() end; return 0 end
function R:GetCenter() return self.cx, self.cy end
function R:GetEffectiveScale() return self.scale end
function R:SetAlpha(a) self.alpha = a end
function R:GetAlpha() return self.alpha end
function R:SetParent(p) self.parent = p end
function R:GetParent() return self.parent end
function R:SetFrameStrata(s) self.strata = s end
function R:SetFrameLevel(l) self.level = l end
function R:GetFrameLevel() return self.level or 1 end
function R:EnableMouse(v) self.mouse = v end
function R:SetScript(name, fn) self.scripts[name] = fn end
function R:GetScript(name) return self.scripts[name] end
function R:RegisterEvent(e) M.events[e] = M.events[e] or {}; M.events[e][#M.events[e] + 1] = self end
function R:UnregisterEvent(e) end
function R:CreateTexture(name, layer) local t = region('Texture', self); t.layer = layer; return t end
function R:CreateMaskTexture() return region('MaskTexture', self) end
function R:CreateFontString(name, layer, template) local t = region('FontString', self); t.template = template; return t end
function R:CreateLine(name, layer) local t = region('Line', self); t.layer = layer; return t end
function R:SetColorTexture(r, g, b, a) self.color = {r, g, b, a}; self.texture = nil end
function R:SetTexture(path) self.texture = path; self.portrait = nil end
function R:SetTexCoord(...) self.coords = {...} end
function R:SetBlendMode(m) self.blend = m end
function R:SetThickness(t) self.thickness = t end
function R:SetStartPoint(point, rel, x, y) self.start = {x = x, y = y, point = point, rel = rel} end
function R:SetEndPoint(point, rel, x, y) self.stop = {x = x, y = y, point = point, rel = rel} end
function R:AddMaskTexture(m) self.masks[#self.masks + 1] = m end
function R:SetText(t) self.text = t end
function R:GetText() return self.text end
function R:SetTextColor(r, g, b) self.textColor = {r, g, b} end
function R:SetFontObject(f) self.font = f end
-- Buttons, check buttons and sliders.
function R:SetChecked(v) self.checked = v and true or false end
function R:GetChecked() return self.checked end
function R:SetNormalTexture(t) self.normal = t end
function R:SetPushedTexture(t) self.pushed = t end
function R:SetHighlightTexture(t) self.highlight = t end
function R:SetCheckedTexture(t) self.checkedTex = t end
function R:SetJustifyH(j) self.justify = j end
function R:Click()
    if self.kind == 'CheckButton' then self.checked = not self.checked end
    local fn = self.scripts.OnClick; if fn then fn(self, 'LeftButton') end
end
function R:SetOrientation(o) self.orientation = o end
function R:SetThumbTexture(t) self.thumb = t end
function R:SetMinMaxValues(lo, hi) self.lo, self.hi = lo, hi end
function R:GetMinMaxValues() return self.lo, self.hi end
function R:SetValueStep(s) self.step = s end
function R:SetObeyStepOnDrag(v) self.obey = v end
function R:EnableMouseWheel(v) self.wheel = v end
function R:SetValue(v)
    v = math.max(self.lo or v, math.min(self.hi or v, v))
    if v == self._value then return end
    self._value = v
    local fn = self.scripts.OnValueChanged; if fn then fn(self, v, true) end
end
function R:GetValue() return self._value end

function CreateFrame(kind, name, parent)
    local f = region(kind, parent)
    if name then _G[name] = f end
    M.frames[#M.frames + 1] = f
    return f
end
UIParent = region('Frame'); UIParent.w, UIParent.h = 1920, 1080
Minimap = region('Frame', UIParent)
WorldMapFrame = region('Frame', UIParent); WorldMapFrame.shown = false
GameTooltip = region('GameTooltip', UIParent); GameTooltip.lines = {}
function GameTooltip:SetOwner(owner) self.owner = owner; self.lines = {} end
function GameTooltip:AddLine(t) self.lines[#self.lines + 1] = t end
function GameTooltip:SetText(t) self.lines = {t} end
function GameTooltip:Show() self.shown = true end
function GameTooltip:Hide() self.shown = false end

-- Name plates: one frame per unit the test puts on screen.
function M.plate(unit, x, y, h)
    local p = M.plates[unit] or region('Frame')
    p.cx, p.cy, p.h = x, y, h or 20
    M.plates[unit] = p
    return p
end
C_NamePlate = {GetNamePlateForUnit = function(unit) if M.instance then return nil end; return M.plates[unit] end}

-- Units.
local function u(unit) return M.units[unit] end
function UnitExists(unit) return u(unit) ~= nil end
function UnitName(unit) local x = u(unit); if x then return x.name, x.realm end end
function GetUnitName(unit, server) local x = u(unit); if not x then return nil end; if server and x.realm and x.realm ~= M.realm then return x.name .. '-' .. x.realm end; return x.name end
function UnitClass(unit) local x = u(unit); if x then return x.class, x.class end end
function UnitGUID(unit) local x = u(unit); return x and x.guid end
function UnitIsConnected(unit) local x = u(unit); return x and not x.offline end
function UnitIsVisible(unit) local x = u(unit); return x and x.visible or false end
-- As the game gives it: north first, then west (the map library TomTom carries reads it so).
function UnitPosition(unit)
    local x = u(unit)
    if not x or M.instance or not x.n then return nil end
    return x.n, x.w, 0, x.inst
end
function GetCameraZoom() return M.zoom end
function GetPlayerFacing() if M.instance then return nil end; return M.facing end
function IsInGroup() return M.grouped end
function IsInRaid() return false end
function InCombatLockdown() return M.combat end
function GetTime() return M.clock end
function SetPortraitTexture(tex, unit) tex.portrait = unit; tex.texture = nil end
function Ambiguate(name, ctx) return (name:gsub('%-' .. M.realm .. '$', '')) end
function GetAddOnMetadata(name, field) return M.meta[field] end
C_CVar = {
    GetCVar = function(k) return M.cvars[k] end,
    SetCVar = function(k, v) M.cvars[k] = tostring(v); M.cvarSets[#M.cvarSets + 1] = k .. '=' .. tostring(v) end,
}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function(p) M.prefixes[p] = true; return true end,
    SendAddonMessage = function(p, text, ch) M.sent[#M.sent + 1] = {prefix = p, text = text, channel = ch, at = M.clock}; return true end,
}
RAID_CLASS_COLORS = {DRUID = {r = 1, g = 0.49, b = 0.04}, PRIEST = {r = 1, g = 1, b = 1}, MAGE = {r = 0.25, g = 0.78, b = 0.92}}
CLASS_ICON_TCOORDS = {DRUID = {0.75, 1, 0, 0.25}, PRIEST = {0.5, 0.75, 0.25, 0.5}, MAGE = {0.25, 0.5, 0, 0.25}}
SlashCmdList = {}
-- The options window (Settings, as on this client).
M.settings = {}
Settings = {
    RegisterCanvasLayoutCategory = function(frame, name) local c = {frame = frame, name = name, ID = 77}; function c:GetID() return self.ID end; M.settings.category = c; return c end,
    RegisterAddOnCategory = function(c) M.settings.registered = c end,
    OpenToCategory = function(id) M.settings.opened = id end,
}
-- The map: a zone 1000 yd across, centred on 0, 0 (map x grows east, y south).
M.mapID = 2521
C_Map = {
    GetBestMapForUnit = function(unit) if M.units[unit] and not M.instance then return M.mapID end end,
    GetPlayerMapPosition = function(map, unit)
        local x = M.units[unit]
        if not x or not x.n or M.instance or M.noMapPos then return nil end
        local v = {x = 0.5 - x.w / 1000, y = 0.5 - x.n / 1000}
        function v:GetXY() return self.x, self.y end
        return v
    end,
}
-- TomTom: waypoints by uid, the arrow's target.
M.waypoints, M.waypointLog = {}, {}
TomTom = {
    AddWaypoint = function(self, m, x, y, opts)
        local uid = {m, x, y, title = opts and opts.title}
        for k, v in pairs(opts or {}) do uid[k] = v end
        M.waypoints[uid] = true
        M.waypointLog[#M.waypointLog + 1] = 'add ' .. m .. ' ' .. string.format('%.3f %.3f', x, y)
        if opts and opts.crazy then M.arrow = uid end
        return uid
    end,
    RemoveWaypoint = function(self, uid) M.waypoints[uid] = nil; M.waypointLog[#M.waypointLog + 1] = 'remove'; if M.arrow == uid then M.arrow = nil end end,
    SetCrazyArrow = function(self, uid, dist, title) M.arrow = uid; M.arrowDist = dist; M.arrowTitle = title end,
}
function M.waypointCount() local n = 0; for _ in pairs(M.waypoints) do n = n + 1 end; return n end
function print(...) local t = {} for i = 1, select('#', ...) do t[i] = tostring((select(i, ...))) end M.printed[#M.printed + 1] = table.concat(t, ' ') end

-- The map library as TomTom carries it: `local y, x = UnitPosition(unit)`, x then y, so its x is
-- west and its y north. Its world map adds a pin on every add, so a pin put back without being
-- taken off is doubled.
M.hbd = {
    GetUnitWorldPosition = function(_, unit) local y, x, _, inst = UnitPosition(unit); if not x then return nil, nil, inst end; return x, y, inst end,
    GetZoneCoordinatesFromWorld = function(_, x, y, zone) return 0.5 - x / 1000, 0.5 - y / 1000 end,
}
M.pins = {
    AddMinimapIconWorld = function(_, ref, icon, inst, x, y, float) M.mini[icon] = {inst = inst, x = x, y = y, float = float}; icon:SetParent(Minimap); icon:Show() end,
    RemoveMinimapIcon = function(_, ref, icon) M.mini[icon] = nil; icon:Hide() end,
    AddWorldMapIconWorld = function(_, ref, icon, inst, x, y, flag) M.worldAdds = M.worldAdds + 1; M.world[icon] = {inst = inst, x = x, y = y, flag = flag}; M.worldLive[icon] = (M.worldLive[icon] or 0) + 1; icon:Show() end,
    RemoveWorldMapIcon = function(_, ref, icon) M.world[icon] = nil; M.worldLive[icon] = 0; icon:Hide() end,
}
M.libs = {['HereBeDragons-2.0'] = M.hbd, ['HereBeDragons-Pins-2.0'] = M.pins}
function LibStub(name, silent) local l = M.libs[name]; if not l and not silent then error('no library ' .. name) end; return l end

function M.fire(event, ...)
    for _, f in ipairs(M.events[event] or {}) do
        local fn = f.scripts.OnEvent
        if fn then fn(f, event, ...) end
    end
end
-- Time passes a frame at a time; each shown frame's OnUpdate runs.
function M.advance(seconds, step)
    step = step or (1 / 30)
    local left = seconds
    while left > 1e-9 do
        local dt = math.min(step, left)
        M.clock = M.clock + dt
        left = left - dt
        for _, f in ipairs(M.frames) do
            local fn = f.scripts.OnUpdate
            if fn and f:IsVisible() then fn(f, dt) end
        end
    end
end
function M.load(dir, name)
    local ns = {}
    local toc = io.open(dir .. '/' .. name .. '.toc'):read('*a')
    M.meta.Version = toc:match('## Version: (%S+)')
    for file in toc:gmatch('([%w_/]+%.lua)') do
        local chunk = assert(loadfile(dir .. '/' .. file))
        chunk(name, ns)
    end
    return ns
end
-- What a stroke shows: where it starts and ends, its colour and how faint.
function M.stroke(s)
    local c, h = s.core, s.halo
    if not c.shown then return {shown = false} end
    return {shown = true, sx = c.start.x, sy = c.start.y, ex = c.stop.x, ey = c.stop.y, alpha = c.alpha, haloAlpha = h.alpha,
            haloShown = h.shown, r = c.color[1], g = c.color[2], b = c.color[3], thick = c.thickness, haloThick = h.thickness,
            sameAsHalo = h.start.x == c.start.x and h.start.y == c.start.y and h.stop.x == c.stop.x and h.stop.y == c.stop.y}
end
return M
