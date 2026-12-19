-- ForeverSquire UI: the HUD (squire/spec/farming.md; ArthasForever2's FARM-40..47, UI/GatherPick.lua and UI/Spots.lua).
-- The game's own minimap, big and see-through in the middle of the screen while he is out in the world (the game adapter
-- moves it: FS.game.hud), with the layers modules offer drawn on it (`hudMarks`: Gathering's spots today), north riding
-- the rim and a tick for the way he faces (FARM-47b). It owns no game data and decides nothing for a module: it shows
-- what they offer. It draws only while it shows (or a minimap layer is on) and he moves or turns, or a layer changes:
-- nothing runs on a clock.
local _, FS = ...
local H = FS.module('HUD', {
    job = 'The big see-through minimap: the layers modules offer, north and the way you face.',
    saved = {version = 1, limit = 30000},
})
H.SIZE = 0.6                 -- its width, of the screen's height (ours)
H.NORTH = {tick = 22, w = 3, h = 12, nw = 9, stroke = 2, gap = 2}   -- FARM-47b
H.GOLD = {1, 0.82, 0, 1}
H.RING_SEGS, H.RING_THICK = 12, 2   -- FARM-59: a ring mark is a hollow circle of 12 short lines (was a gold square)
H.UNDER_GAP, H.UNDER_THICK = 7, 2   -- FARM-59d: an underline mark: 2 px, 7 px under the place (the game's dot above it)

local ui = FS.game.ui
local game = FS.game
local W = {marks = {}, pool = {}}
local shown, why = false, nil
local marks = {}
local ours = setmetatable({}, {__mode = 'k'})

local function store() return H:saved() end
-- FARM-40d: every character may have it, off until switched on for that character; a copy that had it keeps it on.
function H.switchedOn(key)
    local s = store()
    local v = s and s.char and s.char[key or game.me()]
    if v == nil then return s ~= nil and s.default == 'on' end
    return v == true
end

--------------------------------------------------------------------------------------------------- the two HUDs
-- FARM-49 (11-30: "there needs to be like a "i'm leveling" HUD with its own options, and a "I'm farming HUD" with its
-- own options"; "per character"; "yes" to it changing by itself): each character has a Leveling HUD and a Farming HUD,
-- each with one switch per thing it can show (FARM-49's rows); the Farming HUD is in use while he farms (the Director's
-- activity), the Leveling HUD the rest of the time. Gathering's switches follow the HUD in use.
H.TABS = {'leveling', 'farming'}
H.GATHER_KEYS = {'oreHud', 'herbHud', 'moneyNodes', 'skillUps', 'farming', 'switcher', 'nextSpot', 'oreMap', 'herbMap',
                 'oreRings', 'herbRings', 'treasureHud'}
H.DEFAULTS = {
    leveling = {arc = true, objective = true, blue = true, errands = true, ['track:Flight Master'] = true, ['track:Innkeeper'] = true,
                ['addon:ShortestPathForever:pins'] = true, ['addon:ShortestPathForever:route'] = true,
                ['addon:RareScanner'] = true, ['g:oreHud'] = true, ['g:herbHud'] = true, ['g:switcher'] = true,
                -- as Gathering's own switches were (FARM-42i: the next spot always on; FARM-47: skill ups and farming on)
                ['g:skillUps'] = true, ['g:farming'] = true, ['g:nextSpot'] = true,
                ['g:oreRings'] = true, ['g:herbRings'] = true, ['g:treasureHud'] = true},          -- FARM-59, 59a
    farming = {blue = true, errands = true, ['addon:ShortestPathForever:pins'] = true, ['addon:RareScanner'] = true,
               ['g:oreHud'] = true, ['g:herbHud'] = true, ['g:moneyNodes'] = true, ['g:skillUps'] = true,
               ['g:farming'] = true, ['g:switcher'] = true, ['g:nextSpot'] = true,
               ['g:oreRings'] = true, ['g:herbRings'] = true, ['g:treasureHud'] = true},
}
function H.activeTab() return FS.ask('Director', 'activity') == 'Farming' and 'farming' or 'leveling' end
local function profile()
    local s = store()
    if not s then return nil end
    s.prof = type(s.prof) == 'table' and s.prof or {}
    local me = game.me()
    s.prof[me] = type(s.prof[me]) == 'table' and s.prof[me] or {}
    return s.prof[me]
end
-- A switch's value on a tab (the one in use when none is named): his own, else the tab's first value.
function H.value(key, tab)
    tab = tab or H.activeTab()
    local p = profile()
    local own = p and type(p[tab]) == 'table' and p[tab] or nil
    local v = own and own[key]
    if v ~= nil then return v == true end
    return (H.DEFAULTS[tab] or {})[key] == true
end
-- The icons the minimap held, by their source (FARM-49): a row each in the menu, kept for the account.
function H.seen(src, icon)
    local s = store()
    if not s then return end
    s.sources = type(s.sources) == 'table' and s.sources or {}
    local e = s.sources[src]
    if not e then
        s.sources[src] = {icon = icon}
        if W.menu and W.menu:IsShown() then H.drawMenu() end
    elseif icon and not e.icon then
        e.icon = icon
    end
end

-------------------------------------------------------------------------------------------------- when it shows

-- Whether it shows now, and else why not (FARM-40, 40d, 40h).
function H.wanted()
    if not ui.minimap() then return false, 'the game has no minimap' end
    if not H.switchedOn() then return false, 'off for this character' end
    -- FARM-40l (12-03: "no hud to show me where my dead body is"): lying dead it waits; released, a ghost, it shows (in
    -- a town too) with its arc on his corpse
    local ghost = game.ghost()
    if game.dead() and not ghost then return false, 'dead' end
    if game.onTaxi() then return false, 'on a taxi' end
    local here = game.position()
    if not here or here.instance then return false, 'in an instance' end
    -- FARM-40h (12-05: "no hud in major cities are only Stormwind, darnassus, and ironforge"): it steps aside only in a
    -- capital (Q-MAP-06's; his side's are those three), never in a small town. FARM-49f (11-30: "i like having the hud on
    -- in towns and city when i'm leveling or farming sometimes"): the tab in use may keep it on there too
    if not ghost and game.CAPITALS[here.map] and not H.value('towns') then
        return false, 'in a major city'
    end
    if not game.hud.maskReady() then
        if not H.toldRestart then
            H.toldRestart = true
            game.say('HUD: restart the game once (its see-through picture is a new file); it shows out in the world after.')
        end
        return false, 'its see-through picture loads at the next game start'
    end
    return true
end

local function opts()
    return {frame = W.frame, size = math.floor(ui.screenHeight() * H.SIZE), store = store(), ours = ours,
            layerOn = function(src) return H.value(src) end,                                      -- FARM-49
            trackOn = function(name) return H.value('track:' .. name) end,
            seen = H.seen, hideBlue = H.value('blue')}
end
-- FARM-49: the HUD in use put to work: Gathering's switches as its rows say (this character's), the trackings and icons
-- looked at again, the quest drawn again, the menu.
function H.apply()
    local tab = H.activeTab()
    for _, k in ipairs(H.GATHER_KEYS) do
        local v = H.value('g:' .. k, tab)
        if FS.setting('Gathering', k) ~= nil and FS.setting('Gathering', k) ~= v then pcall(FS.setSetting, 'Gathering', k, v) end
    end
    if W.frame then game.hud.changed(opts()) end
    H.tick()                                                   -- FARM-49f: whether it shows here may have changed
    H.questData()
    H.refresh()
    H.drawMenu()
    H:announce('applied')                                         -- UI-59c: the trail asks the Route line switch again
end
-- His click on a row's switch: that tab's own, put to work at once when it is the one in use.
function H.set(tab, key, v)
    local p = profile()
    if not p then return end
    p[tab] = type(p[tab]) == 'table' and p[tab] or {}
    p[tab][key] = v and true or false
    if tab == H.activeTab() then H.apply() else H.drawMenu() end
end

function H.tick()
    if not W.frame then return end
    local want, whyNot = H.wanted()
    why = (not want) and whyNot or nil
    local was = shown
    if want then
        if shown then game.hud.keep(opts()) else game.hud.show(opts()) end
        shown = true
        W.north:Show()
    else
        if shown then game.hud.hide(opts()) else game.hud.idle(opts()) end
        shown = false
        W.north:Hide()
    end
    if was ~= shown then
        H:announce('shown', shown)
        H.refresh()
    end
end

------------------------------------------------------------------------------------------------------ the marks
-- Every module's `hudMarks (view)`: marks in world yards (see Gathering's), asked again when a module announces
-- '<Module>.hudMarks', when he moves (Travel.moved) and when the HUD comes or goes.
-- OTHER-11o (12-02, "continue on": every half-second read on the move asked every layer again, the errands' stops a
-- copy of the whole To do list each time, ~70 KB of throwaway every 25 yd): on a step only the layers that follow where he
-- stands are asked again (Gathering's spots near him); the others when their module says its marks changed.
-- OTHER-11aj (12-08, Loch Modan: each new To do list made the errands' layer announce, and every layer, Gathering's
-- spots too, was asked again, 8-75 ms in his game): a layer that announces is the only one asked again (`only`, its name)
H.FOLLOWS = {Gathering = true}
local byModule = {}
function H.refresh(moved, only)
    marks = {}
    for _, name in ipairs(FS.answering('hudMarks')) do
        local list = byModule[name]
        local again = list == nil or (only ~= nil and name == only)
                      or (only == nil and (moved ~= true or H.FOLLOWS[name]))
        if again then
            list = FS.ask(name, 'hudMarks', {hud = shown}) or {}
            byModule[name] = list
        end
        for _, m in ipairs(list) do
            if not m.layer or H.value(m.layer) then marks[#marks + 1] = m end      -- FARM-49g: its tab's switch
        end
    end
    W.last = nil
    H.place()
    if (shown or #marks > 0) and (H.moving or H.turning or H.looking) then H.drive() end
end

local function frameFor(i, shape)
    local pool = W.pool[shape] or {}
    W.pool[shape] = pool
    local f = pool[i]
    if f then return f end
    local mm = ui.minimap()
    f = ui.frame(nil, mm)
    f:SetSize(12, 12)
    f:EnableMouse(false)
    if f.SetFrameLevel and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + (shape == 'dot' and 8 or 9)) end
    if shape == 'ring' then
        f.edges = {}
        for i = 1, H.RING_SEGS do                                       -- FARM-59: a circle, laid out at its size
            local l = ui.line(f, 2)
            if not l then break end
            if l.SetThickness then l:SetThickness(H.RING_THICK) end
            f.edges[i] = l
        end
        f.lines = #f.edges > 0
        for _, side in ipairs(f.lines and {} or {'TOP', 'BOTTOM', 'LEFT', 'RIGHT'}) do    -- no lines: the square as before
            local t = ui.texture(f, 'OVERLAY')
            t:SetColorTexture(unpack(H.GOLD))
            if side == 'TOP' or side == 'BOTTOM' then
                t:SetPoint(side .. 'LEFT', f, side .. 'LEFT', 0, 0); t:SetPoint(side .. 'RIGHT', f, side .. 'RIGHT', 0, 0); t:SetHeight(2)
            else
                t:SetPoint('TOP' .. side, f, 'TOP' .. side, 0, 0); t:SetPoint('BOTTOM' .. side, f, 'BOTTOM' .. side, 0, 0); t:SetWidth(2)
            end
            f.edges[#f.edges + 1] = t
        end
    elseif shape == 'underline' then                                    -- FARM-59d: as wide as the mark's size
        f.bar = ui.texture(f, 'OVERLAY')
        f.bar:SetPoint('LEFT', f, 'LEFT', 0, -H.UNDER_GAP)
        f.bar:SetPoint('RIGHT', f, 'RIGHT', 0, -H.UNDER_GAP)
        f.bar:SetHeight(H.UNDER_THICK)
    else
        if shape == 'marker' then
            f.border = ui.texture(f, 'BORDER')
            f.border:SetPoint('TOPLEFT', f, 'TOPLEFT', -2, 2)
            f.border:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', 2, -2)
            f.text = ui.text(f, 'small')
            f.text:SetPoint('TOP', f, 'BOTTOM', 0, -2)
        end
        f.tex = ui.texture(f, shape == 'dot' and 'OVERLAY' or 'ARTWORK')
        f.tex:SetAllPoints()
        if shape ~= 'dot' then f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end
    pool[i] = f
    ours[f] = true
    return f
end

-- FARM-59: a ring's lines round its middle at its size, and its colour (the mark's, gold when it has none).
local function layRing(f, size)
    local r, n = size / 2 - 1, #f.edges
    for i, l in ipairs(f.edges) do
        local a1, a2 = (i - 1) * 2 * math.pi / n, i * 2 * math.pi / n
        l:SetStartPoint('CENTER', f, r * math.sin(a1), r * math.cos(a1))
        l:SetEndPoint('CENTER', f, r * math.sin(a2), r * math.cos(a2))
    end
end
local function ringLook(f, size, col)
    if f.lines and f.ringFor ~= size then layRing(f, size); f.ringFor = size end
    local c = col or H.GOLD
    if f.colWas ~= c then
        for _, e in ipairs(f.edges) do e:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
        f.colWas = c
    end
end

-- Where a world place lands on the minimap, in pixels from its middle (Q-MAP-05: wx is north, wy is west).
local function offset(v, here, m)
    local north, east = m.wx - here.wx, here.wy - m.wy
    local sx, sy = east, north
    if v.c then sx, sy = east * v.c + north * v.s, -east * v.s + north * v.c end
    return sx * v.ppy, sy * v.ppy
end

-- The quick part: each mark placed, only when he moved, turned or the minimap changed.
function H.place(force)
    if not W.frame then return end
    local used = {}
    local here = game.position()
    local v = here and here.wx and ui.minimapView(shown) or nil
    if v and #marks > 0 then
        local L = W.last
        if not force and L and L.wx == here.wx and L.wy == here.wy and L.c == v.c and L.s == v.s and L.w == v.w and L.ppy == v.ppy
                and L.n == #marks then
            H.drawQuest()
            return H.drawNorth()
        end
        W.last = {wx = here.wx, wy = here.wy, c = v.c, s = v.s, w = v.w, ppy = v.ppy, n = #marks}
        local mm = ui.minimap()
        for _, m in ipairs(marks) do
            local shape = m.shape or 'icon'
            local x, y = offset(v, here, m)
            local size = m.size or 12
            if m.grow and m.grow > 0 then size = math.floor(size + 2 * m.grow * v.ppy + 0.5) end
            local ok = true
            if m.rim then
                local rim = math.min(v.w, v.h) / 2 - size
                local r = math.sqrt(x * x + y * y)
                if r > rim and r > 0 then x, y = x * rim / r, y * rim / r end
            elseif v.round then
                ok = x * x + y * y <= (v.w / 2) * (v.w / 2)
            else
                ok = math.abs(x) <= v.w / 2 and math.abs(y) <= v.h / 2
            end
            if ok then
                -- OTHER-11l (12-02): only what changed is set (its size, colour, words, fade, shown); its place each frame
                used[shape] = (used[shape] or 0) + 1
                local f = frameFor(used[shape], shape)
                if f.sizeWas ~= size then f:SetSize(size, size); f.sizeWas = size end
                local px, py = math.floor(v.w / 2 + x + 0.5), math.floor(v.h / 2 + y + 0.5)
                if f.pxWas ~= px or f.pyWas ~= py or f.mmWas ~= mm then
                    f:ClearAllPoints()
                    f:SetPoint('CENTER', mm, 'BOTTOMLEFT', px, py)
                    f.pxWas, f.pyWas, f.mmWas = px, py, mm
                end
                local col = m.color
                if f.tex then
                    if f.texWas ~= m.texture then f.tex:SetTexture(m.texture); f.texWas = m.texture end
                    if shape == 'dot' and col and f.colWas ~= col then f.tex:SetVertexColor(unpack(col)); f.colWas = col end
                end
                if f.edges then ringLook(f, size, col) end
                if f.bar and f.colWas ~= (col or H.GOLD) then
                    local c = col or H.GOLD
                    f.bar:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
                    f.colWas = c
                end
                if f.border and col and f.borderWas ~= col then f.border:SetColorTexture(unpack(col)); f.borderWas = col end
                if f.text then
                    local dn, de = m.wx - here.wx, m.wy - here.wy
                    local t = m.yards and (math.floor(math.sqrt(dn * dn + de * de) + 0.5) .. ' yd') or ''
                    if f.textWas ~= t then f.text:SetText(t); f.textWas = t end
                end
                local a = m.alpha or 1
                if f.alphaWas ~= a then f:SetAlpha(a); f.alphaWas = a end
                if not f.shownWas then f:Show(); f.shownWas = true end
                f.mark = m
            end
        end
    end
    for shape, pool in pairs(W.pool) do
        for i = (used[shape] or 0) + 1, #pool do
            if pool[i].shownWas ~= false then pool[i]:Hide(); pool[i].shownWas = false end
            pool[i].mark = nil
        end
    end
    H.drawNorth()
    H.drawQuest()
end

-- FARM-47b: an N on the rim where north is, its foot on the circle's edge and its top pointing out, going round as he
-- turns (three bars: the game turns textures, not words); a gold tick at the top, just inside the rim, for his facing.
function H.northParts(r, a)
    local N = H.NORTH
    local ux, uy = math.sin(a), math.cos(a)                  -- out from the middle
    local vx, vy = math.cos(a), -math.sin(a)                 -- along the rim, clockwise
    local function at(key, u, w, turn)
        return {key = key, x = (r + u) * ux + w * vx, y = (r + u) * uy + w * vy, rot = -a + (turn or 0)}
    end
    local mid = N.gap + N.h / 2
    return {
        {key = 'tick', x = 0, y = r - N.tick / 2, rot = 0},
        at('left', mid, -N.nw / 2),
        at('right', mid, N.nw / 2),
        at('diag', mid, 0, math.atan(N.nw / N.h)),
    }
end
function H.drawNorth()
    local n = W.north
    if not (n and shown) then return end
    local a = ui.northAngle()
    local r = math.floor(ui.screenHeight() * H.SIZE) / 2
    -- OTHER-11i (12-01): its four parts placed again only when north or the circle moved (every frame before)
    if a and n.drawnA and math.abs(a - n.drawnA) < 0.002 and n.drawnR == r then return end
    n.drawnA, n.drawnR = a, r
    if not a then for _, k in ipairs({'tick', 'left', 'right', 'diag'}) do n[k]:Hide() end; return end
    for _, p in ipairs(H.northParts(r, a)) do
        local t = n[p.key]
        t:ClearAllPoints()
        t:SetPoint('CENTER', W.frame, 'CENTER', p.x, p.y)
        t:SetRotation(p.rot)
        t:Show()
    end
end

------------------------------------------------------------------------------------------ your quest (look A)
-- FARM-49 (11-30, his pick A of the samples: "something subtle to let me know i'm inside the quest area"): the step he
-- is on (Leveling's) and nothing else. Out of its area a gold arc rides the rim where the area lies, as wide as it looks
-- from him, with how far; inside it the whole rim is a faint gold ring, brighter where most of its spawns are. The area:
-- the objective's spawn spots (QuestieDB) within H.CLUSTER of the nearest; inside: within H.INSIDE of one (the game's own
-- answer said "not inside" for a Forever quest he stood in, FARM-48a). Two lines under the HUD: the objective and its
-- count, the quest.
H.INSIDE = 60                -- yd from one of the objective's spawn spots that count as inside (ours, 11-30)
H.CLUSTER = 250              -- yd from the nearest spot that the area reaches (ArthasForever2's QUEST-06c)
H.ARC_MIN, H.ARC_MAX = math.rad(14), math.rad(140)
H.ARC_STEP = math.rad(4)
H.HEAVY, H.HEAVY_MIN = math.rad(20), 0.25
H.ARC = {glow = 10, line = 3, ring = 2, bright = 3}
local TAU = 2 * math.pi
local function wrap(a) a = a % TAU; if a < 0 then a = a + TAU end; return a end
local quest

-- Where the area lies from `here` (world yards; Q-MAP-05: wx is north, wy is west): {inside, yards (to its nearest spot),
-- from, to (bearings clockwise from north in radians, the arc that holds the area's spots; to may pass 2 pi), heavy (the
-- bearing most of its spawns lie at; nil when they lie all round)}. Nil with no spot on his continent.
function H.questArc(here, pts)
    if not (here and here.wx) or type(pts) ~= 'table' or #pts == 0 then return nil end
    local near, nd
    for _, p in ipairs(pts) do
        if not (p.c and here.continent) or p.c == here.continent then
            local d = math.sqrt((p.wx - here.wx) ^ 2 + (p.wy - here.wy) ^ 2)
            if not nd or d < nd then near, nd = p, d end
        end
    end
    if not near then return nil end
    local bs, sx, sy, sw = {}, 0, 0, 0
    for _, p in ipairs(pts) do
        if (not (p.c and near.c) or p.c == near.c) and math.sqrt((p.wx - near.wx) ^ 2 + (p.wy - near.wy) ^ 2) <= H.CLUSTER then
            local north, east = p.wx - here.wx, here.wy - p.wy
            if north * north + east * east > 1 then
                local b = wrap(math.atan2(east, north))
                bs[#bs + 1] = b
                local w = p.n or 1
                sx, sy, sw = sx + math.sin(b) * w, sy + math.cos(b) * w, sw + w
            end
        end
    end
    local out = {inside = nd <= H.INSIDE, yards = nd}
    if sw > 0 and math.sqrt(sx * sx + sy * sy) / sw >= H.HEAVY_MIN then out.heavy = wrap(math.atan2(sx, sy)) end
    if #bs == 0 then return out end
    table.sort(bs)
    local gap, at = -1, 1                 -- the widest gap between neighbouring bearings: the arc is the rest of the circle
    for i = 1, #bs do
        local nxt = i < #bs and bs[i + 1] or bs[1] + TAU
        if nxt - bs[i] > gap then gap, at = nxt - bs[i], i end
    end
    local from = at < #bs and bs[at + 1] or bs[1]
    local width = #bs == 1 and 0 or TAU - gap
    local mid = from + width / 2
    if width > H.ARC_MAX and out.heavy then mid = out.heavy end
    width = math.max(H.ARC_MIN, math.min(H.ARC_MAX, width))
    out.from = wrap(mid - width / 2)
    out.to = out.from + width
    return out
end

-- The step he is on, asked of Leveling again (a step done, a count changed, the HUD in use changed).
-- UI-56f (12-08, landing at Refuge Pointe: "its telling me to go 4.6k yards right when i landed": the To do said "Fly
-- from Cedrik Prose to Ironforge, Dun Morogh", the arc pointed at Pilot Stonegear 4619 yd off): while a trip of ours
-- leads the To do's row of the mode the HUD follows, the arc is on the leg under way (the bend ahead, ROUTE-26) and the
-- second line says the leg, as the To do does; on the last walk only its bends move the arc (no bends: the row's own)
function H.onLeg(q, mode)
    local lead = FS.ask('Director', 'leading')
    if not (type(q) == 'table' and type(lead) == 'table' and lead.owner == mode) then return q end
    local way = FS.ask('Trips', 'way')
    if not (type(way) == 'table' and way.id == lead.id and not way.spf and type(way.place) == 'table'
            and way.place.map and way.place.x and way.place.y) then return q end
    local last = way.mode == 'walk' and way.n ~= nil and way.n == way.of
    if last and not way.bends then return q end
    local out = {}
    for k, v in pairs(q) do out[k] = v end
    local p = way.place
    out.spots = {{map = p.map, x = p.x, y = p.y, n = 1}}
    out.map, out.x, out.y = p.map, p.x, p.y
    local w = way.words and tostring(way.words)
    if w and w ~= out.line1 and not last and not way.finding then out.line2 = w end
    return out
end

function H.questData()
    quest = nil
    -- FARM-40l: a ghost's arc and words are his corpse's, whatever the tab's switches
    local corpse = game.ghost() and game.corpse() or nil
    local cc, cx, cy
    if corpse then cc, cx, cy = game.toWorld(corpse.map, corpse.x, corpse.y) end
    local qm = FS.ask('Director', 'mode') == 'Party' and 'Party' or 'Leveling'
    local q = (not cx) and FS.ask(qm, 'hudQuest') or nil                                         -- JOURNEY-19c
    if type(q) == 'table' then q = H.onLeg(q, qm) end                                            -- UI-56f
    if cx then
        quest = {line1 = 'Your corpse', pts = {{c = cc, wx = cx, wy = cy, n = 1}}, corpse = true}
    elseif type(q) == 'table' then
        local pts = {}
        for _, p in ipairs(q.spots or {}) do
            local c, wx, wy = game.toWorld(p.map, p.x, p.y)
            if wx then pts[#pts + 1] = {c = c, wx = wx, wy = wy, n = tonumber(p.n) or 1} end
        end
        quest = {line1 = q.line1, line2 = q.line2, pts = pts}
    end
    W.questSig = nil
    H.drawQuest()
end

local function lineAt(pool, i, thick, c, alpha)
    local l = pool[i]
    if not l then
        l = ui.line(W.quest, 2)
        if not l then return nil end
        pool[i] = l
    end
    if l.SetThickness then l:SetThickness(thick) end
    l:SetColorTexture(c[1], c[2], c[3], alpha)
    l:Show()
    return l
end
local function hidePool(pool) for _, l in ipairs(pool or {}) do l:Hide() end end
-- An arc of the rim at radius r from screen angle a1 to a2 (clockwise from the top), as short straight lines.
local function drawArc(pool, a1, a2, r, thick, c, alpha)
    local n = math.max(1, math.ceil((a2 - a1) / H.ARC_STEP))
    local step = (a2 - a1) / n
    for i = 1, n do
        local s, e = a1 + (i - 1) * step, a1 + i * step
        local l = lineAt(pool, i, thick, c, alpha)
        if not l then return end
        l:SetStartPoint('CENTER', W.quest, r * math.sin(s), r * math.cos(s))
        l:SetEndPoint('CENTER', W.quest, r * math.sin(e), r * math.cos(e))
    end
    for i = n + 1, #pool do pool[i]:Hide() end
end

-- Drawn only when he moved, turned, or what it shows changed.
function H.drawQuest()
    local qf = W.quest
    if not qf then return end
    local here = shown and quest and game.position() or nil
    if not (here and here.wx) then
        if W.questSig ~= 'off' then qf:Hide(); W.questSig = 'off' end
        return
    end
    local a = ui.northAngle()
    local r = math.floor(ui.screenHeight() * H.SIZE) / 2 - 3
    local arcOn, capOn = H.value('arc') or quest.corpse == true, H.value('objective') or quest.corpse == true   -- FARM-40l
    local sig = string.format('%.0f:%.0f:%.3f:%d:%s:%s:%s', here.wx, here.wy, a or -9, r, tostring(arcOn), tostring(capOn),
                              tostring(quest.line1))
    if sig == W.questSig then return end
    W.questSig = sig
    qf:Show()
    if capOn and quest.line1 then
        W.cap1:SetText(quest.line1)
        W.cap2:SetText(quest.line2 or '')
        -- FARM-49d (12-03: "can you put the words on the bottom of the hud on top of the hud, they are in my spells"): the
        -- two lines ride over the rim, the quest's line just above it (was: under it, over his action bars)
        local h2 = 0
        if (quest.line2 or '') ~= '' then
            h2 = (W.cap2.GetStringHeight and tonumber(W.cap2:GetStringHeight())) or 0
            if h2 <= 0 then h2 = 14 end
            h2 = h2 + 3
        end
        W.cap1:ClearAllPoints()
        W.cap1:SetPoint('BOTTOM', qf, 'CENTER', 0, r + 26 + h2)
        W.cap1:Show()
        W.cap2:Show()
    else
        W.cap1:Hide()
        W.cap2:Hide()
    end
    local arc = arcOn and a and H.questArc(here, quest.pts) or nil
    W.arcNow = arc
    local G = H.GOLD
    if not arc then
        hidePool(W.glow); hidePool(W.arc); hidePool(W.ring); hidePool(W.bright); W.yd:Hide()
        return
    end
    if arc.inside then
        hidePool(W.glow); hidePool(W.arc); W.yd:Hide()
        if W.ringR ~= r or #W.ring == 0 then drawArc(W.ring, 0, TAU, r, H.ARC.ring, G, 0.28); W.ringR = r
        else for _, l in ipairs(W.ring) do l:Show() end end
        if arc.heavy then drawArc(W.bright, a + arc.heavy - H.HEAVY, a + arc.heavy + H.HEAVY, r, H.ARC.bright, G, 0.75)
        else hidePool(W.bright) end
    elseif arc.from then
        hidePool(W.ring); hidePool(W.bright)
        drawArc(W.glow, a + arc.from, a + arc.to, r, H.ARC.glow, G, 0.16)
        drawArc(W.arc, a + arc.from, a + arc.to, r, H.ARC.line, G, 0.95)
        local mid = a + (arc.from + arc.to) / 2
        W.yd:SetText(math.floor(arc.yards + 0.5) .. ' yd')
        W.yd:ClearAllPoints()
        W.yd:SetPoint('CENTER', qf, 'CENTER', (r - 26) * math.sin(mid), (r - 26) * math.cos(mid))
        W.yd:Show()
    end
end

-- While he moves or turns, the marks follow every frame; nothing runs once he stands still.
function H.drive()
    if W.driving then return end
    W.driving = true
    local tail = 1
    H:task(function()
        H.place()
        if H.moving or H.turning or H.looking then tail = 1; return true end
        tail = tail - 1
        if tail >= 0 then return true end
        W.driving = false
        return nil
    end, {label = 'draw', combat = true})
end
local function motion(flag, value)
    return function()
        H[flag] = value
        if value and (shown or #marks > 0) then H.drive() end
    end
end
H:listen('PLAYER_STARTED_MOVING', motion('moving', true))
H:listen('PLAYER_STOPPED_MOVING', motion('moving', false))
H:listen('PLAYER_STARTED_TURNING', motion('turning', true))
H:listen('PLAYER_STOPPED_TURNING', motion('turning', false))
H:listen('PLAYER_STARTED_LOOKING', motion('looking', true))
H:listen('PLAYER_STOPPED_LOOKING', motion('looking', false))

------------------------------------------------------------------------------------------------------- the menu
-- FARM-49 (11-30: "We need a better menu for the hud ... it doesn't have to be small or discreet like its really really
-- important and i want a beautiful, easy to read HUD settings that make sense for what we use with it"; "I want the
-- option to turn on or off 1 thing at a time"): one window for this character: the HUD's own switch, the two tabs (the
-- one in use marked; a click on a tab only looks at its switches), and every thing the HUD can show as one row: its
-- picture, its name, where it comes from, its switch. The game's trackings a row each (the quest ones and the finders
-- always on, FARM-40i); every addon that puts icons on the minimap a row of its own, by name (FARM-48), never "other
-- addons"; the quest (look A); gathering only for a character that gathers.
H.MENU_W, H.COL_W, H.COL_GAP, H.ROW_H, H.PAD, H.TOP = 1100, 340, 16, 36, 24, 176
H.TRACK_WORDS = {['Flight Master'] = 'Flight masters', Innkeeper = 'Innkeepers', Mailbox = 'Mailboxes', Repair = 'Repair',
    Banker = 'Bankers', Auctioneer = 'Auctioneers', ['Stable Master'] = 'Stable masters',
    ['Points of Interest'] = 'Points of interest', ['Track Digsites'] = 'Dig sites', ['Food & Drink'] = 'Food and drink',
    Ammunition = 'Ammunition', Reagents = 'Reagents', ['Class Trainer'] = 'Class trainers',
    ['Profession Trainers'] = 'Profession trainers', Barber = 'Barbers', Transmogrifier = 'Transmogrifiers',
    ['Item Upgrade'] = 'Item upgrades', Battlemaster = 'Battlemasters', Target = 'Your target',
    ['Focus Target'] = 'Your focus target'}
H.VENDORS = {['Food & Drink'] = true, Ammunition = true, Reagents = true, ['Class Trainer'] = true,
    ['Profession Trainers'] = true, Barber = true, Transmogrifier = true, ['Item Upgrade'] = true, Battlemaster = true}
H.TARGETS = {Target = true, ['Focus Target'] = true}
-- FARM-49h (11-30): Shortest Path's minimap layer is its boats, lifts and portals (was called "Route stops"), and its
-- town services a switch of their own
H.ADDON_WORDS = {['addon:ShortestPathForever:pins'] = 'Boats, lifts and portals',
    ['addon:ShortestPathForever:services'] = 'Town services: vendors, trainers', ['addon:ShortestPathForever:route'] = 'Route line',
    ['addon:RareScanner'] = 'Rares and treasures', ['addon:GatherMate2'] = 'Gathering spots',
    ['addon:unknown'] = 'Icons from an addon not named yet'}
H.ICON = {arc = 'Interface\\Icons\\INV_Misc_Map_01', objective = 'Interface\\Icons\\INV_Misc_Note_01',
    blue = 'Interface\\Icons\\Spell_Frost_FrostWard', addon = 'Interface\\Icons\\INV_Misc_Gear_01',
    money = 'Interface\\Icons\\INV_Misc_Coin_01', skill = 'Interface\\Icons\\INV_Misc_Book_09',
    farming = 'Interface\\Icons\\INV_Misc_Bag_10', next = 'Interface\\Icons\\Ability_Tracking',
    mine = 'Interface\\Icons\\INV_Ore_Copper_01', herb = 'Interface\\Icons\\INV_Misc_Flower_02',
    switcher = 'Interface\\Icons\\INV_Misc_PocketWatch_01'}
local MC = {bg = {0.045, 0.06, 0.05, 0.97}, card = {0.075, 0.095, 0.085, 1}, rule = {0.13, 0.17, 0.14, 1},
    edge = {0.79, 0.59, 0.16, 0.55}, gold = {0.94, 0.75, 0.31}, text = {0.93, 0.90, 0.84}, grey = {0.58, 0.62, 0.56},
    dim = {0.66, 0.69, 0.63}, off = {0.17, 0.21, 0.18, 1}, on = {0.79, 0.59, 0.16, 1}, knobOn = {1, 0.96, 0.86},
    knobOff = {0.49, 0.53, 0.47}, tab = {0.065, 0.085, 0.075, 1}, tabOn = {0.11, 0.15, 0.12, 1}}

-- Each tab's columns: {{title, note, rows = {{key, name, src, icon, locked}}}}.
local function addonRows()
    local s = store() or {}
    local keys, have = {}, {}
    local loaded = {}
    for _, a in ipairs(game.hud.loadedAddons and game.hud.loadedAddons() or {}) do loaded[a] = true end
    for k in pairs(type(s.sources) == 'table' and s.sources or {}) do
        if not have[k] then have[k] = true; keys[#keys + 1] = k end
    end
    for k in pairs(H.DEFAULTS.leveling) do
        local owner = k:match('^addon:([^:]+)')
        if owner and loaded[owner] and not have[k] then have[k] = true; keys[#keys + 1] = k end
    end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do
        local owner, part = k:match('^addon:([^:]+):?(.*)$')
        local e = type(s.sources) == 'table' and s.sources[k] or nil
        out[#out + 1] = {key = k, name = H.ADDON_WORDS[k] or (part ~= '' and (part:sub(1, 1):upper() .. part:sub(2)) or 'Icons'),
                         src = owner == 'unknown' and 'Hidden until we know whose they are' or owner,
                         icon = (e and e.icon) or H.ICON.addon}
    end
    return out
end
function H.menuSections(tab)
    local G = 'The game'
    local places, vendors, own, always, finders = {}, {}, {}, {}, {}
    local treasure
    local named = {}
    for _, t in ipairs(game.trackList()) do
        if not named[t.name] then
            named[t.name] = true
            local row = {key = 'track:' .. t.name, name = H.TRACK_WORDS[t.name] or t.name, src = G, icon = t.texture}
            local finder = game.finderKind(t)
            if game.questTracking(t) then
                row.locked, row.src = true, G .. ' · also the ! and ? over their heads'
                always[#always + 1] = row
            elseif finder then
                row.locked, row.src = true, G .. ' · your ' .. (finder == 'mine' and 'mining' or 'herb') .. ' tracking'
                finders[#finders + 1] = row
            elseif H.VENDORS[t.name] then vendors[#vendors + 1] = row
            elseif H.TARGETS[t.name] or t.spell then
                own[#own + 1] = row
                if game.keptTracking(t) then treasure = t end                                        -- FARM-59, 59b
            else places[#places + 1] = row end
        end
    end
    local kinds = FS.ask('Gathering', 'kinds') or {}
    local gathers = kinds.mine or kinds.herb
    local farm = FS.ask('Farming', 'target')
    local gather = {
        {key = 'g:moneyNodes', name = 'Money nodes', src = 'ForeverSquire · worth twice the zone usual', icon = H.ICON.money},
        {key = 'g:skillUps', name = 'Skill-up nodes', src = 'ForeverSquire', icon = H.ICON.skill},
        {key = 'g:farming', name = 'Currently farming: ' .. (farm and tostring(farm.name) or 'nothing now'), src = 'ForeverSquire',
         icon = H.ICON.farming},
        {key = 'g:nextSpot', name = 'Lead me to the next spot', src = 'ForeverSquire', icon = H.ICON.next},
    }
    -- FARM-59c (12-06, "the hud is getting confusing, make a separate section in the hud settings for ore/herb/treasure
    -- where i can turn on/off the dark spots and the circles"): the spots' own section, a kind's rows together
    local spotRows = {}
    if kinds.mine then
        spotRows[#spotRows + 1] = {key = 'g:oreHud', name = 'Ore: dark spots', src = 'ForeverSquire · over ore not worth a stop',
                                   icon = H.ICON.mine}
        spotRows[#spotRows + 1] = {key = 'g:oreRings', name = 'Ore: blue underline', src = 'ForeverSquire · under ore that gives skill',
                                   icon = H.ICON.mine}
    end
    if kinds.herb then
        spotRows[#spotRows + 1] = {key = 'g:herbHud', name = 'Herbs: dark spots', src = 'ForeverSquire · over herbs not worth a stop',
                                   icon = H.ICON.herb}
        spotRows[#spotRows + 1] = {key = 'g:herbRings', name = 'Herbs: green underline', src = 'ForeverSquire · under herbs that give skill',
                                   icon = H.ICON.herb}
    end
    if treasure then
        spotRows[#spotRows + 1] = {key = 'g:treasureHud', name = 'Treasure: pink underline',
                                   src = 'ForeverSquire · where chests can be, while ' .. treasure.name .. ' is on', icon = treasure.texture}
    end
    if kinds.mine then
        spotRows[#spotRows + 1] = {key = 'g:oreMap', name = 'Ore on the corner minimap', src = 'ForeverSquire · while the HUD is away',
                                   icon = H.ICON.mine}
    end
    if kinds.herb then
        spotRows[#spotRows + 1] = {key = 'g:herbMap', name = 'Herbs on the corner minimap', src = 'ForeverSquire · while the HUD is away',
                                   icon = H.ICON.herb}
    end
    local spotsSec = #spotRows > 0 and {title = 'Ore, herbs and treasure', rows = spotRows,
        note = "Dark spots hide the game's gold dot on nodes not worth a stop. A coloured underline marks ore and herbs that give skill, and chests."}
    if kinds.mine and kinds.herb then
        gather[#gather + 1] = {key = 'g:switcher', name = 'Switch ore and herb tracking every 3 s', src = 'ForeverSquire', icon = H.ICON.switcher}
    end
    for _, r in ipairs(finders) do gather[#gather + 1] = r end
    local me = FS.ask('Characters', 'me') or {}
    local noGather = {title = tab == 'farming' and 'Gathering' or 'Gathering on the way',
                      note = tostring(me.name or 'This character') .. ' has no Herbalism or Mining, so nothing to gather shows. '
                          .. 'A character with either sees its ore or herbs here.', rows = {}}
    local gatherSec = gathers and {title = tab == 'farming' and 'Gathering' or 'Gathering on the way', rows = gather} or noGather
    local blue = {key = 'blue', name = "Hide the game's blue quest area", src = G .. ' · on the HUD only', icon = H.ICON.blue}
    local addons = {title = 'On your HUD from addons', rows = addonRows()}
    local where = {title = 'Where it shows', rows = {          -- FARM-49f, 49g
        {key = 'towns', name = 'In major cities too', src = 'Off: it steps aside in a major city', icon = H.ICON.arc},
        {key = 'errands', name = 'Errand stops: mail, repair, vendors', src = 'ForeverSquire · on the rim while far',
         icon = H.ICON.money}}}
    if tab == 'leveling' then
        local questRows = {
            {key = 'arc', name = 'Rim arc to your quest', src = 'ForeverSquire · lights the rim when you are inside', icon = H.ICON.arc},
            {key = 'objective', name = 'Objective under the HUD',
             src = 'ForeverSquire · ' .. tostring(quest and quest.line1 or 'the step you are on'), icon = H.ICON.objective},
            blue}
        local col2 = {{title = 'Places', rows = places}, {title = 'Always on', rows = always}}
        if spotsSec then col2[#col2 + 1] = spotsSec end
        return {
            {where, {title = 'Your quest', rows = questRows}, addons, {title = 'Your tracking', rows = own}},
            col2,
            {{title = 'Vendors and trainers', rows = vendors}, gatherSec},
        }
    end
    local col3 = {{title = 'Vendors and trainers', rows = vendors}, {title = 'Your tracking', rows = own}}
    if spotsSec then col3[#col3 + 1] = spotsSec end
    return {
        {where, gatherSec, {title = 'Quests', rows = {blue}}, addons},
        {{title = 'Places', rows = places}, {title = 'Always on', rows = always}},
        col3,
    }
end

local function menuFont(parent, size, color, width, lines) return ui.label(parent, size, color, width, lines) end
local function fill(parent, c, layer)
    local t = ui.texture(parent, layer or 'BACKGROUND')
    t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
    return t
end
-- A switch: a pill that is gold with its knob right when on.
local function makeSwitch(parent)
    local b = ui.button(parent)
    b:SetSize(46, 26)
    b.track = fill(b, MC.off, 'ARTWORK')
    b.track:SetAllPoints()
    b.knob = ui.circle(b, 'OVERLAY', 20, MC.knobOff)
    return b
end
local function setSwitch(b, on)
    b.track:SetColorTexture(unpack(on and MC.on or MC.off))
    b.knob:SetVertexColor(unpack(on and MC.knobOn or MC.knobOff))
    b.knob:ClearAllPoints()
    b.knob:SetPoint('CENTER', b, on and 'RIGHT' or 'LEFT', on and -13 or 13, 0)
    b.on = on
end

local function cardAt(i)
    W.cards[i] = W.cards[i] or (function()
        local c = ui.frame(nil, W.menu)
        c.bg = fill(c, MC.card)
        c.bg:SetAllPoints()
        c.title = menuFont(c, 12, MC.gold, H.COL_W - 32, 1)
        c.title:SetPoint('TOPLEFT', c, 'TOPLEFT', 16, -14)
        c.note = menuFont(c, 13, MC.grey, H.COL_W - 32, 4)
        c.note:SetPoint('TOPLEFT', c.title, 'BOTTOMLEFT', 0, -8)
        return c
    end)()
    return W.cards[i]
end
local function rowAt(i)
    W.rows[i] = W.rows[i] or (function()
        local r = ui.frame(nil, W.menu)
        r:SetSize(H.COL_W - 32, H.ROW_H)
        r.rule = fill(r, MC.rule, 'BORDER')
        r.rule:SetPoint('TOPLEFT', r, 'TOPLEFT', 0, 0)
        r.rule:SetPoint('TOPRIGHT', r, 'TOPRIGHT', 0, 0)
        r.rule:SetHeight(1)
        r.icon = ui.texture(r, 'ARTWORK')
        r.icon:SetSize(24, 24)
        r.icon:SetPoint('LEFT', r, 'LEFT', 0, 0)
        if r.icon.SetTexCoord then r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        r.name = menuFont(r, 14, MC.text, H.COL_W - 32 - 34 - 60, 1)
        r.name:SetPoint('TOPLEFT', r, 'TOPLEFT', 34, -4)
        r.src = menuFont(r, 11, MC.grey, H.COL_W - 32 - 34 - 60, 1)
        r.src:SetPoint('TOPLEFT', r.name, 'BOTTOMLEFT', 0, -2)
        r.switch = makeSwitch(r)
        r.switch:SetPoint('RIGHT', r, 'RIGHT', 0, 0)
        r.switch:SetScript('OnClick', function()
            local e = r.entry
            if not e or e.locked then return end
            H.set(W.tab or H.activeTab(), e.key, not H.value(e.key, W.tab or H.activeTab()))
        end)
        r.always = menuFont(r, 11, MC.grey, 70, 1)
        r.always:SetPoint('RIGHT', r, 'RIGHT', 0, 0)
        r.always:SetText('Always on')
        if r.always.SetJustifyH then r.always:SetJustifyH('RIGHT') end
        return r
    end)()
    return W.rows[i]
end

function H.drawMenu()
    local m = W.menu
    if not (m and m:IsShown()) then return end
    local inUse = H.activeTab()
    local tab = W.tab or inUse
    local me = FS.ask('Characters', 'me') or {}
    W.mWho:SetText(tostring(me.name or game.me()) .. ' · these settings are this character\'s own')
    setSwitch(W.master, H.switchedOn())
    W.mStatus:SetText(shown and 'Showing now' or ('Not showing now: ' .. tostring(why or 'out in the world only')))
    for _, t in ipairs(W.tabs) do
        local on = t.tab == tab
        t.bg:SetColorTexture(unpack(on and MC.tabOn or MC.tab))
        if on then t.bar:Show() else t.bar:Hide() end
        t.sub:SetText(t.tab == inUse and ('In use now · while you ' .. (t.tab == 'farming' and 'farm' or 'level'))
                      or ('Used while you ' .. (t.tab == 'farming' and 'farm' or 'level')))
    end
    local ci, ri, bottom = 0, 0, 0
    for col, sections in ipairs(H.menuSections(tab)) do
        local x = H.PAD + (col - 1) * (H.COL_W + H.COL_GAP)
        local y = H.TOP
        for _, sec in ipairs(sections) do
            ci = ci + 1
            local c = cardAt(ci)
            c.title:SetText(tostring(sec.title):upper())
            local h = 14 + 16
            if sec.note then
                c.note:SetText(sec.note)
                c.note:Show()
                h = h + 8 + ui.textHeight(c.note, 16)
            else
                c.note:Hide()
            end
            h = h + 6
            for _, e in ipairs(sec.rows) do
                ri = ri + 1
                local r = rowAt(ri)
                r.entry = e
                r:ClearAllPoints()
                r:SetPoint('TOPLEFT', m, 'TOPLEFT', x + 16, -(y + h))
                r.icon:SetTexture(e.icon or H.ICON.addon)
                r.name:SetText(e.name)
                r.src:SetText(e.src or '')
                local on = e.locked or H.value(e.key, tab)
                r.name:SetTextColor(unpack(on and MC.text or MC.dim))
                if r.icon.SetDesaturated then r.icon:SetDesaturated(not on) end
                r.icon:SetAlpha(on and 1 or 0.55)
                if e.locked then r.switch:Hide(); r.always:Show()
                else r.always:Hide(); setSwitch(r.switch, on); r.switch:Show() end
                r:Show()
                h = h + H.ROW_H
            end
            if #sec.rows == 0 and not sec.note then h = h + 4 end
            h = h + 10
            c:ClearAllPoints()
            c:SetPoint('TOPLEFT', m, 'TOPLEFT', x, -y)
            c:SetSize(H.COL_W, h)
            c:Show()
            y = y + h + 14
        end
        bottom = math.max(bottom, y)
    end
    for i = ci + 1, #W.cards do W.cards[i]:Hide() end
    for i = ri + 1, #W.rows do W.rows[i]:Hide(); W.rows[i].entry = nil end
    m:SetHeight(bottom + 52)
end

local function buildMenu()
    local m = ui.window(ui.frame('ForeverSquireHudMenu'))
    m:SetFrameStrata('DIALOG')
    m:SetSize(H.MENU_W, 700)
    m:SetPoint('CENTER', ui.root(), 'CENTER', 0, 0)
    m:EnableMouse(true)
    local bg = fill(m, MC.bg)
    bg:SetAllPoints()
    for _, side in ipairs({'TOP', 'BOTTOM', 'LEFT', 'RIGHT'}) do
        local t = fill(m, MC.edge, 'BORDER')
        if side == 'TOP' or side == 'BOTTOM' then
            t:SetPoint(side .. 'LEFT', m, side .. 'LEFT', 0, 0); t:SetPoint(side .. 'RIGHT', m, side .. 'RIGHT', 0, 0); t:SetHeight(1)
        else
            t:SetPoint('TOP' .. side, m, 'TOP' .. side, 0, 0); t:SetPoint('BOTTOM' .. side, m, 'BOTTOM' .. side, 0, 0); t:SetWidth(1)
        end
    end
    local title = menuFont(m, 30, MC.gold, 200, 1)
    title:SetPoint('TOPLEFT', m, 'TOPLEFT', H.PAD, -18)
    title:SetText('HUD')
    W.mWho = menuFont(m, 14, MC.dim, 640, 1)
    W.mWho:SetPoint('TOPLEFT', title, 'BOTTOMLEFT', 0, -6)
    -- the HUD for this character: its own switch, top right
    local mb = ui.frame(nil, m)
    mb:SetSize(300, 46)
    mb:SetPoint('TOPRIGHT', m, 'TOPRIGHT', -H.PAD, -18)
    local mbg = fill(mb, MC.card)
    mbg:SetAllPoints()
    local ml = menuFont(mb, 15, MC.text, 220, 1)
    ml:SetPoint('LEFT', mb, 'LEFT', 14, 0)
    ml:SetText('HUD for this character')
    W.master = makeSwitch(mb)
    W.master:SetPoint('RIGHT', mb, 'RIGHT', -12, 0)
    W.master:SetScript('OnClick', function() H.toggle() end)
    -- the two tabs
    W.tabs = {}
    local tw = (H.MENU_W - 2 * H.PAD - 12) / 2
    for i, tab in ipairs(H.TABS) do
        local b = ui.button(m)
        b:SetSize(tw, 58)
        b:SetPoint('TOPLEFT', m, 'TOPLEFT', H.PAD + (i - 1) * (tw + 12), -86)
        b.tab = tab
        b.bg = fill(b, MC.tab)
        b.bg:SetAllPoints()
        b.bar = fill(b, MC.on, 'ARTWORK')
        b.bar:SetPoint('BOTTOMLEFT', b, 'BOTTOMLEFT', 0, 0)
        b.bar:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 0, 0)
        b.bar:SetHeight(3)
        b.title = menuFont(b, 18, MC.text, tw - 32, 1)
        b.title:SetPoint('TOPLEFT', b, 'TOPLEFT', 18, -10)
        b.title:SetText(tab == 'farming' and 'Farming HUD' or 'Leveling HUD')
        b.sub = menuFont(b, 12, MC.grey, tw - 32, 1)
        b.sub:SetPoint('TOPLEFT', b.title, 'BOTTOMLEFT', 0, -4)
        b:SetScript('OnClick', function() W.tab = tab; H.drawMenu() end)
        W.tabs[#W.tabs + 1] = b
    end
    local how = menuFont(m, 12, MC.grey, H.MENU_W - 2 * H.PAD, 1)
    how:SetPoint('TOPLEFT', m, 'TOPLEFT', H.PAD, -152)
    how:SetText('It changes by itself: the Farming HUD while you farm, the Leveling HUD the rest of the time. '
        .. 'A click on a tab looks at its switches without changing which one is in use.')
    W.mStatus = menuFont(m, 12, MC.grey, 600, 1)
    W.mStatus:SetPoint('BOTTOMLEFT', m, 'BOTTOMLEFT', H.PAD, 18)
    local close = ui.button(m)
    close:SetSize(96, 30)
    close:SetPoint('BOTTOMRIGHT', m, 'BOTTOMRIGHT', -H.PAD, 12)
    local cbg = fill(close, MC.card)
    cbg:SetAllPoints()
    local ct = menuFont(close, 14, MC.text, 90, 1)
    ct:SetPoint('CENTER', close, 'CENTER', 0, 0)
    if ct.SetJustifyH then ct:SetJustifyH('CENTER') end
    ct:SetText('Close')
    close:SetScript('OnClick', function() m:Hide() end)
    W.cards, W.rows = {}, {}
    m:Hide()
    W.menu = m
end
function H.toggleMenu()
    if not W.menu then return end
    if W.menu:IsShown() then W.menu:Hide() else W.tab = nil; W.menu:Show(); H.drawMenu() end
end

-------------------------------------------------------------------------------------------------- switching it
function H.toggle()
    local s = store()
    local key = game.me()
    s.char = s.char or {}
    s.char[key] = not H.switchedOn(key)
    H.tick()
    if not s.char[key] then
        game.say('HUD off for this character. /fshud turns it on again.')
    elseif shown then
        game.say('HUD on: the minimap\'s dots in the middle of the screen, ahead of you is up. /fshud turns it off, /fshud menu sets what shows.')
    else
        game.say('HUD on: it shows out in the world (not now: ' .. tostring(why) .. ').')
    end
    H.drawMenu()
end

local function build()
    local f = ui.frame('ForeverSquireHud')
    f:SetFrameStrata('BACKGROUND')
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 0)
    f:EnableMouse(false)
    f:Hide()
    W.frame = f
    local n = ui.frame('ForeverSquireHudNorth')
    n:SetFrameStrata('HIGH')
    n:SetSize(1, 1)
    n:SetPoint('CENTER', ui.root(), 'CENTER', 0, 0)
    n:EnableMouse(false)
    local N = H.NORTH
    local function bar(w, h)
        local t = ui.texture(n, 'OVERLAY')
        t:SetColorTexture(unpack(H.GOLD))
        t:SetSize(w, h)
        t:Hide()
        return t
    end
    n.tick, n.left, n.right = bar(N.w, N.tick), bar(N.stroke, N.h), bar(N.stroke, N.h)
    n.diag = bar(N.stroke, math.sqrt(N.nw * N.nw + N.h * N.h))
    n:Hide()
    W.north = n
    local q = ui.frame('ForeverSquireHudQuest')                                                       -- FARM-49
    q:SetFrameStrata('LOW')
    q:SetSize(1, 1)
    q:SetPoint('CENTER', ui.root(), 'CENTER', 0, 0)
    q:EnableMouse(false)
    q:Hide()
    W.quest, W.glow, W.arc, W.ring, W.bright = q, {}, {}, {}, {}
    W.cap1 = ui.words(q, 17, {0.96, 0.93, 0.85}, 'CENTER')
    W.cap2 = ui.words(q, 12, {0.72, 0.75, 0.70}, 'CENTER')
    W.cap2:SetPoint('TOP', W.cap1, 'BOTTOM', 0, -3)
    W.yd = ui.words(q, 13, H.GOLD, 'CENTER')
    buildMenu()
end

H.def.init = function(m)
    local b = m:imported()                   -- ArthasForever2's HUD record: on per character, the copy's default, put-backs
    local s = m:saved()
    if b and b.hud then
        local h = b.hud
        if type(h.off) == 'table' then                                   -- FARM-40d: the first HUD's {off = {...}}
            h.char = type(h.char) == 'table' and h.char or {}
            for k in pairs(h.off) do h.char[k] = false end
            h.default = h.default or 'on'
        end
        s.default = h.default == 'on' and 'on' or 'off'
        s.char = type(h.char) == 'table' and h.char or {}
        s.trackOff, s.rotateWas, s.repaired = h.trackOff, h.rotateWas, h.repaired
    end
    s.default = s.default or 'off'
end

H:listen('Core.ready', function()
    build()
    game.hud.login(store())
    H.tick()
    H.apply()                                                                                       -- FARM-49
    game.hud.setBlue(H.value('blue'))          -- FARM-49e (11-30): "get rid of the wow blue quest area": HUD or not
end)
-- FARM-49: the HUD in use follows what he does; the step he is on follows Leveling and his log; an addon loading late
-- (RareScanner after us) names its icons from then on.
H:listen('Director.mode', function() if W.frame then H.apply() end end)
for _, e in ipairs({'Leveling.steps', 'Quests.logChanged', 'Party.steps', 'Director.mode',                  -- JOURNEY-19c
                    'PLAYER_DEAD', 'PLAYER_ALIVE', 'PLAYER_UNGHOST',                                           -- FARM-40l
                    'Trips.started', 'Trips.legs', 'Trips.ended',                         -- UI-56e: a travel step's leg
                    'Trips.bend'}) do                                                     -- ROUTE-26, UI-56f
    H:listen(e, function() if W.quest then H.questData() end end)
end
-- JOURNEY-19d (12-03, Party in Lakeshire: "its confusing because my HUD is pointing somewhere else than what my todo
-- is telling me": the To do led "Turn in Messenger to Stormwind · Magistrate Solomon", 170 yd, the HUD the path's
-- Stolen Weapon 860 yd off): in a party the HUD follows the To do's
-- leading row, so a new lead draws it again
-- QUEST-29e: leveling too (the class quest to pick up the To do leads with); a trip's next leg draws it again
local partyLeadId = false
local LEAD_MODES = {Party = true, Leveling = true}
H:listen('Director.list', function()
    if not (W.quest and LEAD_MODES[FS.ask('Director', 'mode') or '']) then partyLeadId = false; return end
    local r = FS.ask('Director', 'leading')
    local id = r and r.id or nil
    if id == partyLeadId then return end
    partyLeadId = id
    H.questData()
end)
H:listen('Trips.pinned', function()
    if not W.quest then return end
    local r = FS.ask('Director', 'leading')
    if r and r.owner == 'Class kit' then H.questData() end
end)
H:listen('ADDON_LOADED', function()
    game.hud.addonNames = nil
    pcall(game.hud.learnOwners)
end)
H:listen('PLAYER_LOGOUT', function() game.hud.logout(store()) end)
for _, e in ipairs({'PLAYER_ENTERING_WORLD', 'ZONE_CHANGED_NEW_AREA', 'ZONE_CHANGED', 'ZONE_CHANGED_INDOORS', 'PLAYER_DEAD',
                    'PLAYER_ALIVE', 'PLAYER_UNGHOST', 'PLAYER_CONTROL_LOST', 'PLAYER_CONTROL_GAINED'}) do
    H:listen(e, function() H.tick() end)
end
H:listen('Travel.changed', function() FS.queue(H, 'look', H.tick, true) end)                   -- OTHER-11v
-- While it shows, a look as he moves: back in place if the game moved the minimap, new things faded, the marks again.
-- OTHER-11e (11-30: 6-12 ms on every step): the minimap is looked at again every H.KEEP_EVERY seconds while he walks
H.KEEP_EVERY = 2
local keptAt = -1e9
-- OTHER-11ah (12-08, the Barrens: 24-26 ms on every 25 yd step in his game, nothing of it in the test copy): each part
-- timed on its own in the slow frames, the minimap's upkeep (its pins faded) and the marks
H:listen('Travel.moved', function()
    local t = game.now()
    if shown and t - keptAt >= H.KEEP_EVERY then keptAt = t; FS.guard(H, 'minimap upkeep', H.tick) end
    FS.guard(H, 'marks on the move', H.refresh, true)                                -- OTHER-11o
end)
-- FARM-49e: a loading screen may set the minimap up anew: the blue goes again
for _, e in ipairs({'PLAYER_ENTERING_WORLD', 'ZONE_CHANGED_NEW_AREA'}) do
    H:listen(e, function() if W.frame then game.hud.setBlue(H.value('blue'), true) end end)
end
H:listen('Core.settingChanged', function(name)
    if name == 'HUD' then game.hud.changed(opts()) end
    H.refresh()
    H.drawMenu()
end)
H:listen('MINIMAP_UPDATE_TRACKING', function() H.drawMenu() end)
H:listen('Core.ready', function()
    for _, name in ipairs(FS.answering('hudMarks')) do H:listen(name .. '.hudMarks', function() H.refresh(false, name) end) end
end)
H.def.off = function() if shown then game.hud.hide(opts()); shown = false end end

-- FARM-40c, 40e: the Companion's "HUD" (a click switches it, a right-click opens the menu), when its owner adds it.
H:listen('Companion.hud', function() H.toggle() end)
H:listen('Companion.hudMenu', function() H.toggleMenu() end)
H:slash('fshud', function(msg)
    local word = tostring(msg or ''):lower():match('^%s*(%S*)')
    if word == 'menu' then H.toggleMenu() else H.toggle() end
end)

H:answer('shown', function() return shown end)
H:answer('status', function() return {on = shown, why = why, switchedOn = H.switchedOn(), marks = #marks, tab = H.activeTab(),
                                       quest = quest and quest.line1 or nil} end)
H:answer('value', function(key, tab) return H.value(key, tab) end)
H:answer('quest', function()
    return {lines = quest and {quest.line1, quest.line2} or nil, arc = W.arcNow, spots = quest and #quest.pts or 0}
end)
H:answer('debug', function()
    local st = game.hud.status(store())
    st.why, st.marks, st.switchedOn = why, #marks, H.switchedOn()
    -- FARM-48, 48a (11-30): what is on his minimap and from whom, and what the game says about the quest areas
    local ok, inv = pcall(game.hud.inventory, ours)
    st.inventory = ok and inv or ('error: ' .. tostring(inv))
    local ids, tracked = {}, game.trackedQuest and game.trackedQuest()
    if tracked then ids[1] = tracked end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        if #ids >= 8 then break end
        if tonumber(e.id) and tonumber(e.id) ~= tracked then ids[#ids + 1] = tonumber(e.id) end
    end
    local ok2, probe = pcall(game.hud.questAreaProbe, ids)
    st.questArea = ok2 and probe or ('error: ' .. tostring(probe))
    st.questArea = type(st.questArea) == 'table' and st.questArea or {error = st.questArea}
    st.questArea.tracked = tracked
    return st
end)
