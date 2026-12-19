-- ForeverSquire UI: the Map route (squire/spec/travel.md; ArthasForever2's UI/MapRoute.lua, RULES.md UI-57, ROUTE-22).
-- 11-25: "we could even draw our route on the world map?"; the look picked, C1. With the world map open: each stop of
-- the To do a numbered disc in its task's colour (ROUTE-20), the stop the way leads to filled, joined by a gold line
-- from where he stands, each leg's minutes on it; beside it the list: "Your stops", each stop's number, place and what is
-- done there. A stop's mouse-over shows its details; a click picks it, as a click on its row (ROUTE-22). The map's own
-- frames are never hooked (ForeverCore's note: a script in the map's close path blocks the controller's interact
-- action): ours is a child of its canvas, so it shows with the map, and looks again a few times a second only while it
-- shows (its OnUpdate is set when it shows and taken off when it hides).
local _, FS = ...
local MR = FS.module('Map route', {
    job = 'Your stops on the world map: numbered discs in their colours, the legs and their minutes.',
})
MR.EVERY = 0.25             -- seconds between two looks while the map shows (ours)
MR.MAX = 12                 -- stops drawn (ours)
MR.LIST = 8                 -- stops in the list beside it (ours)
MR.PIN = 22                 -- a stop's disc, in screen pixels (ours)
MR.DETOUR = 1.25            -- a leg's walk against the straight line (ROUTE-06c)

local ui = FS.game.ui
local game = FS.game
local W = {pins = {}, lines = {}, chips = {}, list = {}}
local drawn, sig = nil, nil
local GOLD = {1, 0.82, 0}

-- UI-57a (12-02: "can you get rid of the map steps i don't like them"): off unless he turns it on in Settings
local function on() return FS.setting('Wayfinding', 'mapRoute') == true end

-- The stops in the To do's order, one a place: {row, place, num, title, task}.
function MR.stops()
    local out, seen = {}, {}
    for _, r in ipairs(FS.ask('Director', 'list') or {}) do
        local p = type(r.place) == 'table' and r.place.map and r.place.x and r.place.y and r.place or nil
        if p and not r.wait then
            -- a town's stop is one disc with the companion's number (Errands, CITY-08, CITY-12); else one a place, in order
            local key = r.stop and ('stop:' .. r.stop) or string.format('%s:%.2f:%.2f', tostring(p.map), p.x, p.y)
            if not seen[key] then
                seen[key] = true
                out[#out + 1] = {row = r, place = p, num = r.stop or (#out + 1), title = tostring(p.name or r.words), task = tostring(r.words)}
                if #out >= MR.MAX then break end
            end
        end
    end
    return out
end

local function world(p)
    if not p then return nil end
    if p.wx then return p.continent, p.wx, p.wy end
    return game.toWorld(p.map, p.x, p.y)
end
-- A straight leg's minutes at a run, the walk a little longer (a few words).
function MR.minutes(a, b)
    local c1, x1, y1 = world(a)
    local c2, x2, y2 = world(b)
    if not (x1 and x2) or c1 ~= c2 then return nil end
    local d = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    local m = d * MR.DETOUR / (FS.setting('Travel', 'runYards') or 7) / 60
    if m < 1 then return '<1 min' end
    return math.floor(m + 0.5) .. ' min'
end

local function pinAt(i)
    local b = W.pins[i]
    if b then return b end
    b = ui.button(W.layer)
    b.ring = ui.circle(b, 'BORDER', nil, GOLD)
    b.ring:SetAllPoints()
    b.core = ui.circle(b, 'ARTWORK', nil, {0.05, 0.065, 0.085}, 1)
    b.core:SetPoint('TOPLEFT', b, 'TOPLEFT', 2, -2)
    b.core:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', -2, 2)
    b.num = ui.words(b, 11)
    b.num:SetPoint('CENTER', b, 'CENTER', 0, 0)
    b:SetScript('OnEnter', function(self) MR.tip(self, self.stop) end)
    b:SetScript('OnLeave', function() ui.hideTooltip() end)
    b:SetScript('OnClick', function(self) MR.pick(self.stop) end)
    W.pins[i] = b
    return b
end
local function lineAt(i)
    local l = W.lines[i]
    if l then return l end
    l = {under = ui.line(W.layer, 1), top = ui.line(W.layer, 2)}
    W.lines[i] = l
    return l
end
local function chipAt(i)
    local c = W.chips[i]
    if c then return c end
    c = ui.frame(nil, W.layer)
    local bg = ui.texture(c, 'BACKGROUND')
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.065, 0.085, 0.82)
    c.text = ui.words(c, 10, {0.95, 0.96, 0.97})
    c.text:SetPoint('CENTER', c, 'CENTER', 0, 0)
    W.chips[i] = c
    return c
end
local function hideFrom(list, n, parts)
    for i = n, #list do
        local w = list[i]
        if w and parts then
            for _, k in ipairs(parts) do if w[k] then w[k]:Hide() end end
        elseif w then
            w:Hide()
        end
    end
end

function MR.draw()
    if not (W.layer and on() and game.mapShown()) then
        if W.layer then hideFrom(W.pins, 1); hideFrom(W.lines, 1, {'under', 'top'}); hideFrom(W.chips, 1) end
        if W.panel then W.panel:Hide() end
        drawn, sig = nil, nil
        return
    end
    local mapID = game.mapShownId()
    local cw, ch = tonumber((W.canvas:GetWidth())) or 0, tonumber((W.canvas:GetHeight())) or 0
    if not mapID or cw <= 0 or ch <= 0 then return end
    local z = game.mapZoom()
    local stops = MR.stops()
    local lead = FS.ask('Director', 'leading')
    local hx, hy = game.mapHere(mapID)
    local ids = {}
    for _, s in ipairs(stops) do ids[#ids + 1] = tostring(s.row.id) end
    local key = table.concat({tostring(mapID), string.format('%.3f', z), tostring(cw), tostring(ch), tostring(lead and lead.id),
        table.concat(ids, ','), hx and string.format('%.3f:%.3f', hx, hy) or '-'}, '|')
    if key == sig and drawn then return end
    sig = key
    local out = {stops = {}, legs = 0, map = mapID}
    local here = game.position()
    local prevX, prevY, prevP = hx, hy, here
    local nl, nc = 0, 0
    for i, s in ipairs(stops) do
        local x, y = game.mapSpot(s.place, mapID)
        if x then
            local look = FS.ask('Wayfinding', 'look', s.row) or {}
            local c = look.color or GOLD
            if prevX then                                                              -- the leg to it
                nl = nl + 1
                local l = lineAt(nl)
                for k, part in ipairs({l.under, l.top}) do
                    if part then
                        part:SetStartPoint('TOPLEFT', W.layer, prevX * cw, -prevY * ch)
                        part:SetEndPoint('TOPLEFT', W.layer, x * cw, -y * ch)
                        if part.SetThickness then part:SetThickness((k == 1 and 7 or 3.5) / z) end
                        if k == 1 then part:SetColorTexture(0.16, 0.13, 0.08, 0.55)
                        else part:SetColorTexture(1, 0.82, 0, nl == 1 and 1 or 0.6) end
                        part:Show()
                    end
                end
                local mins = prevP and MR.minutes(prevP, s.place)
                if mins then
                    nc = nc + 1
                    local chip = chipAt(nc)
                    chip.text:SetText(mins)
                    chip:SetSize((tonumber((chip.text:GetStringWidth())) or 30) + 10, 16)
                    chip:SetScale(1 / z)
                    chip:ClearAllPoints()
                    chip:SetPoint('CENTER', W.layer, 'TOPLEFT', (prevX + x) / 2 * cw * z, -(prevY + y) / 2 * ch * z)
                    chip:Show()
                end
            end
            prevX, prevY, prevP = x, y, s.place
            local b = pinAt(i)                                                          -- its disc
            b.stop = s
            b:SetSize(MR.PIN, MR.PIN)
            b:SetScale(1 / z)
            b:ClearAllPoints()
            b:SetPoint('CENTER', W.layer, 'TOPLEFT', x * cw * z, -y * ch * z)
            b.ring:SetVertexColor(c[1], c[2], c[3], 1)
            local isLead = lead ~= nil and lead.id == s.row.id
            if isLead then
                b.core:SetVertexColor(c[1], c[2], c[3], 1)
                b.num:SetTextColor(0.05, 0.065, 0.085, 1)
            else
                b.core:SetVertexColor(0.05, 0.065, 0.085, 1)
                b.num:SetTextColor(c[1], c[2], c[3], 1)
            end
            b.num:SetText(tostring(s.num))
            b:Show()
            out.stops[#out.stops + 1] = {num = s.num, title = s.title, task = s.task, x = x, y = y, lead = isLead or nil}
        elseif W.pins[i] then
            W.pins[i]:Hide()
        end
    end
    hideFrom(W.pins, #stops + 1)
    hideFrom(W.lines, nl + 1, {'under', 'top'})
    hideFrom(W.chips, nc + 1)
    out.legs = nl
    drawn = out
    MR.drawList(stops)
end

-- The list beside it, in the map's top left: each stop's number, place and what is done there.
function MR.drawList(stops)
    if not W.panel then
        local p = ui.frame('ForeverSquireMapRouteList', W.map)
        if p.SetFrameStrata then p:SetFrameStrata('HIGH') end
        local bg = ui.texture(p, 'BACKGROUND')
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.065, 0.085, 0.86)
        p.head = ui.words(p, 12, GOLD, 'LEFT')
        p.head:SetPoint('TOPLEFT', p, 'TOPLEFT', 8, -6)
        W.panel = p
    end
    local p = W.panel
    p:ClearAllPoints()
    p:SetPoint('TOPLEFT', W.map.ScrollContainer or W.map, 'TOPLEFT', 8, -8)
    p.head:SetText(FS.ask('Travel', 'inTown') and 'Your walk here' or 'Your stops')
    local n = math.min(#stops, MR.LIST)
    for i = 1, n do
        local s = stops[i]
        local ln = W.list[i]
        if not ln then
            ln = ui.button(p)
            ln:SetSize(232, 28)
            ln.num = ui.words(ln, 11, GOLD)
            ln.num:SetPoint('LEFT', ln, 'LEFT', 4, 0)
            ln.title = ui.words(ln, 11, {1, 1, 1}, 'LEFT')
            ln.title:SetPoint('TOPLEFT', ln, 'TOPLEFT', 24, -2)
            ln.title:SetWidth(204)
            ln.task = ui.words(ln, 10, {0.66, 0.70, 0.76}, 'LEFT')
            ln.task:SetPoint('TOPLEFT', ln, 'TOPLEFT', 24, -15)
            ln.task:SetWidth(204)
            ln:SetScript('OnClick', function(self) MR.pick(self.stop) end)
            ln:SetScript('OnEnter', function(self) MR.tip(self, self.stop) end)
            ln:SetScript('OnLeave', function() ui.hideTooltip() end)
            W.list[i] = ln
        end
        ln.stop = s
        local c = (FS.ask('Wayfinding', 'look', s.row) or {}).color or GOLD
        ln.num:SetTextColor(c[1], c[2], c[3], 1)
        ln.num:SetText(tostring(s.num))
        ln.title:SetText(s.title)
        ln.task:SetText(s.task ~= s.title and s.task or '')
        ln:ClearAllPoints()
        ln:SetPoint('TOPLEFT', p, 'TOPLEFT', 4, -24 - (i - 1) * 28)
        ln:Show()
    end
    for i = n + 1, #W.list do W.list[i]:Hide() end
    p:SetSize(240, 30 + n * 28)
    if n > 0 then p:Show() else p:Hide() end
end

-- A stop's details under the mouse.
function MR.tip(owner, s)
    if not s then return end
    local lines = {}
    if s.task ~= s.title then lines[#lines + 1] = s.task end
    local m = MR.minutes(game.position(), s.place)
    if m then lines[#lines + 1] = m .. ' from here' end
    if s.row.why then lines[#lines + 1] = s.row.why end
    lines[#lines + 1] = 'Click to go there'
    ui.tooltip(owner, tostring(s.num) .. ' · ' .. s.title, lines)
end
-- A click on a stop: his pick (ROUTE-22), as a click on its row.
function MR.pick(s)
    if not (s and s.row) then return end
    MR:announce('pick', s.row.id)
    sig = nil
    MR.draw()
end

-- Ours on the map's canvas: shown with it; its look a few times a second only while the map shows.
local function build()
    if W.layer then return true end
    local canvas, wm = game.mapCanvas()
    if not canvas then return false end
    local f = ui.frame('ForeverSquireMapRoute', canvas)
    f:SetAllPoints(canvas)
    if f.SetFrameLevel and canvas.GetFrameLevel then f:SetFrameLevel((canvas:GetFrameLevel() or 0) + 100) end
    W.layer, W.canvas, W.map = f, canvas, wm
    local since = 0
    local function tick(_, elapsed)
        since = since + (elapsed or 0)
        if since < MR.EVERY then return end
        since = 0
        FS.guard(MR, 'map', MR.draw)
    end
    f:SetScript('OnShow', function(self)
        since = MR.EVERY
        self:SetScript('OnUpdate', tick)
        FS.guard(MR, 'map', function() sig = nil; MR.draw() end)
    end)
    f:SetScript('OnHide', function(self)
        self:SetScript('OnUpdate', nil)
        if W.panel then W.panel:Hide() end
    end)
    return true
end

MR:listen('Core.ready', build)
MR:listen('ADDON_LOADED', function(name) if name == 'Blizzard_WorldMap' then build() end end)
MR:listen('Director.list', function() sig = nil; MR.draw() end)
MR:listen('Core.settingChanged', function(name) if name == 'Wayfinding' then sig = nil; MR.draw() end end)
MR.def.off = function() if W.layer then W.layer:SetScript('OnUpdate', nil) end; drawn = nil end

MR:answer('debug', function() return drawn or {stops = {}, legs = 0} end)
