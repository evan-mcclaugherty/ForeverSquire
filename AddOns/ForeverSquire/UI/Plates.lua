-- ForeverSquire UI: Head marks (squire/spec/travel.md; ArthasForever2's UI/Plates.lua, RULES.md ROUTE-14).
-- Over the head of every NPC his errands go to, a disc (11-18: "i like the number over npcs heads actually that would
-- really help ... make it look cool and visible"; ROUTE-14b/d, 11-24: "something cool looking"): a dark disc in a ring of
-- the task's colour with its line icon (ROUTE-14d); the stop the way leads to bright, bobbing gently, with what is done
-- there under it; the others smaller and dimmer, no words. The bank's mark rides over every banker in view, the house's
-- over every auctioneer. It stays about a yard and a half over the head (ROUTE-14d: its height worked from his distance)
-- and solid from afar (ROUTE-14f). A unit he can attack never carries one (ROUTE-14e: quest mobs are his nameplate
-- addon's to mark). It rides on the game's nameplates (friendly NPC names showing); made out of a fight only.
local _, FS = ...
local P = FS.module('Head marks', {
    job = 'A disc over the head of each NPC your errands go to, the next one bright.',
})
P.SIZE = 40                     -- the disc, in pixels (11-30: "this little blue dot is dumb, not seeable"; was 26)
P.HEAD_YARDS = 1.5              -- how high over the head it stays (ours)
P.FOCAL = 420                   -- pixels a yard makes at one yard from the camera (ours: tuned by eye)
P.CAMERA = 8                    -- yards from the camera to him (ours)
P.REF_YARDS = 20                -- the distance at which the disc is its own size (ours)
P.LIFT = 40                     -- pixels above the nameplate when the NPC's place is not known (11-19)
P.BOB = 4                       -- pixels it bobs (ours)
P.SMALL, P.DIM = 1, 1           -- the other stops' size and brightness (11-30: solid and full size, was 0.7 and 0.65)
P.TEXT_MAX = 34                 -- letters of "what is done there"

local ui = FS.game.ui
local game = FS.game
local badges, units = {}, {}    -- plate -> its disc; unit -> its plate
local marks = {byNpc = {}, byKind = {}, kill = {}}
-- FARM-52 (11-29): the one exception to ROUTE-14e: a mob the farming pick counts on carries a gold coin with its worth
P.KILL_COLOR, P.KILL_LIGHT = {1, 0.78, 0.2}, {1, 0.92, 0.55}
local DARK, INK = {0.05, 0.06, 0.08}, {1, 1, 1}

local function on() return FS.setting('Wayfinding', 'heads') ~= false end
local function shorten(s)
    s = tostring(s or '')
    if #s <= P.TEXT_MAX then return s end
    return s:sub(1, P.TEXT_MAX - 3) .. '...'
end

-- The bankers and auctioneers by NPC id (the guide's places), for the marks that ride over every one of them.
local kindNpcs
local function kindOfNpc(npc)
    if not kindNpcs then
        kindNpcs = {}
        for _, kind in ipairs({'bank', 'house'}) do
            local set = {}
            for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do set[tonumber(id) or id] = true end
            kindNpcs[kind] = set
        end
    end
    for kind, set in pairs(kindNpcs) do if set[npc] then return kind end end
    return nil
end
P:listen('World.places', function() kindNpcs = nil end)          -- 11-29: a banker or auctioneer met counts at once
local HOUSE_OWNERS = {Auction = true, ['House checks'] = true, Relisting = true, Flips = true, Selling = true}

-- What goes over whose head: {byNpc = {[npc id] = mark}, byKind = {bank = mark, house = mark}};
-- mark = {n (its stop's number), text, kind, glyph, color, light, place, next (where the way leads)}.
function P.marks()
    local out = {byNpc = {}, byKind = {}, kill = {}}
    for npc, k in pairs(FS.ask('Farming', 'killNpcs') or {}) do
        out.kill[npc] = {text = shorten(k.text), glyph = 'g_coin', color = P.KILL_COLOR, light = P.KILL_LIGHT, next = true,
                         kill = true}
    end
    local rows = FS.ask('Director', 'list') or {}
    local lead = FS.ask('Director', 'leading')
    local seq = 0
    for _, r in ipairs(rows) do
        local p = type(r.place) == 'table' and r.place or nil
        local npc = p and tonumber(p.npc)
        if p and not r.wait then
            seq = seq + 1
            local look = FS.ask('Wayfinding', 'look', r) or {}
            local kind = (r.owner == 'Bank' and 'bank') or (HOUSE_OWNERS[r.owner or ''] and 'house')
                or (npc and kindOfNpc(npc)) or nil
            local m
            if kind then m = out.byKind[kind] elseif npc then m = out.byNpc[npc] end
            if not m and (npc or kind) then
                -- ROUTE-14: the stop's number as the companion numbers it (Errands' in a town), else its order on the list
                m = {n = r.stop or seq, texts = {}, kind = look.kind, glyph = look.glyph, color = look.color, light = look.light,
                     place = p, ids = {}}
                if kind then out.byKind[kind] = m else out.byNpc[npc] = m end
            end
            if m then
                m.texts[#m.texts + 1] = tostring(r.words)
                m.ids[r.id] = true
            end
        end
    end
    for _, group in ipairs({out.byNpc, out.byKind}) do
        for _, m in pairs(group) do
            m.text = shorten(table.concat(m.texts, ', '))
            m.next = lead ~= nil and m.ids[lead.id] == true
        end
    end
    -- the way leads to an NPC that is no stop of the list (Find's pick): its own mark
    -- ROUTE-20m (12-02): the flight master the trip's leg goes to, his own disc (no row of the list goes to him)
    local way = lead and FS.ask('Trips', 'way')
    local wn = type(way) == 'table' and way.id == lead.id and tonumber(way.npc)
    if wn and not out.byNpc[wn] then
        local look = FS.ask('Wayfinding', 'look', {owner = 'Trips'}) or {}
        out.byNpc[wn] = {n = 1, text = shorten(way.words), kind = look.kind, glyph = look.glyph, color = look.color,
                         light = look.light, place = way.place, next = true, ids = {[lead.id] = true}}
    end
    local lp = lead and type(lead.place) == 'table' and tonumber(lead.place.npc)
    if lp and not out.byNpc[lp] then
        local look = FS.ask('Wayfinding', 'look', lead) or {}
        out.byNpc[lp] = {n = 1, text = shorten(lead.words), kind = look.kind, glyph = look.glyph, color = look.color,
                         light = look.light, place = lead.place, next = true, ids = {[lead.id] = true}}
    end
    return out
end

local function markFor(unit)
    local npc = game.unitNpc(unit)
    if not npc then return nil end
    if game.unitHostile(unit) then return marks.kill and marks.kill[npc] or nil end    -- ROUTE-14e, but FARM-52
    if marks.byNpc[npc] then return marks.byNpc[npc] end
    local kind = kindOfNpc(npc)
    if not kind and tostring(game.plateName(unit) or ''):find('^Auctioneer ') then kind = 'house' end
    return kind and marks.byKind[kind] or nil
end

local function badge(plate)
    local b = badges[plate]
    if b then return b end
    if game.inCombat() then return nil end                                         -- made out of a fight only
    b = ui.frame(nil, plate)
    ui.ownLooks(b)                                                                  -- ROUTE-14f: solid from afar
    b:SetSize(P.SIZE, P.SIZE)
    b:SetPoint('BOTTOM', plate, 'TOP', 0, P.LIFT)
    b.plate = plate
    if b.SetFrameLevel and plate.GetFrameLevel then b:SetFrameLevel((plate:GetFrameLevel() or 0) + 20) end
    b.glow = ui.circle(b, 'BACKGROUND', P.SIZE + 10)
    b.ring = ui.circle(b, 'BORDER', P.SIZE)
    b.disc = ui.circle(b, 'ARTWORK', P.SIZE - 4, DARK, 0.92)
    b.icon = ui.picture(b, 'OVERLAY', nil, math.floor(P.SIZE * 0.62))
    b.icon:SetPoint('CENTER')
    b.label = ui.words(b, 11, INK)
    b.label:SetPoint('TOP', b, 'BOTTOM', 0, -1)
    b.pulse = ui.bob(b, P.BOB, 0.8)
    b:Hide()
    badges[plate] = b
    return b
end

-- ROUTE-14d (11-25: "would be nice if they stay fixed at a certain heigh above their heads"): the gap over the nameplate
-- and the disc's size from his distance to the NPC's known place. lift (px), scale; nothing when the place is unknown.
function P.height(m)
    local d = m and m.place and FS.ask('Travel', 'yards', m.place)
    if not d then return nil end
    local perYard = P.FOCAL / (d + P.CAMERA)
    local lift = math.max(8, math.min(110, P.HEAD_YARDS * perYard))
    local scale = math.max(0.75, math.min(1.35, perYard / (P.FOCAL / (P.REF_YARDS + P.CAMERA))))
    return math.floor(lift + 0.5), scale
end

local function placeBadge(b)
    local m, plate = b.mark, b.plate
    if not (m and plate) then return end
    local lift, scale = P.height(m)
    lift, scale = lift or P.LIFT, scale or 1
    local base = m.next and 1 or P.SMALL
    scale = math.max(scale, 1)                          -- ROUTE-14f (11-30: every stop): never under its size
    if b.lift ~= lift or b.base ~= base * scale then
        b:ClearAllPoints()
        b:SetPoint('BOTTOM', plate, 'TOP', 0, lift / (base * scale))
        b.lift, b.base = lift, base * scale
    end
    local s = base * scale * ui.scale() * (FS.setting('Wayfinding', 'headSize') or 100) / 100     -- UI-63
    if b.scaled ~= s then b:SetScale(s); b.scaled = s end
end

local function show(b, m)
    local c, light = m.color or {1, 0.82, 0}, m.light or {1, 0.9, 0.5}
    b.icon:SetTexture(game.icon(m.glyph or 'g_pin'))
    b.icon:SetVertexColor(light[1], light[2], light[3], 1)
    b.glow:SetVertexColor(c[1], c[2], c[3], 0.22)
    b.label:SetText(m.text or '')
    b.lift, b.scaled, b.base = nil, nil, nil
    if m.next then
        b:SetAlpha(1)
        b.ring:SetVertexColor(c[1], c[2], c[3], 1)
        b.label:Show()
        b.glow:Show()
        if b.pulse and b.pulse.Play and not (b.pulse.IsPlaying and b.pulse:IsPlaying()) then b.pulse:Play() end
    else
        b:SetAlpha(P.DIM)
        b.ring:SetVertexColor(c[1], c[2], c[3], 1)                                  -- 11-30: solid, its own colour
        b.label:Hide()                                                              -- ROUTE-14b: no words on the others
        b.glow:Show()
        if b.pulse and b.pulse.Stop then b.pulse:Stop() end
    end
    b.mark = m
    placeBadge(b)
    b:Show()
end

-- ROUTE-20n (12-02, Darkshire: "my todo doesn't do anything": Councilman Millstipe indoors, within 300 yd, so no pin, and no
-- nameplate of his in view, so no disc): which NPCs carry a disc now, by unit; a change is told, so the pin comes back
-- for an NPC whose disc cannot be seen.
local discOf = {}                -- unit -> npc id whose disc shows there
local function discSet(unit, npc)
    if discOf[unit] == npc then return end
    discOf[unit] = npc
    P:announce('shown')
end
function P.shown(npc)
    npc = tonumber(npc)
    if not npc then return false end
    for _, n in pairs(discOf) do if n == npc then return true end end
    return false
end
P:answer('shown', P.shown)

local function apply(unit)
    local plate = game.plate(unit)
    if not plate then return end
    units[unit] = plate
    local m = on() and markFor(unit) or nil
    local b = badges[plate]
    if m then
        b = b or badge(plate)
        if b then show(b, m) end
    elseif b then
        b:Hide()
        b.mark = nil
    end
    discSet(unit, (m and b and b:IsShown() and not m.kill) and game.unitNpc(unit) or nil)
end

local function remove(unit)
    local plate = units[unit]
    units[unit] = nil
    local b = plate and badges[plate]
    if b then b:Hide(); b.mark = nil end
    discSet(unit, nil)
end

-- ROUTE-14g (12-02, Lenna's game: "lenna doesn't have icons over her quest npcs like i do"): the discs ride on the
-- game's friendly NPC nameplates; while there are discs to show and those are off, a Quick row turns them on at the
-- press (OTHER-16: a game setting changes only on a click, never by itself).
local function platesOff() return tostring(game.friendlyPlates and game.friendlyPlates() or '1') == '0' end
function P.platesRow()
    local want = next(marks.byNpc) ~= nil or next(marks.byKind) ~= nil
    if on() and want and platesOff() then
        P:need('plates', {words = 'Turn on friendly NPC nameplates', quick = true, urgency = 'now',
                          why = "The marks over your quest and errand NPCs ride on the game's friendly NPC nameplates, and "
                              .. 'they are off; your press turns them on (ROUTE-14g)'})
    else
        P:drop('plates')
    end
end
P:listen('Director.pressed', function(owner, key)
    if owner ~= P.name or key ~= 'plates' then return end
    if game.setCVarText then game.setCVarText('nameplateShowFriendlyNPCs', '1') end
    P.platesRow()
end)
P:listen('CVAR_UPDATE', function() P.platesRow() end)

-- Every nameplate in view looked at again (a few: cheap).
function P.refresh()
    marks = P.marks()
    for unit in pairs(units) do apply(unit) end
    P.platesRow()
end

local function anyShown()
    for _, b in pairs(badges) do if b.mark and b:IsShown() then return true end end
    return false
end
-- The heights as he moves (only the discs shown, a few).
FS.wayMotion(P, function()
    for _, b in pairs(badges) do if b.mark and b:IsShown() then placeBadge(b) end end
end, anyShown)

P:listen('NAME_PLATE_UNIT_ADDED', function(unit) apply(unit) end)
P:listen('NAME_PLATE_UNIT_REMOVED', function(unit) remove(unit) end)
P:listen('Core.ready', function() marks = P.marks() end)
P:listen('Director.list', P.refresh)
for _, e in ipairs({'Trips.legs', 'Trips.started', 'Trips.ended'}) do P:listen(e, P.refresh) end      -- ROUTE-20m
P:listen('Farming.steps', P.refresh)                                                -- FARM-52: a pick made or let go
P:listen('PLAYER_REGEN_ENABLED', P.refresh)                                         -- what waited for the fight's end
P:listen('Core.settingChanged', function(name) if name == 'Wayfinding' then P.refresh() end end)
P.def.off = function() for _, b in pairs(badges) do b:Hide(); b.mark = nil end end

-- For Send debug: the nameplates the game gave us, the discs shown, what the errands want over whose head.
P:answer('debug', function()
    local seen, shown, list = 0, 0, {}
    for unit, plate in pairs(units) do
        seen = seen + 1
        local b = badges[plate]
        if b and b.mark and b:IsShown() then
            shown = shown + 1
            list[#list + 1] = string.format('%s npc %s: %s%s', tostring(unit), tostring(game.unitNpc(unit)),
                                            tostring(b.mark.text), b.mark.next and ' (next)' or '')
        end
    end
    local wanted = 0
    for _ in pairs(marks.byNpc) do wanted = wanted + 1 end
    for _ in pairs(marks.byKind) do wanted = wanted + 1 end
    return {seen = seen, shown = shown, wanted = wanted, list = list, friendlyNPCs = game.friendlyPlates()}
end)
