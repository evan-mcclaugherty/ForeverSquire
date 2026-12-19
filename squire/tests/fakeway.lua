-- The fake game's wayfinding parts (the compass, beacon, head marks, minimap trail, map route): nameplates, the game's
-- waypoint frame, the world map's canvas, the corpse, and the drawing pieces (masks, animations, lines). Loaded after
-- fakegame.lua (squire/tests/harness.py); it only adds to the fake.
local Frame = getmetatable(UIParent).__index
local Region = getmetatable(UIParent:CreateTexture()).__index
UIParent.regions = nil

-- masks, animations, lines, the mouse's halves
function Frame:CreateMaskTexture() local m = self:CreateTexture(); m.mask = true; return m end
function Region:AddMaskTexture(m) self.masked = m end
function Region:SetTexCoord(...) self.coords = {...} end
function Frame:SetMouseClickEnabled(v) self.clickEnabled = v end
function Frame:SetMouseMotionEnabled(v) self.motionEnabled = v end
function Frame:SetIgnoreParentAlpha(v) self.ignoreAlpha = v end
function Frame:SetIgnoreParentScale(v) self.ignoreScale = v end
function Frame:GetEffectiveScale() return 1 end
function Frame:GetCenter() return self.cx, self.cy end
function Frame:CreateAnimationGroup()
    local g = {playing = false, anims = {}}
    function g:CreateAnimation(kind)
        local a = {kind = kind}
        function a:SetOffset(x, y) self.offset = {x, y} end
        function a:SetDuration(d) self.duration = d end
        function a:SetSmoothing(s) self.smoothing = s end
        self.anims[#self.anims + 1] = a
        return a
    end
    function g:SetLooping(l) self.looping = l end
    function g:Play() self.playing = true end
    function g:Stop() self.playing = false end
    function g:IsPlaying() return self.playing end
    self.animGroups = self.animGroups or {}
    self.animGroups[#self.animGroups + 1] = g
    return g
end
function Frame:CreateLine(_, layer, _, sub)
    local l = self:CreateTexture()
    l.kind, l.sub = 'Line', sub
    function l:SetStartPoint(...) self.from = {...} end
    function l:SetEndPoint(...) self.to = {...} end
    function l:SetThickness(t) self.thickness = t end
    return l
end

-- nameplates: fake.plates[unit] = a frame (fake.addPlate makes one and fires the event)
fake.plates = {}
C_NamePlate = {GetNamePlateForUnit = function(unit) return fake.plates[unit] end}
function fake.addPlate(unit, npc, opts)
    opts = opts or {}
    fake.units[unit] = {name = opts.name or ('NPC ' .. npc), guid = 'Creature-0-1-0-1-' .. npc .. '-0000ABCD',
                        friend = not opts.hostile, level = 30}
    local p = CreateFrame('Frame', nil, UIParent)
    fake.plates[unit] = p
    fake.fire('NAME_PLATE_UNIT_ADDED', unit)
    return p
end
function fake.removePlate(unit)
    fake.fire('NAME_PLATE_UNIT_REMOVED', unit)
    fake.plates[unit] = nil
end

-- the game's waypoint: super-tracked while the user pin is set (C_SuperTrack, fakegame), its frame in the world
-- (fake.navFrame) while the "show in-game navigation" setting is on, and its distance (fake.navYards)
C_SuperTrack.IsSuperTrackingUserWaypoint = function() return fake.superTracked == true and fake.pin ~= nil end
C_SuperTrack.GetSuperTrackedQuestID = function() return fake.trackedQuest or 0 end
fake.navFrame = CreateFrame('Frame', 'FakeNavigationFrame', UIParent)
fake.navFrame.cx, fake.navFrame.cy = 960, 540
C_Navigation = {
    GetFrame = function()
        if tostring(fake.cvars.showInGameNavigation or '1') == '0' then return nil end
        if (fake.superTracked and fake.pin) or fake.trackedQuest then return fake.navFrame end
        return nil
    end,
    GetDistance = function() return fake.navYards end,
}
SuperTrackedFrame = CreateFrame('Frame', 'SuperTrackedFrame', UIParent)

-- the world map: its canvas in a scroll container; shown and hidden as the game does (its children's OnShow/OnHide run)
WorldMapFrame = CreateFrame('Frame', 'WorldMapFrame', UIParent)
WorldMapFrame.shown = false
WorldMapFrame.ScrollContainer = CreateFrame('Frame', nil, WorldMapFrame)
WorldMapFrame.ScrollContainer.Child = CreateFrame('Frame', 'FakeMapCanvas', WorldMapFrame.ScrollContainer)
WorldMapFrame.ScrollContainer.Child:SetSize(1000, 667)
function WorldMapFrame.ScrollContainer:GetCanvasScale() return fake.mapZoom or 1 end
function WorldMapFrame:GetMapID() return fake.mapShown end
local function tell(f, script)
    for _, c in ipairs(f.children or {}) do
        if c.shown ~= false then
            if c.scripts[script] then c.scripts[script](c) end
            tell(c, script)
        end
    end
end
function WorldMapFrame:Show() self.shown = true; tell(self, 'OnShow') end
function WorldMapFrame:Hide() self.shown = false; tell(self, 'OnHide') end
function fake.openMap(map) fake.mapShown = map; WorldMapFrame:Show() end
function fake.closeMap() WorldMapFrame:Hide() end
C_Map.GetMapPosFromWorldPos = function(cont, v, map)
    local b = fake.maps[map]
    if not b or b[1] ~= cont then return nil end
    return map, {x = (b[5] - v.y) / (b[5] - b[3]), y = (b[4] - v.x) / (b[4] - b[2])}
end

-- the corpse while dead: fake.corpse = {x, y} (0..1) on his map
C_DeathInfo = {GetCorpseMapPosition = function() if fake.corpse then return CreateVector2D(fake.corpse[1], fake.corpse[2]) end end}
