-- Plates: ROUTE-14 (11-18: "i like the number over npcs heads actually that would really help. and i need something
-- on screen not on mini map and map"; "make it look cool and visible"). Over the head of every NPC his town's errands
-- go to, the stop's number as the companion numbers it: gold in a ring, with what is done there under it; the arrow's
-- stop bright, larger and gently pulsing, the rest smaller and dimmer; gone once the stop is done. The bank's number
-- rides over every banker in view, the house's over every auctioneer; a far trip of ours to an NPC (ROUTE-12) marks
-- that NPC. It rides on the game's nameplates (friendly NPC names showing); never the waypoint, so it never fights
-- RestedXP's (ROUTE-03, ROUTE-13).
local _, NS = ...
local G = NS.Game
local PL = {badges = {}, units = {}, titles = {}}
NS.Plates = PL

PL.SIZE = 26                 -- ROUTE-14d: the arrow's stop's disc, in pixels (ours; was ROUTE-14b's 22 px gem)
PL.HEAD_YARDS = 1.5          -- ROUTE-14d: how high over the head it stays (ours)
PL.FOCAL = 420               -- pixels a yard makes at one yard from the camera (ours: tuned by eye)
PL.CAMERA = 8                -- yards from the camera to him (ours)
PL.REF_YARDS = 20            -- the distance at which the disc is its own size (ours)
PL.EVERY = 0.1               -- seconds between two looks at the heights (ours)
PL.ICONS = 'Interface\\AddOns\\ArthasForever2\\UI\\Icons\\'
-- ROUTE-14d: a row's kind to its line icon (UI/Icons, make_way_icons.py)
PL.GLYPH = {['quest-pickup'] = 'g_pickup', ['quest-turnin'] = 'g_turnin', ['quest-obj'] = 'g_objective',
    ['vendor-sell'] = 'g_coin', ['vendor-buy'] = 'g_coin', repair = 'g_hammer', craft = 'g_hammer', make = 'g_hammer',
    ['bank-take'] = 'g_bank', ['bank-put'] = 'g_bank', ['mail-send'] = 'g_mail', ['mail-collect'] = 'g_mail',
    ['house-buy'] = 'g_gavel', ['house-sell'] = 'g_gavel', train = 'g_book', ['train-class'] = 'g_book',
    ['train-prof'] = 'g_book', hearth = 'g_moon', inn = 'g_moon'}
function PL.glyphOf(kind)
    kind = tostring(kind or '')
    if PL.GLYPH[kind] then return PL.GLYPH[kind] end
    if kind:find('^quest') then return 'g_pickup' end
    if kind:find('train') then return 'g_book' end
    if kind:find('mail') then return 'g_mail' end
    if kind:find('bank') then return 'g_bank' end
    if kind:find('house') then return 'g_gavel' end
    if kind:find('flight') or kind:find('taxi') then return 'g_feather' end
    if kind:find('inn') or kind:find('hearth') then return 'g_moon' end
    if kind:find('partner') or kind:find('party') then return 'g_heart' end
    if kind:find('vendor') or kind:find('sell') then return 'g_coin' end
    return 'g_pin'
end
PL.GEM = 13                  -- the diamond's side (ours)
PL.BOB = 4                   -- pixels it bobs (ours)
PL.SMALL = 0.7               -- the other stops' size
PL.DIM = 0.65                -- and their brightness
PL.LIFT = 40                 -- pixels above the nameplate (11-19: 14 sat its words on the NPC's name: "put the nameplate marker higher its interfering")
PL.TEXT_MAX = 34             -- letters of "what is done there"
-- The stops that are a kind of NPC, not one: the unit's title under its name (its tooltip's second line).
PL.TITLE_OF = {bank = 'banker', house = 'auctioneer'}

local GOLD, INK, DARK = {1, 0.82, 0}, {1, 1, 1}, {0.05, 0.06, 0.08}
local MASK = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'
local WHITE = 'Interface\\Buttons\\WHITE8X8'

local function shorten(s)
    s = tostring(s or '')
    if #s <= PL.TEXT_MAX then return s end
    return s:sub(1, PL.TEXT_MAX - 3) .. '...'
end

---------------------------------------------------------------------------------------------------
-- What goes over whose head: {byNpc = {[npc id] = mark}, byKind = {bank = mark, house = mark}};
-- mark = {n (its number's words), text, next (the arrow's stop)}.

function PL.marks()
    local out = {byNpc = {}, byKind = {}, questMobs = {}}
    local e = NS.errands
    -- ROUTE-14e: the NPCs a quest's objective is about (to kill, to loot, a background objective's): Plater's to mark
    for _, r in ipairs(e and e.rows or {}) do
        if r.kind == 'quest-obj' then
            local id = tonumber(tostring(r.stop or ''):match('^%a+:(%d+)'))
            if id then out.questMobs[id] = true end
        end
        for _, s in ipairs(r.steps or {}) do
            for _, id in ipairs(type(s.bgMobs) == 'table' and s.bgMobs or {}) do
                if tonumber(id) then out.questMobs[tonumber(id)] = true end
            end
        end
    end
    local R = NS.Route
    local rs = R and R.state
    -- a far trip of ours to an NPC (ROUTE-12)
    if rs and rs.follow and rs.stops and rs.stops[1] and rs.stops[1].npc and R.ours and R.ours() then
        local st = rs.stops[1]
        out.byNpc[st.npc] = {n = '1', text = shorten(st.info or st.title), next = true, glyph = 'g_pin',
            place = st.map and {map = st.map, x = st.x, y = st.y} or nil}
    end
    -- ROUTE-14a (11-19, Ashgrove: "when i looked up an item and click on the list the arrow pointed me but i did not get
    -- the number above the persons head"): his own pin (Find, the item lookup, a vendor clicked) marks its NPC as the
    -- arrow's stop while it leads; the companion's own stops keep their numbers, none of them bright
    local A = NS.Arrow
    local pin = A and A.state and A.state.pin
    local pinLeads = pin and pin.manual and pin.npc and (G.now() - (pin.at or 0)) <= (A.MANUAL_SECONDS or 0)
    if pinLeads then
        out.byNpc[pin.npc] = {n = '1', text = shorten(pin.title), next = true, pin = true, glyph = 'g_pin', place = pin}
    end
    if not e then return out end
    local row = NS.Arrow and NS.Arrow.state and NS.Arrow.state.row
    local nextStop = row and row.stop
    if pinLeads then nextStop = nil end
    local by, lowest, seq = {}, nil, 0
    -- 11-18 (the Grove of the Ancients, no mailbox: "they looke the same before i finished"): out of a town too, an
    -- errand at an NPC carries a number: the companion's, else its order on the list
    for _, r in ipairs(e.rows or {}) do
        local atNpc = r.stop and tostring(r.stop):match('^%a+:%d+')       -- "vendor:1234", "vendor:1234#now"
        -- ROUTE-14c (11-24: "i need quest markers on quest givers like we do on vendors"; Michelle Belle upstairs, unmarked):
        -- a quest's pickup or turn-in marks its NPC, in a town too
        local giver
        for _, s in ipairs(r.steps or {}) do giver = giver or tonumber(s.giverNpc) end
        if r.stop and not r.grey and (r.n or (not e.inTown and atNpc) or giver) then
            local m = by[r.stop]
            if not m then
                seq = seq + 1
                local num = r.n or seq
                m = {n = tostring(num), num = num, titles = {}, kind = r.kind, glyph = PL.glyphOf(r.kind), place = r.place}
                by[r.stop] = m
                if not lowest or num < lowest.num then lowest = m end
            end
            m.giver = m.giver or giver
            m.titles[#m.titles + 1] = tostring(r.title)
        end
    end
    -- ROUTE-14e (11-26: "no need to put them on the quest mobs to kill, mf plater does that for me"): a background
    -- objective's mobs (QUEST-27) carry no mark of ours (was: a dim mark)
    local anyNext = false
    for stop, m in pairs(by) do
        m.text = shorten(table.concat(m.titles, ', '))
        m.next = stop == nextStop
        if m.next then anyNext = true end
        local npc = tonumber(tostring(stop):match('^%a+:(%d+)')) or m.giver                  -- ROUTE-14c
        if npc then out.byNpc[npc] = out.byNpc[npc] or m
        elseif PL.TITLE_OF[stop] and e.inTown then out.byKind[stop] = m end
    end
    if not anyNext and lowest and not pinLeads then lowest.next = true end   -- the arrow on a row done where he stands
    return out
end

-- An NPC's id from its unit (Creature-0-server-instance-zone-ID-spawn), else nil.
local function npcOf(unit)
    local guid = G.call('UnitGUID', unit)
    if type(guid) ~= 'string' then return nil end
    return tonumber(guid:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-'))
end
PL.npcOf = npcOf

-- Its title under its name ("Banker"), read once an NPC (its tooltip's second line).
local function titleOf(unit, npc)
    if PL.titles[npc] ~= nil then return PL.titles[npc] or nil end
    local data = G.call('C_TooltipInfo.GetUnit', unit)
    local line = type(data) == 'table' and data.lines and data.lines[2]
    local t = line and line.leftText and tostring(line.leftText):lower() or false
    PL.titles[npc] = t
    return t or nil
end

-- 11-19 (40 nameplates in Stormwind's auction house, none numbered: the tooltip's title line is not there to read on
-- Forever's client): the guide's bankers and auctioneers by NPC id, an "Auctioneer ..." by its name.
local kindNpcs
function PL.kindOf(unit, npc)
    if not kindNpcs then
        kindNpcs = {}
        local gp = type(NS.GuideData) == 'table' and NS.GuideData.places or {}
        for kind in pairs(PL.TITLE_OF) do
            local set = {}
            for _, id in ipairs(type(gp[kind]) == 'table' and gp[kind] or {}) do set[tonumber(id) or id] = true end
            kindNpcs[kind] = set
        end
    end
    for kind, set in pairs(kindNpcs) do if set[npc] then return kind end end
    local name = G.call('UnitName', unit)
    if type(name) == 'string' and name:find('^Auctioneer ') then return 'house' end
    return nil
end

function PL.markFor(unit, marks)
    local npc = npcOf(unit)
    if not npc then return nil end
    if marks.byNpc[npc] then
        -- ROUTE-14e: a quest's mob to kill (or loot) is Plater's to mark, not ours
        local m = marks.byNpc[npc]
        if (m.kind == 'quest-obj' or (marks.questMobs and marks.questMobs[npc]))
            and G.call('UnitCanAttack', 'player', unit) then return nil end
        return m
    end
    if next(marks.byKind) then
        local kind = PL.kindOf(unit, npc)
        if kind and marks.byKind[kind] then return marks.byKind[kind] end
        local title = titleOf(unit, npc)
        if title then
            for kind, m in pairs(marks.byKind) do
                if title:find(PL.TITLE_OF[kind], 1, true) then return m end
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- ROUTE-14b (11-24: "can we redesign the icons above npc's instead of a yellow dot with a number? something cool looking
-- maybe not as big as what we currently have? i don't need to see the number at all its nice just to get a visual of
-- 'oh that's who i need to talk to'"): the mark is a small gold diamond, a dark core and a bright point in it; the
-- arrow's stop's bobs gently in a soft glow with what is done there under it, the others are smaller and dim, no words.
-- No number shows (the stop's number is kept on the mark, as ROUTE-14 counts it, for the read-outs).

local function circle(parent, layer, size, c, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetSize(size, size)
    t:SetPoint('CENTER')
    t:SetTexture(WHITE)
    t:SetVertexColor(c[1], c[2], c[3], a or 1)
    local m = parent.CreateMaskTexture and parent:CreateMaskTexture()
    if m and m.SetTexture and t.AddMaskTexture then
        m:SetTexture(MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(t)
        t:AddMaskTexture(m)
    end
    return t
end

local function words(parent, size, c)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size, 'OUTLINE')
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetTextColor(c[1], c[2], c[3], 1)
    return fs
end

-- A square turned on its point: a diamond.
local function diamond(parent, layer, size, c, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetSize(size, size)
    t:SetPoint('CENTER')
    t:SetTexture(WHITE)
    t:SetVertexColor(c[1], c[2], c[3], a or 1)
    if t.SetRotation then t:SetRotation(math.pi / 4) end
    return t
end

function PL.badge(plate)
    local b = PL.badges[plate]
    if b then return b end
    if G.inCombat() then return nil end                             -- made out of combat only
    b = CreateFrame('Frame', nil, plate)
    -- ROUTE-14f (11-27: "i don't want faint icons form afar i want solid icons"): the nameplate's own fade (far off,
    -- behind a wall) and its shrink with distance never reach the disc
    if b.SetIgnoreParentAlpha then pcall(b.SetIgnoreParentAlpha, b, true) end
    if b.SetIgnoreParentScale then pcall(b.SetIgnoreParentScale, b, true) end
    b:SetSize(PL.SIZE, PL.SIZE)
    b:SetPoint('BOTTOM', plate, 'TOP', 0, PL.LIFT)
    b.plate = plate
    if b.SetFrameLevel and plate.GetFrameLevel then b:SetFrameLevel((plate:GetFrameLevel() or 0) + 20) end
    -- ROUTE-14d: a dark disc, a ring in the task's colour, the task's line icon
    b.glow = circle(b, 'BACKGROUND', PL.SIZE + 10, GOLD, 0.22)
    b.ring = circle(b, 'BORDER', PL.SIZE, GOLD, 1)
    b.disc = circle(b, 'ARTWORK', PL.SIZE - 4, DARK, 0.92)
    b.icon = b:CreateTexture(nil, 'OVERLAY')
    b.icon:SetSize(math.floor(PL.SIZE * 0.62), math.floor(PL.SIZE * 0.62))
    b.icon:SetPoint('CENTER')
    b.num = words(b, 12, GOLD)                                     -- the stop's number: kept, never shown (ROUTE-14b)
    b.num:SetPoint('CENTER', 0, 0)
    b.num:Hide()
    b.label = words(b, 11, INK)
    b.label:SetPoint('TOP', b, 'BOTTOM', 0, -1)
    local ag = b.CreateAnimationGroup and b:CreateAnimationGroup()
    if ag and ag.CreateAnimation then
        local a = ag:CreateAnimation('Translation')
        if a and a.SetOffset then
            a:SetOffset(0, PL.BOB)
            a:SetDuration(0.8)
            if a.SetSmoothing then a:SetSmoothing('IN_OUT') end
            ag:SetLooping('BOUNCE')
            b.pulse = ag
        end
    end
    b:Hide()
    PL.badges[plate] = b
    return b
end

-- ROUTE-14d: its colour (the task's, ROUTE-20) and the icon's lighter one.
function PL.colors(m)
    local CP = NS.Compass
    local kind = m.bg and 'quest' or (m.glyph == 'g_pin' and 'quest') or (CP and CP.kind and CP.kind({kind = m.kind})) or 'quest'
    local c = (CP and CP.KIND_COLOR and CP.KIND_COLOR[kind]) or GOLD
    return c, {c[1] + (1 - c[1]) * 0.55, c[2] + (1 - c[2]) * 0.55, c[3] + (1 - c[3]) * 0.55}, kind
end
-- ROUTE-14d (11-25: "would be nice if they stay fixed at a certain heigh above their heads"): the gap over the nameplate
-- and the disc's size worked from his distance to the NPC's known place, so it stays about PL.HEAD_YARDS over the head.
-- {lift (px), scale} or nil when the place is not known.
function PL.height(m)
    local p = m and m.place
    if not (p and NS.Pos and NS.Arrow and NS.Arrow.locate) then return nil end
    local d = NS.Pos.distance(NS.Pos.read(), p.wx and p or NS.Arrow.locate(p))
    if not d then return nil end
    local perYard = PL.FOCAL / (d + PL.CAMERA)
    local lift = math.max(8, math.min(110, PL.HEAD_YARDS * perYard))
    local scale = math.max(0.75, math.min(1.35, perYard / (PL.FOCAL / (PL.REF_YARDS + PL.CAMERA))))
    return math.floor(lift + 0.5), scale
end
-- ROUTE-14f: the interface's own scale, which a frame ignoring its parent's scale no longer gets from it.
function PL.uiScale()
    local up = rawget(_G, 'UIParent')
    local ok, s = pcall(function() return up and up.GetEffectiveScale and up:GetEffectiveScale() end)
    s = ok and tonumber(s) or nil
    return (s and s > 0) and s or 1
end
function PL.place(b)
    local m = rawget(b, 'mark')
    local plate = rawget(b, 'plate')
    if not (m and plate) then return end
    local lift, scale = PL.height(m)
    lift, scale = lift or PL.LIFT, scale or 1
    local base = m.next and 1 or PL.SMALL
    if m.next then scale = math.max(scale, 1) end                   -- ROUTE-14f: never under its own size from afar
    -- ROUTE-14f: its scale is its own (the nameplate's ignored), on the interface's scale as everything else
    local ui = PL.uiScale()
    if rawget(b, 'lift') ~= lift then
        b:ClearAllPoints()
        b:SetPoint('BOTTOM', plate, 'TOP', 0, lift / (base * scale))
        rawset(b, 'lift', lift)
    end
    local s = base * scale * ui
    if rawget(b, 'scaled') ~= s then b:SetScale(s); rawset(b, 'scaled', s) end
end

function PL.show(b, m)
    b.num:SetText(m.n)
    b.label:SetText(m.text or '')
    local c, light = PL.colors(m)
    b.icon:SetTexture(PL.ICONS .. (m.glyph or 'g_pin'))
    b.icon:SetVertexColor(light[1], light[2], light[3], 1)
    b.glow:SetVertexColor(c[1], c[2], c[3], 0.22)
    rawset(b, 'lift', nil); rawset(b, 'scaled', nil)
    if m.next then
        b:SetScale(1)
        b:SetAlpha(1)
        b.ring:SetVertexColor(c[1], c[2], c[3], 1)
        b.label:SetTextColor(INK[1], INK[2], INK[3], 1)
        b.label:Show()
        b.glow:Show()
        local pulse = rawget(b, 'pulse')
        if pulse and not (pulse.IsPlaying and pulse:IsPlaying()) then pulse:Play() end
    else
        b:SetScale(PL.SMALL)
        b:SetAlpha(PL.DIM)
        b.ring:SetVertexColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, 1)
        b.label:Hide()                                             -- ROUTE-14b: no words over the other stops
        local pulse = rawget(b, 'pulse')
        if pulse and pulse.Stop then pulse:Stop() end
        b.glow:Hide()
    end
    b.mark = m
    PL.place(b)
    b:Show()
    PL.watch()
end
-- The heights looked at again as he moves (only the discs shown, a few).
function PL.watch()
    if PL.ticker or not (C_Timer and C_Timer.NewTicker) then return end
    PL.ticker = C_Timer.NewTicker(PL.EVERY, function()
        for _, b in pairs(PL.badges) do
            if b.IsShown and b:IsShown() then pcall(PL.place, b) end
        end
    end)
end

---------------------------------------------------------------------------------------------------
-- Keeping them right: a nameplate shown or gone, the errands changed (the companion's refresh).

local function plateOf(unit)
    local ok, p = pcall(function() return C_NamePlate and C_NamePlate.GetNamePlateForUnit(unit) end)
    return ok and p or nil
end

function PL.apply(unit, marks)
    local plate = plateOf(unit)
    if not plate then return end
    PL.units[unit] = plate
    local m = PL.markFor(unit, marks or PL.marks())
    local b = PL.badges[plate]
    if m then
        b = b or PL.badge(plate)
        if b then PL.show(b, m) end
    elseif b then
        b:Hide()
        b.mark = nil
    end
end

function PL.remove(unit)
    local plate = PL.units[unit]
    PL.units[unit] = nil
    local b = plate and PL.badges[plate]
    if b then b:Hide(); b.mark = nil end
end

-- For "Send debug": the nameplates the game gave us, the numbers shown, what his errands want over whose head.
function PL.debug()
    local seen, shown, list = 0, 0, {}
    for unit, plate in pairs(PL.units) do
        seen = seen + 1
        local b = PL.badges[plate]
        local m = b and rawget(b, 'mark')
        if b and m and b:IsShown() then
            shown = shown + 1
            list[#list + 1] = string.format('%s npc %s: %s %s', tostring(unit), tostring(npcOf(unit)), tostring(m.n), tostring(m.text))
        end
    end
    local marks = PL.marks()
    local wanted = 0
    for _ in pairs(marks.byNpc) do wanted = wanted + 1 end
    for _ in pairs(marks.byKind) do wanted = wanted + 1 end
    local cvar = G.call('C_CVar.GetCVar', 'nameplateShowFriendlyNPCs') or G.call('GetCVar', 'nameplateShowFriendlyNPCs')
    return {seen = seen, shown = shown, wanted = wanted, list = list, friendlyNPCs = cvar}
end

-- Every nameplate in view looked at again (a few: cheap).
function PL.refresh()
    local marks = PL.marks()
    for unit in pairs(PL.units) do pcall(PL.apply, unit, marks) end
end

G.on('NAME_PLATE_UNIT_ADDED', function(_, unit) pcall(PL.apply, unit) end)
G.on('NAME_PLATE_UNIT_REMOVED', function(_, unit) pcall(PL.remove, unit) end)
G.on('PLAYER_REGEN_ENABLED', function() pcall(PL.refresh) end)        -- what waited for the end of combat
