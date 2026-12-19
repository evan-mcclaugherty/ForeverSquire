-- ForeverSquire service: Way in (ROUTE-25). His own marks of the way in to a cave: a right-click on a quest row, standing
-- at its mouth, keeps where he stands for that step, the account's (every character of his, now and later). A step it is
-- for leads to the entrance first: the To do's row, the arrow and beacon, the HUD. ROUTE-25a: once he has been through it
-- (at it, indoors by the game's own word, or at the step's own spot) the step's own place leads, each character's, across
-- reloads, until he is well away from the cave again.
-- ROUTE-27a (12-15, "no just start tracking where i walk"): the ways in the app learns from his recorded walks
-- (forever/walk_gates.py, through the app's FromApp data) lead the same way where no mark of his is for the step; a
-- learned one he removes stays out.
local _, FS = ...
local W = FS.module('Way in', {
    job = 'His marks of the way in to caves: a quest step inside leads to its entrance first while he is outdoors.',
    saved = {version = 1, limit = 40000},
})
W.AT = 15          -- yd: at the entrance he has been through it (ours)
W.NEAR = 40        -- yd: a step whose place is this near a marked step's is in the same place (ours)
W.LEAVE = 100      -- ROUTE-25a: yd from the entrance, past the marked step's own distance from it, that is away again
W.FAR = 400        -- yd: a mark made further than this from its step says so (a slip, ours)
W.MAX = 300        -- marks kept, the oldest dropped first

local function marks()
    local s = W:saved()
    if not s then return {} end
    s.marks = s.marks or {}
    return s.marks
end
local function norm(s) return (tostring(s or ''):lower():gsub('[^%w]', '')) end
local function world(p)
    if not (p and p.map and p.x and p.y) then return nil end
    local c, wx, wy = FS.game.toWorld(p.map, p.x, p.y)
    if not wx then return nil end
    return c, wx, wy
end
local function apart(a, b)
    local ca, ax, ay = world(a)
    local cb, bx, by = world(b)
    if not (ax and bx) or ca ~= cb then return nil end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end
local function short(s) return tostring(s or ''):match('^(.-)%-') or tostring(s or '') end

-- Whether a mark is for this step: the same quest's same step (an objective by its name), or a step whose place is within
-- W.NEAR of the marked step's (another quest's giver or spawns in the same cave).
local function isFor(m, step, place)
    if step and step.dungeon and m.dungeon == step.dungeon then return true end            -- ROUTE-25c: a dungeon's
    if step and tonumber(step.q) and tonumber(m.q) == tonumber(step.q) and m.kind == step.kind
            and (step.kind ~= 'obj' or norm(m.what) == norm(step.what)) then
        return true
    end
    local d = place and apart(place, m.to)
    return d ~= nil and d <= W.NEAR
end
-- ROUTE-27a: the ways in learned from his walks, less those he removed: {map, x, y, to, n, id, learned = true}
local function dropped()
    local s = W:saved()
    if not s then return {} end
    s.dropped = s.dropped or {}
    return s.dropped
end
local learnedMemo, learnedFrom
function W.learned()
    local list = FS.ask('Desktop link', 'data', 'waysIn')
    if type(list) ~= 'table' then return {} end
    if learnedFrom ~= list then
        learnedFrom, learnedMemo = list, {}
        for _, m in ipairs(list) do
            if type(m) == 'table' and m.map and m.x and m.y and type(m.to) == 'table' and m.id then
                learnedMemo[#learnedMemo + 1] = {map = m.map, x = m.x, y = m.y, to = m.to, n = m.n, id = m.id, learned = true}
            end
        end
    end
    local out, gone = {}, dropped()
    for _, m in ipairs(learnedMemo) do if not gone[m.id] then out[#out + 1] = m end end
    return out
end
-- His marks and the learned ways in, his first.
local function every()
    local out = {}
    for _, m in ipairs(marks()) do out[#out + 1] = m end
    for _, m in ipairs(W.learned()) do out[#out + 1] = m end
    return out
end
-- The marks for a step (step: {q, kind, what}; place: where it leads), nearest the place first; a learned way in only
-- where none of his is for it (ROUTE-27a).
function W.marksFor(step, place)
    local out = {}
    for _, m in ipairs(marks()) do
        if isFor(m, step, place) then out[#out + 1] = m end
    end
    if #out == 0 then
        for _, m in ipairs(W.learned()) do
            if isFor(m, step, place) then out[#out + 1] = m end
        end
    end
    if #out > 1 and place then
        table.sort(out, function(a, b) return (apart(place, a) or 1e9) < (apart(place, b) or 1e9) end)
    end
    return out
end
-- ROUTE-25a (12-03: "i've marked the entrance to the quest but now it just keeps telling me to go back to the entrance":
-- a cave the game does not call indoors, so a step past 12 yd in led back out): the marks this character has been
-- through, by id, kept across reloads until he is away again.
local function idOf(m)
    if not m.id then m.id = string.format('%s:%s:%s:%s', tostring(m.at or 0), tostring(m.q), tostring(m.kind), norm(m.what or m.dungeon)) end
    return m.id
end
local function passed()
    local s = W:charSaved()
    if not s then return {} end
    s.passed = s.passed or {}
    return s.passed
end
local function leaveYards(m) return W.LEAVE + (apart(m, m.to) or 0) end
-- The entrance a step leads to now, or nothing: he is outdoors and has not been through it.
function W.entrance(step, place)
    if (#marks() == 0 and #W.learned() == 0) or not place or FS.game.indoors() then return nil end
    local m = W.marksFor(step, place)[1]
    if not m or passed()[idOf(m)] then return nil end
    local d = FS.ask('Travel', 'yards', m)
    if d and d <= W.AT then return nil end
    return {map = m.map, x = m.x, y = m.y, name = 'Entrance', learned = m.learned and (tonumber(m.n) or 2) or nil}, m
end
W:answer('entrance', function(step, place) return W.entrance(step, place) end)
-- The words of a row or the HUD's line while its entrance leads.
W:answer('words', function(words) return 'Entrance: ' .. tostring(words or '') end)
W.WHY = ' · its entrance leads while you are outside, the way in you marked (ROUTE-25); inside, the quest leads'
-- e: the entrance leading (ROUTE-27a: a learned one says so)
W:answer('why', function(e)
    if type(e) == 'table' and e.learned then return string.format(W.WHY_LEARNED, e.learned) end
    return W.WHY
end)
W.WHY_DUNGEON = ' · the way in you marked leads while you are outside (ROUTE-25c); past it, the dungeon itself'
W.WHY_LEARNED = ' · its way in, learned from your own walks (%d went through it), leads while you are outside; inside, '
    .. 'the quest leads. Right-click to remove it (ROUTE-27a)'
-- ROUTE-25b (12-04, Thumpwell's Tundra MacGrann up a small passage on a mountainside: "but does that apply to the pick up of
-- quests too?"): every quest row, not only the plan's steps: the class quest's pickup, its objective and turn-in, a quest
-- the plan does not carry, one offered here. step: {q, kind ('pick'|'obj'|'turn'), what, title, who}; place: where it
-- leads. Gives {place, words, why, way}: the entrance and "Entrance: <words>" while it leads, and the row's `way` (its step
-- at its own place) for the right-click menu.
-- ROUTE-25c (12-04, Excavation Site: Wetlands: "i need to be able to mark entrance for dungeons too because the
-- waypoint you sent me was the entrance, but the entrance is far from where you get into the dungeon area"): a row that
-- leads to a dungeon's entrance takes it as step {dungeon = name}: marked the same way, kept by the dungeon's name.
function W.lead(step, place, words)
    local out = {place = place, words = words, why = ''}
    if type(step) ~= 'table' or not (tonumber(step.q) or step.dungeon) or not (place and place.map and place.x and place.y) then
        return out
    end
    out.way = {q = tonumber(step.q), kind = step.dungeon and 'dungeon' or step.kind, what = step.what,
               title = step.title or step.dungeon, who = step.who, dungeon = step.dungeon,
               map = place.map, x = place.x, y = place.y}
    local e, m = W.entrance(step, place)
    if e then
        out.place, out.words = e, 'Entrance: ' .. tostring(words or '')
        out.why = (m and m.learned) and string.format(W.WHY_LEARNED, tonumber(m.n) or 2)
            or (step.dungeon and W.WHY_DUNGEON or W.WHY)
    end
    return out
end
W:answer('lead', function(step, place, words) return W.lead(step, place, words) end)

------------------------------------------------------------------------------------------------- his marks
-- A quest step's row: {quest, kind, what, map, x, y, title, who} from the row's own `way` (ROUTE-25b), else its mode's
-- ('questOf'), or nothing. With no row given (his pick from the menu), the row is the one the menu was made for, else the
-- Director's of that owner and key.
local menuRow
local function wayOf(owner, key, row)
    if row then return row.way end
    if menuRow and menuRow.owner == owner and menuRow.key == key then return menuRow.way end
    for _, r in ipairs(FS.ask('Director', 'list') or {}) do
        if r.owner == owner and r.key == key then return r.way end
    end
    return nil
end
local function stepOf(owner, key, row)
    local w = wayOf(owner, key, row)
    if type(w) == 'table' and (tonumber(w.q) or w.dungeon) and w.map and w.x and w.y then
        return {quest = tonumber(w.q), kind = w.kind, what = w.what, title = w.title, who = w.who, dungeon = w.dungeon,
                map = w.map, x = w.x, y = w.y}
    end
    local q = owner and FS.ask(owner, 'questOf', key)
    if type(q) ~= 'table' or not (tonumber(q.quest) and q.map and q.x and q.y) then return nil end
    return q
end
local function asStep(q) return {q = q.quest, kind = q.kind, what = q.what, dungeon = q.dungeon} end
-- Where he stands, on the zone's map when the game gives a cave's own (DATA-23).
local function standing()
    local h = FS.game.position(true)
    if not h then return nil end
    if h.zmap and h.zx then return {map = h.zmap, x = h.zx, y = h.zy} end
    if h.map and h.x then return {map = h.map, x = h.x, y = h.y} end
    return nil
end
local function stepName(q)
    if q.dungeon then return tostring(q.dungeon) end                                       -- ROUTE-25c
    if q.kind == 'obj' and q.what and q.what ~= '' then return tostring(q.what) .. ' · ' .. tostring(q.title) end
    return tostring(q.title)
end

function W.mark(owner, key)
    local q = stepOf(owner, key)
    if not q then return false end
    local p = standing()
    if not p then FS.game.say('Where you stand is not known here: nothing marked.'); return false end
    local to = {map = q.map, x = q.x, y = q.y}
    local list = marks()
    for i = #list, 1, -1 do                                   -- the same step marked again: moved to here
        local m = list[i]
        if q.dungeon then
            if m.dungeon == q.dungeon then table.remove(list, i) end                       -- ROUTE-25c
        elseif tonumber(m.q) == tonumber(q.quest) and m.kind == q.kind and (q.kind ~= 'obj' or norm(m.what) == norm(q.what)) then
            table.remove(list, i)
        end
    end
    local m = {map = p.map, x = p.x, y = p.y, q = tonumber(q.quest), kind = q.kind, what = q.what, title = q.title,
               who = q.who, dungeon = q.dungeon, to = to, at = FS.game.time(), by = FS.game.me()}
    list[#list + 1] = m
    passed()[idOf(m)] = FS.game.time()                    -- ROUTE-25a: he stands at it, on his way in
    while #list > W.MAX do table.remove(list, 1) end
    local d = apart(p, to)
    FS.game.say(string.format('Entrance marked for %s%s: every character of yours is led here first while outside, then '
        .. '%s. Right-click the row again to remove it.', stepName(q),
        (d and d > W.FAR and not q.dungeon) and string.format(' (it is %d yd from the quest: a slip?)', math.floor(d + 0.5)) or '',
        q.dungeon and 'on to the dungeon' or 'inside to the quest'))
    W:announce('changed')
    return true
end
-- ROUTE-27a: the learned way in a row leads to now (its place is the entrance), else nothing
local function learnedLeading(owner, key, row)
    local place = row and row.place
    if not place then
        for _, r in ipairs(FS.ask('Director', 'list') or {}) do
            if r.owner == owner and r.key == key then place = r.place; break end
        end
    end
    if type(place) ~= 'table' or not place.map then return nil end
    for _, m in ipairs(W.learned()) do
        if tonumber(m.map) == tonumber(place.map) and math.abs((m.x or 0) - (place.x or -1)) < 0.05
                and math.abs((m.y or 0) - (place.y or -1)) < 0.05 then
            return m
        end
    end
    return nil
end
function W.remove(owner, key)
    local q = stepOf(owner, key)
    if not q then return false end
    local list, n = marks(), 0
    local gone = {}
    local ms = W.marksFor(asStep(q), {map = q.map, x = q.x, y = q.y})
    local led = learnedLeading(owner, key, menuRow and menuRow.owner == owner and menuRow.key == key and menuRow or nil)
    if led then ms[#ms + 1] = led end
    for _, m in ipairs(ms) do
        gone[m] = true
        if m.learned and not dropped()[m.id] then dropped()[m.id] = FS.game.time(); n = n + 1 end   -- ROUTE-27a: stays out
    end
    for i = #list, 1, -1 do
        if gone[list[i]] then table.remove(list, i); n = n + 1 end
    end
    if n > 0 then
        FS.game.say(string.format('Entrance removed for %s.', stepName(q)))
        W:announce('changed')
    end
    return n > 0
end

-- The Companion's right-click menu on a quest step's row (QUEST-22b's contract).
W:answer('rowMenu', function(row)
    if type(row) ~= 'table' then return nil end
    local q = stepOf(row.owner, row.key, row)
    if not q then return nil end
    menuRow = row
    local items = {{words = 'The entrance is here (where you stand)', id = 'mark'}}
    if #W.marksFor(asStep(q), {map = q.map, x = q.x, y = q.y}) > 0 or learnedLeading(row.owner, row.key, row) then
        items[#items + 1] = {words = 'Remove its entrance', id = 'remove'}
    end
    return {title = {}, items = items}
end)
W:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by ~= W.name then return end
    if choice == 'mark' then W.mark(owner, key) elseif choice == 'remove' then W.remove(owner, key) end
end)

------------------------------------------------------------------------------------------------- the watch
-- ROUTE-25a: each mark on his continent: through it when he is at it, indoors near it, or at its step's own spot; away
-- again past W.LEAVE (beyond the step's own distance from it). Indoors or out, or a mark gone through or left: the steps
-- lead again ('Way in.changed').
local lastSig
local function check()
    local list = every()                                                                  -- ROUTE-27a: learned too
    if #list == 0 then lastSig = nil; return end
    local inside = FS.game.indoors()
    local h = FS.game.position()
    local seen = passed()
    local moved = false
    if h and h.wx then
        for _, m in ipairs(list) do
            local c, wx, wy = world(m)
            if wx and c == h.continent then
                local d = math.sqrt((wx - h.wx) ^ 2 + (wy - h.wy) ^ 2)
                local id = idOf(m)
                if seen[id] then
                    if d > leaveYards(m) and not inside then seen[id] = nil; moved = true end
                else
                    local tc, tx, ty = world(m.to)
                    local atSpot = tx and tc == h.continent and math.sqrt((tx - h.wx) ^ 2 + (ty - h.wy) ^ 2) <= W.NEAR
                    if d <= W.AT or atSpot or (inside and d <= leaveYards(m)) then seen[id] = FS.game.time(); moved = true end
                end
            end
        end
    end
    local sig = tostring(inside)
    if sig ~= lastSig or moved then
        local first = lastSig == nil
        lastSig = sig
        if not first or moved then W:announce('changed') end
    end
end
W:listen('Travel.moved', check)
W:listen('ZONE_CHANGED_INDOORS', check)
W:answer('debug', function()
    local out = {count = #marks(), learned = #W.learned(), inside = FS.game.indoors(), sig = lastSig, marks = {}}
    local seen = passed()
    for i, m in ipairs(marks()) do
        if i > 20 then break end
        out.marks[#out.marks + 1] = string.format('%s %s %s @ %s %.1f,%.1f by %s%s, %s yd', tostring(m.q), tostring(m.kind),
            tostring(m.dungeon or m.what or m.who or ''), tostring(m.map), m.x or 0, m.y or 0, short(m.by),
            seen[idOf(m)] and ' (through it)' or '', tostring(FS.ask('Travel', 'yards', m) and math.floor(FS.ask('Travel', 'yards', m)) or '?'))
    end
    return out
end)
