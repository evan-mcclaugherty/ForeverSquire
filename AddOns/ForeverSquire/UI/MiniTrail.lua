-- ForeverSquire UI: the Minimap trail (squire/spec/travel.md; ArthasForever2's UI/MiniTrail.lua, RULES.md UI-59).
-- 11-25, D: "if HUD is disable then yes do D, when hud is open do not show (or at least have a button to turn it off or
-- on)". Gold dots every 10 yd along the walk to the stop the way leads to, and the next stops as numbered dots in their
-- task's colour (UI-57's numbers, ROUTE-20's colours); the leading stop, out of the minimap's reach, rides its rim
-- pointing the way. While the HUD shows (the HUD is the minimap itself, moved), only its dots and only under the HUD's
-- Route line switch (UI-59c, 12-08; was: never on the HUD), and no dots while Shortest Path
-- runs a trip of ours (its own line is on the minimap, UI-59b). It draws when he moves, turns or looks around, when the
-- list changes and when the minimap zooms: nothing runs while he stands still.
local _, FS = ...
local MT = FS.module('Minimap trail', {
    job = 'Gold dots on the minimap to the next stop, and the next stops numbered.',
})
MT.STEP = 10                -- yd between two dots (ours)
MT.DOTS = 48                -- dots at most (ours)
MT.STOPS = 3                -- numbered stops at most (ours)
MT.DOT = 4                  -- px a dot (ours)
MT.DISC = 14                -- px a numbered stop (ours)
MT.GOLD = {1, 0.82, 0}

local ui = FS.game.ui
local game = FS.game
local W = {dots = {}, stops = {}}
local drawn, sig = nil, nil

local function on() return FS.setting('Wayfinding', 'trail') ~= false end
-- UI-59c (12-08, Thumpwell on a trip to Duskwood, the HUD's "Route line · ShortestPathForever" switch on: "with the option
-- checked to see the shortest path on my hud why don't i see it": our legs lead the trip, so Shortest Path draws no line
-- of its own, and the trail never drew on the HUD): while the HUD shows, the trail's dots are its route line, under that
-- switch (his 11-25 "or at least have a button to turn it off or on"); its numbered stops stay off there (the HUD marks
-- its own), and its dots stay inside the HUD's round rim.
MT.ROUTE = 'addon:ShortestPathForever:route'
local function hudShown() return FS.ask('HUD', 'shown') == true end
local function hudLine() return FS.ask('HUD', 'value', MT.ROUTE) == true end
local hudFor, hudV
local function hudView(v)
    if hudFor ~= v then hudFor, hudV = v, setmetatable({round = true}, {__index = v}) end
    return hudV
end

local function layer()
    local mm = ui.minimap()
    if not mm then return nil end
    if not W.frame then
        local f = ui.frame('ForeverSquireMiniTrail', mm)
        f:SetAllPoints(mm)
        if f.SetFrameLevel and mm.GetFrameLevel then f:SetFrameLevel((tonumber((mm:GetFrameLevel())) or 0) + 5) end
        f:EnableMouse(false)
        W.frame = f
    end
    return W.frame
end

local function dotAt(i)
    if W.dots[i] then return W.dots[i] end
    local d = ui.circle(W.frame, 'OVERLAY', MT.DOT)
    W.dots[i] = d
    return d
end

local function stopAt(i)
    if W.stops[i] then return W.stops[i] end
    local f = ui.frame(nil, W.frame)
    f:SetSize(MT.DISC, MT.DISC)
    f:EnableMouse(false)
    f.ring = ui.circle(f, 'BORDER', MT.DISC)
    f.core = ui.circle(f, 'ARTWORK', MT.DISC - 4, {0.05, 0.065, 0.085}, 1)
    f.num = ui.words(f, 9)
    f.num:SetPoint('CENTER', f, 'CENTER', 0, 0)
    f.tip = ui.picture(f, 'OVERLAY', 'chevron', 8, 11)                              -- on the rim: the way on
    f.tip:Hide()
    W.stops[i] = f
    return f
end

local function world(p)
    if p.wx then return p.continent, p.wx, p.wy end
    return game.toWorld(p.map, p.x, p.y)
end
-- A world point's offset from him on the minimap, in pixels (Q-MAP-05: wx is north, wy is west; a turning minimap
-- puts his facing up).
function MT.offset(v, here, wx, wy)
    local north, east = wx - here.wx, here.wy - wy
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

-- The next stops in the list's order, one a place: {row, place, num}.
function MT.stops()
    local out, seen = {}, {}
    for _, r in ipairs(FS.ask('Director', 'list') or {}) do
        local p = type(r.place) == 'table' and r.place.map and r.place.x and r.place.y and r.place or nil
        if p and not r.wait then
            -- a town's stop is one dot with the companion's number (Errands, CITY-08, CITY-12); else one a place, in order
            local key = r.stop and ('stop:' .. r.stop) or string.format('%s:%.2f:%.2f', tostring(p.map), p.x, p.y)
            if not seen[key] then
                seen[key] = true
                out[#out + 1] = {row = r, place = p, num = r.stop or (#out + 1)}
            end
        end
    end
    return out
end

function MT.hide()
    for _, d in ipairs(W.dots) do d:Hide() end
    for _, s in ipairs(W.stops) do s:Hide() end
    drawn, sig = nil, nil
end

-- Whether Shortest Path draws its own line now: a trip of ours its own guidance runs (not handed back in its town).
-- JOURNEY-09: on our legs the trail leads every leg.
local function spfLine()
    local t = FS.ask('Trips', 'trip')
    return t ~= nil and t.guided == true
end

function MT.draw()
    local hud = hudShown()
    if not on() or (hud and not hudLine()) or game.inInstance() then return MT.hide() end           -- UI-59c
    local here = game.position()
    local v = here and here.wx and ui.minimapView(hud)
    if v and hud then v = hudView(v) end
    if not (v and layer()) then return MT.hide() end
    local lead = FS.ask('Director', 'leading')
    local lp = lead and type(lead.place) == 'table' and lead.place.map and lead.place or nil
    local way = lead and FS.ask('Trips', 'way')                                         -- JOURNEY-09: the leg under way
    if way and way.place and way.place.map and (way.id == lead.id or lead.owner == 'Trips') then lp = way.place end
    local stops = MT.stops()
    local ids = {}
    for _, s in ipairs(stops) do ids[#ids + 1] = s.row.id end
    local key = string.format('%.1f|%.1f|%s|%s|%s|%s|%s|%s|%s|%s', here.wx, here.wy, tostring(v.c), tostring(v.ppy),
        tostring(v.w), tostring(lead and lead.id), table.concat(ids, ','), tostring(spfLine()), tostring(hud),
        lp and string.format('%s:%.2f:%.2f', tostring(lp.map), lp.x or 0, lp.y or 0) or '-')
    if key == sig then return end
    sig = key
    local out = {dots = 0, stops = {}}
    -- UI-63: their size, his setting
    local k = (FS.setting('Wayfinding', 'trailSize') or 100) / 100
    local dot, disc = math.max(2, math.floor(MT.DOT * k + 0.5)), math.max(6, math.floor(MT.DISC * k + 0.5))
    -- the dots: at the leading stop, the first half a step from him; ROUTE-26: a walk's bends one after another, round
    -- the mountains (Trips' way), else straight
    local n = 0
    if lp and not spfLine() then
        local pts = {lp}
        if lp == (way and way.place) and type(way.bends) == 'table' then
            for _, p in ipairs(way.bends) do pts[#pts + 1] = p end
        end
        local ax, ay, t, out = here.wx, here.wy, MT.STEP / 2, false
        for _, p in ipairs(pts) do
            local c, wx, wy = world(p)
            if not (wx and c == here.continent) or out or n >= MT.DOTS then break end
            local dx, dy = wx - ax, wy - ay
            local len = math.sqrt(dx * dx + dy * dy)
            while t < len and n < MT.DOTS do
                local x, y = MT.offset(v, here, ax + dx * t / len, ay + dy * t / len)
                if not MT.inside(v, x, y, dot) then out = true; break end
                n = n + 1
                local d = dotAt(n)
                d:SetSize(dot, dot)
                d:ClearAllPoints()
                d:SetPoint('CENTER', W.frame, 'BOTTOMLEFT', v.w / 2 + x, v.h / 2 + y)
                d:SetVertexColor(MT.GOLD[1], MT.GOLD[2], MT.GOLD[3], 0.95 - 0.45 * (n / MT.DOTS))
                d:Show()
                t = t + MT.STEP
            end
            t = t - len                                                   -- the next stretch goes on from here
            ax, ay = wx, wy
        end
    end
    for i = n + 1, #W.dots do W.dots[i]:Hide() end
    out.dots = n
    if hud then                                                                    -- UI-59c: the dots alone
        for i = 1, #W.stops do W.stops[i]:Hide() end
        out.hud = true
        drawn = out
        return
    end
    -- the next stops, numbered; the leading one rides the rim when out of reach
    local m = 0
    for i, s in ipairs(stops) do
        if i > MT.STOPS then break end
        local c, wx, wy = world(s.place)
        if wx and c == here.continent then
            local x, y = MT.offset(v, here, wx, wy)
            local inside = MT.inside(v, x, y, disc / 2)
            local leads = (lead ~= nil and s.row.id == lead.id) or (lead == nil and i == 1)
            if inside or leads then
                local ux, uy = x, y
                if not inside then x, y = MT.rim(v, x, y, disc / 2 + 1) end
                m = m + 1
                local b = stopAt(m)
                if b.size ~= disc then                                                        -- UI-63
                    b:SetSize(disc, disc)
                    b.ring:SetSize(disc, disc)
                    b.core:SetSize(disc - 4, disc - 4)
                    b.size = disc
                end
                local col = (FS.ask('Wayfinding', 'look', s.row) or {}).color or MT.GOLD
                b.ring:SetVertexColor(col[1], col[2], col[3], 1)
                b.num:SetText(tostring(s.num))
                b.num:SetTextColor(col[1], col[2], col[3], 1)
                b:ClearAllPoints()
                b:SetPoint('CENTER', W.frame, 'BOTTOMLEFT', v.w / 2 + x, v.h / 2 + y)
                if inside then
                    b.tip:Hide()
                else
                    local angle = math.atan2(uy, ux)
                    b.tip:SetRotation(angle)
                    b.tip:ClearAllPoints()
                    b.tip:SetPoint('CENTER', b, 'CENTER', math.cos(angle) * disc * 0.7, math.sin(angle) * disc * 0.7)
                    b.tip:SetVertexColor(col[1], col[2], col[3], 1)
                    b.tip:Show()
                end
                b:Show()
                out.stops[m] = {num = s.num, words = s.row.words, rim = not inside}
            end
        end
    end
    for i = m + 1, #W.stops do W.stops[i]:Hide() end
    drawn = out
end

FS.wayMotion(MT, function() MT.draw() end, function() return on() and (not hudShown() or hudLine()) end)
for _, e in ipairs({'Travel.moved', 'Travel.changed', 'Director.list', 'HUD.shown', 'HUD.applied', 'Trips.started', 'Trips.ended',
                    'Trips.handed', 'Trips.legs', 'MINIMAP_UPDATE_ZOOM', 'Core.ready'}) do
    MT:listen(e, function() MT.draw() end)
end
MT:listen('Core.settingChanged', function(name) if name == 'Wayfinding' then sig = nil; MT.draw() end end)
MT.def.off = function() MT.hide() end

MT:answer('debug', function() return drawn or {dots = 0, stops = {}} end)
