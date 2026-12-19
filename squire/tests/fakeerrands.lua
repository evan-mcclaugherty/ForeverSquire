-- The fake game's part for Errands (squire/spec/errands.md): a map's name (C_Map.GetMapInfo). Loaded after
-- fakegame.lua (squire/tests/harness.py); it only adds to the fake.
fake.mapNames = fake.mapNames or {[1429] = 'Elwynn Forest', [1436] = 'Westfall', [1453] = 'Stormwind City',
                                  [1432] = 'Loch Modan'}
if C_Map then
    local info = C_Map.GetMapInfo                      -- fakegame's (DATA-23: fake.mapInfo's type and parent)
    C_Map.GetMapInfo = function(map)
        local i = info and info(map)
        local name = fake.mapNames[map]
        if not (i or name) then return nil end
        local out = {mapID = map, name = name}
        for k, v in pairs(i or {}) do out[k] = v end
        return out
    end
end
