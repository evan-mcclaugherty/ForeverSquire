-- ForeverSquire foundation: the game adapter, travel and trips (squire/spec/travel.md; ArthasForever2's Game/Hearth.lua,
-- Game/Route.lua, Game/Sched.lua, UI/Flight.lua). The flight map (its nodes, the flight taken, the node's button for the
-- glow), the flight he is on, the hearthstone (its bind, its cooldown, the innkeeper's binder option), the game's own
-- waypoint as it stands, and Shortest Path Forever's planning calls that answer later (its walking yards, a trip's legs).
-- Like Game.lua, this file touches WoW; Travel, Trips and the flight map's glow read the game only through it.
local _, FS = ...
local Game = FS.game
local call = Game.call

local function secret(v) return Game.secretValue and Game.secretValue(v) or false end
local function num(v) if type(v) == 'number' and not secret(v) then return v end end
-- OTHER-14r (12-03, Lenna's taint log: "An attempt to compare a secret value was blocked because of taint from
-- ForeverSquire - GamePlayer.lua:13 str()"): the secret check before any compare
local function str(v) if type(v) == 'string' and not secret(v) and v ~= '' then return v end end
local function note(...) if FS.recorder then FS.recorder.note('action', ...) end end

------------------------------------------------------------------------------------------------------ the flight map
-- The flight map's nodes while it is open: {{slot, name, type (CURRENT, REACHABLE, DISTANT, NONE), map (the taxi map),
-- x, y (percent)}}. Q-EVT-13a: CURRENT where he stands, REACHABLE learned; DISTANT is not learned on Forever. The places
-- from C_TaxiMap's nodes (their slotIndex), else TaxiNodePosition (ArthasForever2's Game/Sched.lua S.noteFlight).
function Game.taxiMapId() return num(call('GetTaxiMapID')) end
function Game.taxiMapNodes()
    local map = Game.taxiMapId()
    local pos = {}
    local list = map and call('C_TaxiMap.GetAllTaxiNodes', map)
    for _, n in ipairs(type(list) == 'table' and list or {}) do
        local p = type(n) == 'table' and n.slotIndex and n.position
        if p then
            local x, y = p.x, p.y
            if (not x) and p.GetXY then x, y = p:GetXY() end
            if num(x) and num(y) then pos[n.slotIndex] = {x * 100, y * 100} end
        end
    end
    local out = {}
    for i = 1, (num((call('NumTaxiNodes'))) or 0) do
        local xy = pos[i]
        if not xy then
            local x, y = call('TaxiNodePosition', i)
            if num(x) and num(y) then xy = {x * 100, y * 100} end
        end
        out[#out + 1] = {slot = i, name = str((call('TaxiNodeName', i))), type = str((call('TaxiNodeGetType', i))), map = map,
                         x = xy and xy[1], y = xy and xy[2]}
    end
    return out
end

-- ROUTE-17: the flight taken by the addon, inside the flight map he opened (never with his Shift held, in the gamepad
-- style or in a fight: the caller's guards).
function Game.takeTaxi(slot)
    note('take flight', slot)
    call('TakeTaxiNode', slot)
end

-- UI-45b: which flight he took, his click or ours: the game's TakeTaxiNode, hooked as a function (never a frame of the
-- flight map's, ROUTE-23), tells the bus 'Game.taxiTaken' (slot) while the map is still open.
local taxiHooked = false
function Game.watchTaxi()
    if taxiHooked then return true end
    local hook = rawget(_G, 'hooksecurefunc')
    if type(hook) ~= 'function' or type(rawget(_G, 'TakeTaxiNode')) ~= 'function' then return false end
    taxiHooked = pcall(hook, 'TakeTaxiNode', function(slot) FS.bus.publish('Game.taxiTaken', slot) end) == true
    return taxiHooked
end

-- The flight map's button for a node (the game's TaxiButton<slot>) and the map's own frame, for the glow (ROUTE-23): the
-- glow is drawn over the button, never by hooking it.
function Game.taxiButton(slot) return slot and rawget(_G, 'TaxiButton' .. tostring(slot)) or nil end
function Game.taxiFrame() return rawget(_G, 'TaxiFrame') end

-- A spot on a continent's map (the flight map's) on the zone map under it, as the rest of the addon keeps places
-- (ArthasForever2's S.landing): {map, x, y (percent)}; the spot itself when the game names no zone there.
function Game.zoneSpot(map, x, y)
    if not (map and x and y) then return nil end
    local info = call('C_Map.GetMapInfoAtPosition', map, x / 100, y / 100)
    local child = type(info) == 'table' and num(info.mapID)
    if child and child ~= map then
        local cont, wx, wy = Game.toWorld(map, x, y)
        local vec = CreateVector2D and CreateVector2D(wx or 0, wy or 0) or {x = wx, y = wy}
        if wx then
            local _, pos = call('C_Map.GetMapPosFromWorldPos', cont, vec, child)
            local px, py
            if type(pos) == 'table' then
                px, py = pos.x, pos.y
                if (not px) and pos.GetXY then px, py = pos:GetXY() end
            end
            if num(px) and num(py) then return {map = child, x = px * 100, y = py * 100} end
        end
    end
    return {map = map, x = x, y = y}
end

-- UI-45: on a flight path.
Game.onTaxi = Game.onTaxi or function() return call('UnitOnTaxi', 'player') and true or false end

-- OTHER-08c: the game's "New flight path discovered!" (ERR_NEWTAXIPATH, English as the fallback).
function Game.isNewFlightPath(msg)
    local want = str(rawget(_G, 'ERR_NEWTAXIPATH')) or 'New flight path discovered!'
    return type(msg) == 'string' and msg == want
end

---------------------------------------------------------------------------------------------------- the hearthstone
Game.HEARTHSTONE = 6948
-- QUEST-24: the place the game names for his bind ("Stormwind City", "Auberdine").
function Game.bindLocation() return str((call('GetBindLocation'))) end

-- ROUTE-05b (11-23: every press "Item is not ready yet"): an item's cooldown as the client reads it: start, duration on
-- the GetTime clock (0, 0 when ready); nothing when the client cannot say (OTHER-14n: a secret), which counts as ready.
function Game.itemCooldown(id)
    local start, dur = call('C_Container.GetItemCooldown', id)
    if start == nil then start, dur = call('GetItemCooldown', id) end
    if secret(start) or secret(dur) then return nil end
    return num(start) or 0, num(dur) or 0
end

-- QUEST-24a: the talk window's options: {{id, index, name, type, icon}}.
function Game.gossipOptions()
    local list = call('C_GossipInfo.GetOptions')
    local out = {}
    for _, o in ipairs(type(list) == 'table' and list or {}) do
        if type(o) == 'table' then
            out[#out + 1] = {id = o.gossipOptionID, index = o.orderIndex, name = str(o.name), type = str(o.type), icon = num(o.icon)}
        end
    end
    return out
end
-- The game's own word for home (HOME), upper case; '' when the client has none.
function Game.homeWord() return tostring(str(rawget(_G, 'HOME')) or ''):upper() end
function Game.selectGossipOption(o)
    note('gossip option', o.id or o.index)
    if o.id then call('C_GossipInfo.SelectOption', o.id, '', true)
    elseif o.index then call('C_GossipInfo.SelectOptionByIndex', o.index, '', true) end
end
-- QUEST-24a: the game's "make this inn your home?" answered yes through its binder interaction (RestedXP's way on this
-- client), else ConfirmBinder; its question box then put away. The caller never does this in the gamepad style.
function Game.confirmBinder()
    note('confirm binder')
    local PIM, E = rawget(_G, 'C_PlayerInteractionManager'), rawget(_G, 'Enum')
    local kind = type(E) == 'table' and type(E.PlayerInteractionType) == 'table' and E.PlayerInteractionType.Binder
    if type(PIM) == 'table' and type(PIM.ConfirmationInteraction) == 'function' and kind then
        pcall(PIM.ConfirmationInteraction, kind)
        if type(PIM.ClearInteraction) == 'function' then pcall(PIM.ClearInteraction, kind) end
    else
        call('ConfirmBinder')
    end
    local pop = rawget(_G, 'StaticPopup1')
    if type(pop) == 'table' and type(pop.Hide) == 'function' then pcall(pop.Hide, pop) end
end

---------------------------------------------------------------------------------------------------- the game's pin
-- The game's waypoint as it stands: {map, x, y (percent)}, nothing when none is set (ROUTE-03a: the one ours replaced is
-- given back; UI-47: ours still there after a reload).
function Game.userWaypoint()
    local p = call('C_Map.GetUserWaypoint')
    if type(p) ~= 'table' or not p.uiMapID or not p.position then return nil end
    local x, y = p.position.x, p.position.y
    if (not x) and p.position.GetXY then x, y = p.position:GetXY() end
    if not (num(x) and num(y)) then return nil end
    return {map = p.uiMapID, x = x * 100, y = y * 100}
end

---------------------------------------------------------------------------------------------------- Shortest Path
-- Its calls that answer on a later frame, each tagged with the caller's token so a stale answer is known. Places go as
-- the map id and 0-1 coordinates and come back in percent, as the addon keeps them.
local function pct(p)
    if type(p) ~= 'table' or not (num(p.map) and num(p.x) and num(p.y)) then return nil end
    return {map = p.map, x = p.x * 100, y = p.y * 100}
end
local function plain(text) return (tostring(text or ''):gsub('|T.-|t%s*', '')) end

-- ROUTE-07: walking yards from where he stands to up to 256 places on his continent, one search under its own frame
-- budget (its EstimateWalks); the bus hears 'Game.spfWalked' (token, costs (yards or false each), reason). Returns its
-- cancel, or nil and why it did not start ('combat', 'loading', 'unavailable' on a taxi or inside, 'missing').
function Game.spfWalks(owner, targets, token, from)
    local a = Game.spf()
    if not (a and type(a.EstimateWalks) == 'function') then return nil, 'missing' end
    local list = {}
    for i, p in ipairs(targets) do list[i] = {map = p.map, x = p.x / 100, y = p.y / 100} end
    local origin = from and {map = from.map, x = from.x / 100, y = from.y / 100} or 'player'
    local ok, cancel, why = pcall(a.EstimateWalks, owner, origin, list, function(costs, reason)
        local out = {}
        for i = 1, #list do out[i] = type(costs) == 'table' and num(costs[i]) or false end
        FS.bus.publish('Game.spfWalked', token, out, reason)
    end)
    if not ok then return nil, 'error' end
    return cancel, why
end

-- JOURNEY-09: the route a journey would take from where he stands, without starting one (its PlanRoute, API minor 15):
-- the bus hears 'Game.spfPlanned' (token, route, reason), route = {seconds, legs = {{mode, text, seconds, from, to,
-- bends}}}; ROUTE-26: a walk's bends are its waypoints (percent), where its walking maps searched it.
function Game.spfCanPlan()
    local a = Game.spf()
    return a ~= nil and type(a.PlanRoute) == 'function'
end
function Game.spfPlan(owner, to, token)
    local a = Game.spf()
    if not (a and type(a.PlanRoute) == 'function') then return nil, 'missing' end
    local goal = {map = to.map, x = to.x / 100, y = to.y / 100}
    local ok, cancel, why = pcall(a.PlanRoute, owner, 'player', goal, function(route, reason)
        local out
        if type(route) == 'table' and type(route.legs) == 'table' then
            out = {seconds = num(route.seconds), legs = {}}
            for _, l in ipairs(route.legs) do
                if type(l) == 'table' then
                    local bends
                    if type(l.waypoints) == 'table' then                                     -- ROUTE-26
                        bends = {}
                        for _, w in ipairs(l.waypoints) do
                            local p = pct(w)
                            if p then bends[#bends + 1] = p end
                        end
                        if #bends == 0 then bends = nil end
                    end
                    out.legs[#out.legs + 1] = {mode = str(l.mode) or 'walk', text = plain(l.text), seconds = num(l.seconds) or 0,
                                               from = pct(l.from), to = pct(l.to), bends = bends}
                end
            end
        end
        FS.bus.publish('Game.spfPlanned', token, out, reason)
    end)
    if not ok then return nil, 'error' end
    return cancel, why
end

-- Its journey under way (any owner's) as a copy: {owner, title, left (seconds), legs = {{mode, text, seconds, from,
-- to}}}; nothing when none runs or it is still loading.
function Game.spfJourney()
    local j = Game.spfCall('Journey')
    if type(j) ~= 'table' then return nil end
    local out = {owner = j.owner, title = j.goal and str(j.goal.title), left = num(j.secondsLeft), legs = {},
                 goal = pct(j.goal)}
    for _, l in ipairs(type(j.legs) == 'table' and j.legs or {}) do
        if type(l) == 'table' then
            out.legs[#out.legs + 1] = {mode = str(l.mode) or 'walk', text = plain(l.text), seconds = num(l.seconds) or 0,
                                       from = pct(l.from), to = pct(l.to)}
        end
    end
    return out
end
-- Its guidance's next bend: {map, x, y (percent)}.
function Game.spfBend()
    local g = Game.spfCall('Guidance')
    return type(g) == 'table' and pct(g.point) or nil
end
-- ROUTE-26a: the walk its guidance leads along now, with its roads (its Follow roads, which PlanRoute's walks leave
-- out): {owner, waypoints = {{map, x, y (percent)}}, index (the one ahead)}; nothing while it has none.
function Game.spfRoad()
    local g = Game.spfCall('Guidance')
    if type(g) ~= 'table' or type(g.waypoints) ~= 'table' then return nil end
    local out = {owner = str(g.owner), index = num(g.index) or 1, waypoints = {}}
    for _, w in ipairs(g.waypoints) do
        local p = pct(w)
        if p then out.waypoints[#out.waypoints + 1] = p end
    end
    return out
end
-- JOURNEY-09: its arrow stands down beside ours (SetArrowShown, API minor 10), and its map marks are held back
-- (SuspendMapPins) while our legs lead; both are memory only there, so a reload clears them.
function Game.spfArrow(owner, shown) return Game.spfCall('SetArrowShown', owner, shown and true or false) end
function Game.spfMapPins(owner, held)
    return Game.spfCall(held and 'SuspendMapPins' or 'ResumeMapPins', owner)
end
-- One of its settings as it saved them (ShortestPathForeverDB), for the setup rows.
function Game.spfSetting(key)
    local db = rawget(_G, 'ShortestPathForeverDB')
    if type(db) ~= 'table' then return nil end
    return db[key]
end

------------------------------------------------------------------------------------------------- the UI kit's piece
-- ROUTE-23's glow: a texture fading in and out; nothing where the game has no animations.
function Game.ui.pulse(t, from, to, seconds)
    local ag = t and t.CreateAnimationGroup and t:CreateAnimationGroup()
    if not (ag and ag.CreateAnimation) then return nil end
    local a = ag:CreateAnimation('Alpha')
    if not a then return nil end
    if a.SetFromAlpha then a:SetFromAlpha(from) end
    if a.SetToAlpha then a:SetToAlpha(to) end
    if a.SetDuration then a:SetDuration(seconds) end
    if ag.SetLooping then ag:SetLooping('BOUNCE') end
    return ag
end
