-- GatherPick: where to gather what a "Gather N X" row asks for (FARM-27, the player, 11-16: "it doesn't give me
-- options on where to gather ... this doesn't help me find the best spots nor tell me where they are").
-- A press on the row lists up to five spots, the highest level first ("rank by highest level so i get
-- experience per kill"), each with its zone and coordinates, about how many an hour and the trip ("show
-- the per hour and distance/location because distance doesn't tell me where they are actually at"). A
-- pick points the arrow there at once ("the arrow should obviously point me when i pick something") and
-- becomes the farm pick (FARM-06: out of town its row is the big button, the session counts the loot).
local _, NS = ...
local G, U = NS.Game, NS.U
local GP = {}
NS.GatherPick = GP

GP.FRAME = 'ArthasForever2GatherPick'
GP.WIDTH, GP.LINE_H, GP.MAX = 340, 34, 5
local W = {lines = {}}
GP.widgets = W
local S = {}
GP.state = S

-- The row's item and how many it asks for (one row an item, its steps summed: Rules/Gather.lua).
function GP.need(row)
    local s = row and row.steps and row.steps[1]
    if not s then return nil end
    local n = 0
    for _, st in ipairs(row.steps) do if st.item == s.item then n = n + (st.count or 0) end end
    return {item = s.item, count = n, name = s.name, tier = s.tier}
end

-- The spots, the highest level first (Rules/Farm.lua F.where with order = 'level').
function GP.spots(need)
    local F, FG = NS.Farm, NS.Farming
    if not (F and FG and need) then return {} end
    local ctx = FG.ctx()
    local ok, list = pcall(F.where, ctx, need.item, need.count, {records = FG.records(), here = NS.Pos and NS.Pos.read() or nil,
        faction = ctx:me().faction, locate = NS.Arrow and NS.Arrow.locate or nil, travel = NS.Route and NS.Route.minutes or nil, now = G.now(), order = 'level'})
    local out = {}
    for _, r in ipairs(ok and list or {}) do
        if #out >= GP.MAX then break end
        out[#out + 1] = r
    end
    return out
end

-- "Redridge Mountains 42, 63 · about 12 an hour · 6 min away"
function GP.detail(r)
    local parts = {}
    local p = r.place
    if r.zone then
        parts[#parts + 1] = tostring(r.zone) .. ((p and p.x and p.y) and string.format(' %d, %d', math.floor(p.x * 100 + 0.5), math.floor(p.y * 100 + 0.5)) or '')
    end
    if r.perHour and r.perHour > 0 then
        local n = r.perHour
        parts[#parts + 1] = 'about ' .. (n >= 10 and tostring(math.floor(n + 0.5)) or string.format('%.1f', n)) .. ' an hour'
    end
    if r.trip then parts[#parts + 1] = r.trip < 1 and 'here' or (math.floor(r.trip + 0.5) .. ' min away') end
    if r.tooHigh then parts[#parts + 1] = 'over your level' end
    if r.far then parts[#parts + 1] = 'the other side\'s land' end
    return table.concat(parts, '  ·  ')
end

---------------------------------------------------------------------------------------------------
-- The frame: our own look (NS.Look), beside the companion.

function GP.build()
    if W.frame then return W.frame end
    local L = NS.Look
    local f = CreateFrame('Frame', GP.FRAME, UIParent)
    f:SetSize(GP.WIDTH, 40 + GP.MAX * GP.LINE_H + 26)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    L.fill(f, L.BG)
    W.title = L.words(f, 13, L.GOLD)
    W.title:SetPoint('TOPLEFT', 10, -8)
    W.title:SetPoint('RIGHT', f, 'RIGHT', -10, 0)
    W.sub = L.words(f, 11, L.SOFT)
    W.sub:SetPoint('TOPLEFT', 10, -26)
    W.sub:SetPoint('RIGHT', f, 'RIGHT', -10, 0)
    for i = 1, GP.MAX do
        local b = CreateFrame('Button', nil, f)
        b:SetHeight(GP.LINE_H - 2)
        b:SetPoint('TOPLEFT', 6, -42 - (i - 1) * GP.LINE_H)
        b:SetPoint('RIGHT', f, 'RIGHT', -6, 0)
        b:RegisterForClicks('LeftButtonUp')
        local bg = L.fill(b, L.MUTED, 'BACKGROUND')
        local top = L.words(b, 12, L.WHITE)
        top:SetPoint('TOPLEFT', 6, -3)
        top:SetPoint('RIGHT', b, 'RIGHT', -6, 0)
        local bottom = L.words(b, 11, L.SOFT)
        bottom:SetPoint('TOPLEFT', top, 'BOTTOMLEFT', 0, -3)
        bottom:SetPoint('RIGHT', b, 'RIGHT', -6, 0)
        local idx = i
        b:SetScript('OnClick', function() GP.pick(idx) end)
        W.lines[i] = {button = b, bg = bg, top = top, bottom = bottom}
    end
    local close = L.button(f, 80, 20, 'Not now')
    close:SetPoint('BOTTOMRIGHT', -8, 6)
    close:SetScript('OnClick', function() GP.hide() end)
    W.frame, W.close = f, close
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, GP.FRAME) end   -- Q-UI-05
    f:Hide()
    return f
end

function GP.show(row)
    local need = GP.need(row)
    if not need then return false end
    GP.build()
    S.need, S.spots = need, GP.spots(need)
    local name = need.name or (NS.store and NS.store:get('iteminfo', tostring(U.itemId(need.item) or need.item)) or {}).name or 'it'
    W.title:SetText(string.format('Where to get %d %s', need.count, tostring(name)))
    local own = S.spots[1] and S.spots[1].gather
    W.sub:SetText(#S.spots == 0 and 'No spot known for it in your range yet.'
        or (own and 'Where you gather it first, then the highest level. A click points the arrow there.'
        or 'The highest level first. A click points the arrow there.'))
    local picked = NS.Farming and NS.Farming.picked and NS.Farming.picked()
    local L = NS.Look
    for i, line in ipairs(W.lines) do
        local r = S.spots[i]
        if r then
            line.top:SetText(r.text or '')
            line.bottom:SetText(GP.detail(r))
            local mine = picked and picked.kind == 'item' and picked.label == r.text
            line.bg:SetColorTexture((mine and L.LIT.bg or L.MUTED)[1], (mine and L.LIT.bg or L.MUTED)[2], (mine and L.LIT.bg or L.MUTED)[3], 1)
            line.button:Show()
        else
            line.button:Hide()
        end
    end
    W.frame:ClearAllPoints()
    local C = NS.Companion
    local anchor = C and C.widgets and C.widgets.frame
    if anchor and anchor.IsShown and anchor:IsShown() then W.frame:SetPoint('TOPRIGHT', anchor, 'TOPLEFT', -8, 0)
    else W.frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 60) end
    W.frame:Show()
    return true
end

function GP.hide() if W.frame then W.frame:Hide() end end
function GP.isShown() return W.frame ~= nil and W.frame:IsShown() and true or false end

-- ROUTE-12 (11-18, Idlewood in Stormwind: "i just clicked on the go pick peacebloom in wetfaall and it didn't give me
-- the shortest path"): a spot's trip: a far one is Shortest Path's (R.goPlace), a near one our arrow's, as his own pin
-- (UI-25, UI-39 clears it). True when Shortest Path took it.
function GP.go(place, title)
    if not (place and place.map and place.x and place.y) then return false end
    if NS.Route and NS.Route.goPlace and NS.Route.goPlace(place, title) then return true end
    if NS.Arrow and NS.Arrow.pin then pcall(NS.Arrow.pin, place, title, true) end
    return false
end

-- Whether a trip to the spot leads already: Shortest Path's of ours, or the arrow pinned on it.
function GP.going(place)
    if not (place and place.map and place.x and place.y) then return false end
    if NS.Route and NS.Route.goingTo and NS.Route.goingTo(place) then return true end
    local pin = NS.Arrow and NS.Arrow.state and NS.Arrow.state.pin
    return pin ~= nil and pin.map == place.map and math.abs((pin.x or -1) - place.x) < 1e-4 and math.abs((pin.y or -1) - place.y) < 1e-4
end

-- Whether he stands at the spot (within GP.AT_SPOT yd of its middle, ours).
GP.AT_SPOT = 150
function GP.atSpot(place)
    if not (place and place.map and NS.Pos) then return false end
    local p = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(place) or place
    local d = NS.Pos.distance(NS.Pos.read(), p)
    return d ~= nil and d <= GP.AT_SPOT
end

-- The pick that answers this row's need, else nil.
function GP.pickFor(need)
    local picked = NS.Farming and NS.Farming.picked and NS.Farming.picked()
    if need and picked and picked.kind == 'item' and tostring(picked.item) == tostring(need.item) then return picked end
    return nil
end

-- A pick: the farm pick (FARM-06) and its trip at once (GP.go).
function GP.pick(i)
    local r = S.spots and S.spots[i]
    if not r then return end
    GP.hide()
    local FG = NS.Farming
    if FG and FG.pickNeed then pcall(FG.pickNeed, {item = S.need.item, count = S.need.count, tier = S.need.tier or 'prof'}, r) end
    local pick = FG and FG.picked and FG.picked()
    local place = pick and GP.placeOf(pick) or r.place
    if place then GP.go(place, r.text) end
    local say = NS.Companion and NS.Companion.say or G.say
    say(tostring(r.text) .. ': ' .. GP.detail(r))
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
end

-- The gather row's button: "Go: <its pick>" while that trip has not started and he is away from it, a press starting
-- it (GP.go); else "Where to get ...?", a press opening the list (to pick another spot).
-- Where a pick's trip goes: its circuit's spot nearest him (FARM-33, a herb or ore), else its place.
function GP.placeOf(pick)
    local R = NS.Route
    return (R and R.circuitEntry and R.circuitEntry(pick)) or pick.place
end
local function goable(row)
    local pick = GP.pickFor(GP.need(row))
    local place = pick and pick.place and GP.placeOf(pick)
    if place and not GP.going(place) and not GP.atSpot(place) then return pick, place end
    return nil
end
local function label(row)
    local pick = goable(row)
    if pick then return 'Go: ' .. tostring(pick.label), 'ready' end
    local need = GP.need(row)
    return 'Where to get ' .. (need and (need.count .. ' ' .. tostring(need.name)) or 'it') .. '?', 'ready'
end
local function press(row)
    local pick, place = goable(row)
    if pick then
        local far = GP.go(place, pick.label)
        return 'shown', (far and 'Shortest Path leads to ' or 'The arrow points at ') .. tostring(pick.label)
            .. '. Press again for other spots.'
    end
    -- FARM-31: a herb or ore he gathers himself opens the run planner with it ticked; a kill or a skin, the spots
    local need = GP.need(row)
    local RPL, Ga, FG = NS.RunPlanner, NS.Gather, NS.Farming
    if need and RPL and Ga and Ga.places and FG then
        local ok, places = pcall(Ga.places, FG.ctx(), G.charKey(), need.item)
        local own = false
        for _, e in ipairs(ok and places or {}) do if e.kind == 'herb' or e.kind == 'mine' then own = true end end
        if own and RPL.show(need.item) then return 'shown' end
    end
    if GP.show(row) then return 'shown' end
    return 'nothing'
end
GP.label, GP.press = label, press
if NS.Act and NS.Act.kind then NS.Act.kind('gather', {label = label, press = press}) end

---------------------------------------------------------------------------------------------------
-- FARM-40 (11-20: "what if we built a HUD on the screen? that JUST showed the Ore for mining? no fancy layout no
-- nothing, can't be clicked or its click through so it doesn't interfere with anything that just mimics the mini
-- map on screen?"; FARM-39 had shown the game never names a node to an addon): the game's own minimap, moved to
-- the middle of the screen while a miner or herbalist is out in the world. Big, its map picture made see-through
-- (a clear mask, UI/HudMask.tga), so only its dots show: the ore Find Minerals marks (herbs with Find Herbs), the
-- party, a corpse. It turns with the camera (rotateMinimap on while it shows), so a dot above the middle is ahead
-- of him, at the widest zoom. It never takes a click or the mouse wheel. Addons' minimap buttons and pins
-- (GatherMate2's old spawn spots, through HereBeDragons) are put away meanwhile: only what the game tracks now.
-- FARM-40a (11-20, first look: "i love the size but its showing everything, i just want the actual nodes if they
-- appear from tracking"): OneForAll's square minimap puts its own mask back each time the game sets the minimap up
-- (a camera-turn change does), so the clear mask is put back on top of any mask set while it shows, and the mask he
-- had (square or round) is the one put back after. Everything else on or around the minimap is faded to nothing,
-- never hidden (an addon showing its pin again leaves it unseen): its buttons, pins and icons, the cluster (ring,
-- dial, zone text, clock) and anything anchored to it (the coordinates). The game has one minimap: while the HUD
-- shows, the corner holds nothing (FARM-40a read-out, 11-20: "CreateFrame(): Unknown frame type 'Minimap'").
-- FARM-40b (11-20, second look: the "!" quest icons, a quest area's ring and GatherMate2's icons "flashing every
-- second about"): Forever tracks several things at once (Find Minerals, Flight Master, Innkeeper, Account Completed
-- Quests, Track Quest POIs), so every tracking but Find Minerals and Find Herbs is switched off while it shows and
-- back on after (by name in the saved file: a crash still puts them back; never in combat or a cast). A faded thing
-- an addon sets its alpha on again (GatherMate2 does, each second) goes back to nothing at once. HereBeDragons'
-- pins are never moved (a stand-in broke RXPGuides' copy: "HereBeDragons-Pins-2.0.lua:204: attempt to call a nil
-- value"), and the game's forbidden frames are never touched.
-- Back in the corner as it was in a town, an instance, on a taxi, dead, or after /af hud (or its key: per
-- character, kept). The spawn-spot ping planned before (11-20, "2. yes.") waits: this shows the real ones.
-- FARM-40d (11-20: "off by default when she gets the new version. and every character should get the hud not just
-- gatherers"): every character may have it, off until switched on (a copy that already had the HUD keeps it on
-- unless switched off, as it was).
-- FARM-40e (11-20: "a settings on the companion where i can toggle what i want to see on the hud ... i'd like to
-- have one place to turn everything on and off"; "the minimap goes to just 100% normal what it was before"): a
-- right-click on the companion's "HUD" opens "On the HUD", one switch a kind, all off but ore and herbs: quest areas
-- and markers (the game's quest tracking), flight masters, innkeepers and other tracking (the rest of it),
-- GatherMate2's spots, RareScanner's rares and treasures, other addons' icons (RestedXP's switch gone 11-24). Only the
-- HUD: the minimap in the corner is never changed. An addon's icon is known by HereBeDragons' list of whose it is
-- (the first time an addon adds one, the call's own file says which), GatherMate2's by their name.
local H = {}
NS.Hud = H
H.SIZE = 0.6                 -- its width, of the screen's height (ours)
H.TICK = 0.5                 -- seconds between looks (ours)
H.ZOOM = 0                   -- the widest zoom: the most ground
H.MASK = 'Interface\\AddOns\\ArthasForever2\\UI\\HudMask'     -- clear: the map goes, the dots stay
H.SQUARE = 'Interface\\ChatFrame\\ChatFrameBackground'          -- OneForAll's square mask
H.ROUND = 186178                 -- the round mask by its file ID (OneForAll: the path left Forever's map empty)
H.RINGS = {'MinimapBackdrop', 'MinimapBorder', 'MinimapCompassTexture', 'MinimapNorthTag', 'MinimapCompassTextureUnderlay'}
H.ANCHOR_EVERY = 4               -- ticks between looks for frames anchored to the minimap (2 s)
H.LAYERS = {
    {key = 'questObj', text = 'Your quests: where to go and turn in'},          -- QUEST-06c, on at first
    {key = 'quests', text = 'Quest areas and quest markers'},
    {key = 'town', text = 'Flight masters, innkeepers, other tracking'},
    {key = 'gathermate', text = "GatherMate2's own icons"},
    {key = 'rares', text = 'RareScanner: rares and treasures'},
    {key = 'other', text = "Other addons' minimap icons"},
}
H.OWNER_LAYER = {GatherMate2 = 'gathermate', RareScanner = 'rares'}
H.FINDS = {'Find Minerals', 'Find Herbs'}
H.FINDER_SPELLS = {[2383] = true, [8387] = true, [2580] = true, [8388] = true}   -- Find Herbs, Find Minerals (Sparkles_Forever)
H.on, H.was, H.why, H.size, H.maskOk = false, nil, nil, nil, nil
H.errors = {}

local function pack(...) return {n = select('#', ...), ...} end
-- A method on a frame, nil when it is missing or fails (the failure kept for the debug report).
local function meth(obj, name, ...)
    local f = type(obj) == 'table' and obj[name] or nil
    if type(f) ~= 'function' then return nil end
    local r = pack(pcall(f, obj, ...))
    if not r[1] then
        if #H.errors < 10 then H.errors[#H.errors + 1] = name .. ': ' .. tostring(r[2]) end
        return nil
    end
    return unpack(r, 2, r.n)
end
H.meth = meth

-- Kept across logins (never a fact: nothing in the plan reads it): {default = 'on'|'off', char = {[char] = bool},
-- layers = {[key] = true}, rotateWas, trackOff}. FARM-40d: the first HUD's {off = {...}} (on unless switched off)
-- carries over as default 'on'; a new copy starts 'off'.
local function db()
    local d = NS.store and NS.store.db
    if type(d) ~= 'table' then return {default = 'off', char = {}, layers = {}} end
    if type(d.hud) ~= 'table' then d.hud = {default = 'off'} end
    local h = d.hud
    if type(h.off) == 'table' then
        h.char = type(h.char) == 'table' and h.char or {}
        for k in pairs(h.off) do h.char[k] = false end
        h.off = nil
        h.default = h.default or 'on'
    end
    if h.default ~= 'on' then h.default = 'off' end
    if type(h.char) ~= 'table' then h.char = {} end
    if type(h.layers) ~= 'table' then h.layers = {} end
    return h
end
H.db = db

local function getCVar(k) return G.call('C_CVar.GetCVar', k) or G.call('GetCVar', k) end
local function setCVar(k, v)
    if type(C_CVar) == 'table' and type(C_CVar.SetCVar) == 'function' then return G.call('C_CVar.SetCVar', k, v) end
    return G.call('SetCVar', k, v)
end

-- The tracking switched on now, by name (Find Minerals, Find Herbs ...): the modern list or the classic one.
function H.tracking()
    local out = {}
    local n = G.call('C_Minimap.GetNumTrackingTypes') or G.call('GetNumTrackingTypes') or 0
    for i = 1, n do
        local a, _, c = G.call('C_Minimap.GetTrackingInfo', i)
        local name, active
        if type(a) == 'table' then name, active = a.name, a.active
        else
            if a == nil then a, _, c = G.call('GetTrackingInfo', i) end
            name, active = a, c
        end
        if active and name then out[#out + 1] = name end
    end
    return out
end

-- FARM-40h (11-21: "the HUD is turning on way too late in the open world after i leave a small town, needs to come on
-- quicker"): a small town (no capital) holds the HUD back only within H.TOWN_CORE yd of its mailbox, bank or house, read
-- from where he stands at each look (the town's 150 yd reach, and its 2-second read, stand for the errands).
H.TOWN_CORE = 60              -- yards (ours, adjustable)
function H.inTownCore(pos)
    local P = NS.Pos
    if not (P and P.distance and pos and pos.wx) then return false end
    for _, kind in ipairs({'mailbox', 'bank', 'house'}) do
        for _, pl in ipairs(NS.store and NS.store:get('place', kind) or {}) do
            local d = P.distance(pos, pl)
            if d and d <= H.TOWN_CORE then return true end
        end
    end
    local side = NS.Find and NS.Find.side and NS.Find.side() or nil
    for _, pl in ipairs(P.guideMailboxes and P.guideMailboxes(side) or {}) do
        local d = P.distance(pos, pl)
        if d and d <= H.TOWN_CORE then return true end
    end
    return false
end

-- Whether it shows now, and else why not.
function H.wanted()
    if type(_G.Minimap) ~= 'table' then return false, 'the game has no minimap' end
    local key = G.charKey()
    if not H.switchedOn(key) then return false, 'off for this character' end
    if G.call('UnitIsDeadOrGhost', 'player') then return false, 'dead' end
    if G.flying() then return false, 'on a taxi' end
    if G.call('IsInInstance') then return false, 'in an instance' end
    local w = NS.store and NS.store:get('where', key)
    if w and w.instance then return false, 'in an instance' end
    if w and w.town and (w.capital or H.inTownCore(NS.Pos and NS.Pos.read())) then return false, 'in a town' end   -- FARM-40h
    return true
end

-- The clear picture is a new file: the game finds a new file only at its next start, and says false then.
function H.maskReady()
    if H.maskOk ~= nil then return H.maskOk end
    if not H.probe then
        H.probe = meth(UIParent, 'CreateTexture', nil, 'BACKGROUND')
        meth(H.probe, 'Hide')
    end
    H.maskOk = meth(H.probe, 'SetTexture', H.MASK) ~= false
    return H.maskOk
end

-- Its width: a share of the screen's height (768 when the game cannot say).
function H.wide()
    local h = meth(UIParent, 'GetHeight')
    if type(h) ~= 'number' or h <= 0 then h = 768 end
    return math.floor(h * H.SIZE)
end

function H.makeFrame()
    if H.frame then return H.frame end
    local f = CreateFrame('Frame', 'ArthasForever2Hud', UIParent)
    meth(f, 'SetFrameStrata', 'BACKGROUND')
    meth(f, 'SetPoint', 'CENTER', UIParent, 'CENTER', 0, 0)
    meth(f, 'EnableMouse', false)
    meth(f, 'Hide')
    H.frame = f
    return f
end

-- FARM-40b: the tracking list as the game gives it ({index, name, active, spell}); a secret value is never read.
local function secret(v) return G.call('issecretvalue', v) == true end
function H.trackList()
    local out = {}
    local n = G.call('C_Minimap.GetNumTrackingTypes') or 0
    for i = 1, n do
        local info = G.call('C_Minimap.GetTrackingInfo', i)
        if type(info) == 'table' and not secret(info.name) and type(info.name) == 'string' then
            out[#out + 1] = {index = i, name = info.name, active = info.active == true,
                spell = not secret(info.spellID) and info.spellID or nil}
        end
    end
    return out
end
local function finder(t)
    for _, n in ipairs(H.FINDS) do if t.name == n then return true end end
    return H.FINDER_SPELLS[t.spell or 0] == true
end
local function busy()
    return G.inCombat() or G.call('UnitCastingInfo', 'player') ~= nil or G.call('UnitChannelInfo', 'player') ~= nil
end
-- FARM-40g (11-20: Flight Master, Innkeeper and the quest tracking were found off after the HUD): a tracking is
-- switched by its name, its place in the list looked up right before (the list may reorder as one changes).
local function setTracking(name, on)
    local api = type(C_Minimap) == 'table' and C_Minimap.SetTracking
    if type(api) ~= 'function' then return false end
    for _, t in ipairs(H.trackList()) do
        if t.name == name then
            if t.active == on then return true end
            G.trace('C_Minimap.SetTracking', tostring(name) .. (on and ' on' or ' off'))       -- OTHER-14l
            return (pcall(api, t.index, on))
        end
    end
    return false
end
-- FARM-40e: a tracking's switch: the quest ones (Track Quest POIs, Account Completed Quests ...) or the rest.
function H.trackKind(t) return tostring(t.name):lower():find('quest', 1, true) and 'quests' or 'town' end
-- FARM-44: the finders as the game has them, for the rule, kept on a change.
-- FARM-44b (11-21, the stutter trims: "do fix 1"): only what FARM-44 asks is kept: which finders it has and whether
-- any one is on ({mine = {has}, herb = {has}, on}), so a tracking switcher flipping between them changes nothing and
-- never re-plans. "None on" is kept only once it still reads so H.NONE_ON_WAIT seconds later, so a switch's moment
-- between the two never counts either.
H.FINDER_KIND = {['Find Minerals'] = 'mine', ['Find Herbs'] = 'herb'}
H.FINDER_SPELL_KIND = {[2580] = 'mine', [8388] = 'mine', [2383] = 'herb', [8387] = 'herb'}
H.NONE_ON_WAIT = 2         -- seconds "none on" must last before it is kept (ours)
function H.finderState()
    local out, has, on = {}, false, false
    for _, t in ipairs(H.trackList()) do
        local k = H.FINDER_KIND[t.name] or H.FINDER_SPELL_KIND[t.spell or 0]
        if k then
            out[k], has = {has = true}, true
            if t.active then on = true end
        end
    end
    out.on = on
    return out, has
end
function H.readFinders(again)
    if not NS.store then return end
    local out, has = H.finderState()
    if has and not out.on and not again and C_Timer and C_Timer.After then
        if not H.finderWait then
            H.finderWait = true
            C_Timer.After(H.NONE_ON_WAIT, function() H.finderWait = nil; pcall(H.readFinders, true) end)
        end
        return
    end
    NS.store:set('finders', G.charKey(), out)
end
-- One press: the finder on (the row's own name), read again at once.
function H.finderOn(name)
    local ok = setTracking(name, true)
    pcall(H.readFinders)
    return ok
end
if NS.Act and NS.Act.kind then
    NS.Act.kind('finder', {
        label = function(row) return row.title, 'ready' end,
        press = function(row)
            local s = row.steps and row.steps[1]
            local name = s and s.finder
            if not name then return 'nothing' end
            if H.finderOn(name) then return 'shown', name .. ' is on.' end
            return 'nothing', 'The game did not turn on ' .. name .. '.'
        end,
    })
end
G.on('MINIMAP_UPDATE_TRACKING', function() pcall(H.readFinders) end)
G.on('PLAYER_ENTERING_WORLD', function()
    if C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(H.readFinders) end) end
end)
for _, e in ipairs({'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do G.on(e, function() pcall(H.readFinders) end) end

-- FARM-40i (11-27: "i no longer see the wow ! quest over npc heads"): the quest trackings decide which quest givers
-- show their "!" in the world too: the HUD never touches them.
function H.questTracking(t) return tostring(t and t.name or ''):lower():find('quest', 1, true) ~= nil end
-- FARM-40j: whether the saved file is there to keep the names to put back (at login it may not be yet).
function H.saved()
    local d = NS.store and NS.store.db
    return type(d) == 'table'
end
-- Every tracking but the finders, the quest ones and the switched-on kinds off, each one's name kept to come back;
-- one switched on again while it shows comes back at once.
function H.quiet()
    if H.quieted or busy() or not H.saved() then return end                        -- FARM-40j
    local d = db()
    if type(d.trackOff) ~= 'table' then d.trackOff = {} end
    for _, t in ipairs(H.trackList()) do
        local keep = finder(t) or H.questTracking(t) or H.layerOn(H.trackKind(t))   -- FARM-40i
        if t.active and not keep then
            if setTracking(t.name, false) then d.trackOff[t.name] = true end
        elseif not t.active and keep and d.trackOff[t.name] then
            if setTracking(t.name, true) then d.trackOff[t.name] = nil end
        end
    end
    H.quieted = true
end
-- Back on, by name; false while it must wait (combat, a cast), tried again at the next look.
-- FARM-40j: back only once the game's list reads it on; a name tried H.BACK_TRIES looks in a session is let go.
H.BACK_TRIES = 3
H.backTries = {}
local function isOn(name)
    for _, t in ipairs(H.trackList()) do if t.name == name then return t.active end end
    return nil
end
function H.trackBack()
    local d = db()
    if type(d.trackOff) ~= 'table' or next(d.trackOff) == nil then d.trackOff = nil; return true end
    if busy() then return false end
    local names = {}
    for name in pairs(d.trackOff) do names[#names + 1] = name end
    local left = {}
    for _, name in ipairs(names) do
        setTracking(name, true)
        local on = isOn(name)
        if on == false then
            H.backTries[name] = (H.backTries[name] or 0) + 1
            if H.backTries[name] < H.BACK_TRIES then left[name] = true end
        end
    end
    d.trackOff = next(left) and left or nil            -- one not put back is tried again at the next look
    return d.trackOff == nil
end
-- FARM-40k: once on each character, out of the HUD: every quest tracking found off is put back on (his reports showed
-- each switched off by this addon and never put back).
function H.repairTracking()
    if not H.saved() or busy() then return false end
    local d = db()
    d.repaired = type(d.repaired) == 'table' and d.repaired or {}
    local me = G.charKey and G.charKey()
    if not me or d.repaired[me] then return true end
    local list = H.trackList()
    if #list == 0 then return false end
    for _, t in ipairs(list) do
        if not t.active and H.questTracking(t) then setTracking(t.name, true) end
    end
    d.repaired[me] = G.now()
    return true
end

-- The mask he had: the last one anyone else set, else his shape's (OneForAll answers SQUARE).
H.lastMask = nil
function H.ownMask()
    if H.lastMask ~= nil then return H.lastMask end
    return G.call('GetMinimapShape') == 'SQUARE' and H.SQUARE or H.ROUND
end
function H.applyMask()
    H.setting = true
    meth(_G.Minimap, 'SetMaskTexture', H.MASK)
    H.setting = false
end
-- Another addon or the game sets a mask: kept as his, and while it shows ours goes back on top a moment later.
if type(_G.Minimap) == 'table' and type(hooksecurefunc) == 'function' then
    pcall(hooksecurefunc, _G.Minimap, 'SetMaskTexture', function(_, tex)
        if H.setting then return end
        H.lastMask = tex
        if H.on and H.was then
            H.was.mask = tex
            if C_Timer and C_Timer.After then C_Timer.After(0, function() if H.on then H.applyMask() end end)
            else H.applyMask() end
        end
    end)
end

-- The game's forbidden frames answer nothing to an addon: never touched.
local function forbidden(obj) return meth(obj, 'IsForbidden') and true or false end

-- FARM-40b: an addon setting the alpha of a faded thing again (GatherMate2, each second) is kept as its wish for
-- later, and the thing goes back to nothing at once. Hooked once a thing.
H.watched = setmetatable({}, {__mode = 'k'})
function H.watchAlpha(obj)
    if H.watched[obj] or type(hooksecurefunc) ~= 'function' or meth(obj, 'IsProtected') then return end
    H.watched[obj] = true
    pcall(hooksecurefunc, obj, 'SetAlpha', function(self, a)
        if H.fading or not H.on then return end
        local f = H.was and H.was.faded and H.was.faded[self]
        if not f then return end
        if type(a) == 'number' and a ~= 0 then f.alpha = a end
        if f.visible then return end                       -- switched on: its own alpha stands
        H.fading = true
        pcall(self.SetAlpha, self, 0)
        H.fading = false
    end)
end

-- One thing faded to nothing (and its clicks off), its alpha and mouse kept to come back. `visible`: an icon
-- switched on (FARM-40e) keeps its own alpha, its clicks still off (the HUD is never clicked).
function H.fade(obj, mouse, visible)
    local faded = H.was and H.was.faded
    if not faded or type(obj) ~= 'table' or obj == H.frame or forbidden(obj) then return end
    if not faded[obj] then
        local a = meth(obj, 'GetAlpha')
        faded[obj] = {alpha = type(a) == 'number' and a or 1, mouse = mouse and meth(obj, 'IsMouseEnabled') or nil}
        H.watchAlpha(obj)
    end
    local s = faded[obj]
    s.visible = visible and true or nil
    H.fading = true
    meth(obj, 'SetAlpha', visible and s.alpha or 0)
    H.fading = false
    if faded[obj].mouse and not meth(obj, 'IsProtected') then meth(obj, 'EnableMouse', false) end
end

local function anchoredTo(obj, target)
    if forbidden(obj) then return false end
    for i = 1, (meth(obj, 'GetNumPoints') or 0) do
        local _, rel = meth(obj, 'GetPoint', i)
        if rel == target then return true end
    end
    return false
end

-- Everything but the game's own dots: the minimap's children and pictures, the cluster around it, the rings,
-- and (every 2 s) the screen's frames anchored to it.
function H.tuck()
    if not (H.was and H.was.faded) then return end
    local mm = _G.Minimap
    local owners = H.pinOwners()
    local ours = NS.Spots and NS.Spots.ours or {}
    for _, k in ipairs(pack(meth(mm, 'GetChildren'))) do
        if not ours[k] then                                        -- FARM-42: our own spots are never faded
            local layer = H.layerOf(k, owners)
            H.fade(k, true, layer ~= nil and H.layerOn(layer))
        end
    end
    for _, r in ipairs(pack(meth(mm, 'GetRegions'))) do H.fade(r, false) end
    H.fade(_G.MinimapCluster, false)
    for _, n in ipairs(H.RINGS) do H.fade(_G[n], false) end
    H.ticks = (H.ticks or 0) + 1
    if H.ticks % H.ANCHOR_EVERY == 1 then
        for _, k in ipairs(pack(meth(UIParent, 'GetChildren'))) do
            if k ~= H.frame and k ~= _G.MinimapCluster and anchoredTo(k, mm) then H.fade(k, true) end
        end
    end
end

-- FARM-40e: whose icon a minimap child is. HereBeDragons keeps {ref = {icon = true}} for every addon that puts
-- icons on the minimap; the first time a ref adds one, the call's own file says which addon it is.
function H.hbd()
    local LS = _G.LibStub
    if LS == nil then return nil end
    local ok, pins = pcall(LS, 'HereBeDragons-Pins-2.0', true)
    return ok and type(pins) == 'table' and pins or nil
end
H.refAddon = setmetatable({}, {__mode = 'k'})
function H.ownerFromStack(stack)
    if type(stack) ~= 'string' then return nil end
    for line in stack:gmatch('[^\n]+') do
        if not line:find('HereBeDragons', 1, true) and not line:find('ArthasForever2', 1, true) then
            local a = line:match('AddOns[/\\]([^/\\]+)[/\\]') or line:match('^%[?@?"?([%w_%-!%.]+)[/\\]')
            if a and a ~= 'Interface' then return a end
        end
    end
end
function H.learnOwners()
    local pins = H.hbd()
    if not pins or H.hookedPins == pins or type(hooksecurefunc) ~= 'function' then return end
    H.hookedPins = pins
    local function learn(_, ref)
        if ref == nil or H.refAddon[ref] ~= nil then return end
        H.refAddon[ref] = H.ownerFromStack(G.call('debugstack', 2, 12, 0)) or false
    end
    for _, fn in ipairs({'AddMinimapIconMap', 'AddMinimapIconWorld'}) do
        if type(pins[fn]) == 'function' then pcall(hooksecurefunc, pins, fn, learn) end
    end
end
-- A ref never seen adding one: its addon by its own global, when it has one.
function H.guessOwner(ref)
    for _, name in ipairs({'GatherMate2', 'RareScanner'}) do
        if rawget(_G, name) == ref then return name end
    end
    return nil
end
function H.pinOwners()
    local pins = H.hbd()
    local reg = pins and pins.minimapPinRegistry
    local out = {}
    if type(reg) ~= 'table' then return out end
    for ref, set in pairs(reg) do
        if type(set) == 'table' then
            local owner = H.refAddon[ref] or H.guessOwner(ref) or 'unknown'
            for icon in pairs(set) do out[icon] = owner end
        end
    end
    return out
end
-- The switch a minimap child answers to, or nil for the minimap's own things (buttons, rings): always faded.
function H.layerOf(k, owners)
    local name = meth(k, 'GetName')
    if type(name) == 'string' and name:find('^GatherMatePin') then return 'gathermate' end
    local owner = owners and owners[k]
    if owner == nil then return nil end
    return H.OWNER_LAYER[owner] or 'other'
end

-- FARM-43 (11-20: "we need a way to set the hud up easy for farming or not"; the Map panel, "yes do it"): each
-- character has its own setup: the HUD on or off, what else shows on it, and the gathering spots (FARM-42) on the
-- minimap and on the HUD. One click on Gathering, Questing or Off sets it all; a switch after that makes it its own.
-- A character that gathers nothing starts with Questing's switches; one that gathers, with the account's (FARM-40e).
-- FARM-43a (11-23: "get rid of the set it up for options"): no set-ups; a character that gathers nothing shows the
-- quest areas and rares on its HUD until switched otherwise.
H.QUEST_LAYERS = {quests = true, rares = true}
H.SPOT_DEFAULTS = {skillOnly = true, hideNear = true, near = 90, far = 250, farStyle = 'faint', oreHud = true,
    herbHud = true,                            -- ours: about where the game starts showing a node's dot; adjustable
    fade = true, full = 120, start = 30,       -- FARM-42a: fully shown within 120 yd, 30% at the far distance (ours)
    hudMax = 5, checked = true, checkedMin = 5,  -- FARM-42b: the nearest 5 on the HUD; a checked spot hides 5 minutes
    ring = true, ringAlpha = 15,               -- FARM-42f, FARM-42h: the HUD's ring, 15% white ("can be more faint")
    switcher = true,                           -- FARM-45: our own tracking switcher
    farmOnly = true,                           -- FARM-46, FARM-47: "Currently farming"
    money = false}                             -- FARM-47: "Money nodes", off until switched on
H.RING_STEP = 5
-- FARM-42h (11-21: "these settings are getting confusing for me. i googled the max yards for both herb and mine and its
-- 100 yards. can you make these settings simple and set the circle to 100 yards"; within 100 the icons go but the
-- skill-only dark dots stay; "maybe 200 is the edge of our hud where the faded icons exist and they slowly fade IN to 100
-- yards"): the distances are fixed, whatever a copy saved before. Within the tracking range a spot's icon goes while its
-- finder is on and the game's own dot tells; beyond it a spot is faint (50%, ours) out to the HUD's edge, no fade (the
-- band is too thin to fade across). A checked spot waits 10 minutes, the HUD shows the nearest 5. The panel keeps the
-- kinds, the skill-only switch and the ring. The range is measured, not looked up (11-21: the ring at 100 had ore and
-- herb dots well outside it; "Bruiseweed straight ahead at max distance" was the spot 187 yd off, another herb went at
-- about 189): 185 yd, just inside, so a spot within the ring always has its dot.
H.TRACK_YARDS = 185
H.SPOT_FIXED = {near = H.TRACK_YARDS, hideNear = true, full = H.TRACK_YARDS, far = H.TRACK_YARDS, farStyle = 'faint',
    fade = false, start = 50, checked = true, checkedMin = 10, hudMax = 5,     -- 11-21: checked spots skipped "10 minutes"
    target = true,                             -- FARM-42i (11-23: "lead me to next stop, leave on and take off")
    ring = false,                              -- FARM-42k (11-23: "we now know 185 ... drop the faint circle, no longer needed")
    switchMute = true}                         -- FARM-45a (11-23: "switch without sound doesn't need an option")
H.FULL_STEP, H.START_STEP = 10, 10
H.NEAR_STEP, H.FAR_STEP = 10, 25
H.FAR_STYLES = {'hidden', 'faint', 'shown'}
function H.gathers(key)
    local k = NS.Spots and NS.Spots.kinds(key) or {}
    return (k.mine or k.herb) and true or false
end
function H.setup(key)
    local h = db()
    if type(h.setup) ~= 'table' then h.setup = {} end
    key = key or G.charKey()
    local s = h.setup[key]
    if type(s) ~= 'table' then s = {}; h.setup[key] = s end
    if type(s.layers) ~= 'table' then s.layers = {} end
    if type(s.spots) ~= 'table' then s.spots = {} end
    return s
end
H.LAYER_DEFAULTS = {questObj = true}      -- QUEST-06c: his quests' spots, on until he switches them off
function H.layerOn(key)
    local v = H.setup().layers[key]
    if v ~= nil then return v == true end
    if H.LAYER_DEFAULTS[key] ~= nil and db().layers[key] == nil then return H.LAYER_DEFAULTS[key] end
    if not H.gathers() then return H.QUEST_LAYERS[key] == true end
    return db().layers[key] == true
end
-- A spot switch: this character's, else the default. The minimap's spots follow the copy's default (on for the
-- first HUD's copy, off for a new one), so a new copy's minimap stays as it was until they are switched on.
function H.spotOpt(name)
    if H.SPOT_FIXED[name] ~= nil then return H.SPOT_FIXED[name] end              -- FARM-42h
    local v = H.setup().spots[name]
    if v ~= nil then return v end
    if name == 'oreMap' or name == 'herbMap' then return db().default == 'on' end
    return H.SPOT_DEFAULTS[name]
end
local function changed()
    H.quieted = false
    if H.on then H.quiet(); H.tuck() end
    if NS.Spots and NS.Spots.refresh then NS.Spots.refresh() end
    if NS.Companion and NS.Companion.hudLabel then pcall(NS.Companion.hudLabel) end
    if H.menuShown() then H.drawMenu() end
end
H.changed = changed
function H.setSpotOpt(name, v)
    local s = H.setup()
    s.spots[name] = v
    changed()
end
-- FARM-40e: one switch changed, the HUD redrawn at once.
function H.setLayer(key, on)
    local s = H.setup()
    s.layers[key] = on and true or false
    changed()
end

-- The Map panel (a right-click on the companion's "HUD"): a row a switch, its buttons on the right, lit when on.
-- FARM-43a (11-23: "simplify this and make it easier to see, read, and use"): big words, one plain sentence a row,
-- each kind's minimap and HUD a row of its own; no set-ups, no HUD switch (the companion's "HUD" is that), no
-- distances, the next-spots marker and the silent switch always on.
local MW = {rows = {}}
H.menuWidgets = MW
H.MENU_W, H.MENU_ROW, H.MENU_BTN, H.MENU_SMALL, H.MENU_ROWS = 520, 26, 60, 28, 24
H.MENU_FONT, H.MENU_TITLE = 14, 16
local function onOff(name)
    local on = H.spotOpt(name) and true or false
    return {label = on and 'On' or 'Off', on = on, click = function() H.setSpotOpt(name, not on) end}
end
-- FARM-43b (11-23: "i'm wondeirng if we can revamp the HUD widow?"; "the dark dot for all but what i'm farming isn't clear
-- in the window"; "Can we tell users how to start a farm and where to go?"): the kinds a row each with its minimap and
-- HUD switches side by side; the dark dots under their own heading, each with a line saying what it does (what he
-- farms stays bright whatever its skill); how a farm starts and ends; and whose icons "Other addons" are now.
local function mapHud(name, label)
    local on = H.spotOpt(name) and true or false
    return {label = label, on = on, w = 76, click = function() H.setSpotOpt(name, not on) end}
end
function H.farmingName()
    local FG = NS.Farming
    if not FG then return nil end
    local s = FG.session and FG.session() or nil
    if s and s.goal and s.goal.name then return s.goal.name end
    local pick = FG.picked and FG.picked() or nil
    return pick and (pick.name or pick.label) or nil
end
function H.otherOwners()
    local seen, out = {}, {}
    for _, owner in pairs(H.pinOwners()) do
        if owner ~= 'unknown' and not H.OWNER_LAYER[owner] and not seen[owner] then seen[owner] = true; out[#out + 1] = owner end
    end
    table.sort(out)
    return out
end
-- FARM-47c (11-24: "we can get rid of all the lengthy descriptions"): the three buttons first, then the spots' switches,
-- then what else shows on the HUD. (was: FARM-43b's explaining lines)
function H.menuLines()
    local out = {}
    local k = NS.Spots and NS.Spots.kinds() or {}
    if k.mine or k.herb then
        out[#out + 1] = {kind = 'head', text = 'Show these nodes'}
        out[#out + 1] = {text = 'Money nodes', buttons = {onOff('money')}}
        out[#out + 1] = {text = 'Skill ups', buttons = {onOff('skillOnly')}}
        local farming = H.farmingName()
        out[#out + 1] = {text = 'Currently farming' .. (farming and (': ' .. tostring(farming)) or ': nothing now'),
            buttons = {onOff('farmOnly')}}
        local ranks = {}
        if k.mine then ranks[#ranks + 1] = 'Mining ' .. k.mine end
        if k.herb then ranks[#ranks + 1] = 'Herbalism ' .. k.herb end
        out[#out + 1] = {kind = 'head', text = 'Ore and herb spots  (' .. table.concat(ranks, ', ') .. ')'}
        if k.mine then out[#out + 1] = {text = 'Ore spots on the', buttons = {mapHud('oreMap', 'Minimap'), mapHud('oreHud', 'HUD')}} end
        if k.herb then out[#out + 1] = {text = 'Herb spots on the', buttons = {mapHud('herbMap', 'Minimap'), mapHud('herbHud', 'HUD')}} end
        if k.mine and k.herb then                                                   -- FARM-45
            out[#out + 1] = {text = string.format('Switch ore and herb tracking every %d s', H.SWITCH_EVERY),
                buttons = {onOff('switcher')}}
        end
    end
    out[#out + 1] = {kind = 'head', text = 'Also on the HUD'}
    for _, l in ipairs(H.LAYERS) do
        local on = H.layerOn(l.key)
        out[#out + 1] = {text = l.text, buttons = {{label = on and 'On' or 'Off', on = on, click = function() H.setLayer(l.key, not on) end}}}
    end
    return out
end
local function paintButton(b, on, plain)
    local L = NS.Look
    local look = L and (plain and L.PLAIN or (on and L.LIT or L.DARK))
    if look then
        b.bg:SetColorTexture(look.bg[1], look.bg[2], look.bg[3], 1)
        b.t:SetTextColor(look.text[1], look.text[2], look.text[3], 1)
    end
end
function H.buildMenu()
    if MW.frame then return MW.frame end
    local L = NS.Look
    local f = CreateFrame('Frame', 'ArthasForever2HudMenu', UIParent)
    f:SetSize(H.MENU_W, 40)
    f:SetFrameStrata('DIALOG')
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    if L then L.fill(f, {0.04, 0.045, 0.06, 0.97}) end
    local title = L and L.words(f, H.MENU_TITLE, L.GOLD) or f:CreateFontString(nil, 'OVERLAY')
    title:SetPoint('TOPLEFT', 10, -8)
    title:SetText('Map and HUD')
    for i = 1, H.MENU_ROWS do
        local r = CreateFrame('Frame', nil, f)
        r:SetSize(H.MENU_W - 12, H.MENU_ROW)
        r:SetPoint('TOPLEFT', 6, -32 - (i - 1) * H.MENU_ROW)
        local label = L and L.words(r, H.MENU_FONT, L.WHITE) or r:CreateFontString(nil, 'OVERLAY')
        label:SetPoint('LEFT', 4, 0)
        local btns = {}
        for j = 1, 3 do
            local b = CreateFrame('Button', nil, r)
            b:SetSize(H.MENU_BTN, H.MENU_ROW - 4)
            local bg = b:CreateTexture(nil, 'BACKGROUND')
            bg:SetAllPoints()
            local tx = L and L.words(b, H.MENU_FONT - 1, L.WHITE, 'CENTER') or b:CreateFontString(nil, 'OVERLAY')
            tx:SetPoint('CENTER')
            b:SetScript('OnClick', function()
                local l = MW.shown and MW.shown[i]
                local bb = l and l.buttons and l.buttons[j - (3 - #l.buttons)]      -- the buttons sit at the right
                if bb and bb.click then bb.click() end
            end)
            b:Hide()
            btns[j] = {b = b, bg = bg, t = tx}
        end
        MW.rows[i] = {frame = r, label = label, btns = btns}
        r:Hide()
    end
    -- FARM-40f (11-20: "i had to guess how to close the HUD pop op, would be nice if just clicking anywhere but the pop
    -- up closed it"): a mouse press anywhere but on it (or on "HUD", whose own click switches it) closes it.
    f:SetScript('OnEvent', function(_, event) if event == 'GLOBAL_MOUSE_DOWN' then H.outsideClick() end end)
    f:SetScript('OnHide', function(self) pcall(self.UnregisterEvent, self, 'GLOBAL_MOUSE_DOWN') end)
    MW.frame = f
    f:Hide()
    if type(UISpecialFrames) == 'table' then table.insert(UISpecialFrames, 'ArthasForever2HudMenu') end   -- Q-UI-05
    return f
end
function H.drawMenu()
    if not MW.frame then return end
    local L = NS.Look
    local lines = H.menuLines()
    MW.shown = lines
    for i, w in ipairs(MW.rows) do
        local l = lines[i]
        if l then
            w.label:SetText(l.text or '')
            if L then
                L.tint(w.label, l.kind == 'head' and L.GOLD or (l.kind == 'note' and {0.6, 0.6, 0.6} or L.WHITE))
            end
            local right = nil
            for j = 3, 1, -1 do
                local b = w.btns[j]
                local spec = l.buttons and l.buttons[j - (3 - #(l.buttons or {}))]
                if spec then
                    b.b:SetWidth(spec.w or (spec.small and H.MENU_SMALL or H.MENU_BTN))
                    b.b:ClearAllPoints()
                    if right then b.b:SetPoint('RIGHT', right, 'LEFT', -3, 0) else b.b:SetPoint('RIGHT', w.frame, 'RIGHT', -2, 0) end
                    right = b.b
                    b.t:SetText(spec.label or '')
                    paintButton(b, spec.on, spec.small)
                    b.b:Show()
                else
                    b.b:Hide()
                end
            end
            -- FARM-43a: the words end before the buttons, never under them
            w.label:ClearAllPoints()
            w.label:SetPoint('LEFT', w.frame, 'LEFT', 4, 0)
            if right then w.label:SetPoint('RIGHT', right, 'LEFT', -6, 0) else w.label:SetPoint('RIGHT', w.frame, 'RIGHT', -4, 0) end
            w.frame:Show()
        else
            w.frame:Hide()
        end
    end
    MW.frame:SetHeight(42 + math.min(#lines, H.MENU_ROWS) * H.MENU_ROW)
end
function H.menuShown() return MW.frame ~= nil and MW.frame:IsShown() and true or false end
function H.showMenu(anchor)
    H.buildMenu()
    H.drawMenu()
    MW.frame:ClearAllPoints()
    if anchor then MW.frame:SetPoint('TOPRIGHT', anchor, 'BOTTOMRIGHT', 0, -2)
    else MW.frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 0) end
    MW.anchor = anchor
    MW.frame:Show()
    pcall(MW.frame.RegisterEvent, MW.frame, 'GLOBAL_MOUSE_DOWN')
end
function H.outsideClick()
    if not H.menuShown() then return end
    if meth(MW.frame, 'IsMouseOver') or (MW.anchor and meth(MW.anchor, 'IsMouseOver')) then return end
    MW.frame:Hide()
end
-- A press on one of its buttons by its row's words and the button's label (tests and /af).
function H.pressMenu(rowText, label)
    for i, l in ipairs(MW.shown or {}) do
        if l.text == rowText then
            for _, b in ipairs(l.buttons or {}) do
                if b.label == label and b.click then b.click(); return true end
            end
        end
    end
    return false
end
function H.toggleMenu(anchor) if H.menuShown() then MW.frame:Hide() else H.showMenu(anchor) end end

---------------------------------------------------------------------------------------------------
-- FARM-41 (11-20, the ore-spot layer: "i love that idea ... lets test it first then?"): the read-out that tells
-- whether the minimap answers an addon what it shows at a point, the way a mouse over it does (Sparkles_Forever
-- asks it so). Run at "Send debug": every gathering spot within the minimap's reach is asked at its own point,
-- written four ways, and a coarse grid too; which way the game answers, with what names, at what distance, and
-- which finders are on together, are kept for the report. Nothing is drawn or changed.
H.MINIMAP_YARDS = {outdoor = {[0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3},
    indoor = {[0] = 300, 240, 180, 120, 80, 50}}     -- the minimap's width in yards a zoom (HereBeDragons' table)
H.PROBE_GRID = 10        -- points a side for the coarse grid (ours)
H.PROBE_SPOTS = 30       -- spots asked at most, the nearest (ours)

function H.minimapYards()
    local z = meth(_G.Minimap, 'GetZoom') or 0
    local t = G.call('IsIndoors') and H.MINIMAP_YARDS.indoor or H.MINIMAP_YARDS.outdoor
    return t[z] or t[0]
end
-- A world place's point on the minimap in pixels from its bottom-left corner, or nil off it. Q-MAP-05: wx is north,
-- wy is west; a turning minimap puts his facing up.
function H.minimapPoint(here, place)
    local mm = _G.Minimap
    local w, h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
    if type(w) ~= 'number' or type(h) ~= 'number' or not (here and here.wx and place and place.wx) then return nil end
    local north, east = place.wx - here.wx, here.wy - place.wy
    local sx, sy = east, north
    if tostring(getCVar('rotateMinimap') or '0') == '1' then
        local f = G.call('GetPlayerFacing')
        if type(f) == 'number' and not secret(f) then
            local c, s = math.cos(f), math.sin(f)
            sx, sy = east * c + north * s, -east * s + north * c
        end
    end
    local ppy = w / H.minimapYards()
    local x, y = w / 2 + sx * ppy, h / 2 + sy * ppy
    if x < 0 or y < 0 or x > w or y > h then return nil end
    return x, y
end
-- The ways of writing a minimap point: Sparkles_Forever's own (the screen's pixels: its corner and the point times its
-- effective scale; FARM-41a, 11-20: the first test asked the other four only and none answered), then its four tries.
H.CONVENTIONS = {
    {'pixels', function(mm, x, y)
        local l, b, s = meth(mm, 'GetLeft'), meth(mm, 'GetBottom'), meth(mm, 'GetEffectiveScale')
        if type(l) == 'number' and type(b) == 'number' and type(s) == 'number' then return (l + x) * s, (b + y) * s end
    end},
    {'interface', function(mm, x, y)
        local l, b = meth(mm, 'GetLeft'), meth(mm, 'GetBottom')
        if type(l) == 'number' and type(b) == 'number' then return l + x, b + y end
    end},
    {'minimap', function(_, x, y) return x, y end},
    {'screen', function(mm, x, y)
        local l, b = meth(mm, 'GetLeft'), meth(mm, 'GetBottom')
        local s, u = meth(mm, 'GetEffectiveScale'), meth(UIParent, 'GetEffectiveScale')
        if type(l) == 'number' and type(b) == 'number' and type(s) == 'number' and type(u) == 'number' and u > 0 then
            return (l + x) * s / u, (b + y) * s / u
        end
    end},
    {'fraction', function(mm, x, y)
        local w, h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
        if type(w) == 'number' and type(h) == 'number' and w > 0 and h > 0 then return x / w, y / h end
    end},
}
-- What the minimap says is at a point: its tooltip's names (or nil), and whether the game took the question and
-- answered at all (FARM-41a: the report tells a refused question, an empty answer and a named one apart).
function H.namesAt(px, py)
    local mm = _G.Minimap
    local ok, err = pcall(mm.UpdateMouseoverAtPoint, mm, px, py)
    if not ok then return nil, 'refused', tostring(err) end
    local okData, data = pcall(C_TooltipInfo.GetMinimapMouseover)
    if not okData then return nil, 'refused', tostring(data) end
    if type(data) ~= 'table' or secret(data.lines) or type(data.lines) ~= 'table' then return nil, 'empty' end
    local out = {}
    for _, l in ipairs(data.lines) do
        local t = type(l) == 'table' and l.leftText
        if type(t) == 'string' and not secret(t) then
            for part in t:gmatch('[^\n]+') do
                part = part:gsub('|A.-|a', ''):gsub('|T.-|t', ''):gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '')
                part = part:gsub('^%s+', ''):gsub('%s+$', '')
                if #part >= 2 then out[#out + 1] = part end
            end
        end
    end
    if #out == 0 then return nil, 'blank' end
    return out, 'named'
end
local function addName(list, n)
    for _, x in ipairs(list) do if x == n then return end end
    if #list < 6 then list[#list + 1] = n end
end
-- The gathering spots within the minimap's reach, nearest first: {node, kind, dist, place}.
function H.spotsInReach(here)
    local out = {}
    local zone = here and here.zone
    local rows = zone and NS.NodeData and NS.NodeData.nodes and NS.NodeData.nodes[zone] or {}
    local reach = H.minimapYards() / 2
    for _, r in ipairs(rows) do
        if (r[1] == 'herb' or r[1] == 'mine') and NS.Route and NS.Route.nodeSpots then
            for _, s in ipairs(NS.Route.nodeSpots(here.map, zone, r[1], r[2]) or {}) do
                local d = NS.Pos.distance(here, s)
                if d and d <= reach then out[#out + 1] = {node = r[2], kind = r[1], dist = d, place = s} end
            end
        end
    end
    table.sort(out, function(a, b) return a.dist < b.dist end)
    while #out > H.PROBE_SPOTS do table.remove(out) end
    return out
end
function H.probeTest()
    local mm = _G.Minimap
    local out = {hud = H.on, conventions = {}, spots = {}}
    if type(mm) ~= 'table' or type(mm.UpdateMouseoverAtPoint) ~= 'function' or type(C_TooltipInfo) ~= 'table'
            or type(C_TooltipInfo.GetMinimapMouseover) ~= 'function' then
        out.missing = true
        return out
    end
    local here = NS.Pos and NS.Pos.hereNow() or nil
    out.width, out.zoom, out.yards = meth(mm, 'GetWidth'), meth(mm, 'GetZoom'), H.minimapYards()
    out.indoors = G.call('IsIndoors') and true or false
    out.rotate = tostring(getCVar('rotateMinimap') or '0')
    out.tracking = {}
    for _, t in ipairs(H.trackList()) do if t.active then out.tracking[#out.tracking + 1] = t.name end end
    local mouseWas = meth(mm, 'IsMouseEnabled')
    if mouseWas == false then meth(mm, 'EnableMouse', true) end
    pcall(mm.SetUsingSoftCursor, mm, true)
    local w, h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
    for _, cv in ipairs(H.CONVENTIONS) do
        local c = {name = cv[1], probes = 0, answers = 0, refused = 0, blank = 0, names = {}}
        if type(w) == 'number' and type(h) == 'number' then
            for i = 1, H.PROBE_GRID do
                for j = 1, H.PROBE_GRID do
                    local px, py = cv[2](mm, (i - 0.5) * w / H.PROBE_GRID, (j - 0.5) * h / H.PROBE_GRID)
                    if px then
                        c.probes = c.probes + 1
                        local names, how, err = H.namesAt(px, py)
                        if how == 'refused' then c.refused = c.refused + 1; c.error = c.error or err end
                        if how == 'blank' then c.blank = c.blank + 1 end
                        if names then
                            c.answers = c.answers + 1
                            for _, n in ipairs(names) do addName(c.names, n) end
                        end
                    end
                end
            end
        end
        out.conventions[#out.conventions + 1] = c
    end
    for _, s in ipairs(here and H.spotsInReach(here) or {}) do
        local x, y = H.minimapPoint(here, s.place)
        local e = {node = s.node, kind = s.kind, dist = math.floor(s.dist + 0.5), hits = {}, how = {}}
        if x then
            for _, cv in ipairs(H.CONVENTIONS) do
                local px, py = cv[2](mm, x, y)
                local names, how
                if px then names, how = H.namesAt(px, py) end
                if names then e.hits[cv[1]] = table.concat(names, ', ') else e.how[cv[1]] = how or 'not written' end
            end
        else
            e.off = true
        end
        out.spots[#out.spots + 1] = e
    end
    pcall(mm.SetUsingSoftCursor, mm, false)
    if mouseWas == false then meth(mm, 'EnableMouse', false) end
    return out
end

-- FARM-47b (11-24: "i don't like that yellow big arrow on the HUD, instead i just want the one tick line about the length
-- of that arrow that is just on the top of the circle and then the N symbol floats around the circle as i turn. don't keep
-- the N upright, the bottom of the N should be fixed to the edge of the circle"): an N on the rim where north is, its foot
-- on the circle's edge and its top pointing out, going round as he turns (the HUD turns with him: north is his facing,
-- clockwise from up); the N is three bars, as the game turns textures and not words. A gold tick at the top of the
-- circle, just inside the rim, marks the way he faces. (was: a gold notch with a chevron at north, "arrow A")
H.NORTH = {tick = 22, w = 3, h = 12, nw = 9, stroke = 2, gap = 2}
function H.northFrame()
    if H.nf then return H.nf end
    local f = CreateFrame('Frame', nil, UIParent)
    if f.SetFrameStrata then f:SetFrameStrata('HIGH') end
    f:SetSize(1, 1)
    if f.EnableMouse then f:EnableMouse(false) end
    local function bar(w, h)
        local t = f:CreateTexture(nil, 'OVERLAY')
        if t.SetColorTexture then t:SetColorTexture(1, 0.82, 0, 1) end
        t:SetSize(w, h)
        return t
    end
    local N = H.NORTH
    H.nf = {f = f, tick = bar(N.w, N.tick), left = bar(N.stroke, N.h), right = bar(N.stroke, N.h),
        diag = bar(N.stroke, math.sqrt(N.nw * N.nw + N.h * N.h))}
    f:SetScript('OnUpdate', function() pcall(H.drawNorth) end)
    f:Hide()
    return H.nf
end
function H.northShow(on)
    local nf = H.northFrame()
    if on then nf.f:Show() else nf.f:Hide() end
end
-- Where north is on the screen: the rim point and the angle (radians, clockwise from up); nil when it cannot be told.
function H.northAt()
    local mm, ui = _G.Minimap, _G.UIParent
    if not (mm and ui and mm.GetCenter) then return nil end
    local cx, cy = mm:GetCenter()
    if not (cx and cy) then return nil end
    local k = (mm.GetEffectiveScale and mm:GetEffectiveScale() or 1) / (ui.GetEffectiveScale and ui:GetEffectiveScale() or 1)
    local r = (mm.GetWidth and mm:GetWidth() or 0) / 2 * k
    local a = 0
    if tostring(getCVar('rotateMinimap') or '0') == '1' then
        local facing = tonumber((G.call('GetPlayerFacing')))
        if not facing then return nil end
        a = facing
    end
    return cx * k, cy * k, r, a
end
-- Where each part goes: {key, x, y, rotation}, for the rim at (cx, cy), radius r, north at a (radians clockwise from up).
function H.northParts(cx, cy, r, a)
    local N = H.NORTH
    local ux, uy = math.sin(a), math.cos(a)                  -- out from the middle
    local vx, vy = math.cos(a), -math.sin(a)                 -- along the rim, clockwise
    local function at(key, u, v, turn)
        return {key = key, x = cx + (r + u) * ux + v * vx, y = cy + (r + u) * uy + v * vy, rot = -a + (turn or 0)}
    end
    local mid = N.gap + N.h / 2                              -- the N's foot on the edge, its top out
    return {
        {key = 'tick', x = cx, y = cy + r - N.tick / 2, rot = 0},              -- the way he faces: never turns
        at('left', mid, -N.nw / 2),
        at('right', mid, N.nw / 2),
        at('diag', mid, 0, math.atan(N.nw / N.h)),                            -- top left to foot right
    }
end
function H.drawNorth()
    local nf = H.nf
    if not (nf and H.on) then if nf then nf.f:Hide() end; return end
    local cx, cy, r, a = H.northAt()
    if not cx then for _, t in ipairs({nf.tick, nf.left, nf.right, nf.diag}) do t:Hide() end; return end
    for _, p in ipairs(H.northParts(cx, cy, r, a)) do
        local t = nf[p.key]
        t:ClearAllPoints()
        t:SetPoint('CENTER', UIParent, 'BOTTOMLEFT', p.x, p.y)
        if t.SetRotation then pcall(t.SetRotation, t, p.rot) end
        t:Show()
    end
end

function H.show()
    local mm = _G.Minimap
    pcall(H.northShow, true)                                                     -- FARM-47b
    local f = H.makeFrame()
    if not H.was then
        local was = {parent = meth(mm, 'GetParent'), points = {}, scale = meth(mm, 'GetScale'),
            strata = meth(mm, 'GetFrameStrata'), level = meth(mm, 'GetFrameLevel'), zoom = meth(mm, 'GetZoom'),
            mouse = meth(mm, 'IsMouseEnabled'), wheel = meth(mm, 'IsMouseWheelEnabled'), mask = H.ownMask(), faded = {}}
        was.w, was.h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
        for i = 1, (meth(mm, 'GetNumPoints') or 0) do was.points[i] = pack(meth(mm, 'GetPoint', i)) end
        H.was, H.ticks = was, 0
        local d = db()
        if d.rotateWas == nil then d.rotateWas = tostring(getCVar('rotateMinimap') or '0') end
    end
    pcall(H.learnOwners)
    -- the camera turn first: the game sets the minimap up again on it (and OneForAll its square), then the mask
    H.on = true
    H.quiet()
    setCVar('rotateMinimap', '1')
    local size = H.wide()
    meth(f, 'SetSize', size, size)
    meth(f, 'Show')
    meth(mm, 'SetParent', f)
    meth(mm, 'ClearAllPoints')
    meth(mm, 'SetPoint', 'CENTER', f, 'CENTER', 0, 0)
    meth(mm, 'SetScale', 1)
    meth(mm, 'SetSize', size, size)
    meth(mm, 'SetFrameStrata', 'BACKGROUND')
    H.applyMask()
    meth(mm, 'EnableMouse', false)
    meth(mm, 'EnableMouseWheel', false)
    if (meth(mm, 'GetZoom') or 0) == H.ZOOM then meth(mm, 'SetZoom', H.ZOOM + 1) end   -- a zoom change redraws it
    meth(mm, 'SetZoom', H.ZOOM)
    H.size = size
    H.tuck()
    if not H.toldFind then
        local list, finds = H.trackList(), false
        for _, x in ipairs(list) do if x.active and finder(x) then finds = true end end
        if #list > 0 and not finds then
            H.toldFind = true
            G.say('Ore HUD: Find Minerals is not on, so it shows no ore. Turn it on from the minimap\'s tracking menu.')
        end
    end
end

-- While it shows: back in place if the game moved the minimap, a new size if the screen's changed, new things faded.
function H.keep()
    local size = H.wide()
    local mm = _G.Minimap
    if meth(mm, 'GetParent') ~= H.frame or not anchoredTo(mm, H.frame) or size ~= H.size then return H.show() end
    H.quiet()
    H.tuck()
end

function H.rotateBack()
    local d = db()
    if d.rotateWas ~= nil then
        setCVar('rotateMinimap', d.rotateWas)
        d.rotateWas = nil
    end
end

function H.hide()
    local mm, was = _G.Minimap, H.was
    H.on = false
    pcall(H.northShow, false)                                                    -- FARM-47b
    H.rotateBack()                     -- first: the game (and OneForAll) set the minimap up again on it
    if was then
        meth(mm, 'SetParent', was.parent)
        meth(mm, 'ClearAllPoints')
        for _, p in ipairs(was.points) do meth(mm, 'SetPoint', unpack(p, 1, p.n)) end
        if was.w and was.h then meth(mm, 'SetSize', was.w, was.h) end
        if was.scale then meth(mm, 'SetScale', was.scale) end
        if was.strata then meth(mm, 'SetFrameStrata', was.strata) end
        if was.level then meth(mm, 'SetFrameLevel', was.level) end
        H.setting = true
        meth(mm, 'SetMaskTexture', was.mask)
        H.setting = false
        meth(mm, 'EnableMouse', was.mouse ~= false)
        meth(mm, 'EnableMouseWheel', was.wheel ~= false)
        if was.zoom then meth(mm, 'SetZoom', was.zoom) end
        for obj, s in pairs(was.faded) do
            meth(obj, 'SetAlpha', s.alpha)
            if s.mouse and not meth(obj, 'IsProtected') then meth(obj, 'EnableMouse', true) end
        end
    end
    H.quieted = false
    H.trackBack()
    meth(H.frame, 'Hide')
    H.was = nil
    if C_Timer and C_Timer.After then C_Timer.After(H.SETTLE_AFTER, function() pcall(H.settle) end) end
end

-- FARM-40f (11-20: "when i turn it off and my character is standing still the mini map map background is kinda
-- wonky but as soon as i take a step its fine"): a moment after it goes back, the minimap is set up again (out of
-- combat: the game's own setup, on which OneForAll squares it again) and its map drawn again by a zoom step there
-- and back, a frame apart.
H.SETTLE_AFTER = 0.1
function H.settle()
    if H.on then return end
    local mm, cl = _G.Minimap, _G.MinimapCluster
    if not G.inCombat() and type(cl) == 'table' and type(cl.UpdateMinimapConfig) == 'function' then
        pcall(cl.UpdateMinimapConfig, cl)
    end
    local z = meth(mm, 'GetZoom')
    if type(z) ~= 'number' then return end
    meth(mm, 'SetZoom', z > 0 and z - 1 or z + 1)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function() if not H.on then meth(mm, 'SetZoom', z) end end)
    else
        meth(mm, 'SetZoom', z)
    end
end

function H.tick()
    local want, why = H.wanted()
    if want and not H.maskReady() then
        want, why = false, 'its see-through picture loads at the next game start'
        if not H.toldRestart then
            H.toldRestart = true
            G.say('Ore HUD: restart the game once (its see-through picture is a new file); it shows out in the world after.')
        end
    end
    H.why = (not want) and why or nil
    if want then
        if H.on then H.keep() else H.show() end
    elseif H.on then
        H.hide()
    else
        H.trackBack()                  -- a put-back that had to wait (combat, a cast, a crash while it showed)
        pcall(H.repairTracking)        -- FARM-40k
    end
end

-- FARM-40d: this character's own switch, else the copy's default.
function H.switchedOn(key)
    local h = db()
    local v = h.char[key or G.charKey()]
    if v == nil then return h.default == 'on' end
    return v == true
end

function H.toggle()
    local d, key = db(), G.charKey()
    d.char[key] = not H.switchedOn(key)
    H.tick()
    if NS.Spots and NS.Spots.refresh then NS.Spots.refresh() end
    if NS.Companion and NS.Companion.hudLabel then pcall(NS.Companion.hudLabel) end
    if H.menuShown() then H.drawMenu() end
    if not d.char[key] then
        G.say('Ore HUD off for this character. /af hud (or its key) turns it on again.')
    elseif H.on then
        G.say('Ore HUD on: the minimap\'s dots in the middle of the screen, ahead of you is up. /af hud turns it off.')
    else
        G.say('Ore HUD on: it shows out in the world (not now: ' .. tostring(H.why) .. ').')
    end
end

-- FARM-41b read-out (11-20: Find Minerals found off at the test, Flight Master and Innkeeper before it): every
-- change to the tracking, with which addon asked for it (its file, from the call's stack) or the game alone; the
-- last 20 kept for the debug report.
H.trackLog = {}
H.TRACK_LOG = 20
local function logTrack(what, by)
    local list = {}
    for _, tr in ipairs(H.trackList()) do if tr.active then list[#list + 1] = tr.name end end
    H.trackLog[#H.trackLog + 1] = {at = G.now(), what = what, by = by, on = table.concat(list, ', ')}
    while #H.trackLog > H.TRACK_LOG do table.remove(H.trackLog, 1) end
end
function H.caller()
    local stack = G.call('debugstack', 3, 8, 0)
    if type(stack) ~= 'string' then return 'unknown' end
    for line in stack:gmatch('[^\n]+') do
        local a = line:match('AddOns[/\\]([^/\\]+)[/\\]') or line:match('^%[?@?"?([%w_%-!%.]+)[/\\]')
        if a and a ~= 'Interface' then return a end
    end
    return 'the game'
end
function H.watchTracking()
    if H.trackWatched then return end
    H.trackWatched = true
    if type(hooksecurefunc) == 'function' and type(C_Minimap) == 'table' and type(C_Minimap.SetTracking) == 'function' then
        pcall(hooksecurefunc, C_Minimap, 'SetTracking', function(i, on)
            local info = G.call('C_Minimap.GetTrackingInfo', i)
            local name = type(info) == 'table' and not secret(info.name) and info.name or ('#' .. tostring(i))
            logTrack((on and 'on: ' or 'off: ') .. tostring(name), H.caller())
        end)
    end
    if type(hooksecurefunc) == 'function' and type(CastSpellByID) == 'function' then
        pcall(hooksecurefunc, 'CastSpellByID', function(id)
            if H.FINDER_SPELLS[id or 0] then logTrack('cast ' .. tostring(id), H.caller()) end
        end)
    end
    G.on('MINIMAP_UPDATE_TRACKING', function() pcall(logTrack, 'the tracking changed', nil) end)
end
G.on('PLAYER_LOGIN', function() pcall(H.watchTracking) end)

function H.status()
    local d = db()
    local n = 0
    for _ in pairs(H.was and H.was.faded or {}) do n = n + 1 end
    return {on = H.on, why = H.why, size = H.size, mask = H.maskOk, errors = H.errors,
        off = not H.switchedOn() or nil, rotateWas = d.rotateWas, tracking = H.tracking(), faded = n,
        own = tostring(H.ownMask()), shape = G.call('GetMinimapShape'), trackOff = d.trackOff, trackLog = H.trackLog}
end

NS.commands = NS.commands or {}
NS.commands.hud = function() H.toggle() end
ArthasForever2Hud = function() H.toggle() end
BINDING_NAME_ARTHASFOREVER2_HUD = 'Ore HUD on or off'

-- FARM-45 (11-22: "i'm going to get rid of tracking switcher addon, todo for us build our own tracking switcher"): with
-- Mining and Herbalism both, Find Minerals and Find Herbs take turns every 3 s (ours; the switcher he had did 2) while he
-- moves (its "player is stationary" setting he had on), only while the HUD shows (11-22: "the tracking switcher should
-- be tied to the hud, only when hud is up and hud auto turns on and off when leaving areas already"), never in a fight,
-- a cast or a flight, and never while TrackingSwitch_X is loaded (the two would fight). The HUD keeps the spots of both
-- (FARM-42g).
H.SWITCH_EVERY = 3
H.switchedAt = nil
function H.switchDue()
    if not H.spotOpt('switcher') or not H.on then return false end            -- only while the HUD shows
    if G.call('C_AddOns.IsAddOnLoaded', 'TrackingSwitch_X') or G.call('IsAddOnLoaded', 'TrackingSwitch_X') then return false end
    local k = NS.Spots and NS.Spots.kinds and NS.Spots.kinds() or {}
    if not (k.mine and k.herb) then return false end
    if busy() or G.flying() or G.call('UnitIsDeadOrGhost', 'player') then return false end
    if (G.call('GetUnitSpeed', 'player') or 0) <= 0 then return false end
    return true
end
function H.switchTick()
    if not H.switchDue() then return false end
    local now = G.clock()
    if H.switchedAt and now - H.switchedAt < H.SWITCH_EVERY then return false end
    local mine, herb, onKind
    for _, t in ipairs(H.trackList()) do
        local kind = H.FINDER_KIND[t.name] or H.FINDER_SPELL_KIND[t.spell or 0]
        if kind == 'mine' then mine = t.name elseif kind == 'herb' then herb = t.name end
        if kind and t.active then onKind = kind end
    end
    if not (mine and herb) then return false end
    local name = onKind == 'mine' and herb or mine
    -- FARM-46: farming one item, its finder stays on (switched to once, never away)
    local FG = NS.Farming
    local tg = FG and FG.target and FG.target() or nil
    if tg and (tg.kind == 'mine' or tg.kind == 'herb') then
        if onKind == tg.kind then return false end
        name = tg.kind == 'mine' and mine or herb
    end
    H.switchedAt = now
    if not H.spotOpt('switchMute') then return setTracking(name, true) end
    return H.silently(function() return setTracking(name, true) end)
end
-- FARM-45a (11-22: "can you turn the sound off that switching ore herb make like the other tracking switcher did"): the
-- game's sound effects off for half a second around the switch (ours; set back at once the game does not take, a later
-- timer does), only when they were on; a login after a crash in that half second puts them back.
H.MUTE_FOR = 0.5
function H.silently(fn)
    if getCVar('Sound_EnableSFX') ~= '1' or not (C_Timer and C_Timer.After) then return fn() end
    local d = db()
    d.sfxMuted = true
    setCVar('Sound_EnableSFX', '0')
    local ok, res = pcall(fn)
    C_Timer.After(H.MUTE_FOR, function()
        if db().sfxMuted then setCVar('Sound_EnableSFX', '1'); db().sfxMuted = nil end
    end)
    return ok and res
end
function H.soundBack()
    local d = db()
    if d.sfxMuted then setCVar('Sound_EnableSFX', '1'); d.sfxMuted = nil end
end

-- A login puts back a camera turn left by a crash or a logout while it showed; then a look every half second.
G.on('PLAYER_LOGIN', function()
    pcall(H.soundBack)                                                        -- FARM-45a
    pcall(H.rotateBack)
    pcall(H.learnOwners)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(H.TICK, function() pcall(H.tick) end)
        C_Timer.NewTicker(0.5, function() pcall(H.switchTick) end)              -- FARM-45
    end
end)
G.on('PLAYER_LOGOUT', function() if H.on then pcall(H.rotateBack); pcall(H.trackBack) end end)
