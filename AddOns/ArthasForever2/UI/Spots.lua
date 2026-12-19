-- Spots: where ore and herbs have grown, on the minimap and on the HUD (FARM-42, 11-20: "gathermate puts colored
-- circles on the map for every possible ore which i don't like ... can we just remove the ore icon when we come in
-- range of it ... options for too far, seeable"; "i love that idea"; "herbs as well but obviously we are only going
-- to show what the character can track"; spots "both" on the minimap and the HUD).
--   * One small icon a spot (its ore's or herb's own picture), from GatherMate2's records and our own (close spots
--     are one, NS.Route.nodeSpots): only the kinds this character gathers (Mining: ore, Herbalism: herbs), and with
--     "Only spots that give skill" only nodes its rank still gains from (Rules/Gather.lua G.GREY_AFTER).
--   * In reach (within "Hide a spot within N yd", while that kind's finder is on) the icon goes: the game's own dot
--     shows whether the node is there. Without the finder on, the icon stays (there is no dot to show).
--   * Far (beyond "Far spots: beyond N yd"): hidden, faint or shown, as picked.
--   * Never a circle, never clicked; the HUD never fades them (FARM-40e).
--   FARM-42a (11-20: "its kind of chopping when i turn. gathermate2 worked just liked the mini map totally smooth";
--   "options for like maybe fading IN as i get close? like starting opacity and the opacity gets higher the close i
--   get to a user defined yardage"): placed every frame he moves or turns (the spots near enough looked out four
--   times a second), and with "Fade in as I get close" a spot grows from its starting opacity at the far distance to
--   fully shown within the full distance.
--   FARM-42b (11-20, a screen of copper spots at Gol'Bolar Quarry: "its just too much, so you tell me what you would
--   do?"): the HUD shows only the nearest few (5 at first), the next places to walk; a spot he has checked (been
--   within the hide distance of while its finder was on) stays hidden for a while (5 minutes at first: he has seen
--   whether its node was there); the HUD's icons are the minimap's size.
--   FARM-41c (11-20, the test beside a Copper Vein with Find Minerals on: every question answered with no name):
--   the minimap cannot be asked what it shows, so a spot never says whether its node is up.
local _, NS = ...
local G, U = NS.Game, NS.U
local S = {}
NS.Spots = S

-- FARM-42c (11-21, Idlewood herbing a grey Peacebloom: "i need something on the hud that instead of the symbol for the
-- herb or ore that does NOT give a skill up we need one icon for 'do not herb or mine this' that STAYS on the hud so
-- that a gold circle saying its there does not show up when the other icons fade. it should just cover the gold dot
-- completely by like a red filled in circle 100% opacity"): with "Only spots that give skill" on, a node that gives no
-- skill (grey: its skill + 100 or more; or above his rank) is a solid red circle, a little bigger than the game's dot,
-- fully opaque, over it: it never fades, hides near or waits as checked, on the minimap and the HUD alike.
-- FARM-42d (11-21, the first look: "these need to be way more inconspicuous, way smaller ... maybe darker to blend in
-- more? or maybe just black instead of red this is an eye sore"; "whatever a good color that will blend in with the
-- background"): small, a dark earth colour, still fully opaque over the dot.
S.SIZE_COVER = 10
S.COVER_COLOR = {0.20, 0.16, 0.11, 1}
S.COVER_TEX = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'      -- a filled circle, painted
S.covers, S.coverShown = {}, 0
S.PREPARE = 0.25             -- seconds between looks at which spots are near enough (ours); placed every frame
S.REBUILD = 60               -- seconds a zone's list stands before it is made again (ours; a change makes it at once)
S.MAX = 80                   -- icons at most (ours)
S.SIZE_MAP, S.SIZE_HUD = 12, 12             -- FARM-42b: the HUD's no bigger
S.checked = {}                               -- spot id -> when he was last within the hide distance with its finder on
-- CITY-08g (11-23, the whole-process review): the checked spots are kept in the saved file, so a /reload while gathering
-- never leads back to nodes just found empty; a time from before (or from another clock) older than an hour goes
S.CHECKED_KEEP = 3600
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function()
    if type(ArthasForever2DB) ~= 'table' then return end
    local t = type(ArthasForever2DB.spotsChecked) == 'table' and ArthasForever2DB.spotsChecked or {}
    local now = G.clock()
    for id, at in pairs(t) do
        if type(at) ~= 'number' or at > now or now - at > S.CHECKED_KEEP then t[id] = nil end
    end
    for id, at in pairs(S.checked) do t[id] = at end
    ArthasForever2DB.spotsChecked = t
    S.checked = t
end)
S.TEX = {mine = 'Interface\\Icons\\INV_Ore_Copper_01', herb = 'Interface\\Icons\\INV_Misc_Flower_02'}
S.FINDS = {['Find Minerals'] = 'mine', ['Find Herbs'] = 'herb'}
S.FINDER_SPELLS = {[2580] = 'mine', [8388] = 'mine', [2383] = 'herb', [8387] = 'herb'}
S.pins, S.ours, S.icons = {}, setmetatable({}, {__mode = 'k'}), {}
S.list, S.listKey, S.listAt = nil, nil, 0

-- The kinds this character gathers, by its rank: {mine = rank, herb = rank}.
function S.kinds(key)
    local sk = NS.store and NS.store:get('skills', key or G.charKey()) or {}
    local out = {}
    if type(sk.Mining) == 'table' and (sk.Mining.rank or 0) > 0 then out.mine = sk.Mining.rank end
    if type(sk.Herbalism) == 'table' and (sk.Herbalism.rank or 0) > 0 then out.herb = sk.Herbalism.rank end
    return out
end
local function greyAfter() return (NS.Gather and NS.Gather.GREY_AFTER) or 100 end

-- The spots of the zone this character may want: {kind, node, item, wx, wy, continent}.
-- FARM-47 (11-24: "none, 1, 2, or all 3 can be switched on ... so one of them can't cancel out the other 2"): the three
-- buttons, any together: a node shows when any button on wants it (money, skill, what he farms), else a dark dot; none
-- on, all show. A bingo node (FARM-47a) always shows, ringed in gold. (was: skill-only and farm-only covering apart)
-- yield (11-27, his stutter report: "spots look" 108 ms once a minute, about 1,250 spots made in one frame): a pause
-- every S.BUILD_STEP spots and each node kind, the list made over frames (S.stepBuild)
S.BUILD_STEP = 100
S.BUILD_MS = 3              -- ms of it a frame (ours)
function S.build(here, kinds, skillOnly, target, money, farmOn, yield)
    local out = {}
    local zone = here and here.zone
    local rows = zone and NS.NodeData and NS.NodeData.nodes and NS.NodeData.nodes[zone] or {}
    local values = NS.Farming and NS.Farming.nodeValues and NS.Farming.nodeValues(zone, kinds) or {}      -- bingo always
    local farm = farmOn ~= false and target or nil
    local anyOn = (money and true) or (skillOnly and true) or (farm and true) or false
    for _, r in ipairs(rows) do
        local kind, name, need = r[1], r[2], tonumber(r[3]) or 0
        local rank = kinds[kind]
        -- FARM-42e: leveling mode too (a gather ask for it or not): "Skill ups" shows only what levels the skill
        local base = NS.Gather and NS.Gather.colourBase and NS.Gather.colourBase(need) or need      -- FARM-32b
        local noSkill = rank and (rank < need or rank >= base + greyAfter())
        local val = values[name] or {}
        local isFarm = farm and kind == farm.kind and NS.Farming and NS.Farming.nodeGives and NS.Farming.nodeGives(r, farm.item)
        local show = not anyOn or (money and val.money) or (skillOnly and not noSkill) or (isFarm and true) or false
        if val.bingo then show = true end
        local cover = (not show) or nil
        if rank and (rank >= need or cover) and NS.Route and NS.Route.nodeSpots then
            local item = type(r[8]) == 'table' and r[8][1] or nil
            for _, s in ipairs(NS.Route.nodeSpots(here.map, zone, kind, name) or {}) do
                out[#out + 1] = {kind = kind, node = name, item = item, wx = s.wx, wy = s.wy, continent = s.continent,
                    id = string.format('%s|%d|%d', name, math.floor(s.wx), math.floor(s.wy)), cover = cover,
                    cwx = s.cwx, cwy = s.cwy, spread = s.spread,                                   -- FARM-42j
                    bingo = val.bingo, money = val.money}                                         -- FARM-47a
                if yield and #out % S.BUILD_STEP == 0 then yield() end
            end
        end
        if yield then yield() end
    end
    return out
end
-- The list in the making, a slice of S.BUILD_MS a call; the one shown stays until it is done.
function S.stepBuild()
    local co = S.buildCo
    if not co then return end
    local clock = rawget(_G, 'debugprofilestop')
    local start = clock and clock() or 0
    repeat
        local ok, res = coroutine.resume(co)
        if not ok then S.buildCo = nil; return end
        if coroutine.status(co) == 'dead' then
            S.list, S.listKey, S.listAt = res, S.buildKey, S.buildAt
            S.buildCo = nil
            return
        end
    until not clock or clock() - start >= S.BUILD_MS
end

-- Which kinds the game is tracking now (its finder on).
function S.tracked()
    local out = {}
    for _, t in ipairs(NS.Hud and NS.Hud.trackList and NS.Hud.trackList() or {}) do
        if t.active then
            local k = S.FINDS[t.name] or S.FINDER_SPELLS[t.spell or 0]
            if k then out[k] = true end
        end
    end
    return out
end

-- FARM-42g (11-21: "can you just remember where the herbs and ore's are at and keep them on the map and keep the icon on
-- the hud as i switch back and forth between ore and herb? its annoying watching them app[ear]"): with a tracking
-- switcher flipping Find Minerals and Find Herbs, a kind whose finder was on within the last S.SWITCH_HOLD seconds still
-- counts as on while the other finder is, so its spots near him stay as they were through each flip instead of popping
-- in and out. With no finder on at all a kind is off at once (FARM-42: the spots come back). The game's own dots of the
-- kind switched off still go: the game never says where they are (FARM-41c), so none can be kept.
S.SWITCH_HOLD = 30           -- seconds (ours)
S.lastOn = {}
function S.trackedHeld(now)
    local on = S.tracked()
    for k in pairs(on) do S.lastOn[k] = now end
    if next(on) ~= nil then
        for k, at in pairs(S.lastOn) do
            if not on[k] and now - at <= S.SWITCH_HOLD then on[k] = true end
        end
    end
    return on
end

-- The picture for a node: its ore's or herb's own icon, else a plain one of its kind.
function S.icon(s)
    local key = tostring(s.item or s.kind)
    local t = S.icons[key]
    if t == nil then
        t = s.item and (G.call('C_Item.GetItemIconByID', s.item) or G.call('GetItemIcon', s.item)) or nil
        S.icons[key] = t or false
    end
    return t or S.TEX[s.kind]
end

function S.pin(i)
    local p = S.pins[i]
    if p then return p end
    local f = CreateFrame('Frame', nil, _G.Minimap)
    f:SetSize(S.SIZE_MAP, S.SIZE_MAP)
    if f.EnableMouse then f:EnableMouse(false) end
    local t = f:CreateTexture(nil, 'ARTWORK')
    t:SetAllPoints()
    if t.SetTexCoord then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    p = {f = f, t = t}
    S.pins[i] = p
    S.ours[f] = true
    return p
end
function S.hideFrom(n)
    if n <= 1 then S.shown = 0; S.hideCoversFrom(1) end
    for i = n, #S.pins do S.pins[i].f:Hide() end
end

-- FARM-42c: a red cover.
function S.cover(i)
    local p = S.covers[i]
    if p then return p end
    local mm = _G.Minimap
    local f = CreateFrame('Frame', nil, mm)
    f:SetSize(S.SIZE_COVER, S.SIZE_COVER)
    if f.EnableMouse then f:EnableMouse(false) end
    if f.SetFrameLevel and mm and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 8) end
    local t = f:CreateTexture(nil, 'OVERLAY')
    t:SetAllPoints()
    t:SetTexture(S.COVER_TEX)
    if t.SetVertexColor then t:SetVertexColor(unpack(S.COVER_COLOR)) end                -- FARM-42d
    p = {f = f, t = t}
    S.covers[i] = p
    S.ours[f] = true
    return p
end
-- FARM-42j (11-23: "when 2 or more gathermate2 points are like on eachother, overlapping. can you expand the cover dot to
-- cover the red circles in gathermate2"): a dark dot sits at the middle of the points its spot stands for and reaches
-- over each; while GatherMate2 draws its tracking rings on the minimap it is at least a ring's size. Its ring is 12
-- across on screen whatever the minimap's scale, set 1 left and 1 up (GatherMate2's Display.lua), drawn below ours.
S.GM_RING, S.GM_SHIFT = 12, 1.5
function S.gmRings(hud)
    local gm = rawget(_G, 'GatherMate2')
    local ok, p = pcall(function() return gm.db.profile end)
    if not ok or type(p) ~= 'table' or not p.showMinimap then return nil end
    local show = p.trackShow
    if show == nil or show == 'never' then return nil end
    if hud and not (NS.Hud and NS.Hud.layerOn and NS.Hud.layerOn('gathermate')) then return nil end     -- FARM-40e: faded
    local meth = NS.Hud and NS.Hud.meth
    local scale = meth and meth(_G.Minimap, 'GetScale') or 1
    if type(scale) ~= 'number' or scale <= 0 then scale = 1 end
    return {yards = tonumber(p.trackDistance) or 100, active = show == 'active', r = (S.GM_RING / 2) / scale + S.GM_SHIFT}
end
function S.coverSize(s, d, v, gm)
    local spread = s.spread or 0
    local r = S.SIZE_COVER / 2
    if gm and d <= gm.yards + spread and (not gm.active or (S.trackedNow and S.trackedNow[s.kind])) then
        r = math.max(r, gm.r)
    end
    return math.floor(2 * (r + spread * v.ppy) + 0.5)
end
S.mid = {}
function S.hideCoversFrom(n)
    if n <= 1 then S.coverShown = 0 end
    for i = n, #S.covers do S.covers[i].f:Hide() end
end

-- FARM-42f (11-21: "is there anyway on the HUD to have a circle, faint circle so i know how short i can approach an
-- herb/ore when checking if its there?"; asked whether it should sit at "Hide a spot within N yd": "ok i like that"): a
-- thin faint ring on the HUD around him at the hide distance, while a finder of a kind he gathers is on. Inside it a
-- spot's icon goes and the game's own dot says whether the node is there. The game never says its own pickup range
-- (FARM-41c): where the dots pop in against the ring tells him, and the one setting moves the ring and the hiding alike.
-- Never on the minimap in the corner; none when the ring would pass the HUD's edge.
S.RING_SEGS = 72             -- straight pieces in the ring (ours)
S.RING_THICK = 1.5           -- its line, in pixels (ours)
S.ring = {lines = {}, shown = false}
function S.ringLine(i)
    local R = S.ring
    local l = R.lines[i]
    if l ~= nil then return l or nil end
    local mm = _G.Minimap
    if not R.frame then
        local f = CreateFrame('Frame', nil, mm)
        f:SetAllPoints(mm)
        if f.EnableMouse then f:EnableMouse(false) end
        if f.SetFrameLevel and mm and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 6) end
        R.frame = f
        S.ours[f] = true                                   -- FARM-40a: never faded with the minimap's other things
    end
    l = R.frame.CreateLine and R.frame:CreateLine(nil, 'OVERLAY') or nil
    if l then
        if l.SetThickness then l:SetThickness(S.RING_THICK) end
        if l.SetColorTexture then l:SetColorTexture(1, 1, 1, 1) end
    end
    R.lines[i] = l or false
    return l
end
function S.hideRing()
    local R = S.ring
    if R.shown then
        for _, l in pairs(R.lines) do if l then l:Hide() end end
        if R.frame then R.frame:Hide() end
    end
    R.shown, R.r = false, nil
end
-- The ring's radius in the minimap's pixels now, or nil when none shows.
function S.ringRadius(v)
    local o = S.opts
    if not (v and S.hud and o.ringOn and (o.ringAlpha or 0) > 0 and S.finderOn and o.near) then return nil end
    local r = o.near * v.ppy
    if r <= 0 or r > math.min(v.w, v.h) / 2 then return nil end
    return r
end
function S.drawRing(v)
    local R, o = S.ring, S.opts
    local r = S.ringRadius(v)
    if not r then return S.hideRing() end
    if R.shown and R.r == r and R.a == o.ringAlpha and R.w == v.w and R.h == v.h then return end
    local cx, cy, a = v.w / 2, v.h / 2, o.ringAlpha / 100
    local tau = 2 * math.pi
    for i = 1, S.RING_SEGS do
        local l = S.ringLine(i)
        if l then
            local t1, t2 = (i - 1) / S.RING_SEGS * tau, i / S.RING_SEGS * tau
            l:SetStartPoint('BOTTOMLEFT', R.frame, cx + r * math.cos(t1), cy + r * math.sin(t1))
            l:SetEndPoint('BOTTOMLEFT', R.frame, cx + r * math.cos(t2), cy + r * math.sin(t2))
            l:SetAlpha(a)
            l:Show()
        end
    end
    if R.frame then R.frame:Show() end
    R.shown, R.r, R.a, R.w, R.h = true, r, o.ringAlpha, v.w, v.h
end

-- FARM-42i (11-21: "how would you adjust it so that we know where to go to find the next ore/herb? ... so we have a target
-- to go to"; the picture: "yes build the picture its great", the other spot icons "gone entirely so only the target
-- shows"; the arrow: "no"; "i'm just leveling most of the time ... the whole point of this is just not miss nodes i can
-- level up on"): "Lead me to the next spots", always on since 11-23 (FARM-43a): one marker on the HUD, the node's own picture in a gold frame with the yards under it, at the place to
-- walk to next: of the spots he is tracking (with "Only spots that give skill", those that give skill) not checked
-- within the last 10 minutes and beyond his tracking range, the one whose walk checks the most spots a yard (its yards
-- over the spots within the range of it). Past the HUD's edge it sits on the rim, pointing the way. Within the range of
-- it, it is checked and the next one is picked; it stays put unless another is clearly better (a quarter). The HUD shows
-- no other spot icons: the game's own dots within the range, the dark dots, the ring and the marker.
S.TARGET_SIZE = 22           -- px (ours)
S.TARGET_EVERY = 2           -- seconds between two picks (ours); at once when it is checked
S.TARGET_NEAREST = 60        -- unchecked spots weighed, the nearest (ours)
S.TARGET_KEEP = 0.75         -- another wins only at under three quarters of the walk a spot (ours)
S.target, S.targetAt = nil, 0
function S.targetFrame()
    if S.tf then return S.tf end
    local mm = _G.Minimap
    local f = CreateFrame('Frame', nil, mm)
    f:SetSize(S.TARGET_SIZE, S.TARGET_SIZE)
    if f.EnableMouse then f:EnableMouse(false) end
    if f.SetFrameLevel and mm and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 9) end
    local border = f:CreateTexture(nil, 'BORDER')
    border:SetPoint('TOPLEFT', f, 'TOPLEFT', -2, 2)
    border:SetPoint('BOTTOMRIGHT', f, 'BOTTOMRIGHT', 2, -2)
    if border.SetColorTexture then border:SetColorTexture(1, 0.82, 0, 0.95) end
    local t = f:CreateTexture(nil, 'ARTWORK')
    t:SetAllPoints()
    if t.SetTexCoord then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    local text = f:CreateFontString(nil, 'OVERLAY', 'GameFontNormalSmall')
    text:SetPoint('TOP', f, 'BOTTOM', 0, -2)
    S.tf = {f = f, t = t, text = text}
    S.ours[f] = true
    return S.tf
end
function S.hideTarget()
    if S.tf and S.tf.f:IsShown() then S.tf.f:Hide() end
end
local function checkedNow(s, now)
    local o, seen = S.opts, S.checked[s.id]
    return o.checkedOn and seen ~= nil and now - seen < o.checkedFor
end
function S.pickTarget(here, want, now)
    local o = S.opts
    if not (S.hud and o.targetOn and S.finderOn) or S.coversOnly then S.target = nil; return end   -- FARM-46a
    local cur = S.target
    if cur and checkedNow(cur, now) then cur = nil end
    if cur and now - (S.targetAt or 0) < S.TARGET_EVERY then return end
    local list = {}
    for _, s in ipairs(S.list or {}) do
        if want[s.kind] and not s.cover and S.trackedNow and S.trackedNow[s.kind] and not checkedNow(s, now)
                and (not s.continent or not here.continent or s.continent == here.continent) then
            local dn, de = s.wx - here.wx, s.wy - here.wy
            local d = math.sqrt(dn * dn + de * de)
            if d > o.near then list[#list + 1] = {s = s, d = d} end
        end
    end
    table.sort(list, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.s.id < b.s.id end)
    for i = #list, S.TARGET_NEAREST + 1, -1 do list[i] = nil end
    local r2 = o.near * o.near
    local best, curScore
    for _, a in ipairs(list) do
        local n = 0
        for _, b in ipairs(list) do
            local dn, de = a.s.wx - b.s.wx, a.s.wy - b.s.wy
            if dn * dn + de * de <= r2 then n = n + 1 end
        end
        a.n, a.score = n, a.d / n
        if not best or a.score < best.score then best = a end
        if cur and a.s.id == cur.id then curScore = a.score end
    end
    S.targetAt = now
    if cur and curScore and best and best.s.id ~= cur.id and best.score >= curScore * S.TARGET_KEEP then return end
    S.target, S.targetN = best and best.s or nil, best and best.n or nil
end
-- Where a world place lands on the minimap, in pixels from its centre (no edge).
function S.offset(v, here, s)
    local north, east = s.wx - here.wx, here.wy - s.wy          -- Q-MAP-05: wx is north, wy is west
    local sx, sy = east, north
    if v.c then sx, sy = east * v.c + north * v.s, -east * v.s + north * v.c end
    return sx * v.ppy, sy * v.ppy
end
function S.drawTarget(v, here)
    local t = S.target
    if not (t and S.hud and v) then S.targetRim = nil; return S.hideTarget() end
    local x, y = S.offset(v, here, t)
    local rim = math.min(v.w, v.h) / 2 - S.TARGET_SIZE
    local r = math.sqrt(x * x + y * y)
    S.targetRim = r > rim
    if r > rim and r > 0 then x, y = x * rim / r, y * rim / r end
    local p = S.targetFrame()
    p.f:ClearAllPoints()
    p.f:SetPoint('CENTER', _G.Minimap, 'BOTTOMLEFT', v.w / 2 + x, v.h / 2 + y)
    local tex = S.icon(t)
    if p.tex ~= tex then p.t:SetTexture(tex); p.tex = tex end
    local dn, de = t.wx - here.wx, t.wy - here.wy
    p.yards = math.floor(math.sqrt(dn * dn + de * de) + 0.5)
    p.text:SetText(p.yards .. ' yd')
    p.f:Show()
end

-- How a world place lands on the minimap now: one look at its size, zoom, turn and his facing for all spots.
-- OTHER-14 (11-27, his stutter reports: the spots and the quest dots made a new view each frame): the view is made again
-- only when something in it changed (the size, the zoom, the shape, the turning and his facing); else the last one.
local viewWas
function S.view(hud)
    local mm = _G.Minimap
    local meth = NS.Hud and NS.Hud.meth
    local w, h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
    if type(w) ~= 'number' or type(h) ~= 'number' or w <= 0 then return nil end
    local ppy = w / NS.Hud.minimapYards()
    local round = not hud and G.call('GetMinimapShape') ~= 'SQUARE'
    local rot = G.call('C_CVar.GetCVar', 'rotateMinimap') or G.call('GetCVar', 'rotateMinimap')
    local c, sn
    if tostring(rot or '0') == '1' then
        local f = G.call('GetPlayerFacing')
        if type(f) == 'number' and G.call('issecretvalue', f) ~= true then c, sn = math.cos(f), math.sin(f) end
    end
    local v = viewWas
    if v and v.w == w and v.h == h and v.ppy == ppy and v.round == round and v.c == c and v.s == sn then return v end
    v = {w = w, h = h, ppy = ppy, round = round, c = c, s = sn}
    viewWas = v
    return v
end
function S.point(v, here, s)
    local x, y = S.offset(v, here, s)
    if v.round then
        if x * x + y * y > (v.w / 2) * (v.w / 2) then return nil end
    elseif math.abs(x) > v.w / 2 or math.abs(y) > v.h / 2 then
        return nil
    end
    return v.w / 2 + x, v.h / 2 + y
end

-- How much of a spot shows at d yards (o: the switches), or nil when it is gone.
function S.alpha(d, kind, o)
    if o.hideNear and d <= o.near and S.trackedNow and S.trackedNow[kind] then return nil end
    if d > o.far then
        if o.farStyle == 'hidden' then return nil end
        if o.farStyle == 'shown' then return 1 end
        return o.start
    end
    if o.fade and d > o.full then
        local span = o.far - o.full
        if span <= 0 then return 1 end
        return o.start + (1 - o.start) * (o.far - d) / span
    end
    return 1
end

-- The slow look (four times a second): what is wanted, the zone's list, the finders on, and the spots near enough
-- to land on the minimap, the switches read once.
S.cand, S.opts = {}, {}
function S.prepare()
    S.active = false
    local Hd = NS.Hud
    local mm = _G.Minimap
    if not (Hd and Hd.spotOpt and mm and NS.Pos) then return end
    local hud = Hd.on and true or false
    local key = G.charKey()
    local kinds = S.kinds(key)
    local want = {mine = kinds.mine and Hd.spotOpt(hud and 'oreHud' or 'oreMap'),
        herb = kinds.herb and Hd.spotOpt(hud and 'herbHud' or 'herbMap')}
    local FG = NS.Farming
    local tg = FG and FG.target and FG.target() or nil                                          -- FARM-46
    S.coversOnly = nil
    if tg then
        -- FARM-47: the other kind stays (the buttons decide each node); FARM-46a (11-22, his partner's HUD off and the minimap's spots off: "can you make sure that non tin or whatever we
        -- are farming gets hidden?"): farming one item, the other nodes' dark dots show whatever the spot switches say;
        -- the farmed item's own icons keep to them
        if kinds[tg.kind] and not want[tg.kind] then want[tg.kind], S.coversOnly = true, true end
    end
    if not (want.mine or want.herb) or G.flying() or G.call('UnitIsDeadOrGhost', 'player') or G.call('IsInInstance') then
        return
    end
    local here = NS.Pos.hereNow()
    if not (here and here.wx) then return end
    local skillOnly = Hd.spotOpt('skillOnly') and true or false
    local moneyOn = Hd.spotOpt('money') and true or false                                       -- FARM-47
    local farmOn = Hd.spotOpt('farmOnly') and true or false
    local lk = table.concat({tostring(here.map), tostring(here.zone), tostring(kinds.mine), tostring(kinds.herb),
        tostring(skillOnly), tostring(moneyOn), tostring(farmOn), tostring(tg and tg.item)}, '|')
    local now = G.clock()
    if lk ~= S.listKey or now - S.listAt > S.REBUILD then
        if not (S.buildCo and S.buildKey == lk) then
            local a = {here, kinds, skillOnly, tg, moneyOn, farmOn}
            S.buildKey, S.buildAt = lk, now
            S.buildCo = coroutine.create(function() return S.build(a[1], a[2], a[3], a[4], a[5], a[6], coroutine.yield) end)
        end
        S.stepBuild()
    end
    if now - (S.trackAt or 0) > 2 then S.trackedNow, S.trackAt = S.trackedHeld(now), now end      -- FARM-42g
    local o = S.opts
    o.near, o.far, o.farStyle, o.hideNear = Hd.spotOpt('near'), Hd.spotOpt('far'), Hd.spotOpt('farStyle'), Hd.spotOpt('hideNear')
    o.fade, o.full, o.start = Hd.spotOpt('fade'), Hd.spotOpt('full'), (Hd.spotOpt('start') or 30) / 100
    o.checkedOn, o.checkedFor = Hd.spotOpt('checked'), (Hd.spotOpt('checkedMin') or 5) * 60
    o.ringOn, o.ringAlpha = Hd.spotOpt('ring'), Hd.spotOpt('ringAlpha')                        -- FARM-42f
    o.targetOn = Hd.spotOpt('target') and true or false                                       -- FARM-42i
    o.gm = S.gmRings(hud)                                                                     -- FARM-42j
    -- FARM-42l (11-23: "just don't show ANYTHING outside of that circle that isn't turned 'ON'"): on the HUD, past the
    -- tracking range a dark dot has no game dot to cover; it shows there only over GatherMate2's own icons, when those
    -- are switched on for the HUD
    o.trackYards = Hd.TRACK_YARDS or 185
    o.gmPins = not hud or (Hd.layerOn and Hd.layerOn('gathermate')) or false
    S.finderOn = S.trackedNow and ((want.mine and S.trackedNow.mine) or (want.herb and S.trackedNow.herb)) and true or false
    o.max = hud and Hd.spotOpt('hudMax') or S.MAX
    S.hud, S.size = hud, hud and S.SIZE_HUD or S.SIZE_MAP
    -- near enough to land on the minimap: within its corner's reach, and a little more for the walk until the next look
    local reach = (Hd.minimapYards and Hd.minimapYards() or 467) * 0.75 + 40
    local cand = S.cand
    for i = #cand, 1, -1 do cand[i] = nil end
    for _, s in ipairs(S.list or {}) do
        if want[s.kind] and (not s.continent or not here.continent or s.continent == here.continent) then
            local dn, de = s.wx - here.wx, s.wy - here.wy
            local d2 = dn * dn + de * de
            if d2 <= reach * reach then cand[#cand + 1] = s end
            -- FARM-42b: within the hide distance with its finder on, the spot is checked (never a cover: FARM-42c)
            if not s.cover and S.trackedNow and S.trackedNow[s.kind] and d2 <= o.near * o.near then S.checked[s.id] = now end
        end
    end
    S.pickTarget(here, want, now)                                                              -- FARM-42i
    S.active = true
    S.last = nil                          -- placed again at the next draw
end

-- The quick part, every frame: the near spots placed, only when he moved, turned or the minimap changed.
S.last = nil
function S.draw()
    if not S.active then
        if S.shown ~= 0 then S.hideFrom(1) end
        if S.ring.shown then S.hideRing() end
        S.hideTarget()
        return
    end
    local here = NS.Pos.hereNow()
    if not (here and here.wx) then return end
    local v = S.view(S.hud)
    if not v then S.hideRing(); return S.hideFrom(1) end
    S.drawRing(v)                                                      -- FARM-42f: drawn again only when it changed
    local L = S.last
    if L and L.wx == here.wx and L.wy == here.wy and L.c == v.c and L.s == v.s and L.w == v.w and L.ppy == v.ppy then return end
    S.last = {wx = here.wx, wy = here.wy, c = v.c, s = v.s, w = v.w, ppy = v.ppy}
    local mm, o, size = _G.Minimap, S.opts, S.size
    local now = G.clock()
    -- the spots that show, nearest first (FARM-42b: the HUD keeps the nearest few)
    local show = S.showList or {}
    S.showList = show
    local m, c = 0, 0
    local covers = S.coverList or {}
    S.coverList = covers
    for _, s in ipairs(S.cand) do
        local dn, de = s.wx - here.wx, s.wy - here.wy
        local d = math.sqrt(dn * dn + de * de)
        local seen = o.checkedOn and S.checked[s.id]
        if s.cover then
            -- FARM-42c: a red cover wherever it lands on the minimap, always fully shown
            -- FARM-42j: at the middle of its points, over each of them (and GatherMate2's rings)
            local at = s
            if s.cwx then at = S.mid; at.wx, at.wy = s.cwx, s.cwy end
            local x, y = S.point(v, here, at)
            if x and S.hud and not o.gmPins and d > (o.trackYards or 185) then x = nil end            -- FARM-42l
            if x and c < S.MAX then
                c = c + 1
                local e = covers[c] or {}
                covers[c] = e
                e.x, e.y, e.size = x, y, S.coverSize(s, d, v, o.gm)
            end
        -- within the hide distance the hide switch says; beyond it a checked spot waits out its minutes; on the HUD
        -- only the marker (FARM-42i)
        elseif not S.hud and not S.coversOnly and not (seen and now - seen < o.checkedFor and d > o.near) then
            local a = S.alpha(d, s.kind, o)
            if a then
                local x, y = S.point(v, here, s)
                if x then
                    m = m + 1
                    local e = show[m] or {}
                    show[m] = e
                    e.s, e.d, e.a, e.x, e.y = s, d, a, x, y
                end
            end
        end
    end
    for i = #show, m + 1, -1 do show[i] = nil end
    table.sort(show, function(a, b) return a.d < b.d end)
    local n = math.min(m, o.max or S.MAX, S.MAX)
    for i = 1, n do
        local e = show[i]
        local p = S.pin(i)
        if p.size ~= size then p.f:SetSize(size, size); p.size = size end
        p.f:ClearAllPoints()
        p.f:SetPoint('CENTER', mm, 'BOTTOMLEFT', e.x, e.y)
        local tex = S.icon(e.s)
        if p.tex ~= tex then p.t:SetTexture(tex); p.tex = tex end
        p.f:SetAlpha(e.a)
        p.f:Show()
    end
    S.shown = n
    S.hideFrom(n + 1)
    for i = 1, c do
        local e = covers[i]
        local p = S.cover(i)
        local sz = e.size or S.SIZE_COVER
        if p.size ~= sz then p.f:SetSize(sz, sz); p.size = sz end                     -- FARM-42j
        p.f:ClearAllPoints()
        p.f:SetPoint('CENTER', mm, 'BOTTOMLEFT', e.x, e.y)
        p.f:SetAlpha(1)
        p.f:Show()
    end
    for i = #covers, c + 1, -1 do covers[i] = nil end
    S.coverShown = c
    S.hideCoversFrom(c + 1)
    S.drawBingo(v, here)                                               -- FARM-47a
    S.drawTarget(v, here)                                              -- FARM-42i
end

-- FARM-47a: a gold ring round each bingo node in reach (its middle clear: the game's own dot shows inside it).
S.BINGO_SIZE, S.BINGO_EDGE = 20, 2
S.rings = {}
function S.bingoRing(i)
    local r = S.rings[i]
    if r then return r end
    local mm = _G.Minimap
    local f = CreateFrame('Frame', nil, mm)
    f:SetSize(S.BINGO_SIZE, S.BINGO_SIZE)
    if f.EnableMouse then f:EnableMouse(false) end
    if f.SetFrameLevel and mm and mm.GetFrameLevel then f:SetFrameLevel((mm:GetFrameLevel() or 1) + 9) end
    local e = S.BINGO_EDGE
    local edges = {}
    for _, side in ipairs({'TOP', 'BOTTOM', 'LEFT', 'RIGHT'}) do
        local t = f:CreateTexture(nil, 'OVERLAY')
        if t.SetColorTexture then t:SetColorTexture(1, 0.82, 0, 1) end
        if side == 'TOP' or side == 'BOTTOM' then
            t:SetPoint(side .. 'LEFT', f, side .. 'LEFT', 0, 0); t:SetPoint(side .. 'RIGHT', f, side .. 'RIGHT', 0, 0); t:SetHeight(e)
        else
            t:SetPoint('TOP' .. side, f, 'TOP' .. side, 0, 0); t:SetPoint('BOTTOM' .. side, f, 'BOTTOM' .. side, 0, 0); t:SetWidth(e)
        end
        edges[#edges + 1] = t
    end
    r = {f = f, edges = edges}
    S.rings[i] = r
    S.ours[f] = true
    return r
end
function S.drawBingo(v, here)
    local n = 0
    local mm = _G.Minimap
    for _, s in ipairs(S.cand or {}) do
        if s.bingo and n < 6 then
            local x, y = S.point(v, here, s)
            if x then
                n = n + 1
                local r = S.bingoRing(n)
                r.f:ClearAllPoints()
                r.f:SetPoint('CENTER', mm, 'BOTTOMLEFT', x, y)
                r.f:Show()
            end
        end
    end
    for i = n + 1, #S.rings do S.rings[i].f:Hide() end
    S.bingoShown = n
end

-- One full look and draw (a switch changed, and the tests).
function S.update()
    S.prepare()
    S.last = nil
    S.draw()
end

-- A switch changed: the list is made again at the next draw.
function S.refresh() S.listKey = nil end

-- FARM-42g: each switch is seen as it happens (a switcher may flip faster than the two-second look)
G.on('MINIMAP_UPDATE_TRACKING', function()
    pcall(function()
        local now = G.clock()
        S.trackedNow, S.trackAt = S.trackedHeld(now), now
    end)
end)

-- Every frame: the quick part; four times a second the slow look first.
G.on('PLAYER_LOGIN', function()
    local f = CreateFrame('Frame')
    S.acc = 0
    f:SetScript('OnUpdate', function(_, elapsed)
        local O = NS.Readouts
        local measure = O and O.measure
        S.acc = S.acc + (elapsed or 0)
        if S.acc >= S.PREPARE then
            S.acc = 0
            if measure then pcall(measure, 'spots look', S.prepare) else pcall(S.prepare) end
        end
        if S.buildCo then
            if measure then pcall(measure, 'spots build', S.stepBuild) else pcall(S.stepBuild) end
        end
        if measure then pcall(measure, 'spots', S.draw) else pcall(S.draw) end
    end)
    S.driver = f
end)
