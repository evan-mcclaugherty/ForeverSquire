-- ForeverSquire data plug: Item data (squire/spec/data-plugs.md).
-- What an item is: the game's own answer first (the game adapter's itemInfo), else the fixed list (Data/ItemList.lua,
-- VMaNGOS 1.12: "id;quality;item level;required level;class;subclass;slot;vendor pays;flags;name" a line), else
-- QuestieDB's name. An item the client has not loaded is asked for, and announced as `Item data.loaded (id)` when it
-- arrives; only the items asked for count (Q-ITEM-02, Q-ITEM-03: a login loads hundreds unasked).
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Item data', {
    job = "What an item is: the game's own answer, else the item list, else QuestieDB's name.",
    saved = {version = 1, limit = 400000},
})
-- What ArthasForever2 learned of items that a tooltip read again would not say (open, camp, locked, refuse, bundles...),
-- carried over once, by item key.
P.def.init = function(m)
    local b = m:imported()
    if b and b.itemLearned then m:saved().learned = b.itemLearned end
end

local list
local asked = {}

local function rows()
    if list then return list end
    list = {}
    local d = type(FS.ItemData) == 'table' and FS.ItemData or nil
    for line in tostring(d and d.rows or ''):gmatch('[^\n]+') do
        local id, q, ilvl, req, cls, sub, slot, sell, flags, name = line:match('^(%d+);(%d*);(%d*);(%d*);(%d*);(%d*);(%d*);(%d*);(%d*);(.*)$')
        if id then
            list[tonumber(id)] = {name = name, quality = tonumber(q), ilvl = tonumber(ilvl), reqLevel = tonumber(req),
                                  classId = tonumber(cls), subclassId = tonumber(sub), slot = tonumber(slot),
                                  sellPrice = tonumber(sell), bound = flags == '1', from = 'list'}
        end
    end
    return list
end

-- OTHER-11ag (12-06, "weren't these supposed to be processed on their own or? like a version or file check or something
-- on game start"): Forever's client keeps no item cache on disk (its Cache/WDB holds creatures, objects and quests, no
-- items) and forgets what it loaded at a /reload, so every reload asked the server again for every item read (860 in
-- 3 s in Stormwind). The game's own answer for an item is kept between sessions, for this game build and P.KEPT_DAYS at
-- most; an item the client does not hold is read from it, nothing asked. Whenever the client answers, that is kept.
P.KEPT_DAYS, P.KEPT_MAX = 14, 4000
local FIELDS = {'name', 'quality', 'ilvl', 'reqLevel', 'stack', 'equipLoc', 'sellPrice', 'classId', 'subclassId', 'bind'}
local NUMERIC = {quality = true, ilvl = true, reqLevel = true, stack = true, sellPrice = true, classId = true,
                 subclassId = true, bind = true}
local keptStore, keptSeen, keptRead = nil, {}, {}
local function store()
    if keptStore then return keptStore end
    local s = P:saved()
    if not s then return nil end
    local build, now = FS.game.build(), FS.game.time()
    local k = s.kept
    if type(k) ~= 'table' or k.build ~= build or type(k.items) ~= 'table'
            or now - (tonumber(k.at) or 0) > P.KEPT_DAYS * 86400 then
        k = {build = build, at = now, items = {}}
        s.kept = k
    end
    keptStore = k.items
    return keptStore
end
local function keep(id, g)
    if keptSeen[id] then return end
    local items = store()
    if not items then return end
    keptSeen[id] = true
    local parts = {}
    for i, f in ipairs(FIELDS) do
        local v = g[f]
        parts[i] = v == nil and '' or (tostring(v):gsub('\t', ' '))
    end
    local line = table.concat(parts, '\t')
    if items[id] ~= line then items[id] = line; keptRead[id] = nil end
end
local function kept(id)
    local d = keptRead[id]
    if d == nil then
        local items = store()
        local line = items and items[id]
        if type(line) ~= 'string' then return nil end
        d = {}
        local i = 0
        for v in (line .. '\t'):gmatch('([^\t]*)\t') do
            i = i + 1
            local f = FIELDS[i]
            if not f then break end
            if NUMERIC[f] then d[f] = tonumber(v) else d[f] = v end
        end
        if not d.name or d.name == '' then return nil end
        keptRead[id] = d
    end
    local out = {id = id, from = 'game', kept = true}
    for k, v in pairs(d) do out[k] = v end
    return out
end
P.def.beforeSave = function(m)
    local s = m:saved()
    local k = s and s.kept
    local n = 0
    for _ in pairs(type(k) == 'table' and type(k.items) == 'table' and k.items or {}) do n = n + 1 end
    if n > P.KEPT_MAX then s.kept, keptStore, keptSeen, keptRead = nil, nil, {}, {} end
end

local function item(id)
    id = tonumber(id)
    if not id then return nil end
    if not FS.game.itemCached(id) then                    -- OTHER-11ag: the kept answer, nothing asked of the server
        local k = kept(id)
        if k then return k end
    end
    local g = FS.game.itemInfo(id)
    if g then
        g.id, g.from = id, 'game'
        keep(id, g)
        return g
    end
    if not asked[id] then
        asked[id] = true
        FS.game.requestItem(id)
    end
    local r = rows()[id]
    if r then
        local out = {id = id}
        for k, v in pairs(r) do out[k] = v end
        return out
    end
    return nil
end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['ItemList.lua'] end)
P:answer('learned', function(key)
    local s = P:saved()
    local l = s and s.learned
    local r = l and (l[tostring(key)] or l[tostring(tonumber(tostring(key):match('^(%d+)')) or '')])
    return r and r.v or nil
end)
P:answer('item', item)
-- 11-30 (his town entry, "unplayable": ~3,700 auction items loaded in 15 seconds): what is known of an item without the
-- client loading it: the game's answer when it holds the item, else the list's row; nothing asked for.
local function listed(id)
    id = tonumber(id)
    if not id then return nil end
    if FS.game.itemCached(id) then return item(id) end
    local k = kept(id)                                    -- OTHER-11ag: the game's answer from before wins over the list
    if k then return k end
    local r = rows()[id]
    if not r then return nil end
    local out = {id = id}
    for k, v in pairs(r) do out[k] = v end
    return out
end
P:answer('listed', listed)
-- OTHER-11y (12-03, "why is ironforge so bad?": his game loaded 2,160 items in 135 s after a /reload in Ironforge, a
-- thousand of them two to five times as the client let them go again, the stutters on those frames): what a reader that needs only the list's fields
-- (name, quality, levels, class, slot, sell price) asks: 'listed' (never a load), else, for an item the list lacks,
-- 'item' (loaded once, as before).
P:answer('lean', function(id) return listed(id) or item(id) end)

-- A name always: the game's, the list's, QuestieDB's, else "item <id>" (never stored as a name, Q-ITEM-02).
P:answer('name', function(id)
    local it = item(id)
    if it and it.name then return it.name end
    local q = FS.ask('Quest data', 'item', id)
    if q and q.n then return q.n end
    return tonumber(id) and ('item ' .. tonumber(id)) or nil
end)

-- An item's id by its exact name (a spell's reagent, as its tooltip names it): the list's; nothing when it lacks it.
local byName
P:answer('idByName', function(name)
    if type(name) ~= 'string' then return nil end
    if not byName then
        byName = {}
        for id, r in pairs(rows()) do
            local k = r.name and r.name:lower()
            if k and (not byName[k] or id < byName[k]) then byName[k] = id end
        end
    end
    return byName[name:lower()]
end)

-- UI-28c (Browse): the whole list by id ({name, quality, ilvl, reqLevel, classId, subclassId, slot, sellPrice, bound}),
-- read without a load; shared, so never changed by the one who asks.
P:answer('rows', function() return rows() end)

-- Find: items of the list by name (a pick shows who sells it), at most 20.
P:answer('find', function(words)
    local out = {}
    for id, r in pairs(rows()) do
        if #out >= 20 then break end
        if r.name and r.name:lower():find(words, 1, true) then
            out[#out + 1] = {kind = 'item', name = r.name, words = r.name .. ': who sells it', item = id, from = 'list'}
        end
    end
    return out
end)

-- OTHER-11af (12-06, his Stormwind reload: 566 items arrived in one second, 165 of them on one frame, and every listener
-- ran for each): what arrives is passed on P.LOADED_A_FRAME a frame, the rest in the frames after, in the order it came
P.LOADED_A_FRAME = 30
local passedAt, passedN = nil, 0
local queue, qHead, qTail, draining = {}, 1, 0, false
local function drain()
    if draining then return end
    draining = true
    P:task(function()
        local n = 0
        while qHead <= qTail and n < P.LOADED_A_FRAME do
            local id = queue[qHead]
            queue[qHead] = nil
            qHead, n = qHead + 1, n + 1
            P:announce('loaded', id)
        end
        if qHead <= qTail then return true end
        queue, qHead, qTail, draining = {}, 1, 0, false
        return nil
    end, {label = 'items loaded', combat = true})
end
P:listen('GET_ITEM_INFO_RECEIVED', function(id, ok)
    id = tonumber(id)
    if id and asked[id] then
        asked[id] = nil
        if ok ~= false then
            local t = FS.game.now()
            if passedAt ~= t then passedAt, passedN = t, 0 end
            if passedN < P.LOADED_A_FRAME and qHead > qTail then
                passedN = passedN + 1
                P:announce('loaded', id)
            else
                qTail = qTail + 1
                queue[qTail] = id
                drain()
            end
        end
    end
end)

P:answer('debug', function()
    local n, waiting = 0, 0
    for _ in pairs(rows()) do n = n + 1 end
    for _ in pairs(asked) do waiting = waiting + 1 end
    local kn = 0
    for _ in pairs(store() or {}) do kn = kn + 1 end
    return {stamp = FS.dataStamps and FS.dataStamps['ItemList.lua'], listed = n, waiting = waiting,
            queued = qTail - qHead + 1, kept = kn}
end)
