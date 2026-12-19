-- ForeverSquire foundation: Saved data (squire/spec/foundation.md).
-- Each module's saved data in its own section of ForeverSquireDB, with a version and a size limit. A section is never
-- wiped: a migration that fails keeps the old data and stops the module (Q-SV-07).
local _, FS = ...
local Saved = {}
FS.saved = Saved

Saved.SCHEMA = 1
Saved.ready = false
local db

function Saved.prepare(m)
    local spec = m.def.saved
    if not spec or not db then return end
    local want = spec.version or 1
    local s = db.modules[m.name]
    if type(s) ~= 'table' then
        s = {v = want}
        db.modules[m.name] = s
    end
    if type(s.account) ~= 'table' then s.account = {} end
    if type(s.chars) ~= 'table' then s.chars = {} end
    if type(s.logs) ~= 'table' then s.logs = {} end
    s.v = s.v or want
    m.section = s
    if s.v < want then
        if spec.migrate then
            local done = FS.guard(m, 'migrate', function() spec.migrate(s, s.v) return true end)
            if done then s.v = want end
        else
            s.v = want
        end
    elseif s.v > want then
        FS.stop(m, 'saved', 'its saved data is version ' .. s.v .. '; this build knows ' .. want)
    end
end

-- OTHER-15 (11-28, his first session): while the game gave no realm, everything was filed under the fallback realm
-- ("Corwin Ashgrove-Forever") beside the same character under its real one, so To do had him mail to himself. Such
-- records fold into the real character (one realm for that name only): a record's own fields win over the older one's
-- (they are the newer), and every string naming the fallback key (Crafting Mode's crafter, a request's id) names the
-- real one. Nothing is walked when no such key is there. Returns how many keys and strings changed.
function Saved.fixRealms(t)
    local fallback = FS.game and FS.game.FALLBACK_REALM or 'Forever'
    local real, bad = {}, {}
    for _, mod in pairs(type(t) == 'table' and type(t.modules) == 'table' and t.modules or {}) do
        for key in pairs(type(mod) == 'table' and type(mod.chars) == 'table' and mod.chars or {}) do
            local n, r = tostring(key):match('^(.-)%-([^#|]+)$')
            if n and r == fallback then bad[n] = true
            elseif n and r ~= '' then
                if real[n] == nil then real[n] = key elseif real[n] ~= key then real[n] = false end
            end
        end
    end
    local map = {}
    for n in pairs(bad) do if real[n] then map[n .. '-' .. fallback] = real[n] end end
    if next(map) == nil then return 0 end
    local tag = '-' .. fallback
    local function mapped(s)
        if not s:find(tag, 1, true) then return nil end
        if map[s] then return map[s] end
        local base, rest = s:match('^(.-%-' .. fallback .. ')([#|].*)$')
        return base and map[base] and (map[base] .. rest) or nil
    end
    local seen, changed = {}, 0
    local function walk(tbl)
        if seen[tbl] then return end
        seen[tbl] = true
        local renames = {}
        for k, v in pairs(tbl) do
            if type(v) == 'string' then
                local to = mapped(v)
                if to then tbl[k] = to; changed = changed + 1 end
            elseif type(v) == 'table' then
                walk(v)
            end
            if type(k) == 'string' and mapped(k) then renames[#renames + 1] = k end
        end
        for _, k in ipairs(renames) do
            local v, to = tbl[k], mapped(k)
            tbl[k] = nil
            local old = tbl[to]
            if type(old) == 'table' and type(v) == 'table' then
                for f, x in pairs(v) do old[f] = x end
            else
                tbl[to] = v
            end
            changed = changed + 1
        end
    end
    walk(t)
    return changed
end

-- Boot hands in ForeverSquireDB as the game loaded it (nil the first time); the table to keep is returned.
function Saved.load(t)
    db = type(t) == 'table' and t or {}
    db.schema = db.schema or Saved.SCHEMA
    if type(db.modules) ~= 'table' then db.modules = {} end
    db.realmsFixed = (db.realmsFixed or 0) + Saved.fixRealms(db)
    Saved.ready = true
    for m in FS.each() do Saved.prepare(m) end
    -- ArthasForever2's data, carried over once (Data/Import.lua, written by the app): kept by owner until each
    -- module takes its share. A later import is not taken over an earlier one.
    local imp = FS.imported
    if type(imp) == 'table' and type(imp.buckets) == 'table' and db.importStamp == nil then
        db.imported = imp.buckets
        db.importStamp = imp.stamp or 0
        db.importFrom = imp.from
        db.importedAt = FS.game.time()
    end
    FS.imported = nil
    return db
end

-- A module's share of ArthasForever2's data, once: taken, it leaves the import.
function Saved.takeImported(m)
    local bucket = db and type(db.imported) == 'table' and db.imported[m.name]
    if not bucket then return nil end
    db.imported[m.name] = nil
    db.importTaken = db.importTaken or {}
    db.importTaken[m.name] = FS.game.time()
    return bucket
end

function Saved.importWaiting()
    local out = {}
    if db and type(db.imported) == 'table' then
        for name, bucket in pairs(db.imported) do out[#out + 1] = {name = name, bytes = Saved.sizeOf(bucket)} end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function Saved.db() return db end

function Saved.account(m)
    return m.section and m.section.account or nil
end

function Saved.char(m)
    local s = m.section
    if not s then return nil end
    local me = FS.game.me()
    local c = s.chars[me]
    if not c then
        c = {}
        s.chars[me] = c
    end
    return c
end

-- A capped log, newest kept; its cap is declared in the module's def.logs.
function Saved.log(m, name, entry)
    local s = m.section
    if not s then return end
    local cap = m.def.logs and m.def.logs[name]
    assert(cap, m.name .. ' has no cap for its log ' .. tostring(name))
    local l = s.logs[name]
    if not l then
        l = {}
        s.logs[name] = l
    end
    l[#l + 1] = entry
    if #l > cap + math.ceil(cap / 5) then
        local keep = {}
        for i = #l - cap + 1, #l do keep[#keep + 1] = l[i] end
        s.logs[name] = keep
    end
end

-- About the bytes a value takes in the saved file.
function Saved.sizeOf(v)
    local seen = {}
    local function size(x)
        local t = type(x)
        if t == 'string' then return #x + 3 end
        if t == 'number' then return 8 end
        if t == 'boolean' then return 5 end
        if t ~= 'table' then return 4 end
        if seen[x] then return 0 end
        seen[x] = true
        local n = 4
        for k, y in pairs(x) do n = n + size(k) + size(y) + 4 end
        return n
    end
    return size(v)
end

function Saved.sizes()
    local out = {}
    for m in FS.each() do
        if m.section then
            out[#out + 1] = {name = m.name, bytes = Saved.sizeOf(m.section), limit = m.def.saved.limit}
        end
    end
    return out
end

function Saved.overLimit()
    local out = {}
    for _, s in ipairs(Saved.sizes()) do
        if s.limit and s.bytes > s.limit then out[#out + 1] = s end
    end
    return out
end
