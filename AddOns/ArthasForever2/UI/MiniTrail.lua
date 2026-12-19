-- MiniTrail: the minimap's trail (RULES.md UI-59; 11-25, D: "if HUD is disable then yes do D, when hud is open do not show
-- (or at least have a button to turn it off or on)"). Gold dots along the walk to the stop the arrow leads to (the turns of
-- Shortest Path's walking path, ROUTE-20b, else straight at it), and the next stops as numbered dots in their task's
-- colour (UI-57's numbers, ROUTE-20's colours); the arrow's stop, out of the minimap's reach, rides its rim pointing the
-- way. Never while the ore HUD shows (the HUD is the minimap itself, moved: "the LESS on the HUD the better"), and no dots
-- while Shortest Path leads a journey (its own line is on the minimap). Settings can switch it off.
local _, NS = ...
local G = NS.Game
local MT = {}
NS.MiniTrail = MT

MT.STEP = 10                -- yd between two dots (ours)
MT.DOTS = 48                -- dots at most (ours)
MT.STOPS = 3                -- numbered stops at most (ours)
MT.DOT = 4                  -- px a dot (ours)
MT.DISC = 14                -- px a numbered stop (ours)
MT.EVERY = 0.05             -- seconds between two looks (ours)
MT.GOLD = {1, 0.82, 0}
local MASK = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'
local ICONS = 'Interface\\AddOns\\ArthasForever2\\UI\\Icons\\'
local W = {dots = {}, stops = {}}
MT.widgets = W

function MT.on()
    local s = NS.store and NS.store:get('settings', 'account')
    return not (type(s) == 'table' and s.noMiniTrail)
end

local function round(parent, layer)
    local t = parent:CreateTexture(nil, layer)
    t:SetTexture('Interface\\Buttons\\WHITE8X8')
    local m = parent.CreateMaskTexture and parent:CreateMaskTexture()
    if m and m.SetTexture and t.AddMaskTexture then
        m:SetTexture(MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(t)
        t:AddMaskTexture(m)
    end
    return t
end

local function layer()
    local mm = rawget(_G, 'Minimap')
    if not mm then return nil end
    if not W.frame then
        local f = CreateFrame('Frame', 'ArthasForever2MiniTrail', mm)
        f:SetAllPoints(mm)
        if f.SetFrameLevel and mm.GetFrameLevel then f:SetFrameLevel((tonumber((mm:GetFrameLevel())) or 0) + 5) end
        if f.EnableMouse then f:EnableMouse(false) end
        W.frame = f
    end
    return W.frame
end

local function dotAt(i)
    if W.dots[i] then return W.dots[i] end
    local d = round(W.frame, 'OVERLAY')
    d:SetSize(MT.DOT, MT.DOT)
    W.dots[i] = d
    return d
end

local function stopAt(i)
    if W.stops[i] then return W.stops[i] end
    local f = CreateFrame('Frame', nil, W.frame)
    f:SetSize(MT.DISC, MT.DISC)
    if f.EnableMouse then f:EnableMouse(false) end
    f.ring = round(f, 'BORDER')
    f.ring:SetAllPoints()
    f.core = round(f, 'ARTWORK')
    f.core:SetPoint('TOPLEFT', 2, -2)
    f.core:SetPoint('BOTTOMRIGHT', -2, 2)
    f.core:SetVertexColor(0.05, 0.065, 0.085, 1)
    f.num = f:CreateFontString(nil, 'OVERLAY')
    f.num:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', 9, 'OUTLINE')
    f.num:SetPoint('CENTER', 0, 0)
    f.tip = f:CreateTexture(nil, 'OVERLAY')                                     -- on the rim: the way on
    f.tip:SetTexture(ICONS .. 'chevron')
    f.tip:SetSize(8, 11)
    f.tip:Hide()
    W.stops[i] = f
    return f
end

local function kindColor(row)
    local CP = NS.Compass
    local k = CP and CP.kind and CP.kind(row) or 'quest'
    return (CP and CP.KIND_COLOR and CP.KIND_COLOR[k]) or MT.GOLD
end

-- How a world place lands on the minimap now: its size, zoom and turn (his facing up while it turns).
function MT.view()
    local mm = rawget(_G, 'Minimap')
    local Hd = NS.Hud
    if not (mm and mm.GetWidth and Hd and Hd.minimapYards) then return nil end
    local w, h = tonumber((mm:GetWidth())), tonumber((mm:GetHeight()))
    local yards = tonumber((Hd.minimapYards()))
    if not (w and h and w > 0 and yards and yards > 0) then return nil end
    local v = {w = w, h = h, ppy = w / yards, round = G.call('GetMinimapShape') ~= 'SQUARE'}
    local rot = G.call('C_CVar.GetCVar', 'rotateMinimap') or G.call('GetCVar', 'rotateMinimap')
    if tostring(rot or '0') == '1' then
        local f = G.call('GetPlayerFacing')
        if type(f) == 'number' and G.call('issecretvalue', f) ~= true then v.c, v.s = math.cos(f), math.sin(f) end
    end
    return v
end
function MT.offset(v, here, p)
    local north, east = p.wx - here.wx, here.wy - p.wy          -- Q-MAP-05: wx is north, wy is west
    local sx, sy = east, north
    if v.c then sx, sy = east * v.c + north * v.s, -east * v.s + north * v.c end
    return sx * v.ppy, sy * v.ppy
end
function MT.inside(v, x, y, pad)
    local rx, ry = v.w / 2 - (pad or 0), v.h / 2 - (pad or 0)
    if v.round then return x * x + y * y <= rx * rx end
    return math.abs(x) <= rx and math.abs(y) <= ry
end
-- A point out of reach, pulled in along its way to the minimap's edge.
function MT.rim(v, x, y, pad)
    local rx, ry = v.w / 2 - pad, v.h / 2 - pad
    if v.round then
        local d = math.sqrt(x * x + y * y)
        if d > 0 then return x * rx / d, y * rx / d end
        return x, y
    end
    local k = math.max(math.abs(x) / rx, math.abs(y) / ry)
    if k > 0 then return x / k, y / k end
    return x, y
end

local function sameLand(a, b) return not (a.continent and b.continent and a.continent ~= b.continent) end

-- The walk to the arrow's stop as world points from him: the walking path's turns still ahead (ROUTE-20b), then the
-- stop; nil with no stop, or while Shortest Path leads (its line is on the minimap).
-- UI-59b (11-27: "these two separate different dotted lines are confusing"): whether Shortest Path runs a trip now
-- (any: ours, or its own to a pin), and so draws its own line; read twice a second at most.
MT.SPF_EVERY = 0.5
function MT.spfLine()
    local t = G.clock()
    if MT.spfAt and t - MT.spfAt < MT.SPF_EVERY then return MT.spfOn end
    MT.spfAt = t
    local R = NS.Route
    local api = R and R.api and R.api()
    local ok, j = false, nil
    if api and type(api.Journey) == 'function' then ok, j = pcall(api.Journey) end
    MT.spfOn = (ok and type(j) == 'table' and type(j.legs) == 'table' and #j.legs > 0) or false
    return MT.spfOn
end
function MT.path(here)
    if MT.spfLine() then return nil end                                       -- UI-59b: its line, not two
    local A = NS.Arrow
    local sh = A and A.shown
    if not (sh and sh.point) then return nil end
    local g = sh.guide
    if g and not g.straight then return nil end
    local dest = sh.dest or sh.point
    dest = A.locate and A.locate(dest) or dest
    if not (dest and dest.wx and sameLand(here, dest)) then return nil end
    local pts = {here}
    local R = NS.Route
    local hs = sh.hop and R and R.hopState and R.hopState()
    if hs and hs.points then
        for k = hs.i or 1, #hs.points do pts[#pts + 1] = hs.points[k] end
    end
    pts[#pts + 1] = dest
    return pts
end

-- Dots every MT.STEP yd along the walk, the first half a step from him.
function MT.dots(pts)
    local out, carry = {}, MT.STEP / 2
    for k = 1, #pts - 1 do
        local a, b = pts[k], pts[k + 1]
        if a.wx and b.wx and sameLand(a, b) then
            local dx, dy = b.wx - a.wx, b.wy - a.wy
            local len = math.sqrt(dx * dx + dy * dy)
            local t = carry
            while t < len and #out < MT.DOTS do
                out[#out + 1] = {wx = a.wx + dx * t / len, wy = a.wy + dy * t / len}
                t = t + MT.STEP
            end
            carry = t - len
        end
        if #out >= MT.DOTS then break end
    end
    return out
end

function MT.hide()
    for _, d in ipairs(W.dots) do d:Hide() end
    for _, s in ipairs(W.stops) do s:Hide() end
    MT.drawn, MT.sig = nil, nil
end

function MT.draw()
    if not MT.on() or (NS.Hud and NS.Hud.on) or G.call('IsInInstance') then return MT.hide() end
    local here = NS.Pos and NS.Pos.read()
    local v = here and here.wx and MT.view()
    if not (v and layer()) then return MT.hide() end
    local A = NS.Arrow
    local sh = A and A.shown or {}
    local R = NS.Route
    local hs = R and R.hopState and R.hopState() or {}
    local sig = string.format('%.1f|%.1f|%s|%s|%s|%s|%s|%s|%s', here.wx, here.wy, tostring(v.c), tostring(v.ppy),
        tostring(v.w), tostring(sh), tostring(NS.errands), tostring(hs.points), tostring(hs.i))
    if sig == MT.sig then return end
    MT.sig = sig
    local drawn = {dots = 0, stops = {}}
    local n = 0
    local pts = MT.path(here)
    if pts then
        for i, d in ipairs(MT.dots(pts)) do
            local x, y = MT.offset(v, here, d)
            if MT.inside(v, x, y, MT.DOT) then
                n = n + 1
                local t = dotAt(n)
                t:ClearAllPoints()
                t:SetPoint('CENTER', W.frame, 'BOTTOMLEFT', v.w / 2 + x, v.h / 2 + y)
                t:SetVertexColor(MT.GOLD[1], MT.GOLD[2], MT.GOLD[3], 0.95 - 0.45 * (i / MT.DOTS))
                t:Show()
            end
        end
    end
    for i = n + 1, #W.dots do W.dots[i]:Hide() end
    drawn.dots = n
    -- the next stops, numbered; the arrow's own rides the rim when out of reach
    local MR = NS.MapRoute
    local list = MR and MR.stops and MR.stops() or {}
    local m = 0
    for i, s in ipairs(list) do
        if i > MT.STOPS then break end
        local p = A and A.locate and A.locate(s.place) or s.place
        if p and p.wx and sameLand(here, p) then
            local x, y = MT.offset(v, here, p)
            local inside = MT.inside(v, x, y, MT.DISC / 2)
            local lead = (sh.row ~= nil and s.row == sh.row) or (sh.row == nil and i == 1)
            if inside or lead then
                local ux, uy = x, y
                if not inside then x, y = MT.rim(v, x, y, MT.DISC / 2 + 1) end
                m = m + 1
                local b = stopAt(m)
                local c = kindColor(s.row)
                b.ring:SetVertexColor(c[1], c[2], c[3], 1)
                b.num:SetText(tostring(s.num or i))
                b.num:SetTextColor(c[1], c[2], c[3], 1)
                b:ClearAllPoints()
                b:SetPoint('CENTER', W.frame, 'BOTTOMLEFT', v.w / 2 + x, v.h / 2 + y)
                if inside then
                    b.tip:Hide()
                else
                    local angle = math.atan2(uy, ux)
                    if b.tip.SetRotation then b.tip:SetRotation(angle) end
                    b.tip:ClearAllPoints()
                    b.tip:SetPoint('CENTER', b, 'CENTER', math.cos(angle) * 10, math.sin(angle) * 10)
                    b.tip:SetVertexColor(c[1], c[2], c[3], 1)
                    b.tip:Show()
                end
                b:Show()
                drawn.stops[m] = {num = s.num or i, title = s.title, rim = not inside}
            end
        end
    end
    for i = m + 1, #W.stops do W.stops[i]:Hide() end
    MT.drawn = drawn
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function()
    if W.driver then return end
    local f = CreateFrame('Frame')
    local acc = 0
    f:SetScript('OnUpdate', function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc < MT.EVERY then return end
        acc = 0
        local O = NS.Readouts
        if O and O.measure then pcall(O.measure, 'minimap trail', MT.draw) else pcall(MT.draw) end
    end)
    W.driver = f
end)
