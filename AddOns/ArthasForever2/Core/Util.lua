-- Util: plain Lua helpers. Nothing in Core/ calls the game: the tests load Core/ in a Lua with no
-- game at all, so a rule or the planner that reaches for the game fails its test (docs/history/REDESIGN.md, why 5).
local _, NS = ...
local U = {}
NS.U = U

-- Numbers before strings, each in its natural order: one fixed order for every table walk.
local function keyLess(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    if ta == 'number' or ta == 'string' then return a < b end
    return tostring(a) < tostring(b)
end
U.keyLess = keyLess

-- Keys all numbers or all strings (nearly every table) sort with the built-in `<`, the same order as
-- keyLess at a fraction of its cost: the plan sorts recipe books and guide tables thousands of times a
-- build, and the Lua comparator was half of it (11-17: 140-250 ms frames, "wow is getting spikey").
-- A recipe book mixes both (spell ids and a few named fields): numbers then strings, each sorted alone.
-- QUEST-21a (11-25: "Quell The Uprising" in QuestieDB, "Quell the Uprising" in the game): a quest title as compared:
-- no capitals, single spaces, none at the ends.
function U.titleKey(s)
    if type(s) ~= 'string' then return nil end
    return (s:lower():gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', ''))
end

function U.keys(t)
    local nums, strs, other = {}, {}, nil
    if t then
        for k in pairs(t) do
            local tk = type(k)
            if tk == 'number' then nums[#nums + 1] = k
            elseif tk == 'string' then strs[#strs + 1] = k
            else other = true; nums[#nums + 1] = k end
        end
    end
    if other then
        for _, k in ipairs(strs) do nums[#nums + 1] = k end
        table.sort(nums, keyLess)
        return nums
    end
    table.sort(nums)
    if #strs == 0 then return nums end
    table.sort(strs)
    if #nums == 0 then return strs end
    for _, k in ipairs(strs) do nums[#nums + 1] = k end
    return nums
end

-- pairs in a fixed order. The planner never walks a table with plain pairs: a replay must give
-- the same plan, and Lua's own table order is not fixed.
function U.spairs(t)
    local ks, i = U.keys(t), 0
    return function()
        i = i + 1
        local k = ks[i]
        if k ~= nil then return k, t[k] end
    end
end

function U.deepEqual(a, b)
    if a == b then return true end
    if type(a) ~= 'table' or type(b) ~= 'table' then return false end
    for k, v in pairs(a) do if not U.deepEqual(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function U.copy(v)
    if type(v) ~= 'table' then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = U.copy(x) end
    return out
end

-- One text for a value, keys sorted, so equal tables give equal text: plan digests and sizes.
local function ser(v, out)
    local t = type(v)
    if t == 'table' then
        out[#out + 1] = '{'
        for _, k in ipairs(U.keys(v)) do
            ser(k, out); out[#out + 1] = '='; ser(v[k], out); out[#out + 1] = ','
        end
        out[#out + 1] = '}'
    elseif t == 'string' then
        out[#out + 1] = string.format('%q', v)
    elseif t == 'number' then
        if v == math.floor(v) and v > -1e15 and v < 1e15 then out[#out + 1] = string.format('%d', v)
        else out[#out + 1] = string.format('%.17g', v) end
    else
        out[#out + 1] = tostring(v)
    end
end
function U.serialize(v)
    local out = {}
    ser(v, out)
    return table.concat(out)
end

-- A short fingerprint of a text (djb2, kept under 2^31 so Lua 5.1's doubles stay exact).
function U.hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
    return string.format('%08x', h)
end

function U.money(c)
    c = math.floor((c or 0) + 0.5)
    local neg = c < 0
    if neg then c = -c end
    local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. 'g' end
    if s > 0 then parts[#parts + 1] = s .. 's' end
    if cp > 0 or #parts == 0 then parts[#parts + 1] = cp .. 'c' end
    return (neg and '-' or '') .. table.concat(parts, ' ')
end

-- An item's key from a link or item string (Q-ITEM-04): "id:suffix" when the suffix field is set,
-- else "id:firstBonus" when it has bonuses (Forever's gear rolls), else "id".
function U.itemKey(x)
    if type(x) == 'number' then return tostring(x) end
    if type(x) ~= 'string' then return nil end
    local str = x:match('item:([%-%d:]+)')
    if not str then
        if x:match('^%d+$') or x:match('^%d+:%-?%d+$') then return x end
        return nil
    end
    local f, i = {}, 0
    for part in (str .. ':'):gmatch('([^:]*):') do i = i + 1; f[i] = tonumber(part) or 0 end
    local id = f[1]
    if not id or id == 0 then return nil end
    if (f[7] or 0) ~= 0 then return id .. ':' .. f[7] end
    if (f[13] or 0) > 0 and (f[14] or 0) ~= 0 then return id .. ':' .. f[14] end
    return tostring(id)
end

-- OTHER-11a: worked out once a key (a new string from the match each call before); emptied past 50,000 keys.
local idOf, idCount = {}, 0
-- DATA-18 (11-22, "20 item 765" on his partner's Farm tab, Silverleaf her game had never loaded: "there seems to be a lot of
-- errors with naming"): an item's name when the game has not loaded it, from the addon's own item list (Data/Items.lua,
-- VMaNGOS 1.12; read once, at the first ask); nil when the list does not have it. Never stored (Q-ITEM-02).
local dataNames
function U.dataName(item)
    local d = NS.ItemData
    if not (d and type(d.rows) == 'string') then return nil end
    if not dataNames then
        dataNames = {}
        for id, name in d.rows:gmatch('(%d+);%d+;%d+;%d+;%d+;%d+;%d+;%d+;%d+;([^\n]+)') do dataNames[tonumber(id)] = name end
    end
    local id = U.itemId(item)
    return id and dataNames[id] or nil
end
-- QUEST-22, QUEST-22c (11-27: "i keep telling you they aren't here and you keep sending me"): whether a 'notHere' mark
-- still stands: an NPC missed twice stays out until he sees it again (its nameplate clears the mark, Game/QuestNotes.lua);
-- once, for its `keep` (a day unless the mark says).
U.NOT_HERE_KEEP = 86400
function U.notHereLive(r, now)
    if type(r) ~= 'table' then return false end
    if (tonumber(r.n) or 1) >= 2 then return true end
    return ((tonumber(now) or 0) - (tonumber(r.at) or 0)) <= (tonumber(r.keep) or U.NOT_HERE_KEEP)
end

-- FIGHT-36a: an item's id by its exact name, from the same list (the first id of that name).
local dataIds
function U.idByName(name)
    if type(name) ~= 'string' or name == '' then return nil end
    if not dataIds then
        U.dataName(0)
        dataIds = {}
        for id, nm in pairs(dataNames or {}) do
            if not dataIds[nm] or id < dataIds[nm] then dataIds[nm] = id end
        end
    end
    return dataIds[name]
end
-- The name to show for an item the game has not loaded: the item list's, else "item N".
function U.itemName(item) return U.dataName(item) or ('item ' .. tostring(item)) end

function U.itemId(key)
    local tk = type(key)
    if tk ~= 'string' and tk ~= 'number' then return tonumber(tostring(key or ''):match('^(%d+)')) end
    local v = idOf[key]
    if v ~= nil then return v or nil end
    v = tonumber(tostring(key):match('^(%d+)'))
    if idCount >= 50000 then idOf, idCount = {}, 0 end
    idOf[key], idCount = v or false, idCount + 1
    return v
end

-- Q-OTHER-12: days from 1970-01-01 to a calendar date (Hinnant's days_from_civil): the game's Lua may lack os.date.
function U.civil(y, m, d)
    y = (m <= 2) and (y - 1) or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
