-- ForeverSquire foundation: the game adapter, leveling (squire/spec/leveling.md).
-- The game's tracked quest (QUEST-20a) and the flight map's prices (JOURNEY-13). Like Game.lua, this file touches WoW.
-- Ported from ArthasForever2's Game/Route.lua R.trackQuest and Game/Find.lua F.readTaxi.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

-- QUEST-20a: the quest the game tracks (its area and marker show), nil for none; 0 clears it.
function Game.trackedQuest()
    local id = num((call('C_SuperTrack.GetSuperTrackedQuestID')))
    if id and id > 0 then return id end
    return nil
end
function Game.trackQuest(id)
    if FS.recorder then FS.recorder.note('action', 'track quest ' .. tostring(id)) end
    call('C_SuperTrack.SetSuperTrackedQuestID', num(id) or 0)
end

-- JOURNEY-13 (Q-EVT-13a): the flight map while it is open: the point he stands at (CURRENT) and each point he can fly
-- to (REACHABLE) with its price in copper: {current = name, prices = {[name] = copper}}; nothing when it is not open.
function Game.taxiPrices()
    local n = num((call('NumTaxiNodes'))) or 0
    if n <= 0 then return nil end
    local out = {prices = {}}
    for i = 1, n do
        local name, kind = str((call('TaxiNodeName', i))), str((call('TaxiNodeGetType', i)))
        if name and name ~= '' then
            if kind == 'CURRENT' then out.current = name end
            if kind == 'REACHABLE' then out.prices[name] = num((call('TaxiNodeCost', i))) end
        end
    end
    return out
end
