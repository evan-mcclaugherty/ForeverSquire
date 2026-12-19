-- Import: the old addon's data into the store, once (DATA-01; docs/history/FACTS.md, "Carried over from the old
-- addon"). import_old.py writes Data/Import.lua (NS.ImportData) from the old saved files; here, at the
-- first load that has it, every fact the store does not hold yet is seeded with src = 'import' and its
-- old time, so the store's source order lets each live read replace it as it comes (the bank keeps its
-- old time until the next visit). db.imported marks it done: a new import file (another stamp) only
-- fills what is still missing, and never replaces a fact.
-- The import's reference data (the prices the desktop's feed lacks, the ledger's per-item sums, the
-- open flip basis) is added to the store's references at every load, after the feed.
local _, NS = ...
local G, U = NS.Game, NS.U
local I = {}
NS.Import = I

-- Kinds whose value is a list gathered from many reads: the import's entries join the store's.
local function union(cur, add)
    local seen, out = {}, U.copy(cur)
    for _, v in ipairs(cur) do seen[v] = true end
    for _, v in ipairs(add) do if not seen[v] then out[#out + 1] = v; seen[v] = true end end
    table.sort(out, U.keyLess)
    return out
end
-- Places: one record per spot; an imported one within 25 yd of one the store holds is the same spot
-- (Q-MAP-10, as Readers.place keeps them).
local function samePlace(a, b)
    if a.npc or b.npc then return a.npc == b.npc end
    if not (a.wx and b.wx) or (a.continent ~= b.continent) then return false end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return dx * dx + dy * dy < 25 * 25
end
local function mergePlaces(cur, add)
    local out = U.copy(cur)
    for _, p in ipairs(add) do
        local dup = false
        for _, q in ipairs(cur) do if samePlace(p, q) then dup = true; break end end
        if not dup then out[#out + 1] = U.copy(p) end
    end
    return out
end
I.MERGE = {sells = union, vendorsIn = union, place = mergePlaces}

-- Seed the store from the import. Returns the counts seeded, or nil when there is nothing to do.
function I.seed(store, data)
    data = data or NS.ImportData
    if not store or type(data) ~= 'table' or type(data.facts) ~= 'table' then return nil end
    local db = store.db
    if db.imported and db.imported.stamp == data.generated then return nil end   -- runs once
    local counts, skipped = {}, {}
    for _, kind in ipairs(U.keys(data.facts)) do
        if NS.Store.KINDS[kind] then
            local merge, n = I.MERGE[kind], 0
            for key, rec in U.spairs(data.facts[kind]) do
                local cur, r = store:get(kind, key)
                if cur == nil then
                    if store:set(kind, key, U.copy(rec.v), rec.src or 'import', rec.at) then n = n + 1 end
                elseif merge and type(cur) == 'table' and type(rec.v) == 'table' then
                    if store:set(kind, key, merge(cur, rec.v), r.src, r.at) then n = n + 1 end
                end
            end
            counts[kind] = n
        else
            skipped[#skipped + 1] = kind               -- a kind this build does not know: left out
        end
    end
    -- Logs (the farm records): only into an empty log, oldest first, so the newest stay under the cap.
    for _, name in ipairs(U.keys(data.logs or {})) do
        if NS.Store.LOGS[name] and #store:log(name) == 0 then
            local list = U.copy(data.logs[name])
            table.sort(list, function(a, b) return (a.at or 0) < (b.at or 0) end)
            for _, e in ipairs(list) do store:append(name, e) end
            counts['log:' .. name] = #list
        end
    end
    db.imported = {stamp = data.generated, at = store:now(), from = U.copy(data.from), counts = counts,
        skipped = #skipped > 0 and skipped or nil}
    return counts
end

-- The import's references: its prices fill what the feed lacks (docs/history/FACTS.md); the ledger's per-item sums,
-- the open flip basis, roll names and disenchants seen are their own tables for later steps' rules.
function I.refs(store, data)
    data = data or NS.ImportData
    local refs = type(data) == 'table' and data.refs
    if not store or type(refs) ~= 'table' then return end
    local stamp = 'import:' .. tostring(data.generated)
    local market = G.market()
    local mine = refs.prices and refs.prices[market]
    if mine then
        local cur = store.refs.prices
        local merged, added = {}, 0
        for k, v in pairs(cur and cur.data or {}) do merged[k] = v end       -- the feed's own table stays as it is
        for k, v in pairs(mine) do
            if merged[k] == nil then merged[k] = v; added = added + 1 end
        end
        store:addRef('prices', merged, cur and cur.stamp or stamp)
        I.pricesAdded = added
        -- OTHER-11b (11-22: "why is our addon in game memory 250MB?"): of the old addon's price list (every market, 5 MB
        -- held all session) only what fills the feed's gaps stays, for the next reference load
        local kept = {}
        for k, v in pairs(mine) do if not (cur and cur.data and cur.data[k] ~= nil) then kept[k] = v end end
        refs.prices = {[market] = kept}
    end
    for _, name in ipairs({'ledger', 'basis', 'rollNames', 'deSeen'}) do
        if refs[name] then store:addRef('import.' .. name, refs[name], stamp) end
    end
end

-- At the load: seed once, then wrap the reference loading so the import's prices follow the feed's
-- (Boot loads the references at PLAYER_LOGIN through NS.loadRefs).
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(store)
    local ok, counts = pcall(I.seed, store)
    if not ok then
        G.say('the old addon\'s data could not be carried over: ' .. tostring(counts))
    elseif counts then
        local n = 0
        for _, c in pairs(counts) do n = n + c end
        G.say(string.format('carried over the old addon\'s data: %d records (/af import says what)', n))
    end
    -- The seeds are in the store now (or were already): only the references stay in memory.
    if type(NS.ImportData) == 'table' then NS.ImportData.facts, NS.ImportData.logs = nil, nil end
    -- OTHER-11b: the old recipe book nothing reads (2 MB)
    if type(NS.ImportData) == 'table' and type(NS.ImportData.refs) == 'table' then NS.ImportData.refs.recipeBook = nil end
    local load = NS.loadRefs
    if load and not I.wrapped then
        I.wrapped = true
        NS.loadRefs = function(s)
            load(s)
            local okR, err = pcall(I.refs, s)
            if not okR then G.say('the old prices could not be read: ' .. tostring(err)) end
        end
    end
end)

-- /af import: what was carried over, and when.
NS.commands = NS.commands or {}
NS.commands.import = function()
    local imp = NS.store and NS.store.db.imported
    if not imp then
        G.say(NS.ImportData and 'the old addon\'s data is waiting for the next load' or 'nothing carried over: no Import.lua (run import_old.py)')
        return
    end
    G.say(string.format('carried over from the old addon %s (%s):', date and date('%Y-%m-%d %H:%M', imp.at) or tostring(imp.at),
        imp.from and imp.from.core and ('version ' .. imp.from.core) or 'old version unknown'))
    local parts = {}
    for _, k in ipairs(U.keys(imp.counts or {})) do parts[#parts + 1] = k .. ' ' .. imp.counts[k] end
    print('  ' .. table.concat(parts, ', '))
    if I.pricesAdded then print(string.format('  %d old prices fill what the feed lacks', I.pricesAdded)) end
end
