-- ForeverSquire UI: the party on the maps (OTHER-02e).
-- 12-03, ForeverTogether taken out of the game: "i like the party icons on the maps can we fit that in somewhere
-- else?". Its portraits, kept: each party member's face in a ring of their class colour on the minimap (riding its rim
-- when they are beyond it; within the Wayfinding card's yards it steps aside, off his own arrow) and on the world map,
-- through the map library another addon carries (HereBeDragons, in RareScanner on his PC; without one nothing shows). Where they stand: the game's
-- map position for them, else what the partner's copy told over the party link. Looked at every PP.EVERY seconds, only
-- in a party; the world map's pin moves only while the map shows (and once when it is first put there).
local _, FS = ...
local PP = FS.module('Party on the map', {
    job = "Your party's portraits on the minimap and the world map, ringed in their class colour.",
})
PP.EVERY = 0.5              -- seconds between looks while in a party (ForeverTogether: the world pin every 0.5 s)
PP.MINI, PP.WORLD = 20, 24  -- px: the minimap's portrait and the world map's (ForeverTogether's sizes)

local game = FS.game
local members = {}          -- [unit] = {unit, mini, world, guid, miniOn, worldOn, wmap, wx, wy}
local ticker

local function on() return FS.setting('Wayfinding', 'partyPins') ~= false end
local function hideWithin() return tonumber(FS.setting('Wayfinding', 'partyPinHide')) or 20 end

local function member(unit)
    local m = members[unit]
    if not m then
        m = {unit = unit, mini = game.portraitPin(PP.MINI), world = game.portraitPin(PP.WORLD)}
        members[unit] = m
    end
    return m
end
local function off(m)
    if m.miniOn then game.unpinMinimap(m.mini); m.miniOn = nil end
    if m.worldOn then game.unpinWorldMap(m.world); m.worldOn, m.wmap, m.wx, m.wy = nil, nil, nil, nil end
end
function PP.clear() for _, m in pairs(members) do off(m) end end

-- Where a member stands: the game's own map position, else (the partner) its copy's word over the party link.
local function placeOf(unit, partnerUnit)
    local p = game.unitPlace(unit)
    if p and p.map and p.x then return p end
    if unit == partnerUnit then
        local at = FS.ask('Party link', 'partnerAt')
        if type(at) == 'table' and at.map and at.x then return at end
    end
    return nil
end

function PP.update()
    if not on() or not game.mapPins() then PP.clear(); return end
    local roster = game.roster()
    local partnerUnit = FS.ask('Party link', 'partnerUnit')
    local seen = {}
    for _, r in ipairs(roster or {}) do
        local m = member(r.unit)
        seen[r.unit] = true
        local guid = r.name
        if guid ~= m.guid then m.guid = guid; m.mini.face, m.world.face = nil, nil end
        local place = r.online and placeOf(r.unit, partnerUnit) or nil
        if not place then
            off(m)
        else
            local color = game.paintPin(m.mini, r.unit)
            game.paintPin(m.world, r.unit)
            local yards = FS.ask('Travel', 'yards', place)
            m.mini.tip = {name = r.name, yards = yards, color = color}
            m.world.tip = m.mini.tip
            if yards and yards < hideWithin() then
                if m.miniOn then game.unpinMinimap(m.mini); m.miniOn = nil end
            else
                m.miniOn = game.pinMinimap(m.mini, place.map, place.x, place.y) or nil
            end
            local moved = not m.wx or m.wmap ~= place.map or math.abs(place.x - m.wx) + math.abs(place.y - m.wy) > 0.05
            if moved and (game.mapShown() or not m.worldOn) then
                m.worldOn = game.pinWorldMap(m.world, place.map, place.x, place.y) or nil
                m.wmap, m.wx, m.wy = place.map, place.x, place.y
            end
        end
    end
    for unit, m in pairs(members) do if not seen[unit] then off(m) end end
end

-- Only in a party: a look every PP.EVERY seconds; out of it, every portrait taken off.
function PP.refresh()
    local grouped = game.groupKind() ~= nil and on()
    if grouped and not ticker then
        ticker = PP:every(PP.EVERY, PP.update, 'party portraits')
        PP.update()
    elseif not grouped then
        if ticker then ticker.stop(); ticker = nil end
        PP.clear()
    end
end
for _, e in ipairs({'Core.ready', 'GROUP_ROSTER_UPDATE', 'PLAYER_ENTERING_WORLD'}) do PP:listen(e, PP.refresh) end
PP:listen('Core.settingChanged', function(name, key)
    if name == 'Wayfinding' and (key == 'partyPins' or key == 'partyPinHide') then
        if ticker then ticker.stop(); ticker = nil end
        PP.refresh()
    end
end)
PP:listen('UNIT_PORTRAIT_UPDATE', function(unit)
    local m = members[unit]
    if m then m.mini.face, m.world.face = nil, nil end
end)
PP.def.off = function() if ticker then ticker.stop(); ticker = nil end PP.clear() end
PP:answer('debug', function()
    local out = {library = game.mapPins() ~= nil, on = on(), ticking = ticker ~= nil, members = {}}
    for unit, m in pairs(members) do
        out.members[#out.members + 1] = {unit = unit, name = m.guid, mini = m.miniOn, world = m.worldOn, map = m.wmap}
    end
    return out
end)
