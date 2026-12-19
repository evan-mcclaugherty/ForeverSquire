-- The fake game's travel parts (squire/spec/travel.md): the flight map's places, its buttons and the flight taken; the
-- flight he is on; the hearthstone (its bind, its cooldown) and the innkeeper's talk; the game's waypoint as it stands;
-- and Shortest Path's planning calls (PlanRoute, EstimateWalks, Journey, Guidance, its arrow and map marks). Loaded
-- after fakegame.lua (squire/tests/harness.py); it only adds to the fake.

-- the flight map: fake.taxi = {{name, type, x, y (0..1 on fake.taxiMap)}}; fake.openTaxi() makes its buttons and fires
-- TAXIMAP_OPENED; TakeTaxiNode(i) goes to fake.acts
fake.taxiMap = 1429
function GetTaxiMapID() return fake.taxi and fake.taxiMap or nil end
C_TaxiMap = {GetAllTaxiNodes = function(map)
    local out = {}
    for i, n in ipairs(fake.taxi or {}) do
        if n[3] then out[#out + 1] = {slotIndex = i, name = n[1], position = CreateVector2D(n[3], n[4])} end
    end
    return out
end}
function TaxiNodePosition(i) local n = fake.taxi and fake.taxi[i]; if n then return n[3], n[4] end end
function TakeTaxiNode(i) fake.acts[#fake.acts + 1] = {'takeTaxi', i} end
TaxiFrame = CreateFrame('Frame', 'TaxiFrame', UIParent)
function fake.openTaxi()
    for i = 1, #(fake.taxi or {}) do
        if not _G['TaxiButton' .. i] then CreateFrame('Button', 'TaxiButton' .. i, TaxiFrame) end
    end
    fake.fire('TAXIMAP_OPENED')
end

-- on a flight: fake.onTaxi
function UnitOnTaxi() return fake.onTaxi or false end

-- the hearthstone: fake.bind (GetBindLocation), fake.itemCooldowns[id] = {start, duration}
fake.itemCooldowns = {}
function GetBindLocation() return fake.bind end
C_Container.GetItemCooldown = function(id)
    local c = fake.itemCooldowns[id]
    if c then return c[1], c[2], 1 end
    return 0, 0, 1
end
HOME = 'Home'
ERR_NEWTAXIPATH = 'New flight path discovered!'
-- the talk window's options: fake.gossipOptions = {{gossipOptionID, name, type, icon}}
fake.gossipOptions = {}
C_GossipInfo.GetOptions = function() return fake.gossipOptions end
C_GossipInfo.SelectOption = function(id) fake.acts[#fake.acts + 1] = {'selectOption', id} end
Enum.PlayerInteractionType.Binder = 20
C_PlayerInteractionManager.ConfirmationInteraction = function(k) fake.acts[#fake.acts + 1] = {'confirmInteraction', k} end
function ConfirmBinder() fake.acts[#fake.acts + 1] = {'confirmBinder'} end

-- the game's waypoint as it stands (fake.pin, 0..1)
C_Map.GetUserWaypoint = function()
    if not fake.pin then return nil end
    return {uiMapID = fake.pin.map, position = CreateVector2D(fake.pin.x, fake.pin.y)}
end

-- Shortest Path's planning: fake.spf.planFor(to) gives a route {seconds, legs = {{mode, text, seconds, from, to}}} (places
-- 0..1) or nil and a reason; fake.spf.walkCost(from, to) the yards of a walk (default: the straight line 1.5 times); both
-- answer on the next frame, as its path jobs do. opts.noPlan: an older Shortest Path without PlanRoute.
local install = fake.installSpf
function fake.installSpf(opts)
    opts = opts or {}
    local S = install(opts)
    local API = ShortestPathForever.API
    local function note(name, ...) S.calls[#S.calls + 1] = {name, ...} end
    S.arrowHidden, S.pinsHeld, S.plans = {}, {}, 0
    if not opts.noPlan then
        API.minor = 15
        function API.PlanRoute(owner, from, to, cb)
            note('PlanRoute', owner, to.map, to.x, to.y)
            if fake.combat then return nil, 'combat' end
            if fake.onTaxi then return nil, 'unavailable' end
            S.plans = S.plans + 1
            local live = true
            C_Timer.After(0, function()
                if not live then return end
                local route, why
                if S.planFor then route, why = S.planFor(to) end
                cb(route, why or (route == nil and 'unreachable' or nil))
            end)
            return function() live = false end
        end
    end
    function API.EstimateWalks(owner, from, targets, cb)
        note('EstimateWalks', owner, #targets)
        if fake.combat then return nil, 'combat' end
        local origin = from
        if from == 'player' then origin = {map = fake.pos.map, x = fake.pos.x, y = fake.pos.y} end
        local live = true
        C_Timer.After(0, function()
            if not live then return end
            local costs = {}
            for i, t in ipairs(targets) do
                if S.walkCost then costs[i] = S.walkCost(origin, t)
                else
                    local c1, a = C_Map.GetWorldPosFromMapPos(origin.map, origin)
                    local c2, b = C_Map.GetWorldPosFromMapPos(t.map, t)
                    costs[i] = (a and b and c1 == c2) and math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1.5 or false
                end
            end
            cb(costs)
        end)
        return function() live = false end
    end
    function API.NavVersion() return opts.nav or '1.50.4' end
    function API.Journey() return S.journey end
    function API.Guidance() return S.guidance end
    function API.SetArrowShown(owner, shown) note('SetArrowShown', owner, shown); S.arrowHidden[owner] = not shown or nil; return true end
    function API.SuspendMapPins(owner) note('SuspendMapPins', owner); S.pinsHeld[owner] = true; return true end
    function API.ResumeMapPins(owner) note('ResumeMapPins', owner); S.pinsHeld[owner] = nil; return true end
    return S
end
