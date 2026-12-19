-- The fake game, leveling's part (squire/spec/leveling.md): the tracked quest (QUEST-20a) and the flight map's prices
-- (JOURNEY-13). Loaded after fakegame.lua and the fakes before it by name; it adds and never edits theirs.
C_SuperTrack.SetSuperTrackedQuestID = function(id)
    fake.trackedQuest = (id ~= 0) and id or nil
    fake.tracks = fake.tracks or {}
    table.insert(fake.tracks, id)
end
C_SuperTrack.GetSuperTrackedQuestID = function() return fake.trackedQuest or 0 end
-- fake.taxi rows: {name, type, copper}
function TaxiNodeCost(i) return fake.taxi and fake.taxi[i] and fake.taxi[i][3] or 0 end
