-- Snapshot: the facts a plan read, the plan's decisions and the version, kept in the saved file so
-- the Python tests can replay his game (docs/history/FACTS.md, principle 7). Only the facts the plan read are
-- kept, so a snapshot stays small and replays exactly.
local _, NS = ...
local U = NS.U
local S = {}
NS.Snapshot = S

S.KEEP = 1                  -- UI-46: one (each is several MB of tables in memory)

local function subset(src, keys)
    local out = {}
    if not src then return out end
    if keys['*'] then
        for k, v in pairs(src) do out[k] = U.copy(v) end
    else
        for k in pairs(keys) do if src[k] ~= nil then out[k] = U.copy(src[k]) end end
    end
    return out
end

function S.capture(view, plan, reason, version)
    local store = view.store
    local facts, refs = {}, {}
    for kind, keys in pairs(view.readSet and view:readSet() or view.reads) do facts[kind] = subset(store.db.facts[kind], keys) end
    for name, keys in pairs(view.refReads) do
        local r = store.refs[name]
        if r then refs[name] = {stamp = r.stamp, data = subset(r.data, keys)} end
    end
    local d = NS.Planner.decisions(plan)
    return {v = version, reason = reason, now = view.now, char = plan.char, facts = facts, refs = refs,
        observed = U.copy(store.db.observed), decisions = d, digest = U.hash(U.serialize(d))}
end

-- Newest first; only the last few are kept.
function S.save(store, snap)
    local list = store.db.snaps
    table.insert(list, 1, snap)
    while #list > S.KEEP do table.remove(list) end
end

-- A store holding just the snapshot's facts, its clock stopped at the snapshot's time.
function S.restore(snap)
    local db = {facts = U.copy(snap.facts), observed = U.copy(snap.observed or {})}
    local store = NS.Store.new(db, function() return snap.now end)
    for name, r in pairs(snap.refs or {}) do store:addRef(name, U.copy(r.data), r.stamp) end
    return store
end

-- The plan again from the snapshot. Same digest = the planner decides as it did in the game.
function S.replay(snap, rules)
    local store = S.restore(snap)
    local plan = NS.Planner.build(store:view(snap.now), snap.char, rules)
    local d = NS.Planner.decisions(plan)
    return plan, U.hash(U.serialize(d)) == snap.digest, d
end
