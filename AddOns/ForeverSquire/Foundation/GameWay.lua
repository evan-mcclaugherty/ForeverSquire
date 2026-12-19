-- ForeverSquire foundation: the game adapter, wayfinding (squire/spec/travel.md; ArthasForever2's UI/Compass.lua,
-- Beacon.lua, Plates.lua, MiniTrail.lua and MapRoute.lua). The game's nameplates, its waypoint's frame in the world, the
-- world map's canvas, the corpse, and the UI kit's drawing pieces the way pictures need (round discs, outlined words, a
-- bob, lines, a fading ribbon). Like Game.lua, this file touches WoW; the way's UI reads the game only through it.
local _, FS = ...
local Game = FS.game
local call = Game.call
local UI = Game.ui

local function secret(v) return Game.secretValue and Game.secretValue(v) or false end
local function num(v) if type(v) == 'number' and not secret(v) then return v end end
local function meth(obj, name, ...)
    local f = obj and obj[name]
    if type(f) ~= 'function' then return nil end
    local ok, a, b, c, d = pcall(f, obj, ...)
    if not ok then return nil end
    return a, b, c, d
end

------------------------------------------------------------------------------------------------------- the icons
-- ROUTE-14d's line icons (UI/Icons, ArthasForever2's make_way_icons.py). The game finds a new file only at its next
-- start (SetTexture says false until then, as the HUD's mask): till then the same pictures from ArthasForever2's
-- folder, which the game found at its start; else the game's own.
Game.ICON_FOLDERS = {'Interface\\AddOns\\ForeverSquire\\UI\\Icons\\', 'Interface\\AddOns\\ArthasForever2\\UI\\Icons\\'}
Game.ICON_STANDIN = {g_pickup = 'Interface\\GossipFrame\\AvailableQuestIcon', g_turnin = 'Interface\\GossipFrame\\ActiveQuestIcon',
    g_coin = 'Interface\\GossipFrame\\VendorGossipIcon', g_book = 'Interface\\GossipFrame\\TrainerGossipIcon',
    g_feather = 'Interface\\GossipFrame\\TaxiGossipIcon', g_bank = 'Interface\\GossipFrame\\BankerGossipIcon',
    g_moon = 'Interface\\GossipFrame\\BinderGossipIcon'}
local iconOk = {}
local probe
-- ROUTE-01b (11-30, his "4b": "i'll try 4b to make sure it stays on roads"): Shortest Path's road preference at its most:
-- follow roads on, a road detour of `pct` (its slider's top is 200%). Its settings before, or nil when it is not loaded.
function Game.spfRoads(pct)
    local db = rawget(_G, 'ShortestPathForeverDB')
    if type(db) ~= 'table' then return nil end
    local was = {followRoads = db.followRoads, roadDetour = db.roadDetour}
    db.followRoads = true
    db.roadDetour = pct
    return was
end
function Game.icon(name)
    for _, folder in ipairs(Game.ICON_FOLDERS) do
        local ok = iconOk[folder]
        if ok == nil then
            probe = probe or meth(UIParent, 'CreateTexture', nil, 'BACKGROUND')
            if probe then meth(probe, 'Hide') end
            ok = probe ~= nil and meth(probe, 'SetTexture', folder .. 'g_pin') ~= false
            iconOk[folder] = ok
        end
        if ok then return folder .. name end
    end
    return Game.ICON_STANDIN[name] or 'Interface\\Minimap\\MiniMap-QuestArrow'
end
function Game.iconFolder()
    Game.icon('g_pin')
    for _, folder in ipairs(Game.ICON_FOLDERS) do if iconOk[folder] then return folder end end
    return nil
end

------------------------------------------------------------------------------------------------ the UI kit's pieces
local MASK = 'Interface\\CHARACTERFRAME\\TempPortraitAlphaMask'
local WHITE = 'Interface\\Buttons\\WHITE8X8'

-- A round disc of one colour (the over-head disc's ring and core, the minimap's dots, the map's stops).
function UI.circle(parent, layer, size, c, a)
    local t = parent:CreateTexture(nil, layer or 'ARTWORK')
    if size then t:SetSize(size, size); t:SetPoint('CENTER') end
    t:SetTexture(WHITE)
    if c then t:SetVertexColor(c[1], c[2], c[3], a or 1) end
    local m = parent.CreateMaskTexture and parent:CreateMaskTexture()
    if m and m.SetTexture and t.AddMaskTexture then
        pcall(m.SetTexture, m, MASK, 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
        m:SetAllPoints(t)
        pcall(t.AddMaskTexture, t, m)
    end
    return t
end
-- Words with an outline, at a size in points, that never wrap.
function UI.words(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(rawget(_G, 'STANDARD_TEXT_FONT') or 'Fonts\\FRIZQT__.TTF', size or 12, 'OUTLINE')
    if fs.SetJustifyH then fs:SetJustifyH(justify or 'CENTER') end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if color then fs:SetTextColor(color[1], color[2], color[3], 1) end
    return fs
end
-- FARM-49: plain words at a size in points (no outline: a window's), cut to `width` and `lines` as UI.fit does.
function UI.label(parent, size, color, width, lines)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(rawget(_G, 'STANDARD_TEXT_FONT') or 'Fonts\\FRIZQT__.TTF', size or 12, '')
    if color then fs:SetTextColor(color[1], color[2], color[3], 1) end
    return UI.fit(fs, width, lines or 1)
end
-- A picture of ours (Game.icon), sized.
function UI.picture(parent, layer, name, w, h)
    local t = parent:CreateTexture(nil, layer or 'ARTWORK')
    if name then t:SetTexture(Game.icon(name)) end
    if w then t:SetSize(w, h or w) end
    return t
end
-- A gentle bob up and down (the over-head disc's); nothing where the game has no animations.
function UI.bob(f, px, seconds)
    local ag = f.CreateAnimationGroup and f:CreateAnimationGroup()
    if not (ag and ag.CreateAnimation) then return nil end
    local a = ag:CreateAnimation('Translation')
    if not a then return nil end
    if a.SetOffset then a:SetOffset(0, px) end
    if a.SetDuration then a:SetDuration(seconds) end
    if a.SetSmoothing then a:SetSmoothing('IN_OUT') end
    if ag.SetLooping then ag:SetLooping('BOUNCE') end
    return ag
end
-- UI-28b: a texture sliding px to the right and starting over (the To do's working light); nothing where the game has
-- no animations.
function UI.slide(t, px, seconds)
    local ag = t and t.CreateAnimationGroup and t:CreateAnimationGroup()
    if not (ag and ag.CreateAnimation) then return nil end
    local a = ag:CreateAnimation('Translation')
    if not a then return nil end
    if a.SetOffset then a:SetOffset(px, 0) end
    if a.SetDuration then a:SetDuration(seconds) end
    if a.SetSmoothing then a:SetSmoothing('IN_OUT') end
    if ag.SetLooping then ag:SetLooping('REPEAT') end
    return ag
end
-- A line between two points of a frame (the map's legs); nothing where the game cannot draw one.
function UI.line(parent, sub)
    if not parent.CreateLine then return nil end
    return parent:CreateLine(nil, 'ARTWORK', nil, sub or 1)
end
-- F2's glass: a texture fading from one alpha to another across it, left to right.
function UI.fade(t, c, a1, a2)
    t:SetColorTexture(1, 1, 1, 1)
    local mk = rawget(_G, 'CreateColor')
    local ok = false
    if t.SetGradient and type(mk) == 'function' then
        ok = pcall(t.SetGradient, t, 'HORIZONTAL', mk(c[1], c[2], c[3], a1), mk(c[1], c[2], c[3], a2))
    end
    if not ok then t:SetColorTexture(c[1], c[2], c[3], math.max(a1, a2) * 0.8) end
end
-- UI-56: the mouse shows the details, its clicks pass through (where the game allows only one of them).
function UI.motionOnly(f)
    if f.SetMouseClickEnabled and f.SetMouseMotionEnabled then
        pcall(f.SetMouseClickEnabled, f, false)
        pcall(f.SetMouseMotionEnabled, f, true)
        return true
    end
    if f.EnableMouse then f:EnableMouse(false) end
    return false
end
-- ROUTE-14f: a frame on a nameplate keeps its own alpha and scale (the plate's fade and shrink never reach it).
function UI.ownLooks(f)
    if f.SetIgnoreParentAlpha then pcall(f.SetIgnoreParentAlpha, f, true) end
    if f.SetIgnoreParentScale then pcall(f.SetIgnoreParentScale, f, true) end
end
-- The interface's own scale, and the screen's size in its units.
function UI.scale()
    local s = num((meth(UIParent, 'GetEffectiveScale')))
    return (s and s > 0) and s or 1
end
function UI.screenSize()
    local w, h = num((meth(UIParent, 'GetWidth'))), num((meth(UIParent, 'GetHeight')))
    return w or 0, h or 0
end
-- Where a frame's centre sits on the screen, as a share of it (0..1 each way).
function UI.share(f)
    local x, y = meth(f, 'GetCenter')
    x, y = num(x), num(y)
    if not (x and y) then return nil end
    local s = (num((meth(f, 'GetEffectiveScale'))) or 1) / UI.scale()
    local w, h = UI.screenSize()
    if w <= 0 or h <= 0 then return nil end
    return x * s / w, y * s / h
end

--------------------------------------------------------------------------------------------------- the nameplates
-- ROUTE-14: the frame the game gives a unit's nameplate, and the NPC's id from its GUID (Creature-0-…-<id>-<spawn>).
function Game.plate(unit)
    local np = rawget(_G, 'C_NamePlate')
    if not (np and np.GetNamePlateForUnit) then return nil end
    local ok, p = pcall(np.GetNamePlateForUnit, unit)
    return ok and p or nil
end
function Game.unitNpc(unit)
    local g = call('UnitGUID', unit)
    if type(g) ~= 'string' or secret(g) then return nil end
    return tonumber(g:match('^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-'))
end
-- OTHER-11j (12-01): an NPC's (a nameplate's) name; it was also called unitName and, loaded after GameParty.lua, took the
-- party's "First Last" reader's place, so a partner was told apart by the first name only (QUEST-13h)
function Game.plateName(unit)
    local n = call('UnitName', unit)
    if type(n) ~= 'string' or secret(n) then return nil end
    return n
end
function Game.unitHostile(unit) return call('UnitCanAttack', 'player', unit) == true end
function Game.friendlyPlates() return Game.cvar and Game.cvar('nameplateShowFriendlyNPCs') or nil end

----------------------------------------------------------------------------------------------- the game's waypoint
-- ROUTE-20: the one point the game places in the world (its user waypoint, or the quest it tracks) and the frame it
-- draws there (C_Navigation.GetFrame), made only with its "show in-game navigation" setting on.
function Game.waypointTracked()
    local user = call('C_SuperTrack.IsSuperTrackingUserWaypoint') == true
    local quest = not user and num(call('C_SuperTrack.GetSuperTrackedQuestID')) or nil
    if quest and quest <= 0 then quest = nil end
    return user, quest
end
function Game.navFrame() return call('C_Navigation.GetFrame') end
function Game.navYards()
    local d = num(call('C_Navigation.GetDistance'))
    return d
end
-- Turns the game's navigation on (it makes no frame without it); `store` keeps what he had, put back at logout.
function Game.navOn(store)
    local v = Game.cvar and Game.cvar('showInGameNavigation')
    if tostring(v) == '0' then
        if store then store.navWas = '0' end
        if Game.setCVar then Game.setCVar('showInGameNavigation', '1') end
    end
end
function Game.navBack(store)
    if store and store.navWas then
        if Game.setCVar then Game.setCVar('showInGameNavigation', store.navWas) end
        store.navWas = nil
    end
end
-- The game's own marker on its point, hidden while ours shows (Waypoint UI's way: its Show hooked) and back after.
local markerHidden, hooked = false, false
local function marker() return rawget(_G, 'SuperTrackedFrame') end
function Game.hideGameMarker(hide)
    local t = marker()
    markerHidden = hide and true or false
    if not t then return end
    if hide then
        if not hooked and type(rawget(_G, 'hooksecurefunc')) == 'function' then
            hooked = true
            pcall(hooksecurefunc, t, 'Show', function(self) if markerHidden then self:Hide() end end)
            pcall(hooksecurefunc, t, 'SetShown', function(self, on) if markerHidden and on then self:Hide() end end)
        end
        if meth(t, 'IsShown') then meth(t, 'Hide') end
    else
        meth(t, 'CheckInitializeNavigationFrame')
        if Game.navFrame() then meth(t, 'Show') end
    end
end

-------------------------------------------------------------------------------------------------- the world map
-- UI-57: the world map's canvas (what ours rides on, so it moves and zooms with it), whether the map shows, the map it
-- shows and its zoom. The map's own frames are never hooked (ForeverCore's note: a script in the map's close path
-- blocks the controller's interact action); ours is a child of its canvas, shown with it.
function Game.mapCanvas()
    local wm = rawget(_G, 'WorldMapFrame')
    if type(wm) ~= 'table' then return nil end
    local sc = wm.ScrollContainer
    return (sc and sc.Child) or meth(wm, 'GetCanvas'), wm
end
function Game.mapShown()
    local wm = rawget(_G, 'WorldMapFrame')
    return type(wm) == 'table' and meth(wm, 'IsShown') == true
end
function Game.mapShownId()
    local wm = rawget(_G, 'WorldMapFrame')
    return wm and num((meth(wm, 'GetMapID'))) or nil
end
function Game.mapZoom()
    local wm = rawget(_G, 'WorldMapFrame')
    local z = wm and wm.ScrollContainer and num((meth(wm.ScrollContainer, 'GetCanvasScale')))
    return (z and z > 0) and z or 1
end
-- A place on a map (0..1 each way): its own map's spot, else through the world; nothing off that map.
function Game.mapSpot(place, mapID)
    if not (place and mapID) then return nil end
    if place.map == mapID and place.x and place.y then return place.x / 100, place.y / 100 end
    local cont, wx, wy = place.continent, place.wx, place.wy
    if not wx then cont, wx, wy = Game.toWorld(place.map, place.x, place.y) end
    if not wx then return nil end
    local vec = rawget(_G, 'CreateVector2D') and CreateVector2D(wx, wy) or {x = wx, y = wy}
    local _, pos = call('C_Map.GetMapPosFromWorldPos', cont, vec, mapID)
    local x, y = pos and pos.x, pos and pos.y
    if pos and not x and pos.GetXY then x, y = pos:GetXY() end
    if not (x and y) or x < -0.05 or x > 1.05 or y < -0.05 or y > 1.05 then return nil end
    return x, y
end
function Game.mapHere(mapID)
    local v = mapID and call('C_Map.GetPlayerMapPosition', mapID, 'player')
    if not v then return nil end
    local x, y = v.x, v.y
    if not x and v.GetXY then x, y = v:GetXY() end
    return num(x), num(y)
end

------------------------------------------------------------------------------------------------------ the corpse
-- UI-56: his corpse while he is dead, as a place (percent), else nothing.
function Game.corpse()
    if not call('UnitIsDeadOrGhost', 'player') then return nil end
    local map = call('C_Map.GetBestMapForUnit', 'player')
    local v = map and call('C_DeathInfo.GetCorpseMapPosition', map)
    if not v then return nil end
    local x, y = v.x, v.y
    if not x and v.GetXY then x, y = v:GetXY() end
    x, y = num(x), num(y)
    if not (x and y) or (x == 0 and y == 0) then return nil end
    return {map = map, x = x * 100, y = y * 100, name = 'Your corpse'}
end
