-- ForeverSquire foundation: the game adapter, farming and gathering (squire/spec/farming.md).
-- Where a loot window's loot came from (Q-LOOT-05..08), the game's tracking (Find Minerals, Find Herbs and the rest,
-- FARM-40b/g/i/j/k, FARM-44, FARM-45), and the ore HUD: the game's own minimap moved to the middle of the screen, its
-- map picture see-through so only its dots show (FARM-40, 40a, 40f), ported from ArthasForever2's Game/Farm.lua,
-- UI/GatherPick.lua and UI/Spots.lua. Like Game.lua, this file touches WoW; the modules and the HUD's drawing read the
-- game only through what it names here.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str
local UI = Game.ui

local function secret(v) return Game.secretValue and Game.secretValue(v) or false end
local function pack(...) return {n = select('#', ...), ...} end

------------------------------------------------------------------------------------------------- who is looted
-- Q-LOOT-06: a loot window names only its source GUID. "Creature-0-1-0-1-<id>-<spawn>", "GameObject-...-<id>-...".
function Game.guidInfo(g)
    if type(g) ~= 'string' or secret(g) then return nil end
    local kind, id = g:match('^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')
    return kind, tonumber(id)
end

-- The loot window's source: the first slot's GUID the game names (GetLootSourceInfo's first return).
function Game.lootSource()
    for i = 1, (num((call('GetNumLootItems'))) or 0) do
        local g = call('GetLootSourceInfo', i)
        if type(g) == 'string' and not secret(g) then return g end
    end
    return nil
end
function Game.fishingLoot() return call('IsFishingLoot') == true end

-- Q-LOOT-06: a creature's name and level come only from reading it as a target or under the mouse.
function Game.unitSeen(unit)
    local g = call('UnitGUID', unit)
    if type(g) ~= 'string' or secret(g) then return nil end
    local kind = Game.guidInfo(g)
    if kind ~= 'Creature' and kind ~= 'Vehicle' then return nil end
    return {guid = g, name = str((call('UnitName', unit))), level = num((call('UnitLevel', unit)))}
end

-- Q-SPELL-14: a cast is known by its spell id; its name tells the gathering kind (Herb Gathering, Mining, ...).
-- (One spell name for every module: C_Spell.GetSpellName first, then the global, then C_Spell.GetSpellInfo.)
function Game.spellName(id)
    local n = call('C_Spell.GetSpellName', id)
    if type(n) == 'string' and not secret(n) and n ~= '' then return n end
    n = call('GetSpellInfo', id)
    if type(n) == 'string' and not secret(n) then return n end
    local info = call('C_Spell.GetSpellInfo', id)
    return type(info) == 'table' and str(info.name) or nil
end

function Game.unitSpeed() return num((call('GetUnitSpeed', 'player'))) or 0 end
function Game.casting()
    return call('UnitCastingInfo', 'player') ~= nil or call('UnitChannelInfo', 'player') ~= nil
end
function Game.itemIcon(id)
    if not id then return nil end
    return call('C_Item.GetItemIconByID', id) or call('GetItemIcon', id)
end
function Game.cvar(name) return call('C_CVar.GetCVar', name) or call('GetCVar', name) end
function Game.setCVar(name, value)
    if FS.recorder then FS.recorder.note('action', 'cvar ' .. tostring(name) .. ' ' .. tostring(value)) end
    if type(C_CVar) == 'table' and type(C_CVar.SetCVar) == 'function' then return call('C_CVar.SetCVar', name, value) end
    return call('SetCVar', name, value)
end

---------------------------------------------------------------------------------------------------- the tracking
-- FARM-40b: the tracking list as the game gives it ({index, name, active, spell}); a secret value is never read.
function Game.trackList()
    local out = {}
    local n = num((call('C_Minimap.GetNumTrackingTypes'))) or 0
    for i = 1, n do
        local info = call('C_Minimap.GetTrackingInfo', i)
        if type(info) == 'table' and type(info.name) == 'string' and not secret(info.name) then
            out[#out + 1] = {index = i, name = info.name, active = info.active == true,
                             spell = not secret(info.spellID) and info.spellID or nil,
                             texture = not secret(info.texture) and info.texture or nil}
        end
    end
    return out
end

-- FARM-40g: a tracking is switched by its name, its place in the list looked up right before (the list may reorder as
-- one changes). True when it already was so or the game took it.
function Game.setTracking(name, on)
    local api = type(C_Minimap) == 'table' and C_Minimap.SetTracking
    if type(api) ~= 'function' then return false end
    -- FARM-49 (11-30): every tracker of that name (Forever lists "Banker" twice), each looked up right before its switch
    local found, ok = false, true
    for _ = 1, 4 do
        local hit
        for _, t in ipairs(Game.trackList()) do
            if t.name == name then
                found = true
                if t.active ~= on then hit = t; break end
            end
        end
        if not hit then break end
        if FS.recorder then FS.recorder.note('action', 'tracking ' .. tostring(name) .. (on and ' on' or ' off')) end
        if not pcall(api, hit.index, on) then ok = false; break end
    end
    return found and ok
end

-- FARM-45a: a switch makes no sound: the game's sound effects off for half a second around it, only when they were on;
-- `store` keeps that they are off, so a login after a crash in that half second puts them back (Game.soundBack).
Game.MUTE_FOR = 0.5
function Game.silently(fn, store)
    if tostring(Game.cvar('Sound_EnableSFX') or '0') ~= '1' then return fn() end
    if store then store.sfxMuted = true end
    Game.setCVar('Sound_EnableSFX', '0')
    local ok, res = pcall(fn)
    Game.after(Game.MUTE_FOR, function()
        if not store or store.sfxMuted then Game.setCVar('Sound_EnableSFX', '1') end
        if store then store.sfxMuted = nil end
    end)
    return ok and res
end
function Game.soundBack(store)
    if store and store.sfxMuted then Game.setCVar('Sound_EnableSFX', '1'); store.sfxMuted = nil end
end

----------------------------------------------------------------------------------------------- the minimap's view
-- H.MINIMAP_YARDS (HereBeDragons' table): the minimap's width in yards at each zoom.
Game.MINIMAP_YARDS = {outdoor = {[0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3},
                      indoor = {[0] = 300, 240, 180, 120, 80, 50}}

-- OTHER-11i (12-01): no table made a call (several a frame, all garbage), but for the methods that give a list
local MANY = {GetChildren = true, GetRegions = true}
local function failed(name, err)
    local H = Game.hud
    if H and #H.errors < 10 then H.errors[#H.errors + 1] = name .. ': ' .. tostring(err) end
end
local function meth(obj, name, ...)
    local f = type(obj) == 'table' and obj[name] or nil
    if type(f) ~= 'function' then return nil end
    if MANY[name] then
        local r = pack(pcall(f, obj, ...))
        if not r[1] then failed(name, r[2]); return nil end
        return unpack(r, 2, r.n)
    end
    local ok, a, b, c, d, e, g = pcall(f, obj, ...)
    if not ok then failed(name, a); return nil end
    return a, b, c, d, e, g
end

-- FARM-53: whether he stands indoors (a cave, a mine, a building), the game's own word.
function Game.indoors() return call('IsIndoors') and true or false end

function Game.minimapYards()
    local z = meth(rawget(_G, 'Minimap'), 'GetZoom') or 0
    local t = call('IsIndoors') and Game.MINIMAP_YARDS.indoor or Game.MINIMAP_YARDS.outdoor
    return t[z] or t[0]
end

-- The UI kit's minimap: the frame the HUD's marks ride on, so they move with it.
function UI.minimap() return rawget(_G, 'Minimap') end

-- How a world place lands on the minimap now (UI/Spots.lua's S.view): {w, h, ppy (pixels a yard), round, c, s (the turn,
-- with his facing, while the minimap rotates)}. Made again only when something in it changed (OTHER-14, 11-27).
local viewWas
function UI.minimapView(hud)
    local mm = rawget(_G, 'Minimap')
    local w, h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
    if type(w) ~= 'number' or type(h) ~= 'number' or w <= 0 then return nil end
    local ppy = w / Game.minimapYards()
    local round = not hud and call('GetMinimapShape') ~= 'SQUARE'
    local c, sn
    if tostring(Game.cvar('rotateMinimap') or '0') == '1' then
        local f = call('GetPlayerFacing')
        if type(f) == 'number' and not secret(f) then c, sn = math.cos(f), math.sin(f) end
    end
    local v = viewWas
    if v and v.w == w and v.h == h and v.ppy == ppy and v.round == round and v.c == c and v.s == sn then return v end
    v = {w = w, h = h, ppy = ppy, round = round, c = c, s = sn}
    viewWas = v
    return v
end

-- FARM-47b: north's angle on the HUD, radians clockwise from up: his facing while the minimap turns, else 0.
function UI.northAngle()
    if tostring(Game.cvar('rotateMinimap') or '0') ~= '1' then return 0 end
    local f = call('GetPlayerFacing')
    if type(f) ~= 'number' or secret(f) then return nil end
    return f
end

------------------------------------------------------------------------------------------------------- the HUD
-- FARM-40 (11-20): the game's own minimap moved to the middle of the screen while it shows: big, its map picture
-- see-through (a clear mask, UI/HudMask.tga), so only its dots show; it turns with him (rotateMinimap on) at the widest
-- zoom and never takes a click or the mouse wheel. FARM-40a: OneForAll's square mask comes back each time the game sets
-- the minimap up, so ours goes back on top of any mask set while it shows, and the one he had is put back after;
-- everything else on or around the minimap is faded to nothing, never hidden. FARM-40b: every tracking but the finders
-- (and, FARM-40i, the quest trackings) is switched off while it shows and back on after, by name, kept in the HUD's
-- saved data (FARM-40j); never in a fight or a cast.
local H = {errors = {}, on = false, was = nil}
Game.hud = H
H.MASK = 'Interface\\AddOns\\ForeverSquire\\UI\\HudMask'
H.SQUARE = 'Interface\\ChatFrame\\ChatFrameBackground'         -- OneForAll's square mask
H.ROUND = 186178                                                -- the round mask by its file id
H.RINGS = {'MinimapBackdrop', 'MinimapBorder', 'MinimapCompassTexture', 'MinimapNorthTag', 'MinimapCompassTextureUnderlay'}
H.ANCHOR_EVERY = 4               -- looks between looks for frames anchored to the minimap
H.ZOOM = 0                       -- the widest zoom: the most ground
H.FINDS = {['Find Minerals'] = 'mine', ['Find Herbs'] = 'herb'}
H.FINDER_SPELLS = {[2580] = 'mine', [8388] = 'mine', [2383] = 'herb', [8387] = 'herb'}   -- Sparkles_Forever's ids
-- FARM-44c (12-04: "Dwarves have Find Treasure, which can be on at the same time as ore or herbs"): kept on beside the
-- finders, never a finder itself (FARM-44a's "one finder on" is the ore's and the herbs')
H.KEEP_ON, H.KEEP_SPELLS = {['Find Treasure'] = true}, {[2481] = true}
H.OWNER_LAYER = {GatherMate2 = 'gathermate', RareScanner = 'rares'}
H.BACK_TRIES = 3
H.SETTLE_AFTER = 0.1
H.backTries = {}

function Game.finderKind(t) return H.FINDS[t.name] or H.FINDER_SPELLS[t.spell or 0] end
function Game.keptTracking(t) return (H.KEEP_ON[t.name] or H.KEEP_SPELLS[t.spell or 0]) == true end
-- FARM-40i: every tracking whose name says Quest decides which givers show their "!" in the world: never touched.
function Game.questTracking(t) return tostring(t and t.name or ''):lower():find('quest', 1, true) ~= nil end

local function busy() return Game.inCombat() or Game.casting() end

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

-- The mask he had: the last one anyone else set, else his shape's (OneForAll answers SQUARE).
function H.ownMask()
    if H.lastMask ~= nil then return H.lastMask end
    return call('GetMinimapShape') == 'SQUARE' and H.SQUARE or H.ROUND
end
function H.applyMask()
    H.setting = true
    meth(rawget(_G, 'Minimap'), 'SetMaskTexture', H.MASK)
    H.setting = false
end
local function hookMask()
    local mm = rawget(_G, 'Minimap')
    if H.maskHooked or type(mm) ~= 'table' or type(hooksecurefunc) ~= 'function' then return end
    H.maskHooked = true
    pcall(hooksecurefunc, mm, 'SetMaskTexture', function(_, tex)
        if H.setting then return end
        H.lastMask = tex
        if H.on and H.was then
            H.was.mask = tex
            Game.after(0, function() if H.on then H.applyMask() end end)
        end
    end)
end

local function forbidden(obj) return meth(obj, 'IsForbidden') and true or false end

-- FARM-40b: an addon setting a faded thing's alpha again (GatherMate2 did, each second) keeps its wish for later, and
-- the thing goes back to nothing at once. Hooked once a thing.
H.watched = setmetatable({}, {__mode = 'k'})
function H.watchAlpha(obj)
    if H.watched[obj] or type(hooksecurefunc) ~= 'function' or meth(obj, 'IsProtected') then return end
    H.watched[obj] = true
    pcall(hooksecurefunc, obj, 'SetAlpha', function(self, a)
        if H.fading or not H.on then return end
        local f = H.was and H.was.faded and H.was.faded[self]
        if not f then return end
        if type(a) == 'number' and a ~= 0 then f.alpha = a end
        if f.visible then return end
        H.fading = true
        pcall(self.SetAlpha, self, 0)
        H.fading = false
    end)
end

-- One thing faded to nothing (and its clicks off), its alpha and mouse kept to come back; `visible`: an icon switched on
-- (FARM-40e) keeps its own alpha, its clicks still off (the HUD is never clicked).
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
    if s.mouse and not meth(obj, 'IsProtected') then meth(obj, 'EnableMouse', false) end
end

local function anchoredTo(obj, target)
    if forbidden(obj) then return false end
    for i = 1, (meth(obj, 'GetNumPoints') or 0) do
        local _, rel = meth(obj, 'GetPoint', i)
        if rel == target then return true end
    end
    return false
end

-- FARM-40e: whose icon a minimap child is. HereBeDragons keeps {ref = {icon = true}} for every addon that puts icons on
-- the minimap; the first time a ref adds one, the call's own file says which addon it is.
function H.hbd()
    local LS = rawget(_G, 'LibStub')
    if LS == nil then return nil end
    local ok, pins = pcall(LS, 'HereBeDragons-Pins-2.0', true)
    return ok and type(pins) == 'table' and pins or nil
end
H.refAddon = setmetatable({}, {__mode = 'k'})
function H.ownerFromStack(stack)
    if type(stack) ~= 'string' then return nil end
    for line in stack:gmatch('[^\n]+') do
        if not line:find('HereBeDragons', 1, true) and not line:find('ForeverSquire', 1, true) then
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
        H.refAddon[ref] = H.ownerFromStack(call('debugstack', 2, 12, 0)) or false
    end
    for _, fn in ipairs({'AddMinimapIconMap', 'AddMinimapIconWorld'}) do
        if type(pins[fn]) == 'function' then pcall(hooksecurefunc, pins, fn, learn) end
    end
end
function H.guessOwner(ref)
    for _, name in ipairs({'GatherMate2', 'RareScanner'}) do
        if rawget(_G, name) == ref then return name end
    end
    for _, name in ipairs(H.loadedAddons()) do                          -- FARM-49: any addon's own global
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
-- FARM-49 (11-30: "i want to know exactly what addon is putting what on our HUD and how can we control it"): the switch a
-- minimap child answers to, 'addon:<Addon>' or 'addon:<Addon>:<part>' (a frame named for its addon:
-- ShortestPathForeverMinimapPins is 'addon:ShortestPathForever:pins'); nil for the minimap's own things and the buttons
-- round it (always faded). An icon HereBeDragons keeps with no addon known yet is 'addon:unknown'.
H.addonNames = nil
function H.loadedAddons()
    if H.addonNames then return H.addonNames end
    local out = {}
    local n = tonumber((call('C_AddOns.GetNumAddOns'))) or tonumber((call('GetNumAddOns'))) or 0
    for i = 1, n do
        local name = call('C_AddOns.GetAddOnInfo', i)
        if name == nil then name = call('GetAddOnInfo', i) end
        local loaded = call('C_AddOns.IsAddOnLoaded', i)
        if loaded == nil then loaded = call('IsAddOnLoaded', i) end
        if type(name) == 'string' and not secret(name) and loaded then out[#out + 1] = name end
    end
    table.sort(out, function(a, b) return #a > #b end)                   -- the longest name that fits wins
    H.addonNames = out
    return out
end
-- UI-59c: our own minimap layers that a HUD switch shows: the trail's dots are the route line, as Shortest Path's own
H.OUR_LAYERS = {ForeverSquireMiniTrail = 'addon:ShortestPathForever:route'}
function H.sourceOf(k, owners)
    local owner = owners and owners[k]
    if owner then return 'addon:' .. owner end
    local name = meth(k, 'GetName')
    if type(name) ~= 'string' or secret(name) then return nil end
    if H.OUR_LAYERS[name] then return H.OUR_LAYERS[name] end
    if name:find('^GatherMatePin') then return 'addon:GatherMate2' end
    if name:find('MinimapButton') or name:find('^LibDBIcon') or name:find('^Minimap') then return nil end
    for _, a in ipairs(H.loadedAddons()) do
        if a ~= 'ForeverSquire' and name:sub(1, #a) == a and #name > #a then
            local part = name:sub(#a + 1):gsub('^Minimap', ''):gsub('^_', '')
            return 'addon:' .. a .. (part ~= '' and (':' .. part:lower()) or '')
        end
    end
    return nil
end
-- A minimap child's picture, for the menu's row (nothing when the client keeps it from addons).
H.srcCache = setmetatable({}, {__mode = 'k'})
function H.iconOf(k)
    for _, f in ipairs({'texture', 'icon', 'Texture', 'Icon'}) do
        local t = type(k) == 'table' and rawget(k, f)
        local file = type(t) == 'table' and meth(t, 'GetTexture') or nil
        if file ~= nil and not secret(file) then return file end
    end
    return nil
end

-- FARM-49h (11-30: "we need to find what addon or option is settings thess town markers and turn them off so that our HUD
-- options acutally work. i have NONE of these turned on in the HUD"): Shortest Path's minimap layer
-- (ShortestPathForeverMinimapPins) carries its world map's town services (vendors, trainers: its own town filter) beside
-- its docks, lifts and portals, and shows each pin again on every redraw (ten a second while he moves). While the HUD
-- shows with "Town services" off, a service pin is hidden again the moment it is shown; after the HUD, each comes back.
H.SPF_PINS = 'ShortestPathForeverMinimapPins'
H.SPF_SERVICES = 'addon:ShortestPathForever:services'
local spfHooked = setmetatable({}, {__mode = 'k'})
local function servicePin(pin)
    local e = type(pin) == 'table' and rawget(pin, 'entry')
    return type(e) == 'table' and e.service ~= nil
end
function H.spfServices(frame, show)
    H.spfShow = show
    local hook = rawget(_G, 'hooksecurefunc')
    for _, pin in ipairs(pack(meth(frame, 'GetChildren'))) do
        if not spfHooked[pin] and type(hook) == 'function' then
            spfHooked[pin] = true
            hook(pin, 'Show', function(p) if H.on and not H.spfShow and servicePin(p) then meth(p, 'Hide') end end)
        end
        if servicePin(pin) then
            if H.on and not show then meth(pin, 'Hide') else meth(pin, 'Show') end
        end
    end
end

-- FARM-40m (12-16, Brightwell: "oneforall places all buttons inside the one button. but when the hud is up and i left
-- click the oneforall button, none of the slide out buttons work. i have to disable the hud, then do it, then re enable
-- the hud"): the HUD took the clicks of the addons' minimap buttons (FARM-40a); OneForAll's "1" button then moved them
-- into its bar (its Collect minimap buttons, a second after login and at each click), showing them again with no clicks.
-- A minimap child another addon took off the minimap is no longer the HUD's: its clicks and alpha go back at once, and
-- the moment OneForAll's bar opens too.
H.ONEFORALL_BAR = 'OneForAllMinimapCollectorBar'
function H.letGo()
    local faded = H.was and H.was.faded
    if not faded then return end
    local mm = rawget(_G, 'Minimap')
    for obj, s in pairs(faded) do
        if s.child and meth(obj, 'GetParent') ~= mm then
            faded[obj] = nil
            H.fading = true
            meth(obj, 'SetAlpha', s.alpha or 1)
            H.fading = false
            if s.mouse and not meth(obj, 'IsProtected') then meth(obj, 'EnableMouse', true) end
        end
    end
end
local barHooked = setmetatable({}, {__mode = 'k'})
local function watchBar()
    local bar = rawget(_G, H.ONEFORALL_BAR)
    local hook = rawget(_G, 'hooksecurefunc')
    if type(bar) ~= 'table' or barHooked[bar] or type(hook) ~= 'function' then return end
    barHooked[bar] = true
    pcall(hook, bar, 'Show', function() pcall(H.letGo) end)
end

-- Everything but the game's own dots and ours: the minimap's children and pictures, the cluster around it, the rings,
-- and (every 4th look) the screen's frames anchored to it.
function H.tuck(opts)
    if not (H.was and H.was.faded) then return end
    H.letGo()                                                                               -- FARM-40m
    watchBar()
    local mm = rawget(_G, 'Minimap')
    local owners = H.pinOwners()
    local ours = opts and opts.ours or {}
    for _, k in ipairs(pack(meth(mm, 'GetChildren'))) do
        if not ours[k] then
            -- OTHER-11e (11-30: 12 ms on every step): a frame's own name says the same each time; HereBeDragons' owner
            -- is looked up each time (an addon may be named late)
            local src = owners[k] and ('addon:' .. owners[k]) or H.srcCache[k]
            if src == nil then src = H.sourceOf(k, owners) or false; H.srcCache[k] = src end
            src = src or nil
            if src and opts and opts.seen then opts.seen(src, H.iconOf(k)) end
            H.fade(k, true, src ~= nil and opts and opts.layerOn and opts.layerOn(src) == true)
            local s = H.was.faded[k]
            if s then s.child = true end                                                    -- FARM-40m
            if src == 'addon:ShortestPathForever:pins' then                                    -- FARM-49h
                if opts and opts.seen then opts.seen(H.SPF_SERVICES, nil) end
                H.spfServices(k, opts and opts.layerOn and opts.layerOn(H.SPF_SERVICES) == true or false)
            end
        end
    end
    for _, r in ipairs(pack(meth(mm, 'GetRegions'))) do H.fade(r, false) end
    H.fade(rawget(_G, 'MinimapCluster'), false)
    for _, n in ipairs(H.RINGS) do H.fade(rawget(_G, n), false) end
    H.ticks = (H.ticks or 0) + 1
    if H.ticks % H.ANCHOR_EVERY == 1 then
        for _, k in ipairs(pack(meth(UIParent, 'GetChildren'))) do
            if k ~= H.frame and k ~= rawget(_G, 'MinimapCluster') and anchoredTo(k, mm) then H.fade(k, true) end
        end
    end
end

-- FARM-40b, 40e, 40i, 40j: every tracking but the finders, the quest ones and those of a switched-on kind off, each one's
-- name kept in `store.trackOff` to come back; one switched on again while it shows comes back at once. Only once the
-- saved data can keep the names (FARM-40j), never in a fight or a cast.
function Game.trackKind(t) return Game.questTracking(t) and 'quests' or 'town' end
-- FARM-49 (11-30): each tracker as the HUD's tab in use says (opts.trackOn(name)), the finders and the quest ones always
-- kept (FARM-40i); one the HUD switched off is in `store.trackOff`, one it switched on in `store.trackOn`, both put back
-- as they were once it goes.
function H.quiet(opts)
    local store = opts and opts.store
    if H.quieted or busy() or type(store) ~= 'table' then return end
    if type(store.trackOff) ~= 'table' then store.trackOff = {} end
    if type(store.trackOn) ~= 'table' then store.trackOn = {} end
    local done = {}
    for _, t in ipairs(Game.trackList()) do
        if not done[t.name] then
            done[t.name] = true
            local fixed = Game.finderKind(t) ~= nil or Game.questTracking(t) or Game.keptTracking(t)   -- FARM-44c
            local want = fixed or (opts.trackOn and opts.trackOn(t.name) == true) or false
            if t.active and not want then
                if Game.setTracking(t.name, false) then
                    if store.trackOn[t.name] then store.trackOn[t.name] = nil else store.trackOff[t.name] = true end
                end
            elseif not t.active and want and not fixed then
                if Game.setTracking(t.name, true) then
                    if store.trackOff[t.name] then store.trackOff[t.name] = nil else store.trackOn[t.name] = true end
                end
            end
        end
    end
    H.quieted = true
end
-- Back on, by name; false while it must wait (a fight, a cast). FARM-40j: back only once the game's list reads it on; a
-- name tried H.BACK_TRIES times a session is let go.
local function isOn(name)
    for _, t in ipairs(Game.trackList()) do if t.name == name then return t.active end end
    return nil
end
function H.trackBack(store)
    if type(store) ~= 'table' then return false end
    -- FARM-49: a tracker the HUD switched on goes off again (once; one that will not is let go)
    if type(store.trackOn) == 'table' and next(store.trackOn) ~= nil and not busy() then
        for name in pairs(store.trackOn) do Game.setTracking(name, false) end
        store.trackOn = nil
    end
    if type(store.trackOff) ~= 'table' or next(store.trackOff) == nil then store.trackOff = nil; return true end
    if busy() then return false end
    local names = {}
    for name in pairs(store.trackOff) do names[#names + 1] = name end
    table.sort(names)
    local left = {}
    for _, name in ipairs(names) do
        Game.setTracking(name, true)
        if isOn(name) == false then
            H.backTries[name] = (H.backTries[name] or 0) + 1
            if H.backTries[name] < H.BACK_TRIES then left[name] = true end
        end
    end
    store.trackOff = next(left) and left or nil
    return store.trackOff == nil
end
-- FARM-40k: once on each character, out of the HUD, every quest tracking found off is put back on.
function H.repairTracking(store, me)
    if type(store) ~= 'table' or busy() then return false end
    store.repaired = type(store.repaired) == 'table' and store.repaired or {}
    if not me or store.repaired[me] then return true end
    local list = Game.trackList()
    if #list == 0 then return false end
    for _, t in ipairs(list) do
        if not t.active and Game.questTracking(t) then Game.setTracking(t.name, true) end
    end
    store.repaired[me] = Game.time()
    return true
end

-- opts: {frame (ours, the HUD's container, made by the HUD with the UI kit), size, store (the HUD's saved data: trackOff,
-- rotateWas), layerOn (fn(layer) -> on), ours (a set of our own frames on the minimap, never faded)}.
function H.show(opts)
    local mm = rawget(_G, 'Minimap')
    if type(mm) ~= 'table' or not opts or not opts.frame then return false end
    hookMask()
    local f = opts.frame
    H.frame = f
    if not H.was then
        local was = {parent = meth(mm, 'GetParent'), points = {}, scale = meth(mm, 'GetScale'),
                     strata = meth(mm, 'GetFrameStrata'), level = meth(mm, 'GetFrameLevel'), zoom = meth(mm, 'GetZoom'),
                     mouse = meth(mm, 'IsMouseEnabled'), wheel = meth(mm, 'IsMouseWheelEnabled'), mask = H.ownMask(),
                     faded = {}}
        was.w, was.h = meth(mm, 'GetWidth'), meth(mm, 'GetHeight')
        for i = 1, (meth(mm, 'GetNumPoints') or 0) do was.points[i] = pack(meth(mm, 'GetPoint', i)) end
        H.was, H.ticks = was, 0
        if opts.store and opts.store.rotateWas == nil then opts.store.rotateWas = tostring(Game.cvar('rotateMinimap') or '0') end
    end
    pcall(H.learnOwners)
    if FS.recorder then FS.recorder.note('action', 'hud show') end
    -- the camera turn first: the game sets the minimap up again on it (and OneForAll its square), then the mask
    H.on = true
    H.quiet(opts)
    Game.setCVar('rotateMinimap', '1')
    local size = opts.size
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
    if (meth(mm, 'GetZoom') or 0) == H.ZOOM then meth(mm, 'SetZoom', H.ZOOM + 1) end     -- a zoom change redraws it
    meth(mm, 'SetZoom', H.ZOOM)
    H.size = size
    H.tuck(opts)
    H.setBlue(opts.hideBlue == true)
    return true
end

-- FARM-49 (11-30: "no blue shaded area nothing like that"): the game's quest and task areas (the blue shading) drawn at
-- nothing while the HUD shows, back after. His client has the calls (FARM-48a: SetQuestBlobInsideAlpha and the rest);
-- they have no getters, so "back" is 1 (Q-HUD-01).
-- 11-30 ("yes its still there in the HUD": the dotted ring of the area stayed): the rings too, and the dig sites'.
H.BLUE_CALLS = {'SetQuestBlobInsideAlpha', 'SetQuestBlobOutsideAlpha', 'SetQuestBlobRingAlpha', 'SetTaskBlobInsideAlpha',
                'SetTaskBlobOutsideAlpha', 'SetTaskBlobRingAlpha', 'SetArchBlobInsideAlpha', 'SetArchBlobOutsideAlpha',
                'SetArchBlobRingAlpha'}
H.BLUE_SCALARS = {'SetQuestBlobRingScalar', 'SetTaskBlobRingScalar', 'SetArchBlobRingScalar'}
-- `force`: set again even when it was (a loading screen may set the minimap up anew)
function H.setBlue(off, force)
    if H.blueOff == off and not force then return end
    local mm = rawget(_G, 'Minimap')
    for _, fn in ipairs(H.BLUE_CALLS) do meth(mm, fn, off and 0 or 1) end
    if off then for _, fn in ipairs(H.BLUE_SCALARS) do meth(mm, fn, 0) end end
    H.blueOff = off
end

-- While it shows: back in place if the game moved the minimap, a new size if the screen's changed, new things faded.
function H.keep(opts)
    local mm = rawget(_G, 'Minimap')
    if meth(mm, 'GetParent') ~= H.frame or not anchoredTo(mm, H.frame) or opts.size ~= H.size then return H.show(opts) end
    H.quiet(opts)
    H.tuck(opts)
    H.setBlue(opts.hideBlue == true)
    return true
end

function H.rotateBack(store)
    if store and store.rotateWas ~= nil then
        Game.setCVar('rotateMinimap', store.rotateWas)
        store.rotateWas = nil
    end
end

-- FARM-40f: a moment after it goes back, the minimap is set up again (out of a fight: the game's own setup, on which
-- OneForAll squares it again) and its map drawn again by a zoom step there and back, a frame apart.
function H.settle()
    if H.on then return end
    local mm, cl = rawget(_G, 'Minimap'), rawget(_G, 'MinimapCluster')
    if not Game.inCombat() and type(cl) == 'table' and type(cl.UpdateMinimapConfig) == 'function' then
        pcall(cl.UpdateMinimapConfig, cl)
    end
    local z = meth(mm, 'GetZoom')
    if type(z) ~= 'number' then return end
    meth(mm, 'SetZoom', z > 0 and z - 1 or z + 1)
    Game.after(0, function() if not H.on then meth(mm, 'SetZoom', z) end end)
end

function H.hide(opts)
    local mm, was = rawget(_G, 'Minimap'), H.was
    H.on = false
    local spf = rawget(_G, H.SPF_PINS)
    if spf then H.spfServices(spf, true) end                                           -- FARM-49h: back after
    if FS.recorder then FS.recorder.note('action', 'hud hide') end
    H.rotateBack(opts and opts.store)        -- first: the game (and OneForAll) set the minimap up again on it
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
    H.trackBack(opts and opts.store)
    H.setBlue(opts and opts.hideBlue == true)          -- FARM-49e (11-30): the blue stays away on the corner minimap too
    meth(H.frame, 'Hide')
    H.was = nil
    Game.after(H.SETTLE_AFTER, function() pcall(H.settle) end)
end

-- Out of the HUD: a put-back that had to wait (a fight, a cast, a crash while it showed), and FARM-40k once.
function H.idle(opts)
    H.trackBack(opts and opts.store)
    pcall(H.repairTracking, opts and opts.store, Game.me())
end
-- A switch changed what it keeps: looked at again at once.
function H.changed(opts)
    H.quieted = false
    if H.on then H.quiet(opts); H.tuck(opts); H.setBlue(opts.hideBlue == true) end
end

-- A login puts back a camera turn and a sound left by a crash or a logout while it showed.
function H.login(store, soundStore)
    Game.soundBack(soundStore)
    H.rotateBack(store)
    pcall(H.learnOwners)
end
function H.logout(store)
    if H.on then H.rotateBack(store); H.trackBack(store) end
end

-- FARM-48 (11-30, read-out for the HUD's new menu: "i want to know exactly what addon is putting what on our HUD and how
-- can we control it"): every tracking the game offers with its on/off; every minimap child by the addon that put it there
-- (HereBeDragons' record, else its frame's name, else its parent's), with how many and one picture each.
function H.inventory(ours)
    local out = {tracking = {}, pins = {}}
    for _, t in ipairs(Game.trackList()) do out.tracking[#out.tracking + 1] = t.name .. (t.active and ' (on)' or ' (off)') end
    local mm = rawget(_G, 'Minimap')
    local owners = H.pinOwners()
    local by = {}
    for _, k in ipairs(pack(meth(mm, 'GetChildren'))) do
        if not (ours and ours[k]) then
            local name = meth(k, 'GetName')
            local who = owners[k]
            if not who and type(name) == 'string' then who = 'frame ' .. (name:match('^([%a_]+)') or name) end
            who = who or 'unnamed'
            local e = by[who] or {n = 0, shown = 0}
            by[who] = e
            e.n = e.n + 1
            if meth(k, 'IsShown') then e.shown = e.shown + 1 end
            if not e.icon then
                local t = k.texture or k.icon or k.Texture or k.Icon
                local file = type(t) == 'table' and meth(t, 'GetTexture') or nil
                if file ~= nil and not secret(file) then e.icon = tostring(file) end
            end
        end
    end
    for who, e in pairs(by) do out.pins[#out.pins + 1] = string.format('%s: %d (%d shown)%s', who, e.n, e.shown, e.icon and (' ' .. e.icon) or '') end
    table.sort(out.pins)
    return out
end
-- FARM-48a: what the game answers about a quest's own area (its blue shading): C_Minimap.IsInsideQuestBlob for each quest
-- asked ('secret' when the client hides the answer from addons), and which of the minimap's quest-area calls exist.
function H.questAreaProbe(ids)
    local out = {inside = {}, calls = {}}
    local inside = type(C_Minimap) == 'table' and C_Minimap.IsInsideQuestBlob or nil
    for _, id in ipairs(ids or {}) do
        local v = 'no call'
        if inside then
            local ok, a = pcall(inside, id)
            if not ok then v = 'error'
            elseif secret(a) then v = 'secret'
            else v = tostring(a) end
        end
        out.inside[#out.inside + 1] = tostring(id) .. '=' .. v
    end
    local mm = rawget(_G, 'Minimap')
    for _, fn in ipairs({'SetQuestBlobInsideAlpha', 'SetQuestBlobOutsideAlpha', 'SetQuestBlobRingAlpha', 'SetQuestBlobRingScalar',
                         'SetTaskBlobInsideAlpha', 'SetTaskBlobOutsideAlpha', 'SetTaskBlobRingAlpha', 'SetArchBlobInsideAlpha'}) do
        if type(mm) == 'table' and type(mm[fn]) == 'function' then out.calls[#out.calls + 1] = fn end
    end
    return out
end

function H.status(store)
    local n = 0
    for _ in pairs(H.was and H.was.faded or {}) do n = n + 1 end
    local on = {}
    for _, t in ipairs(Game.trackList()) do if t.active then on[#on + 1] = t.name end end
    return {on = H.on, size = H.size, mask = H.maskOk, errors = H.errors, faded = n, own = tostring(H.ownMask()),
            shape = call('GetMinimapShape'), tracking = on, trackOff = store and store.trackOff,
            rotateWas = store and store.rotateWas}
end

-- The screen's height, for the HUD's size (768 when the game cannot say).
function UI.screenHeight()
    local h = meth(UIParent, 'GetHeight')
    if type(h) ~= 'number' or h <= 0 then h = 768 end
    return h
end
