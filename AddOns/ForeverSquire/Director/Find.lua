-- ForeverSquire: Find (squire/spec/director.md, part 3; the blueprint's "Find and the HUD").
-- Your search. It asks every module that answers `find (words)`, keeps one result a person or place (a place met live
-- beats the same one from the data), lists the nearest first, and makes your pick your own errand: a need, urgency Now,
-- that the Director puts first and Wayfinding leads to. It owns no data but its own log of presses (UI-14a).
-- A result: {kind, name, words, place = {map, x, y (percent), name, npc}, item, from, owner, dist, follow, nowhere}.
-- Who answers what (the blueprint's table): World (places, services, people by name), Quest data (people), Item data
-- (items), Dungeon data and Dungeons (entrances), Vendor (the nearest vendor to sell junk, vendors by what they sell),
-- Training (class, weapon, pet, portal and profession trainers, and a profession's ranks), Quests (quest givers with a
-- quest for you now), Party (your partner, party members), Calendar (holidays), Cooking, First Aid and Fishing (the
-- ranks no trainer gives). A new kind becomes searchable when its module answers `find`; Find does not change.
local _, FS = ...
local F = FS.module('Find', {
    job = 'Your search: asks every module that answers find, lists the nearest, and makes your pick your own errand.',
    saved = {version = 1, limit = 40000},
    logs = {finds = 40},
})
F.MAX = 30
F.LOG_TOP = 4                -- UI-14a: the nearest few kept with each press
F.SPF_WAIT = 12              -- UI-14b: seconds Shortest Path may show no way before we say so (ours)
F.FOLLOW_MOVE = 25           -- UI-14d: yards a party member moves before the errand follows (ours)
F.FOLLOW_THERE = 10          -- UI-14d: yards that count as with them (ours)
F.FOLLOW_FOR = 1800          -- UI-14d: 30 minutes, then the errand ends
-- UI-44e: the categories' lines. Each searches its words, and a click goes to the nearest that answers. `class`: only
-- for that class; `notClass`: not for those.
F.PLACES = {
    {text = 'Mailbox', words = 'mailbox'}, {text = 'Bank', words = 'bank'}, {text = 'Auction house', words = 'auction house'},
    {text = 'Repair', words = 'repair'}, {text = 'Flight master', words = 'flight master'},
    {text = 'Innkeeper', words = 'innkeeper'}, {text = 'Stable master', words = 'stable master', class = 'HUNTER'},
    {text = 'Quest givers with a quest for you', words = 'quest givers'},
}
F.TRAINERS = {
    {text = 'Class trainer', words = 'class trainer'},
    {text = 'Profession trainer', professions = true},
    {text = 'Weapon master', words = 'weapon master'},
    {text = 'Pet trainer', words = 'pet trainer', class = 'HUNTER'},
    {text = 'Portal trainer', words = 'portal trainer', class = 'MAGE'},
}
F.VENDORS = {
    {text = 'Nearest vendor: sell junk', words = 'sell junk'},
    {text = 'Food and drink', words = 'food and drink'},
    {text = 'Ammo', words = 'ammo', class = 'HUNTER'},
    {text = 'Poison supplies', words = 'poison supplies', class = 'ROGUE'},
    {text = 'Class reagents', words = 'reagents', notClass = {WARRIOR = true, HUNTER = true, ROGUE = true}},
    {text = 'Trade supplies', words = 'trade supplies'},
    {text = 'Fishing supplies', words = 'fishing supplies'},
    {text = 'Weapons', words = 'weapons'}, {text = 'Armor', words = 'armor'}, {text = 'Bags', words = 'bags'},
}
F.PROFESSIONS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Herbalism',
                 'Mining', 'Skinning', 'Cooking', 'First Aid', 'Fishing'}

local results, lastWords = {}, ''
local follow                 -- UI-14d: {name, owner, last = place, at}
local going = false          -- his errand stands (Find:go)
local lastPick               -- {name, at, entry (its log line)}

local function say(text) FS.game.say(text) end
local function stopGoing() follow, going = nil, false; F:drop('go') end
local function className() local c = FS.ask('Characters', 'me') or {}; return c.class and tostring(c.class):upper() or nil end

-- How far: Travel's minutes; on his map by the map's own percent until Travel answers; anything elsewhere after.
local function distance(pos, place)
    if not place then return 2e9 end                    -- an item, a holiday: after every place
    local t = FS.ask('Travel', 'minutes', place)
    if t then return t end
    if not (pos and pos.x and place.map == pos.map and place.x) then return 1e9 end
    local dx, dy = place.x - pos.x, place.y - pos.y
    return math.sqrt(dx * dx + dy * dy)
end

local function keyOf(r)
    if r.place and r.place.npc then return 'npc' .. r.place.npc end
    if r.item then return 'item' .. r.item end
    return (r.kind or '') .. ':' .. (r.name or '') .. ':' .. tostring(r.place and r.place.map) .. ':' .. tostring(r.place and r.place.x)
end

local function sorted(list, all)
    local pos = FS.game.position()
    for _, r in ipairs(list) do r.dist = distance(pos, r.place) end
    table.sort(list, function(a, b)
        if a.dist ~= b.dist then return a.dist < b.dist end
        return (a.words or a.name or '') < (b.words or b.name or '')
    end)
    while not all and #list > F.MAX do table.remove(list) end
    return list
end

local function clean(words) return (tostring(words or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')) end

-- What every module that answers says of the words, one result a person or place, nearest first. Asks nothing slow:
-- Shortest Path is never asked while he looks at a list (ROUTE-06c). `all`: every result (a category's whole list), else
-- the nearest F.MAX.
function F.lookup(words, all)
    words = clean(words)
    if #words < 2 then return {} end
    local byKey, order = {}, {}
    for _, name in ipairs(FS.answering('find')) do
        for _, r in ipairs(FS.ask(name, 'find', words) or {}) do
            r.owner = r.owner or name
            local k = keyOf(r)
            local old = byKey[k]
            if not old then
                byKey[k] = r
                order[#order + 1] = k
            elseif r.from == 'met' and old.from ~= 'met' then
                byKey[k] = r
            end
        end
    end
    local out = {}
    for _, k in ipairs(order) do out[#out + 1] = byKey[k] end
    return sorted(out, all)
end

function F.search(words)
    lastWords = clean(words)
    results = F.lookup(lastWords)
    -- UI-44f, UI-28c: items found: a last line opens the big window's Browse at the words, every such item with its prices
    for _, r in ipairs(results) do
        if r.kind == 'item' then
            results[#results + 1] = {kind = 'browse', text = lastWords,
                                     words = 'Every item like "' .. lastWords .. '" with its prices: Browse \226\128\186'}
            break
        end
    end
    F:announce('results', results, lastWords)
    return results
end

------------------------------------------------------------------------------------------------------- a pick
-- UI-14a (11-20, Sparkwright in Loch Modan: "Find didn't work for class trainer who is really far away"; nothing of it was
-- in the saved file): each press is logged: what was asked, the nearest few with their yards, minutes and source, the
-- one picked, the line said; whether Shortest Path took the trip is added when it does (Trips.started). Send debug shows
-- the last of them.
local function logPress(words, list, r, line)
    local top = {}
    for i = 1, math.min(#(list or {}), F.LOG_TOP) do
        local e = list[i]
        local yd = e.place and FS.ask('Travel', 'yards', e.place)
        top[#top + 1] = string.format('%s (map %s, %s yd, %s min, %s)', tostring(e.name or e.words), tostring(e.place and e.place.map),
            yd and math.floor(yd + 0.5) or '?', e.dist and e.dist < 1e8 and string.format('%.1f', e.dist) or '?', tostring(e.from))
    end
    local entry = {at = FS.game.time(), char = FS.game.me(), words = words, n = list and #list or 0, top = table.concat(top, '; '),
                   picked = r and tostring(r.name or r.words) or nil, line = line}
    F:log('finds', entry)
    return entry
end

local function yardsText(place)
    local yd = FS.ask('Travel', 'yards', place)
    local min = FS.ask('Travel', 'minutes', place)
    if not yd then return 'on another continent or map' end
    local t = math.floor(yd + 0.5) .. ' yd'
    if min and min >= 1 then t = t .. ', ' .. math.floor(min + 0.5) .. ' min' end
    return t
end

-- His own errand to a result: "Go to X", Now, asked. A result with no place says why (UI-14: "a silent click is worse").
function F.choose(r, words, list)
    if not r then return nil end
    local name = r.place and r.place.name or r.name or r.words or '?'
    local line
    if not (r.place and r.place.map and r.place.x) then
        line = tostring(r.words or r.name) .. ': ' .. (r.nowhere or 'no place is known for it, so nothing is pointed at.')
        say(line)
        logPress(words, list, r, line)
        return line
    end
    follow = nil
    if r.follow then follow = {name = r.name, owner = r.owner, last = r.place, at = FS.game.now()} end
    F:need('go', {words = 'Go to ' .. name, why = r.why or ('You asked Find for ' .. tostring(r.words or r.name)),
                  urgency = 'now', place = r.place, asked = true, look = r.look})
    going = true
    line = name .. ': ' .. yardsText(r.place) .. '.'
    say(line)
    lastPick = {name = name, at = FS.game.now(), entry = logPress(words, list, r, line)}
    F:announce('picked', r)
    if r.follow then
        local token = follow
        F:after(F.FOLLOW_FOR, function() if follow == token then stopGoing() end end, 'follow ends')
    end
    return line
end

-- A pick on the list: an item shows who sells it; a place becomes the errand.
function F.pick(i)
    local r = results[tonumber(i)]
    if not r then return end
    if r.kind == 'browse' then F:announce('browse', r.text); return end           -- UI-28c: the big window's Browse
    if r.kind == 'item' and r.item then
        local list = {}
        for _, npc in ipairs(FS.ask('World', 'vendorsOf', r.item) or {}) do
            local n = FS.ask('World', 'npc', npc)
            if n and n.map then
                list[#list + 1] = {kind = 'vendor', name = n.name, words = n.name .. ' sells ' .. r.name, from = n.from,
                                   place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = npc}}
            end
        end
        if #list == 0 then
            say(r.name .. ': no vendor of it is known.')
            logPress(lastWords, results, r, r.name .. ': no vendor known')
            return
        end
        results = sorted(list)
        F:announce('results', results, r.name)
        return
    end
    return F.choose(r, lastWords, results)
end

-- One press for a kind: the nearest that answers the words (a tile, a category's line, a rank).
function F.go(words, none)
    local list = F.lookup(words)
    for _, r in ipairs(list) do
        if r.place and r.place.map and r.place.x then return F.choose(r, clean(words), list) end
    end
    local line = list[1] and F.choose(list[1], clean(words), list) or nil
    if line then return line end
    line = none or ('Nothing known for "' .. tostring(words) .. '" yet.')
    say(line)
    logPress(clean(words), list, nil, line)
    return line
end

-- The category lines for his class (UI-44e).
local function forClass(e, class)
    if e.class and e.class ~= class then return false end
    if e.notClass and class and e.notClass[class] then return false end
    return true
end
function F.category(which)
    local class = className()
    local src = which == 'Places' and F.PLACES or which == 'Trainers' and F.TRAINERS or which == 'Vendors' and F.VENDORS or {}
    local out = {}
    for _, e in ipairs(src) do if forClass(e, class) then out[#out + 1] = e end end
    return out
end
-- The professions to pick from: his own first, then the rest; how many are his.
function F.professions()
    local skills = FS.ask('Characters', 'skills') or {}
    local first, rest = {}, {}
    for _, p in ipairs(F.PROFESSIONS) do
        local s = skills[p]
        if type(s) == 'table' and (s.rank or 0) > 0 then first[#first + 1] = p else rest[#rest + 1] = p end
    end
    local mine = #first
    for _, p in ipairs(rest) do first[#first + 1] = p end
    return first, mine
end

-- UI-14c (11-23: "put the NUMBER you can go and train at a mimimum as another expanding window"): a profession's ranks for
-- the character playing (Training's answer): the nearest trainer of it first, then each rank.
function F.ranks(prof)
    local out = {{text = 'Nearest ' .. prof .. ' trainer', nearest = true, prof = prof}}
    for _, e in ipairs(FS.ask('Training', 'ranks', prof) or {}) do out[#out + 1] = e end
    return out
end
function F.pickRank(prof, word)
    if not word then return F.go(prof:lower() .. ' trainer', 'No ' .. prof .. ' trainer known yet.') end
    for _, e in ipairs(FS.ask('Training', 'ranks', prof) or {}) do
        if e.word == word then
            if e.learned then
                local line = word .. ' ' .. prof .. ' is learned already.'
                say(line)
                return line
            end
            if e.special then return F.go(e.special.words or (word .. ' ' .. prof)) end   -- a book or a quest (PROF-09a)
            return F.go(word:lower() .. ' ' .. prof:lower() .. ' trainer', 'No ' .. prof .. ' trainer known yet.')
        end
    end
end

-- UI-44e: what the empty search shows: the nearest vendor to sell junk, and his party.
function F.tiles()
    local vendor
    for _, r in ipairs(F.lookup('sell junk')) do if r.place then vendor = r; break end end
    return {vendor = vendor, party = F.lookup('party member')}
end

---------------------------------------------------------------------------------------- a party member, followed
-- UI-14d (11-24: "Find > Partner that takes me to the person i'm questing with"): the errand follows where they stand as
-- they move, until he is within 10 yd, picks something else, Stop, or 30 minutes pass.
local function followUp()
    if not follow then return end
    local now
    for _, r in ipairs(FS.ask(follow.owner or 'Party', 'find', tostring(follow.name):lower()) or {}) do
        if r.follow and r.name == follow.name then now = r end
    end
    if not (now and now.place and now.place.map) then return end
    local d = FS.ask('Travel', 'yards', now.place)
    if d and d <= F.FOLLOW_THERE then
        local name = follow.name
        stopGoing()
        say('With ' .. tostring(name) .. '.')
        return
    end
    local a, b = follow.last, now.place
    local ca, xa, ya = FS.game.toWorld(a.map, a.x, a.y)
    local cb, xb, yb = FS.game.toWorld(b.map, b.x, b.y)
    local moved = (ca and cb and ca == cb) and math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2) or F.FOLLOW_MOVE
    if moved >= F.FOLLOW_MOVE then
        follow.last = now.place
        F:need('go', {words = 'Go to ' .. tostring(follow.name), why = 'You asked Find for ' .. tostring(follow.name),
                      urgency = 'now', place = now.place, asked = true})
    end
end

------------------------------------------------------------------------------------------------ Shortest Path
-- UI-14b (11-20, Sparkwright: "nothing happens at all" while Shortest Path had no way 15 s on): while it is still finding
-- the way, say so; a trip of ours it has shown no way for 12 s (no legs worked out, or no stop of its own guidance) says
-- the compass points straight at it (ours always does).
F:listen('Trips.started', function(id, title)
    if id ~= 'Find:go' then return end
    local name = title or (lastPick and lastPick.name) or 'there'
    if lastPick and lastPick.entry then lastPick.entry.spf = true end
    say('Shortest Path is finding the way to ' .. tostring(name) .. '\226\128\166')
    local at = FS.game.now()
    F:after(F.SPF_WAIT, function()
        local trip = FS.ask('Trips', 'trip')
        if not (trip and trip.id == 'Find:go' and not trip.handed) then return end
        if lastPick and lastPick.at > at then return end
        if trip.mode == 'legs' then                                    -- JOURNEY-09: it only works out our legs
            if trip.legs then return end
        elseif FS.game.spfCall('CurrentStop', 'ForeverSquire') ~= nil then
            return
        end
        say('Shortest Path found no way to ' .. tostring(name) .. ' yet: the compass points straight at it.')
    end, 'no way yet')
end)

F:answer('results', function() return results, lastWords end)
F:answer('lookup', function(words, all) return F.lookup(words, all) end)
F:answer('tiles', F.tiles)
F:answer('category', F.category)
F:answer('professions', F.professions)
F:answer('ranks', F.ranks)
F:answer('following', function() return follow and follow.name or nil end)
F:answer('debug', function()
    local log = F.section and F.section.logs and F.section.logs.finds or {}
    local last = {}
    for i = math.max(1, #log - 4), #log do last[#last + 1] = log[i] end
    return {words = lastWords, results = #results, following = follow and follow.name or nil, finds = last}
end)

-- What the Find panel sends; Stop ends the errand, and so does arriving (Travel).
F:listen('Find panel.search', function(words) F.search(words) end)
F:listen('Find panel.pick', function(i) F.pick(i) end)
F:listen('Find panel.go', function(words) F.go(words) end)
F:listen('Find panel.choose', function(r, words) if type(r) == 'table' then F.choose(r, clean(words), nil) end end)
F:listen('Find panel.rank', function(prof, word) F.pickRank(prof, word) end)
F:listen('Find panel.stop', function()
    local had = going
    stopGoing()
    say(had and 'Stopped pointing there.' or "Find is pointing at nothing (the Companion's Stop holds the way).")
end)
-- UI-32: a place picked on the big window (its Vendors page, a dungeon's entrance) is his own errand, as a pick here.
F:listen('Big window.pin', function(r)
    if type(r) ~= 'table' or not (r.place and r.place.map and r.place.x) then return end
    follow = nil
    F:need('go', {words = 'Go to ' .. (r.place.name or r.name), why = r.why or ('You picked ' .. tostring(r.name)),
                  urgency = 'now', place = r.place, asked = true})
    going = true
    F:announce('picked', r)
end)
F:listen('Companion.stop', stopGoing)
F:listen('Travel.arrived', function(owner, key)
    if owner == 'Find' and key == 'go' and not follow then stopGoing() end
end)
F:listen('Travel.moved', followUp)
F:listen('Party link.heard', function(kind) if kind == 'P' then followUp() end end)
F:listen('Party link.left', function() if follow then stopGoing() end end)
