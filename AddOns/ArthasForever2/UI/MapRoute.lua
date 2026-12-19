-- MapRoute: the To do's stops drawn on the world map (RULES.md UI-57; 11-25: "we could even draw our route on the world
-- map?"; the look picked, C1: "C1"; "go ahead"). With the map open: each stop a numbered disc in its task's colour
-- (ROUTE-20), the arrow's stop filled, joined by a gold line from where he stands, each leg's minutes on it, a quest
-- objective's kill area a soft gold circle, and beside it the list: "Your loop · about N min", each stop's name and what
-- is done there. A stop's mouse-over shows its details; a click picks it (ROUTE-22). The map's own frames are never
-- hooked (ForeverCore's note: a script in the map's close path blocks the controller's interact action): its open state
-- is looked at a few times a second, and ours rides on its canvas.
local _, NS = ...
local G = NS.Game
local MR = {}
NS.MapRoute = MR

MR.EVERY = 0.25             -- seconds between two looks at the map (ours)
MR.MAX = 12                 -- stops drawn (ours)
MR.LIST = 8                 -- stops in the list beside it (ours)
MR.PIN = 22                 -- a stop's disc, in screen pixels (ours)
MR.AREA_NEAR = 250          -- yd round a stop whose spawns make its kill area (UI-56's)
MR.DETOUR = 1.25            -- a leg's walk against the straight line, for its minutes (ours)
local MASK = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'

local W = {pins = {}, lines = {}, chips = {}, areas = {}, list = {}}
MR.widgets = W

function MR.on()
    local s = NS.store and NS.store:get('settings', 'account')
    return not (type(s) == 'table' and s.noMapRoute)
end

local function canvasOf()
    local wm = rawget(_G, 'WorldMapFrame')
    if type(wm) ~= 'table' or not (wm.IsShown and wm:IsShown()) then return nil end
    local sc = wm.ScrollContainer
    local c = (sc and sc.Child) or (wm.GetCanvas and wm:GetCanvas()) or nil
    return c, wm
end
-- The canvas's zoom: our marks keep their screen size.
local function zoomOf(wm)
    local z = wm and wm.ScrollContainer and wm.ScrollContainer.GetCanvasScale and wm.ScrollContainer:GetCanvasScale()
    z = tonumber(z)
    return (z and z > 0) and z or 1
end

-- A place on the map shown (0..1 each way), or nil when it is not on it.
function MR.onMap(place, mapID)
    if not (place and mapID) then return nil end
    if place.map == mapID and place.x and place.y then return place.x, place.y end
    local A = NS.Arrow
    local p = A and A.locate and A.locate(place) or place
    if not (p and p.wx and p.wy) then return nil end
    local vec = CreateVector2D and CreateVector2D(p.wx, p.wy) or {x = p.wx, y = p.wy}
    local _, pos = G.call('C_Map.GetMapPosFromWorldPos', p.continent, vec, mapID)
    local x, y = pos and pos.x, pos and pos.y
    if pos and not x and pos.GetXY then x, y = pos:GetXY() end
    if not (x and y) or x < -0.05 or x > 1.05 or y < -0.05 or y > 1.05 then return nil end
    return x, y
end

-- The stops in the To do's order: places with work to do, one a place, the town's own numbers when it has them.
function MR.stops()
    local e = NS.errands
    local out, seen = {}, {}
    for _, r in ipairs(e and e.rows or {}) do
        local p = r.place
        if p and p.map and p.x and p.y and not r.grey then
            local key = tostring(r.stop or '') .. '|' .. string.format('%d:%.3f:%.3f', p.map, p.x, p.y)
            if not seen[key] then
                seen[key] = true
                out[#out + 1] = {row = r, place = p, title = tostring(r.placeName or r.title), task = tostring(r.title), n = r.n}
                if #out >= MR.MAX then break end
            end
        end
    end
    local seq = 0
    for _, s in ipairs(out) do
        seq = seq + 1
        s.num = s.n or seq
    end
    return out
end

-- A straight leg's minutes at a run, the walk a little longer (a few words).
function MR.minutes(a, b)
    local d = NS.Pos and NS.Pos.distance(a, b)
    if not d then return nil end
    local A = NS.Arrow
    local m = d * MR.DETOUR / ((A and A.YARDS_PER_SEC) or 7) / 60
    if m < 1 then return '<1 min' end
    return math.floor(m + 0.5) .. ' min'
end

local function words(parent, size, color)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size, 'OUTLINE')
    fs:SetJustifyH('CENTER')
    fs:SetWordWrap(false)
    if color then fs:SetTextColor(color[1], color[2], color[3], 1) end
    return fs
end
local function circle(parent, layer, c, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetTexture('Interface\\Buttons\\WHITE8X8')
    t:SetVertexColor(c[1], c[2], c[3], a or 1)
    local m = parent.CreateMaskTexture and parent:CreateMaskTexture()
    if m and m.SetTexture and t.AddMaskTexture then
        m:SetTexture(MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(t)
        t:AddMaskTexture(m)
    end
    return t
end

local function kindColor(row)
    local CP = NS.Compass
    local k = CP and CP.kind and CP.kind(row) or 'quest'
    return (CP and CP.KIND_COLOR and CP.KIND_COLOR[k]) or {1, 0.82, 0}
end

local function layerOn(canvas)
    if not W.layer then
        local f = CreateFrame('Frame', 'ArthasForever2MapRoute', canvas)
        W.layer = f
    end
    local f = W.layer
    if f.GetParent and f:GetParent() ~= canvas and f.SetParent then f:SetParent(canvas) end
    f:ClearAllPoints()
    f:SetAllPoints(canvas)
    if f.SetFrameLevel and canvas.GetFrameLevel then f:SetFrameLevel((canvas:GetFrameLevel() or 0) + 100) end
    f:Show()
    return f
end

local function pinAt(i)
    local b = W.pins[i]
    if b then return b end
    b = CreateFrame('Button', nil, W.layer)
    b.ring = circle(b, 'BORDER', {1, 0.82, 0})
    b.ring:SetAllPoints()
    b.core = circle(b, 'ARTWORK', {0.05, 0.065, 0.085}, 1)
    b.core:SetPoint('TOPLEFT', 2, -2)
    b.core:SetPoint('BOTTOMRIGHT', -2, 2)
    b.num = words(b, 11)
    b.num:SetPoint('CENTER', 0, 0)
    b:SetScript('OnEnter', function(self) MR.tip(self, self.stop) end)
    b:SetScript('OnLeave', function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
    b:SetScript('OnClick', function(self) MR.pick(self.stop) end)
    W.pins[i] = b
    return b
end
local function lineAt(i)
    local l = W.lines[i]
    if l then return l end
    local under = W.layer.CreateLine and W.layer:CreateLine(nil, 'ARTWORK', nil, 1) or nil
    local top = W.layer.CreateLine and W.layer:CreateLine(nil, 'ARTWORK', nil, 2) or nil
    l = {under = under, top = top}
    W.lines[i] = l
    return l
end
local function chipAt(i)
    local c = W.chips[i]
    if c then return c end
    local f = CreateFrame('Frame', nil, W.layer)
    local bg = f:CreateTexture(nil, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.065, 0.085, 0.82)
    f.text = words(f, 10, {0.95, 0.96, 0.97})
    f.text:SetPoint('CENTER')
    W.chips[i] = f
    return f
end
local function areaAt(i)
    local a = W.areas[i]
    if a then return a end
    a = circle(W.layer, 'BACKGROUND', {1, 0.82, 0}, 0.16)
    W.areas[i] = a
    return a
end

-- The kill area of a quest objective's stop on the map shown: its centre and radius (map units), or nil.
function MR.area(stop, mapID)
    local r = stop.row
    local alts = r and tostring(r.kind or ''):find('quest') and stop.place.alts
    if not (type(alts) == 'table' and #alts > 1) then return nil end
    local cx, cy = MR.onMap(stop.place, mapID)
    if not cx then return nil end
    local A = NS.Arrow
    local centre = A.locate(stop.place)
    local rad = 0
    for _, a in ipairs(alts) do
        local d = NS.Pos.distance(centre, A.locate(a))
        if d and d <= MR.AREA_NEAR then
            local x, y = MR.onMap(a, mapID)
            if x then rad = math.max(rad, math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)) end
        end
    end
    if rad <= 0 then return nil end
    return cx, cy, rad * 1.15
end

-- 11-27 debug ("map route failed: MapRoute.lua:204: attempt to index local 'w'"): a stop off the map shown makes no disc
-- at its number, so a list may have gaps; a gap is passed over.
local function hideFrom(list, n, field)
    for i = n, #list do
        local w = list[i]
        if w == nil then
        elseif field then
            for _, k in ipairs(field) do if w[k] then w[k]:Hide() end end
        elseif w.Hide then w:Hide() end
    end
end
MR.hideFrom = hideFrom

function MR.draw()
    local canvas, wm = canvasOf()
    if not (canvas and MR.on()) then
        if W.layer then W.layer:Hide() end
        if W.panel then W.panel:Hide() end
        MR.drawn, MR.sig = nil, nil
        return
    end
    local mapID = wm.GetMapID and wm:GetMapID()
    local layer = layerOn(canvas)
    local cw, ch = tonumber(canvas:GetWidth()) or 0, tonumber(canvas:GetHeight()) or 0
    if cw <= 0 or ch <= 0 then return end
    local z = zoomOf(wm)
    local stops = MR.stops()
    local A = NS.Arrow
    local lead = A and A.state and A.state.row
    -- where he stands, for the first leg
    local hx, hy
    local v = G.call('C_Map.GetPlayerMapPosition', mapID, 'player')
    if v then hx, hy = v.x, v.y; if not hx and v.GetXY then hx, hy = v:GetXY() end end
    -- drawn again only when something it shows changed (the map, its zoom, the stops, the lead, where he stands)
    local ids = {}
    for _, s in ipairs(stops) do ids[#ids + 1] = tostring(s.row.id) end
    local sig = table.concat({tostring(mapID), string.format('%.3f', z), tostring(cw), tostring(ch), tostring(lead and lead.id),
        table.concat(ids, ','), hx and string.format('%.3f:%.3f', hx, hy) or '-'}, '|')
    if sig == MR.sig and MR.drawn then return end
    MR.sig = sig
    local drawn = {stops = {}, legs = 0, areas = 0, map = mapID}
    local here = NS.Pos and NS.Pos.read() or {}
    local prevX, prevY, prevP = hx, hy, here
    local nl, nc, na = 0, 0, 0
    for i, s in ipairs(stops) do
        local x, y = MR.onMap(s.place, mapID)
        if x then
            local c = kindColor(s.row)
            -- the kill area under it
            local ax, ay, rad = MR.area(s, mapID)
            if ax then
                na = na + 1
                local a = areaAt(na)
                local px = rad * math.min(cw, ch)
                a:ClearAllPoints()
                a:SetSize(px * 2, px * 2)
                a:SetPoint('CENTER', layer, 'TOPLEFT', ax * cw, -ay * ch)
                a:Show()
            end
            -- the leg to it
            if prevX then
                nl = nl + 1
                local l = lineAt(nl)
                local bright = (nl == 1)
                for k, part in ipairs({l.under, l.top}) do
                    if part then
                        part:SetStartPoint('TOPLEFT', layer, prevX * cw, -prevY * ch)
                        part:SetEndPoint('TOPLEFT', layer, x * cw, -y * ch)
                        if part.SetThickness then part:SetThickness((k == 1 and 7 or 3.5) / z) end
                        if k == 1 then part:SetColorTexture(0.16, 0.13, 0.08, 0.55)
                        else part:SetColorTexture(1, 0.82, 0, bright and 1 or 0.6) end
                        part:Show()
                    end
                end
                local mins = MR.minutes(prevP, A.locate(s.place))
                if mins then
                    nc = nc + 1
                    local chip = chipAt(nc)
                    chip.text:SetText(mins)
                    chip:SetSize(((chip.text.GetStringWidth and tonumber((chip.text:GetStringWidth()))) or 30) + 10, 16)
                    chip:SetScale(1 / z)
                    chip:ClearAllPoints()
                    chip:SetPoint('CENTER', layer, 'TOPLEFT', (prevX + x) / 2 * cw * z, -(prevY + y) / 2 * ch * z)
                    chip:Show()
                end
            end
            prevX, prevY, prevP = x, y, A.locate(s.place)
            -- its disc
            local b = pinAt(i)
            b.stop = s
            b:SetSize(MR.PIN, MR.PIN)
            b:SetScale(1 / z)
            b:ClearAllPoints()
            b:SetPoint('CENTER', layer, 'TOPLEFT', x * cw * z, -y * ch * z)
            b.ring:SetVertexColor(c[1], c[2], c[3], 1)
            local isLead = lead and lead.id == s.row.id
            if isLead then
                b.core:SetVertexColor(c[1], c[2], c[3], 1)
                b.num:SetTextColor(0.05, 0.065, 0.085, 1)
            else
                b.core:SetVertexColor(0.05, 0.065, 0.085, 1)
                b.num:SetTextColor(c[1], c[2], c[3], 1)
            end
            b.num:SetText(tostring(s.num))
            b:Show()
            drawn.stops[#drawn.stops + 1] = {num = s.num, title = s.title, task = s.task, x = x, y = y, lead = isLead or nil}
        elseif W.pins[i] then
            W.pins[i]:Hide()
        end
    end
    hideFrom(W.pins, #stops + 1)
    hideFrom(W.lines, nl + 1, {'under', 'top'})
    hideFrom(W.chips, nc + 1)
    hideFrom(W.areas, na + 1)
    drawn.legs, drawn.areas = nl, na
    MR.drawn = drawn
    MR.drawList(wm, stops)
end

-- The list beside it, in the map's top left: the loop's minutes, the experience an hour, each stop.
function MR.drawList(wm, stops)
    if not W.panel then
        local p = CreateFrame('Frame', 'ArthasForever2MapRouteList', wm)
        if p.SetFrameStrata then p:SetFrameStrata('HIGH') end
        local bg = p:CreateTexture(nil, 'BACKGROUND')
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.065, 0.085, 0.86)
        p.head = words(p, 12, {1, 0.82, 0})
        p.head:SetJustifyH('LEFT')
        p.head:SetPoint('TOPLEFT', 8, -6)
        p.sub = words(p, 10, {0.8, 0.83, 0.88})
        p.sub:SetJustifyH('LEFT')
        p.sub:SetPoint('TOPLEFT', 8, -22)
        W.panel = p
    end
    local p = W.panel
    local anchor = wm.ScrollContainer or wm
    p:ClearAllPoints()
    p:SetPoint('TOPLEFT', anchor, 'TOPLEFT', 8, -8)
    local route = NS.store and NS.store:get('questRoute', G.charKey())
    local mins = type(route) == 'table' and type(route.loop) == 'table' and route.loop.mins or nil
    local quest = false
    for _, s in ipairs(stops) do if tostring(s.row.kind or ''):find('^quest') then quest = true end end
    local e = NS.errands
    local tg = e and e.together                                                            -- QUEST-13n
    p.head:SetText(tg and ('Adventure with ' .. tostring(tg.name) .. ' · ' .. tostring(tg.adventure and tg.adventure.name or ''))
        or ((e and e.inTown) and 'Your walk here' or (quest and 'Your loop' or 'Your stops')))
    local x = NS.Companion and NS.Companion.xpInfo and NS.Companion.xpInfo()
    local bits = {}
    if mins and quest then bits[#bits + 1] = 'about ' .. mins .. ' min' end
    if x and x.rate then bits[#bits + 1] = tostring(x.rate) .. ' XP an hour' end
    p.sub:SetText(table.concat(bits, ' · '))
    local n = math.min(#stops, MR.LIST)
    for i = 1, n do
        local s = stops[i]
        local ln = W.list[i]
        if not ln then
            local b = CreateFrame('Button', nil, p)
            b:SetSize(232, 28)
            b.num = words(b, 11, {1, 0.82, 0})
            b.num:SetPoint('LEFT', 4, 0)
            b.title = words(b, 11, {1, 1, 1})
            b.title:SetJustifyH('LEFT')
            b.title:SetPoint('TOPLEFT', 24, -2)
            b.title:SetPoint('RIGHT', -4, 0)
            b.task = words(b, 10, {0.66, 0.70, 0.76})
            b.task:SetJustifyH('LEFT')
            b.task:SetPoint('TOPLEFT', 24, -15)
            b.task:SetPoint('RIGHT', -4, 0)
            b:SetScript('OnClick', function(self) MR.pick(self.stop) end)
            b:SetScript('OnEnter', function(self) MR.tip(self, self.stop) end)
            b:SetScript('OnLeave', function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
            ln = b
            W.list[i] = b
        end
        ln.stop = s
        local c = kindColor(s.row)
        ln.num:SetTextColor(c[1], c[2], c[3], 1)
        ln.num:SetText(tostring(s.num))
        ln.title:SetText(s.title)
        ln.task:SetText(s.task ~= s.title and s.task or '')
        ln:ClearAllPoints()
        ln:SetPoint('TOPLEFT', p, 'TOPLEFT', 4, -38 - (i - 1) * 28)
        ln:Show()
    end
    for i = n + 1, #W.list do W.list[i]:Hide() end
    p:SetSize(240, 44 + n * 28)
    if n > 0 then p:Show() else p:Hide() end
end

-- A stop's details under the mouse.
function MR.tip(owner, s)
    local tip = GameTooltip
    if not (tip and s) then return end
    tip:SetOwner(owner, 'ANCHOR_RIGHT')
    local c = kindColor(s.row)
    tip:AddLine(tostring(s.num) .. ' · ' .. s.title, c[1], c[2], c[3])
    if s.task ~= s.title then tip:AddLine(s.task, 1, 1, 1, true) end
    local A = NS.Arrow
    local mins = A and MR.minutes(NS.Pos.read(), A.locate(s.place))
    if mins then tip:AddLine(mins .. ' from here', 0.8, 0.83, 0.88) end
    tip:AddLine('Click to go there', 0.36, 0.70, 1)
    tip:Show()
end
-- A click on a stop: his pick (ROUTE-22), as a click on its row.
function MR.pick(s)
    if not (s and s.row and NS.Companion and NS.Companion.click) then return end
    pcall(NS.Companion.click, s.row, 'LeftButton')
    pcall(MR.draw)
end

function MR.start()
    if MR.ticker or not (C_Timer and C_Timer.NewTicker) then return end
    MR.ticker = C_Timer.NewTicker(MR.EVERY, function()
        local ok, err = pcall(MR.draw)
        if not ok and not MR.errSaid then MR.errSaid = true; G.say('map route failed: ' .. tostring(err)) end
    end)
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function() pcall(MR.start) end)
