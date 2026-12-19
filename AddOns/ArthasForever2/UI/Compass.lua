-- Compass: the bar at the top centre of the screen (RULES.md UI-56; 11-25: "the compasss bar is AWESOME i want it at the
-- top center of the screen and completely replace the arrow in our companion"; "1. 180. 2. yards. 3. leave it alone. 4
-- just show the details no clicking, make it clickthrough. 5 yeah like 2nd floors, on top of towers, down in cave ...
-- 6. don't need the 2 next stop i just need the 1 next stop. no nearest city"; the look picked: F2, the glass ribbon).
-- 180 degrees wide, the cardinal letters and ticks turning as he turns; on it the one next stop as a crystal in its
-- task's colour with its name and yards, his partner and party, a quest's kill area as a band, his corpse when dead.
-- It shows what the arrow follows (UI/Arrow.lua A.shown): the beacon, the compass and the companion lead to one place.
local _, NS = ...
local G = NS.Game
local CP = {}
NS.Compass = CP

CP.W, CP.BAR_H = 560, 30        -- the bar, in pixels (ours)
CP.TOP = -6                     -- its distance from the top of the screen (ours)
CP.SPAN = math.pi               -- 180 degrees across it
CP.EVERY = 0.05                 -- seconds between two looks (ours)
CP.UPDOWN = 4                   -- yards above or below him that count as another floor (ours)
CP.AREA_NEAR = 250              -- yards round the stop whose spawn spots make its kill area (ours)
CP.ICONS = 'Interface\\AddOns\\ArthasForever2\\UI\\Icons\\'
-- ROUTE-20 (A1 "but with different colors like A2 for different things"): one colour a task, the beacon's too
CP.KIND_COLOR = {quest = {1, 0.82, 0}, town = {0.31, 0.64, 1}, train = {0.71, 0.55, 1}, travel = {0.09, 0.78, 0.68},
    partner = {0.89, 0.31, 0.55}, corpse = {0.88, 0.90, 0.94}}
CP.LETTERS = {{'N', 0}, {'NW', math.pi / 4}, {'W', math.pi / 2}, {'SW', 3 * math.pi / 4}, {'S', math.pi},
    {'SE', -3 * math.pi / 4}, {'E', -math.pi / 2}, {'NE', -math.pi / 4}}
CP.PARTY = 4

local W = {}
CP.widgets = W

-- The kind of a stop, for its colour: a quest's, training, travel, the partner's, else a town errand.
function CP.kind(row, guide)
    if guide and guide.leg and guide.leg.mode and guide.leg.mode ~= 'walk' then return 'travel' end
    local k = tostring(row and row.kind or '')
    if k:find('^quest') or k == 'level-back' or k == 'next-quest' then return 'quest' end
    if k:find('train') then return 'train' end
    if k:find('partner') or k:find('party') then return 'partner' end
    if k == 'hearth' or k == 'teleport' or k:find('flight') or k:find('inn') or k:find('boat') or k == 'next-city' then return 'travel' end
    if row then return 'town' end
    return 'quest'
end

-- Where on the bar a bearing relative to straight ahead falls (radians, left positive): x from its left edge, and
-- whether it is on the bar at all.
function CP.xOf(rel)
    local half = CP.SPAN / 2
    local x = CP.W / 2 - rel / half * (CP.W / 2)
    return x, math.abs(rel) <= half
end
local function norm(a)
    a = (a + math.pi) % (2 * math.pi) - math.pi
    if a <= -math.pi then a = a + 2 * math.pi end
    return a
end
CP.norm = norm

local function tex(parent, layer, file, w, h)
    local t = parent:CreateTexture(nil, layer or 'ARTWORK')
    if file then t:SetTexture(CP.ICONS .. file) end
    if w then t:SetSize(w, h or w) end
    return t
end
local function words(parent, size, justify)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size or 12, 'OUTLINE')
    fs:SetJustifyH(justify or 'CENTER')
    fs:SetWordWrap(false)
    return fs
end
-- F2: a dark glass middle fading out at both ends.
local function ribbon(f)
    local w = CP.W
    local fade = math.floor(w * 0.16)
    local parts = {}
    local function part(x, width, a1, a2)
        local t = f:CreateTexture(nil, 'BACKGROUND')
        t:SetPoint('TOPLEFT', f, 'TOPLEFT', x, 0)
        t:SetSize(width, CP.BAR_H)
        t:SetColorTexture(1, 1, 1, 1)
        local ok = false
        if t.SetGradient and type(CreateColor) == 'function' then
            ok = pcall(t.SetGradient, t, 'HORIZONTAL', CreateColor(0.05, 0.065, 0.085, a1), CreateColor(0.05, 0.065, 0.085, a2))
        end
        if not ok then t:SetColorTexture(0.05, 0.065, 0.085, math.max(a1, a2) * 0.8) end
        parts[#parts + 1] = t
    end
    part(0, fade, 0, 0.8)
    part(fade, w - 2 * fade, 0.8, 0.8)
    part(w - fade, fade, 0.8, 0)
    return parts
end

function CP.build()
    if W.frame then return W.frame end
    local f = CreateFrame('Frame', 'ArthasForever2Compass', UIParent)
    f:SetSize(CP.W, CP.BAR_H + 44)
    f:SetPoint('TOP', UIParent, 'TOP', 0, CP.TOP)
    if f.SetFrameStrata then f:SetFrameStrata('LOW') end
    if f.EnableMouse then f:EnableMouse(false) end                                   -- clicks pass through
    W.frame = f
    W.ribbon = ribbon(f)
    W.ticks = {}
    for i = 1, 24 do
        local t = f:CreateTexture(nil, 'ARTWORK')
        t:SetColorTexture(1, 1, 1, 0.55)
        t:SetSize(1, 5)
        t:Hide()
        W.ticks[i] = t
    end
    W.letters = {}
    for i, l in ipairs(CP.LETTERS) do
        local fs = words(f, #l[1] == 1 and 14 or 11)
        fs:SetText(l[1])
        if l[1] == 'N' then fs:SetTextColor(1, 1, 1, 1) else fs:SetTextColor(0.84, 0.86, 0.9, 1) end
        W.letters[i] = fs
    end
    W.notch = tex(f, 'OVERLAY', 'tri', 9, 6)
    W.notch:SetPoint('TOP', f, 'TOPLEFT', CP.W / 2, -CP.BAR_H + 1)
    -- a quest's kill area: a band over the bearings its spawns cover
    W.band = f:CreateTexture(nil, 'BORDER')
    W.band:SetColorTexture(1, 0.82, 0, 0.16)
    W.band:Hide()
    W.bandText = words(f, 10)
    W.bandText:SetTextColor(1, 0.9, 0.5, 1)
    -- the partner and the party
    W.party = {}
    for i = 1, CP.PARTY do
        local h = tex(f, 'ARTWORK', 'heart', 13, 13)
        h:SetVertexColor(0.89, 0.31, 0.55, 1)
        local n = words(f, 10)
        n:SetTextColor(1, 0.76, 0.86, 1)
        h:Hide(); n:Hide()
        W.party[i] = {heart = h, name = n}
    end
    -- the next stop: a crystal in its colour, its glow, ▲ or ▼, the chevron at the end, its name and yards
    W.glow = tex(f, 'ARTWORK', 'glow', 40, 40)
    W.mark = tex(f, 'OVERLAY', 'crystal', 18, 24)
    W.updown = tex(f, 'OVERLAY', 'tri', 9, 9)
    W.chevron = tex(f, 'OVERLAY', 'chevron', 10, 16)
    W.label = words(f, 12)
    for _, w in ipairs({W.glow, W.mark, W.updown, W.chevron, W.label}) do w:Hide() end
    -- UI-56: the details under the mouse, clicks passing through (motion only, where the game allows it)
    local hit = CreateFrame('Frame', nil, f)
    hit:SetSize(40, CP.BAR_H + 4)
    local motionOnly = hit.SetMouseClickEnabled and hit.SetMouseMotionEnabled
    if motionOnly then
        pcall(hit.SetMouseClickEnabled, hit, false)
        pcall(hit.SetMouseMotionEnabled, hit, true)
        hit:SetScript('OnEnter', function(self) CP.tip(self) end)
        hit:SetScript('OnLeave', function() if GameTooltip then pcall(GameTooltip.Hide, GameTooltip) end end)
    elseif hit.EnableMouse then
        hit:EnableMouse(false)
    end
    hit:Hide()
    W.hit = hit
    local since = 0
    f:SetScript('OnUpdate', function(_, elapsed)
        since = since + (elapsed or 0)
        if since < CP.EVERY then return end
        since = 0
        local ok, err = pcall(CP.update)
        if not ok and not CP.errSaid then CP.errSaid = true; G.say('compass failed: ' .. tostring(err)) end
    end)
    return f
end

-- Whether it shows: on unless switched off in Settings (UI-56); the companion's arrow comes back when it is off.
function CP.on()
    local s = NS.store and NS.store:get('settings', 'account')
    return not (type(s) == 'table' and s.noCompass)
end

-- His height and a place's, when the game gives both (UI-56: "2nd floors, on top of towers, down in cave").
function CP.updown(point)
    local z = point and tonumber(point.z)
    if not z then return nil end
    local _, _, pz = G.call('UnitPosition', 'player')
    pz = tonumber(pz)
    if not pz or pz == 0 or G.secret(pz) then return nil end
    local dz = z - pz
    if dz >= CP.UPDOWN then return 'up' end
    if dz <= -CP.UPDOWN then return 'down' end
    return nil
end

-- The kill area of a quest objective's stop: the bearings its spawn spots near the stop cover (min, max) or nil.
function CP.area(row, here, facing)
    local p = row and row.place
    local alts = p and p.alts
    if not (type(alts) == 'table' and #alts > 1 and NS.Arrow and NS.Arrow.locate and NS.Pos) then return nil end
    local A = NS.Arrow
    local centre = A.locate(p)
    local lo, hi
    for _, a in ipairs(alts) do
        local w = A.locate(a)
        local d = centre and NS.Pos.distance(centre, w)
        if d and d <= CP.AREA_NEAR then
            local aim = A.aim(here, w, facing)
            if aim and aim.rel then
                if not lo or aim.rel < lo then lo = aim.rel end
                if not hi or aim.rel > hi then hi = aim.rel end
            end
        end
    end
    if not lo or hi - lo < 0.05 then return nil end
    return lo, hi
end

local function place(w, x, y, anchor)
    w:ClearAllPoints()
    w:SetPoint(anchor or 'CENTER', W.frame, 'TOPLEFT', x, y)
    w:Show()
end

function CP.update()
    local f = W.frame
    if not f then return end
    local A = NS.Arrow
    if A and A.setCompass then A.setCompass(CP.on()) end                     -- the companion's arrow goes while it shows
    local facing = G.call('GetPlayerFacing')
    if not CP.on() or type(facing) ~= 'number' or G.secret(facing) then f:SetAlpha(0); return end   -- an instance: no way to tell
    f:SetAlpha(1)
    if A and A.draw then pcall(A.draw) end                                    -- the arrow's target, fresh
    local here = NS.Pos and NS.Pos.read() or {}
    local mid = -CP.BAR_H / 2
    -- the letters and ticks
    for i, l in ipairs(CP.LETTERS) do
        local x, on = CP.xOf(norm(l[2] - facing))
        if on and x > 10 and x < CP.W - 10 then place(W.letters[i], x, mid) else W.letters[i]:Hide() end
    end
    for k = 0, 23 do
        local t = W.ticks[k + 1]
        local x, on = CP.xOf(norm(k * math.pi / 12 - facing))
        if k % 3 ~= 0 and on and x > 6 and x < CP.W - 6 then place(t, x, -CP.BAR_H + 4, 'BOTTOM') else t:Hide() end
    end
    -- the partner and the party
    local n = 0
    for i = 1, CP.PARTY do
        local unit = 'party' .. i
        local e = W.party[i]
        local spot = G.call('UnitExists', unit) and NS.Find and NS.Find.partnerPlace and NS.Find.partnerPlace(unit) or nil
        local aim = spot and A and A.aim(here, spot, facing)
        if aim and aim.rel then
            local x, on = CP.xOf(aim.rel)
            if not on then x = aim.rel > 0 and 8 or CP.W - 8 end
            place(e.heart, x, mid)
            local nm = G.call('UnitName', unit)
            e.name:SetText((nm and not G.secret(nm)) and tostring(nm) or '')
            place(e.name, x, -CP.BAR_H - 6, 'TOP')
            n = n + 1
        else
            e.heart:Hide(); e.name:Hide()
        end
    end
    CP.partyShown = n
    -- the next stop (the arrow's), or his corpse while dead
    local shown = A and A.shown or {}
    local aim, title, point, tail = CP.target(here, facing)                       -- UI-56a: at the beacon
    local color
    local kind = CP.kind(shown.row, shown.guide)
    local corpse = CP.corpse and CP.corpse(here, facing)
    if corpse then aim, title, kind, point, tail = corpse.aim, 'Your corpse', 'corpse', nil, 0 end
    color = CP.KIND_COLOR[kind] or CP.KIND_COLOR.quest
    CP.shownKind = kind
    -- the kill area
    local lo, hi
    if not corpse and shown.row and tostring(shown.row.kind or ''):find('quest') then lo, hi = CP.area(shown.row, here, facing) end
    if lo then
        local x1, x2 = CP.xOf(hi), CP.xOf(lo)
        x1, x2 = math.max(0, x1), math.min(CP.W, x2)
        if x2 - x1 >= 6 then
            W.band:ClearAllPoints()
            W.band:SetPoint('TOPLEFT', f, 'TOPLEFT', x1, -2)
            W.band:SetSize(x2 - x1, CP.BAR_H - 4)
            W.band:Show()
            W.bandText:SetText(tostring(shown.row.placeName or 'Kill area'))
            W.bandText:SetWidth(math.max(40, x2 - x1))
            place(W.bandText, (x1 + x2) / 2, -CP.BAR_H - 20, 'TOP')
        else lo = nil end
    end
    if not lo then W.band:Hide(); W.bandText:Hide() end
    if not (aim and aim.rel and not aim.far and title and title ~= '') then
        for _, w in ipairs({W.glow, W.mark, W.updown, W.chevron, W.label, W.hit}) do w:Hide() end
        CP.markX = nil
        return
    end
    local x, on = CP.xOf(aim.rel)
    local edge = not on
    if edge then x = aim.rel > 0 and 14 or CP.W - 14 end
    CP.markX, CP.edge = x, edge
    W.mark:SetVertexColor(color[1], color[2], color[3], 1)
    W.glow:SetVertexColor(color[1], color[2], color[3], 0.55)
    place(W.glow, x, mid)
    place(W.mark, x, mid)
    if edge then
        W.chevron:SetVertexColor(1, 1, 1, 1)
        if W.chevron.SetTexCoord then
            if aim.rel > 0 then W.chevron:SetTexCoord(1, 0, 0, 1) else W.chevron:SetTexCoord(0, 1, 0, 1) end
        end
        place(W.chevron, aim.rel > 0 and x - 14 or x + 14, mid)
    else
        W.chevron:Hide()
    end
    local ud = CP.updown((point and point.z) and point or shown.point)
    if ud then
        if W.updown.SetTexCoord then
            if ud == 'up' then W.updown:SetTexCoord(0, 1, 0, 1) else W.updown:SetTexCoord(0, 1, 1, 0) end
        end
        place(W.updown, x + 13, mid + 8)
    else
        W.updown:Hide()
    end
    CP.shownUpdown = ud
    local yards = aim.yards and math.floor(aim.yards + (tail or 0) + 0.5) or nil
    local text = tostring(title) .. (yards and (' · ' .. yards .. ' yd') or '')
        .. ((ud == 'up' and ' · above you') or (ud == 'down' and ' · below you') or '')
    W.label:SetText(text)
    CP.labelText = text
    W.label:ClearAllPoints()
    if edge and aim.rel < 0 then W.label:SetPoint('TOPRIGHT', f, 'TOPLEFT', CP.W, -CP.BAR_H - 4)
    elseif edge then W.label:SetPoint('TOPLEFT', f, 'TOPLEFT', 0, -CP.BAR_H - 4)
    else W.label:SetPoint('TOP', f, 'TOPLEFT', x, -CP.BAR_H - 4) end
    W.label:Show()
    place(W.hit, x, mid)
end

-- UI-56a (11-26: "compass should proably just point at the marker you placed instead of following or looking to where
-- shortest path is pointing at"): where the beacon stands: our waypoint's place, its name, the straight yards; with no
-- waypoint of ours the arrow's place; Shortest Path's next bend only for a place on another land. aim, title, point, tail.
-- ROUTE-20i (11-27: "the compasss was still pointing to the guard even though the route was telling me to go to the
-- flight path"): a trip of ours Shortest Path leads whose walk now ends at a flight, boat, portal or the Hearthstone:
-- that walk's end and its words, else nil. Read twice a second at most.
CP.LEG_EVERY = 0.5
function CP.transfer()
    local t = G.clock()
    if CP.legAt and t - CP.legAt < CP.LEG_EVERY then return CP.legCached end
    CP.legAt, CP.legCached = t, nil
    local R = NS.Route
    if not (R and R.state and R.state.follow and R.ours and R.ours()) then return nil end
    local api = R.api and R.api()
    if not (api and type(api.Journey) == 'function') then return nil end
    local ok, j = pcall(api.Journey)
    if not (ok and type(j) == 'table' and type(j.legs) == 'table') then return nil end
    if R.pinTrip and R.pinTrip(j) then return nil end                                   -- ROUTE-20c: not ours
    local a, b = j.legs[1], j.legs[2]
    if type(a) == 'table' and type(b) == 'table' and a.mode == 'walk' and b.mode ~= 'walk'
            and type(a.to) == 'table' and a.to.map and a.to.x and a.to.y then
        CP.legCached = {place = {map = a.to.map, x = a.to.x, y = a.to.y}, name = tostring(a.text or '')}
    end
    return CP.legCached
end

function CP.target(here, facing)
    local A = NS.Arrow
    local shown = A and A.shown or {}
    local tr = CP.transfer()                                                             -- ROUTE-20i
    if tr and A then
        local tp = A.locate(tr.place)
        local taim = tp and A.aim(here, tp, facing)
        if taim and taim.rel and not taim.far then return taim, (tr.name ~= '' and tr.name) or shown.top, tp, 0 end
    end
    local wp = A and A.state and A.state.wp
    if wp and wp.map and wp.x and wp.y and A.pinIsOurs and A.pinIsOurs() then
        local p = A.locate({map = wp.map, x = wp.x, y = wp.y})
        local aim = A.aim(here, p, facing)
        if aim and aim.rel and not aim.far then
            local name = wp.name and tostring(wp.name):match('^([^\n]*)') or nil
            return aim, (name and name ~= '' and name) or shown.top, p, 0
        end
    end
    local dest = shown.dest or (shown.row and shown.row.place)
    local p = dest and A and A.locate(dest)
    local aim = p and A.aim(here, p, facing)
    if aim and aim.rel and not aim.far then
        local row = shown.row
        return aim, (row and (row.placeName or row.title)) or shown.top, p, 0
    end
    return shown.aim, shown.top, shown.point, shown.tail
end

-- His corpse while he is dead: its aim from here, or nil.
function CP.corpse(here, facing)
    if not G.call('UnitIsDeadOrGhost', 'player') then return nil end
    local map = G.call('C_Map.GetBestMapForUnit', 'player')
    local v = map and G.call('C_DeathInfo.GetCorpseMapPosition', map)
    local x, y = v and v.x, v and v.y
    if v and not x and v.GetXY then x, y = v:GetXY() end
    if not (x and y) or (x == 0 and y == 0) then return nil end
    local A = NS.Arrow
    local spot = A.locate({map = map, x = x, y = y})
    local aim = A.aim(here, spot, facing)
    return aim and {aim = aim, point = spot} or nil
end

-- UI-56: the details of the next stop under the mouse: its place, what is done there, the yards and minutes.
function CP.tip(owner)
    local tip = GameTooltip
    local A = NS.Arrow
    local shown = A and A.shown or {}
    if not (tip and shown.top) then return end
    tip:SetOwner(owner, 'ANCHOR_BOTTOM')
    local c = CP.KIND_COLOR[CP.shownKind or 'quest'] or CP.KIND_COLOR.quest
    tip:AddLine(tostring(shown.top), c[1], c[2], c[3])
    local row = shown.row
    if row and row.title and row.title ~= shown.top then tip:AddLine(tostring(row.title), 1, 1, 1, true) end
    if shown.bottom and shown.bottom ~= '' then tip:AddLine(tostring(shown.bottom), 0.8, 0.83, 0.88) end
    if row and row.why then tip:AddLine(tostring(row.why), 0.62, 0.66, 0.72, true) end
    tip:Show()
end

function CP.show()
    CP.build()
    W.frame:Show()
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function() pcall(CP.show) end)
