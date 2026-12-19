-- Position: where he stands, read once a frame (Q-MAP-03), and whether that is a town (a dungeon,
-- raid or battleground never is: FIELD-03) (CITY-05: a
-- capital, or within 150 yd of a mailbox, bank or auction house). The 'where' fact changes only when
-- the zone, the subzone, the town or the instance does, so walking around never rebuilds the plan.
local _, NS = ...
local G, U = NS.Game, NS.U
local P = {}
NS.Pos = P

P.CAPITALS = {[1453] = 'Stormwind City', [1454] = 'Orgrimmar', [1455] = 'Ironforge', [1456] = 'Thunder Bluff',
    [1457] = 'Darnassus', [1458] = 'Undercity'}
P.TOWN_RADIUS = 150
P.BANK_REACH = 300           -- PROF-01a: a town with a bank he has used within this many yards is a city (CITY-07's reach)

local cache, cacheAt

-- {map, x, y (0-1), continent, wx, wy (world yards), zone, sub, instance}
function P.read()
    local t = G.clock()
    if cache and cacheAt == t then return cache end
    local inInst, kind = G.call('IsInInstance')
    local pos = {zone = G.call('GetRealZoneText') or G.call('GetZoneText'), sub = G.call('GetSubZoneText')}
    if inInst and kind and kind ~= 'none' then
        pos.instance = kind                                -- no map position inside (Q-MAP-01)
    else
        local map = G.call('C_Map.GetBestMapForUnit', 'player')
        local v = map and G.call('C_Map.GetPlayerMapPosition', map, 'player')
        if v then
            local x, y = v.x, v.y
            if (not x) and v.GetXY then x, y = v:GetXY() end
            pos.map, pos.x, pos.y = map, x, y
            local vec = CreateVector2D and CreateVector2D(x, y) or {x = x, y = y}
            local cont, w = G.call('C_Map.GetWorldPosFromMapPos', map, vec)
            if w then
                local wx, wy = w.x, w.y
                if (not wx) and w.GetXY then wx, wy = w:GetXY() end
                pos.continent, pos.wx, pos.wy = cont, wx, wy
            end
        end
    end
    cache, cacheAt = pos, t
    return pos
end

-- Yards between two places with world positions on the same continent, else nil.
function P.distance(a, b)
    if not (a and b and a.wx and b.wx) then return nil end
    if a.continent and b.continent and a.continent ~= b.continent then return nil end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math.sqrt(dx * dx + dy * dy)
end

-- A place record from where he stands (the NPC he talks to is within a few yards, Q-MAP-10).
function P.here()
    local p = P.read()
    return {map = p.map, x = p.x, y = p.y, continent = p.continent, wx = p.wx, wy = p.wy, zone = p.zone, sub = p.sub}
end
-- OTHER-14 (11-27, his stutter reports): the same, read only, one table a frame for what draws every frame (the spots,
-- the quest dots, the HUD): never written into nor kept (P.here is for that)
local hereFor, hereFn, hereWas
function P.hereNow()
    local p = P.read()
    if hereFor ~= p or hereFn ~= P.here then hereFor, hereFn, hereWas = p, P.here, P.here() end
    return hereWas
end

-- CITY-05 (11-18, Darkshire, its mailbox never opened by any of his characters: "we are in duskwood main town..
-- nothing relaly happened for us in duskwood"): the guide's mailboxes of his side make a town as the ones he used do
-- (guide data fills the places not visited). Their world positions are worked out once a session; a guide mailbox's
-- town is named for the subzone he first stood in there, so the name holds while he walks about.
P.guideNames = {}
-- CITY-08g (11-23, the whole-process review): the names are kept in the saved file, so a /reload while standing in
-- another subzone of that town names it the same, and its saved visit is found again (CITY-08f)
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function()
    if type(ArthasForever2DB) ~= 'table' then return end
    if type(ArthasForever2DB.guideTownNames) ~= 'table' then ArthasForever2DB.guideTownNames = {} end
    for k, v in pairs(P.guideNames) do ArthasForever2DB.guideTownNames[k] = ArthasForever2DB.guideTownNames[k] or v end
    P.guideNames = ArthasForever2DB.guideTownNames
end)
local guideBoxes, guideSide
function P.guideMailboxes(side)
    if guideBoxes and guideSide == side then return guideBoxes end
    local F = NS.Find
    if not (F and F.mailboxSpots and F.locate and F.friendly) then return {} end
    local list = {}
    for _, m in ipairs(F.mailboxSpots()) do                                  -- QUEST-05b: QuestieDB's, else the guide's
        if F.friendly(m.side, side) then
            local ok, spot = pcall(function() return F.locate({map = m.place.map, x = m.place.x, y = m.place.y}) end)
            if ok and spot and spot.wx then
                spot.guide = m.key                                             -- a stable key: its town's name is kept by it
                list[#list + 1] = spot
            end
        end
    end
    guideBoxes, guideSide = list, side
    return list
end
function P.forgetGuide() guideBoxes, guideSide = nil, nil end

-- The town he is in: a capital by map, else the nearest recorded mailbox, bank or house within reach, else the
-- guide's nearest mailbox of his side within reach.
function P.town(pos)
    pos = pos or P.read()
    if pos.instance then return nil end
    if pos.map and P.CAPITALS[pos.map] then return P.CAPITALS[pos.map], true end
    local store = NS.store
    if not store or not pos.wx then return nil end
    local best, bestD
    for _, kind in ipairs({'mailbox', 'bank', 'house'}) do
        for _, pl in ipairs(store:get('place', kind) or {}) do
            local d = P.distance(pos, pl)
            if d and d <= P.TOWN_RADIUS and (not bestD or d < bestD) then best, bestD = pl, d end
        end
    end
    if best then return best.sub ~= '' and best.sub or best.zone, false end
    local side = NS.Find and NS.Find.side and NS.Find.side() or nil
    for _, pl in ipairs(P.guideMailboxes(side)) do
        local d = P.distance(pos, pl)
        if d and d <= P.TOWN_RADIUS and (not bestD or d < bestD) then best, bestD = pl, d end
    end
    if best then
        local name = P.guideNames[best.guide]
        if not name then
            name = (pos.sub and pos.sub ~= '') and pos.sub or pos.zone or best.zone
            P.guideNames[best.guide] = name
        end
        return name, false
    end
    return nil
end

-- PROF-01a: whether a town has a bank: a capital, or a bank he has used within P.BANK_REACH yd.
function P.hasBank(pos, capital)
    if capital then return true end
    local store = NS.store
    if not (store and pos and pos.wx) then return false end
    for _, pl in ipairs(store:get('place', 'bank') or {}) do
        local d = P.distance(pos, pl)
        if d and d <= P.BANK_REACH then return true end
    end
    return false
end

function P.update()
    if not NS.store then return end
    if G.flying() then return end                      -- UI-45: the towns flown over are never entered
    local pos = P.read()
    local town, capital = P.town(pos)
    NS.store:set('where', G.charKey(), {zone = pos.zone, sub = pos.sub, map = pos.map, continent = pos.continent,
        instance = pos.instance, town = town, capital = capital or nil,
        bank = (town and P.hasBank(pos, capital)) or nil})
end

function P.register()
    for _, e in ipairs({'PLAYER_ENTERING_WORLD', 'ZONE_CHANGED', 'ZONE_CHANGED_INDOORS', 'ZONE_CHANGED_NEW_AREA'}) do
        G.on(e, function() NS.Readers.soon('where', 0.2) end)
    end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(2, function() pcall(P.update) end) end
    G.on('PLAYER_CONTROL_GAINED', function() NS.Readers.soon('where', 0.5) end)   -- UI-45: landed
end
