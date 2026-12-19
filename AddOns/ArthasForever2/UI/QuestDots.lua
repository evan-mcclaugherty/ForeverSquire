-- QuestDots: his quests' spots on the minimap and the HUD (RULES.md QUEST-06c). Each quest row of the To do (Rules/
-- Quest.lua) brings every spot of its open objective and its turn-in; those within the minimap's view show as small
-- markers: gold where a quest's mobs or objects are, green where a finished quest is turned in, the row the button does
-- brighter. With his quests un-watched (QUEST-18a) the game draws no quest areas on the minimap any more, so the
-- corner's minimap always shows these; the HUD shows them while its "Your quests" switch is on (on at first).
local _, NS = ...
local G = NS.Game
local Q = {}
NS.QuestDots = Q

Q.SIZE_MAP, Q.SIZE_HUD = 7, 11      -- px (ours)
Q.MAX = 40                          -- markers at most (ours)
Q.EVERY = 0.5                       -- seconds between looks at the rows (ours)
Q.GOLD = {0.95, 0.76, 0.31}
Q.GREEN = {0.36, 0.81, 0.54}
Q.pins, Q.list, Q.where = {}, {}, {}
-- QUEST-06c (11-27: "what if we just did an outline of the zone to quest in and on the edges indicated if we were inside
-- it or not? because the circle expands and shrinks as i move ... and its way to dark anyway"): the button's objective's
-- area as a dotted outline at its true size, green while he is inside, gold outside
Q.AREA_NEAR = 250                   -- yd round its nearest spot that make its area (MapRoute's, ours)
Q.AREA_PAD = 20                     -- yd round the outermost spot (ours)
Q.AREA_MIN = 25                     -- yd at least (ours)
Q.RIM_GAP = 9                       -- px between the outline's dots (ours)
Q.RIM_MAX = 90                      -- dots at most (ours)
Q.RIM_SIZE = 4                      -- px a dot (ours)
Q.IN = {0.36, 0.86, 0.48}           -- green: inside
Q.OUT = {0.98, 0.78, 0.25}          -- gold: outside
Q.rim, Q.areas = {}, {}

-- Shown on the HUD while its layer is on; on the corner's minimap always.
function Q.wanted(hud)
    if hud then return NS.Hud and NS.Hud.layerOn and NS.Hud.layerOn('questObj') and true or false end
    return true
end

-- A map spot in world coordinates, kept (spots never move).
local function located(a)
    local k = tostring(a.map) .. ':' .. tostring(a.x) .. ':' .. tostring(a.y)
    local w = Q.where[k]
    if w == nil then
        local p = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate({map = a.map, x = a.x, y = a.y})
        w = (p and p.wx) and {wx = p.wx, wy = p.wy, continent = p.continent} or false
        Q.where[k] = w
    end
    return w or nil
end

-- QUEST-06c: an objective row's area: its spots within Q.AREA_NEAR of its nearest, their middle and how far they reach.
function Q.area(r, leadId)
    local st = r.steps and r.steps[1]
    local p = st and st.place
    if not (p and type(p.alts) == 'table' and #p.alts >= 2) then return nil end
    local c = located(p)
    if not c then return nil end
    local pts = {}
    for _, a in ipairs(p.alts) do
        local w = a.map and a.x and a.y and located(a)
        if w and w.continent == c.continent then
            local d = math.sqrt((w.wx - c.wx) ^ 2 + (w.wy - c.wy) ^ 2)
            if d <= Q.AREA_NEAR then pts[#pts + 1] = w end
        end
    end
    if #pts < 2 then return nil end
    local sx, sy = 0, 0
    for _, w in ipairs(pts) do sx, sy = sx + w.wx, sy + w.wy end
    local mx, my = sx / #pts, sy / #pts
    local reach = 0
    for _, w in ipairs(pts) do reach = math.max(reach, math.sqrt((w.wx - mx) ^ 2 + (w.wy - my) ^ 2)) end
    return {wx = mx, wy = my, continent = c.continent, yards = math.max(Q.AREA_MIN, reach + Q.AREA_PAD),
        lead = (leadId ~= nil and r.id == leadId) or nil}
end

-- The markers: every spot of each quest row (its open objective's, or its turn-in's), the button's row lead.
function Q.collect(rows, leadId)
    local out = {}
    Q.areas = {}
    for _, r in ipairs(rows or {}) do                                   -- QUEST-06c: the objectives' areas, the lead first
        if r.kind == 'quest-obj' and not r.grey then
            local a = Q.area(r, leadId)
            if a then table.insert(Q.areas, a.lead and 1 or #Q.areas + 1, a) end
        end
    end
    for _, r in ipairs(rows or {}) do
        if (r.kind == 'quest-obj' or r.kind == 'quest-turnin') and not r.grey then
            local st = r.steps and r.steps[1]
            local p = st and st.place
            local list = p and (type(p.alts) == 'table' and p.alts or {p}) or {}
            for _, a in ipairs(list) do
                if a.map and a.x and a.y then
                    local w = located(a)
                    if w then
                        out[#out + 1] = {wx = w.wx, wy = w.wy, continent = w.continent, turnin = r.kind == 'quest-turnin' or nil,
                            lead = (leadId ~= nil and r.id == leadId) or nil}
                    end
                end
            end
        end
    end
    return out
end

function Q.pin(i)
    local p = Q.pins[i]
    if p then return p end
    local mm = _G.Minimap
    local f = CreateFrame('Frame', nil, mm)
    if f.EnableMouse then f:EnableMouse(false) end
    if f.SetFrameLevel and mm and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 7) end
    local edge = f:CreateTexture(nil, 'BORDER')
    edge:SetPoint('TOPLEFT', f, 'TOPLEFT', -1, 1)
    edge:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', 1, -1)
    if edge.SetColorTexture then edge:SetColorTexture(0, 0, 0, 0.85) end
    local t = f:CreateTexture(nil, 'ARTWORK')
    t:SetAllPoints()
    p = {f = f, t = t}
    Q.pins[i] = p
    if NS.Spots and NS.Spots.ours then NS.Spots.ours[f] = true end      -- FARM-40a: never faded with the minimap's own
    return p
end
function Q.hideFrom(n)
    for i = n, #Q.pins do Q.pins[i].f:Hide() end
    if n <= 1 then Q.shown = 0; Q.hideRim(1) end
end
-- QUEST-06c: the outline's dots
function Q.rimDot(i)
    local d = Q.rim[i]
    if d then return d end
    local mm = _G.Minimap
    local f = CreateFrame('Frame', nil, mm)
    if f.EnableMouse then f:EnableMouse(false) end
    if f.SetFrameLevel and mm and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 6) end
    f:SetSize(Q.RIM_SIZE, Q.RIM_SIZE)
    local t = f:CreateTexture(nil, 'ARTWORK')
    t:SetAllPoints()
    if t.SetTexture then t:SetTexture('Interface\\Buttons\\WHITE8X8') end
    d = {f = f, t = t}
    Q.rim[i] = d
    if NS.Spots and NS.Spots.ours then NS.Spots.ours[f] = true end
    return d
end
function Q.hideRim(n)
    for i = n, #Q.rim do Q.rim[i].f:Hide() end
    Q.rimShown = n - 1
end
-- The area of the button's objective (else the first) as dots round its true size, those off the map left out; green
-- while he stands inside it. How many dots drawn.
function Q.drawOutline(v, here)
    local S = NS.Spots
    local a = Q.areas and Q.areas[1]
    Q.inside = nil
    if not a or (a.continent and here.continent and a.continent ~= here.continent) then Q.hideRim(1); return 0 end
    local cx, cy = S.offset(v, here, a)
    local r = a.yards * v.ppy
    local inside = math.sqrt((a.wx - here.wx) ^ 2 + (a.wy - here.wy) ^ 2) <= a.yards
    Q.inside = inside
    local c = inside and Q.IN or Q.OUT
    local count = math.max(12, math.min(Q.RIM_MAX, math.floor(2 * math.pi * r / Q.RIM_GAP)))
    local edge = v.w / 2 - Q.RIM_SIZE
    local n = 0
    for i = 1, count do
        local t = (i - 1) / count * 2 * math.pi
        local x, y = cx + r * math.cos(t), cy + r * math.sin(t)
        local on
        if v.round then on = x * x + y * y <= edge * edge
        else on = math.abs(x) <= edge and math.abs(y) <= v.h / 2 - Q.RIM_SIZE end
        if on then
            n = n + 1
            local d = Q.rimDot(n)
            d.f:ClearAllPoints()
            d.f:SetPoint('CENTER', _G.Minimap, 'BOTTOMLEFT', v.w / 2 + x, v.h / 2 + y)
            if d.t.SetVertexColor then d.t:SetVertexColor(c[1], c[2], c[3], 0.95) end
            d.f:Show()
        end
    end
    Q.hideRim(n + 1)
    return n
end

-- The lead is the row the arrow follows, as the companion last drew it (asking for the button's row here would fill the
-- companion's half-second label memo out of turn: the button lagged after a sale, test_rules_sell).
function Q.look()
    local C = NS.Companion
    local lead = C and C.state and C.state.following or nil
    Q.list = Q.collect(NS.errands and NS.errands.rows, lead and lead.id)
    Q.last = nil
end

function Q.draw()
    local mm, S = _G.Minimap, NS.Spots
    if not (mm and S and S.view and S.point and NS.Pos) then return end
    local hud = NS.Hud and NS.Hud.on and true or false
    if #Q.list == 0 or not Q.wanted(hud) or G.flying() or G.call('IsInInstance') then return Q.hideFrom(1) end
    local here = NS.Pos.hereNow()
    if not (here and here.wx) then return end
    local v = S.view(hud)
    if not v then return Q.hideFrom(1) end
    local L = Q.last
    if L and L.wx == here.wx and L.wy == here.wy and L.c == v.c and L.w == v.w and L.ppy == v.ppy and L.hud == hud then return end
    Q.last = {wx = here.wx, wy = here.wy, c = v.c, w = v.w, ppy = v.ppy, hud = hud}
    local size = hud and Q.SIZE_HUD or Q.SIZE_MAP
    Q.drawOutline(v, here)                                                 -- QUEST-06c: under the markers
    local n = 0
    for _, s in ipairs(Q.list) do
        if n >= Q.MAX then break end
        if not s.continent or not here.continent or s.continent == here.continent then
            local x, y = S.point(v, here, s)
            if x then
                n = n + 1
                local p = Q.pin(n)
                local sz = s.lead and size + 2 or size
                if p.size ~= sz then p.f:SetSize(sz, sz); p.size = sz end
                p.f:ClearAllPoints()
                p.f:SetPoint('CENTER', mm, 'BOTTOMLEFT', x, y)
                local c = s.turnin and Q.GREEN or Q.GOLD
                if p.t.SetColorTexture then p.t:SetColorTexture(c[1], c[2], c[3], s.lead and 1 or 0.75) end
                p.f:Show()
            end
        end
    end
    Q.shown = n
    Q.hideFrom(n + 1)
end

function Q.update()
    Q.look()
    Q.draw()
end

G.on('PLAYER_LOGIN', function()
    if Q.frame or type(rawget(_G, 'CreateFrame')) ~= 'function' then return end
    local f = CreateFrame('Frame')
    local acc = 0
    f:SetScript('OnUpdate', function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc >= Q.EVERY then acc = 0; pcall(Q.look) end
        pcall(Q.draw)
    end)
    Q.frame = f
end)
