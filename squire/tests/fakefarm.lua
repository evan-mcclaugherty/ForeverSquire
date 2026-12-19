-- The fake game's farming and gathering parts (step 12): the minimap and its tracking, loot sources, casts, speed and
-- CVars. Loaded after fakegame.lua (squire/tests/harness.py); it only adds to the fake and overrides its functions.
local Frame = getmetatable(UIParent).__index
function Frame:GetNumPoints() return self.point and 1 or 0 end
function Frame:GetChildren() return unpack(self.children or {}) end
function Frame:GetRegions() return unpack(self.regions or {}) end
function Frame:GetScale() return self.scale or 1 end
function Frame:SetScale(s) self.scale = s end
function Frame:GetFrameStrata() return self.strata or 'MEDIUM' end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:IsMouseEnabled() return self.mouse ~= false end
function Frame:IsMouseWheelEnabled() return self.wheel ~= false end
function Frame:IsProtected() return self.secure end
function Frame:IsForbidden() return false end
function Frame:GetName() return self.name end
local Region = getmetatable(UIParent:CreateTexture()).__index
UIParent.regions = nil
function Region:GetAlpha() return self.alpha or 1 end

-- hooksecurefunc(table, name, fn) or hooksecurefunc(name, fn): fn runs after the original.
function hooksecurefunc(a, b, c)
    local t, name, fn = a, b, c
    if type(a) == 'string' then t, name, fn = _G, a, b end
    local orig = t[name]
    t[name] = function(...)
        local r = {orig(...)}
        fn(...)
        return unpack(r)
    end
end

-- The minimap: fake.minimap.zoom, its mask; a pin of another addon's on it.
Minimap = CreateFrame('Frame', 'Minimap', UIParent)
Minimap:SetSize(140, 140)
Minimap:SetPoint('TOPRIGHT', UIParent, 'TOPRIGHT', -10, -10)
Minimap.zoom = 2
function Minimap:GetZoom() return self.zoom end
function Minimap:SetZoom(z) self.zoom = z end
function Minimap:SetMaskTexture(t) self.mask = t end
MinimapCluster = CreateFrame('Frame', 'MinimapCluster', UIParent)
fake.minimapPin = CreateFrame('Frame', 'SomeAddonMinimapButton', Minimap)
function GetMinimapShape() return fake.minimapShape or 'ROUND' end
function IsIndoors() return fake.indoors == true end

-- The tracking: fake.tracking = {{name, active, spell}}; the finders take turns as the game's do.
fake.tracking = {
    {name = 'Find Minerals', active = false, spell = 2580},
    {name = 'Find Herbs', active = false, spell = 2383},
    {name = 'Flight Master', active = true},
    {name = 'Innkeeper', active = true},
    {name = 'Account Completed Quests', active = true},
}
fake.trackingSets = {}
C_Minimap = {
    GetNumTrackingTypes = function() return #fake.tracking end,
    GetTrackingInfo = function(i)
        local t = fake.tracking[i]
        return t and {name = t.name, active = t.active, spellID = t.spell}
    end,
    SetTracking = function(i, on)
        local t = fake.tracking[i]
        if not t then return end
        fake.trackingSets[#fake.trackingSets + 1] = {t.name, on}
        if on and t.spell then
            for _, o in ipairs(fake.tracking) do if o.spell and o ~= t then o.active = false end end
        end
        t.active = on and true or false
    end,
}
function fake.trackingOn(name)
    for _, t in ipairs(fake.tracking) do if t.name == name then return t.active end end
end

-- CVars as strings, as the game keeps them.
fake.cvars.rotateMinimap = '0'
fake.cvars.Sound_EnableSFX = '1'
C_CVar.GetCVar = function(k) local v = fake.cvars[k]; if v == nil then return nil end return tostring(v) end
C_CVar.SetCVar = function(k, v) fake.cvars[k] = tostring(v) end

-- Moving, casting, flying; spells by id; the loot's source.
function GetUnitSpeed() return fake.speed or 0 end
function UnitCastingInfo() return fake.casting end
function UnitChannelInfo() return nil end
function UnitOnTaxi() return fake.onTaxi or false end
fake.spells = {[2575] = 'Mining', [2366] = 'Herb Gathering', [8613] = 'Skinning', [7620] = 'Fishing', [8690] = 'Hearthstone',
               [921] = 'Pick Pocket', [2580] = 'Find Minerals', [2383] = 'Find Herbs'}
function GetSpellInfo(id) return fake.spells[id] end
function GetLootSourceInfo() return fake.lootGuid end
function IsFishingLoot() return fake.fishing or false end
C_Item.GetItemIconByID = function(id) return 'icon:' .. tostring(id) end
