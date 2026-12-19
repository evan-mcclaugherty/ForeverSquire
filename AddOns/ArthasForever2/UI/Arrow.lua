-- Arrow: the companion's own arrow and the map pin; never TomTom (UI-22). It points at the picked row's
-- place (UI-23), keeps pointing until 6 yd and then says "Here" (UI-24); a pin he made by hand leads
-- until he arrives, picks a row, or 30 min pass (UI-25); a row with no place shows a pin only while it
-- is fresh (UI-26); the text gives yards and minutes, "Across the sea", and names the place on a long
-- trip, green ahead, gold to the side, red behind (UI-27).
local _, NS = ...
local G = NS.Game
local A = {}
NS.Arrow = A

A.HERE = 6                  -- yards: "Here" (UI-24)
A.YARDS_PER_SEC = 7         -- running speed for the minutes (ours, adjustable)
A.FAR_MINUTES = 10          -- a long trip names the place (CITY-19, ours)
A.MANUAL_SECONDS = 30 * 60  -- a hand pin leads this long (UI-25, ours)
A.FRESH_SECONDS = 5 * 60    -- a place-less row shows a pin this long (UI-26, ours)
A.EVERY = 0.1               -- seconds between two looks at the arrow
A.SIZE = 34

local GREEN, GOLD, RED = {0.25, 0.82, 0.42}, {1, 0.82, 0}, {1, 0.35, 0.29}
local WHITE, SOFT = {1, 1, 1}, {0.80, 0.83, 0.88}

-- The state: the pin (a hand pin or the last one set), the row the arrow follows, the drawn signature.
local S = {pin = nil, row = nil, since = 0}
A.state = S
-- UI-47 (11-23, the whole-process review): the pin, our waypoint and the guide's it replaced are kept over a /reload
-- (Game/Boot.lua's keepers): our town waypoint is still known as ours, the guide's is still given back, his hand pin
-- leads its full time
NS.keepers = NS.keepers or {}
NS.keepers[#NS.keepers + 1] = {key = 'arrow',
    save = function() return {pin = S.pin, wp = S.wp, wpTag = S.wpTag, wpTagDoable = S.wpTagDoable, theirs = S.theirs,
        theirsQuest = S.theirsQuest, quiet = S.quiet} end,
    load = function(t)
        for _, k in ipairs({'pin', 'wp', 'wpTag', 'wpTagDoable', 'theirs', 'theirsQuest', 'quiet'}) do
            if S[k] == nil then S[k] = t[k] end
        end
        S.dirty = true
    end}

---------------------------------------------------------------------------------------------------
-- The arithmetic (pure: the tests run it without a game).

-- From where he stands, facing the way he faces, to a place: yards, minutes, and how far round it is
-- from straight ahead (radians, left positive). nil without a position (an instance, Q-MAP-01);
-- {far = true} on another continent.
-- Q-MAP-05: world x is north and world y is west (GetWorldPosFromMapPos, as HereBeDragons reads it);
-- GetPlayerFacing is 0 for north and a quarter turn left is west: bearing = atan2(dWest, dNorth) - facing.
function A.aim(here, dest, facing)
    if not (here and here.wx and here.wy and dest and dest.wx and dest.wy) then return nil end
    if here.continent and dest.continent and here.continent ~= dest.continent then return {far = true} end
    local dn, dw = dest.wx - here.wx, dest.wy - here.wy
    local yards = math.sqrt(dn * dn + dw * dw)
    local out = {yards = yards, minutes = yards / A.YARDS_PER_SEC / 60}
    if type(facing) == 'number' then
        local rel = math.atan2(dw, dn) - facing
        rel = (rel + math.pi) % (2 * math.pi) - math.pi
        if rel <= -math.pi then rel = rel + 2 * math.pi end        -- (-pi, pi]
        out.rel = rel
    end
    return out
end

-- Green straight ahead, gold to the side, red behind (UI-27).
function A.color(rel)
    local off = math.abs(rel or 0)
    if off <= math.rad(30) then return GREEN end
    if off <= math.rad(100) then return GOLD end
    return RED
end

local function minutesText(m)
    if m < 1 then return 'under a minute' end
    return 'about ' .. math.floor(m + 0.5) .. ' min'
end

-- Where a far place is: its zone and map coordinates (CITY-19).
local function whereText(dest)
    local zone = dest.zone
    if not zone then return nil end
    if dest.x and dest.y then return string.format('%s (%.0f, %.0f)', zone, dest.x * 100, dest.y * 100) end
    return zone
end

-- The two lines under the arrow: what it points at, and how far (UI-24, UI-27).
function A.text(dest, aim)
    local title = (dest and dest.title) or 'The pinned spot'
    if not aim then return title, 'No position here' end
    if aim.far then
        local w = whereText(dest)
        -- ROUTE-06: Shortest Path Forever's real time across the sea, when it has answered
        if aim.minutes then return title, (w or 'Across the sea') .. ', ' .. minutesText(aim.minutes) end
        return title, 'Across the sea' .. (w and (': ' .. w) or '')
    end
    if aim.yards < A.HERE then return title, 'Here' end
    local m = aim.minutes or 0
    if m > A.FAR_MINUTES then
        local w = whereText(dest)
        if w then return title, w .. ', ' .. minutesText(m) end
    end
    return title, math.floor(aim.yards + 0.5) .. ' yd, ' .. minutesText(m)
end

---------------------------------------------------------------------------------------------------
-- Pins.

-- A place record with world coordinates (a guide place has map coordinates only, Q-MAP-04).
function A.locate(p)
    if not p or p.wx or not (p.map and p.x and p.y) then return p end
    local vec = CreateVector2D and CreateVector2D(p.x, p.y) or {x = p.x, y = p.y}
    local cont, w = G.call('C_Map.GetWorldPosFromMapPos', p.map, vec)
    if type(w) ~= 'table' then return p end
    local wx, wy = w.x, w.y
    if (not wx) and w.GetXY then wx, wy = w:GetXY() end
    local out = {}
    for k, v in pairs(p) do out[k] = v end
    out.continent, out.wx, out.wy = cont, wx, wy
    return out
end


-- The game's map pin (Q-MAP-08): the user waypoint, supertracked. Never TomTom (UI-22). ROUTE-13 (11-18: "i want
-- waypoints set for every destination we set"): with Waypoint UI its marker is named for the place and what is done
-- there ("Marda Weller · Sell junk (3), Repair"). quiet: no sound. tag: his click's town stop, so it comes off once that
-- place is done (ROUTE-03a). The guide's waypoint it replaces is remembered, to give back.
-- ROUTE-13b (11-25: "if its an npc just put the name, then a new line, and simple reason ... we don't need coordinates
-- on them"): Waypoint UI's bubble: the place's name alone, then one short reason on its own line. info: a reason, or
-- a list of them (the first is said, "(+2 more)" for the rest). The name is never said twice, no zone, no coordinates.
A.BUBBLE_MAX = 40            -- characters a line (ours)
local DOT = ' \194\183 '       -- " · "
local function trim(s) return (tostring(s or ''):gsub('^%s+', ''):gsub('%s+$', '')) end
local function noCoords(s)
    s = tostring(s or '')
    s = s:gsub('%s*%([^()]-%d+%.?%d*%s*,%s*%d+%.?%d*%)', '')          -- "(76.0, 11.0)", "(Dun Morogh 42, 50)"
    s = s:gsub('%s+%d+%.%d+%s*,%s*%d+%.%d+', '')                      -- "Library 76.0, 11.0"
    return trim(s)
end
local function parts(s)
    local out, i = {}, 1
    while true do
        local a, b = s:find(DOT, i, true)
        if not a then out[#out + 1] = trim(s:sub(i)); break end
        out[#out + 1] = trim(s:sub(i, a - 1))
        i = b + 1
    end
    return out
end
local function cut(s, max)
    if #s <= max then return s end
    local t = s:sub(1, math.max(1, max - 3))
    local w = t:match('^(.*%S)%s+%S*$')
    if w and #w >= max / 2 then t = w end
    t = t:gsub('[\192-\255][\128-\191]*$', '')                         -- never half a letter
    return trim(t) .. '...'
end
-- the name taken out of a reason, with the word that led to it ("Turn in 5 books to Garion Wendell")
local LEAD = {at = true, to = true, from = true, with = true}
local function without(r, name)
    if name == '' then return r end
    local i = r:lower():find(name:lower(), 1, true)
    if not i then return r end
    local before, rest = trim(r:sub(1, i - 1)), trim(r:sub(i + #name))
    local head, word = before:match('^(.-)%s*(%a+)$')
    if word and LEAD[word:lower()] then before = head end
    return trim(before .. ((before ~= '' and rest ~= '') and ' ' or '') .. rest)
end
function A.bubbleText(title, info)
    local name = parts(noCoords(title))[1] or ''
    local list = type(info) == 'table' and info or ((info ~= nil and info ~= '') and {info} or {})
    local reasons, seen = {}, {}
    for _, l in ipairs(list) do
        for _, seg in ipairs(parts(noCoords(l))) do
            if seg ~= '' and seg:lower() ~= name:lower() then
                local r = without(seg, name)
                if r ~= '' and not seen[r:lower()] then seen[r:lower()] = true; reasons[#reasons + 1] = r end
                break                                                        -- its first part: no reward, no zone
            end
        end
    end
    if name == '' then name = table.remove(reasons, 1) or '' end
    name = cut(name, A.BUBBLE_MAX)
    if #reasons == 0 then return name end
    local more = #reasons > 1 and (' (+' .. (#reasons - 1) .. ' more)') or ''
    return name .. '\n' .. cut(reasons[1], A.BUBBLE_MAX - #more) .. more
end

function A.mapPin(place, title, info, quiet, tag)
    if not (place and place.map and place.x and place.y) then return false end
    if C_Map and C_Map.CanSetUserWaypointOnMap and not G.call('C_Map.CanSetUserWaypointOnMap', place.map) then return false end
    if not (S.wp and A.pinIsOurs()) then S.theirs, S.theirsQuest = A.currentPin(), A.trackedQuest() end
    S.wpTag, S.wpTagDoable = tag, nil
    -- ROUTE-20a (11-25: "replace and remove"): the game's own waypoint, which our beacon draws (UI/Beacon.lua); its
    -- words are the beacon's (ROUTE-13b)
    S.wp = {map = place.map, x = place.x, y = place.y, name = title and A.bubbleText(title, info) or nil}
    G.trace('C_Map.SetUserWaypoint', S.wp.name)                                              -- OTHER-14l
    A.setNative(place)
    return true
end
-- The game's waypoint on a place, super-tracked (what the beacon and the game's own marker show).
function A.setNative(place)
    local point
    if UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local ok, p = pcall(UiMapPoint.CreateFromCoordinates, place.map, place.x, place.y)
        if ok then point = p end
    end
    if not point then
        point = {uiMapID = place.map, position = CreateVector2D and CreateVector2D(place.x, place.y) or {x = place.x, y = place.y}}
    end
    G.call('C_Map.SetUserWaypoint', point)
    G.call('C_SuperTrack.SetSuperTrackedUserWaypoint', true)
    return true
end
-- ROUTE-20b: our waypoint moved on to a turn of the walking path to its place (its words and its stop kept); key: the
-- place it leads to.
function A.movePin(place, key)
    local wp = S.wp
    if not (wp and place and place.map and place.x and place.y) then return false end
    if wp.map == place.map and math.abs((wp.x or 0) - place.x) < 0.0005 and math.abs((wp.y or 0) - place.y) < 0.0005 then
        return false
    end
    wp.map, wp.x, wp.y, wp.dest = place.map, place.x, place.y, key
    A.setNative(place)
    return true
end

-- ROUTE-20f, ROUTE-20g: whether a row leads to an NPC (one the over-head discs mark: a stop at an NPC, the bank's or the
-- house's, a quest's giver), not to a place with nobody there.
function A.npcRow(row)
    if not row then return false end
    local stop = tostring(row.stop or '')
    if stop:match('^%a+:%d+') or stop == 'bank' or stop == 'house' or stop:match('^bank#') then return true end
    for _, s in ipairs(row.steps or {}) do if tonumber(s.giverNpc) then return true end end
    return tonumber(row.giverNpc) ~= nil
end

-- ROUTE-13: whether the game's waypoint is still ours (another addon may have set its own since). Unknown (no way to
-- read it) counts as ours: never a fight over nothing.
function A.pinIsOurs()
    local wp = S.wp
    if not wp then return false end
    local cur = G.call('C_Map.GetUserWaypoint')
    if cur == nil then
        if C_Map and C_Map.GetUserWaypoint then return false end            -- it was cleared
        return true
    end
    local pos = cur.position
    local x, y = pos and pos.x, pos and pos.y
    if (not x) and pos and pos.GetXY then x, y = pos:GetXY() end
    if not x then return false end
    if cur.uiMapID ~= wp.map then
        -- the game may keep it on another map of the same place: the same spot in world yards
        local a, b = A.locate({map = cur.uiMapID, x = x, y = y}), A.locate({map = wp.map, x = wp.x, y = wp.y})
        local d = NS.Pos and NS.Pos.distance(a, b)
        if not (d and d <= 3) then return false end
    elseif math.abs(x - wp.x) > 0.001 or math.abs(y - wp.y) > 0.001 then
        return false
    end
    local tracked = G.call('C_SuperTrack.IsSuperTrackingUserWaypoint')
    return tracked ~= false
end

-- The game's waypoint now, {map, x, y}, or nil (none, or no way to read it).
function A.currentPin()
    local cur = G.call('C_Map.GetUserWaypoint')
    local pos = type(cur) == 'table' and cur.position
    if not (pos and cur.uiMapID) then return nil end
    local x, y = pos.x, pos.y
    if (not x) and pos.GetXY then x, y = pos:GetXY() end
    if not (x and y) then return nil end
    return {map = cur.uiMapID, x = x, y = y}
end

-- ROUTE-03c (11-19: RestedXP super-tracks its step's quest, and ours took that over until its next step: "yes" to
-- giving it back): the quest the game tracked when ours went on (not its waypoint), else nil.
function A.trackedQuest()
    if G.call('C_SuperTrack.IsSuperTrackingUserWaypoint') then return nil end
    local id = tonumber((G.call('C_SuperTrack.GetSuperTrackedQuestID')))     -- 11-19: no answer is nil, not an error
    return id and id > 0 and id or nil
end
-- That quest tracked again, while it is still in his log.
function A.giveQuestBack(id)
    if not id then return false end
    local idx = G.call('C_QuestLog.GetLogIndexForQuestID', id)
    if idx == nil and C_QuestLog and C_QuestLog.GetLogIndexForQuestID then return false end
    if not (C_SuperTrack and C_SuperTrack.SetSuperTrackedQuestID) then return false end
    G.trace('C_SuperTrack.SetSuperTrackedQuestID', id)                                    -- OTHER-14l
    return pcall(C_SuperTrack.SetSuperTrackedQuestID, id) and true or false
end

-- ROUTE-13: our waypoint taken off when ours stops leading: only while it is still ours. theirs: the guide's waypoint
-- ours replaced, given back as the guide set it (ROUTE-03a: RestedXP sets its own only when its step moves on), and
-- the quest it tracked (ROUTE-03c).
function A.clearPin(theirs)
    if not S.wp then return false end
    theirs = theirs or S.theirs
    local quest = S.theirsQuest
    S.theirs, S.theirsQuest, S.wpTag, S.wpTagDoable = nil, nil, nil, nil
    local ours = A.pinIsOurs()
    S.wp = nil
    if not ours then return false end
    G.trace('C_Map.ClearUserWaypoint')                                                    -- OTHER-14l
    G.call('C_Map.ClearUserWaypoint')
    if theirs and theirs.map and theirs.x and theirs.y then
        local point
        if UiMapPoint and UiMapPoint.CreateFromCoordinates then
            local ok, p = pcall(UiMapPoint.CreateFromCoordinates, theirs.map, theirs.x, theirs.y)
            if ok then point = p end
        end
        point = point or {uiMapID = theirs.map, position = CreateVector2D and CreateVector2D(theirs.x, theirs.y) or {x = theirs.x, y = theirs.y}}
        G.call('C_Map.SetUserWaypoint', point)
        G.call('C_SuperTrack.SetSuperTrackedUserWaypoint', true)
    end
    -- ROUTE-03c (11-26: the game's quest marker "floats or just slides"): the quest it tracked is not tracked again
    return true
end

-- Pin a place. manual: his own pin (an alt-click), which leads the arrow (UI-25). npc: the NPC it leads to, whose head
-- gets the number (ROUTE-14a).
function A.pin(place, title, manual, npc)
    place = A.locate(place)
    if not place then return false end
    if NS.Route and NS.Route.release then NS.Route.release() end                                   -- ROUTE-21: his pick
    local p = {}
    for k, v in pairs(place) do p[k] = v end
    p.title = title or p.title
    p.manual = manual and true or nil
    p.npc = tonumber(npc) or tonumber(p.npc)
    p.at = G.now()
    S.pin = p
    S.dirty = true
    A.mapPin(p, p.title)
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return true
end

-- A row picked: his own pin has done its work (UI-25).
function A.dropManual()
    if S.pin then S.pin.manual = nil end
end

-- UI-39: a right-click on the arrow, or Find's "Stop pointing", clears a pin at once (the player, 11-16: "how do
-- i clear it? it was just stuck on showing me where repair was").
function A.unpin()
    local had = S.pin ~= nil
    -- ROUTE-05: a right-click on our arrow ends Shortest Path's trip of ours too; in town our waypoint comes off until
    -- the arrow's next place (ROUTE-13). ROUTE-21 (11-25: "i've tried right clicking it, i've tried Find > Stop
    -- Pointing... nothing works"): it holds, a dungeon trip ends too
    -- ROUTE-22 (11-25: "or i right click it to cancel what i clicked on"): his pick (a row clicked, his own pin) is let
    -- go and the list leads again; with nothing of his picked, it is ROUTE-21's Stop
    local C = NS.Companion
    local pinned = S.pin and S.pin.manual and (G.now() - (S.pin.at or 0) <= A.MANUAL_SECONDS)
    local picked = C and C.locked and C.locked()
    if pinned or picked then
        if picked then C.unlock() end
        if NS.Route and NS.Route.leading() then NS.Route.cancel() end
        if NS.Route and NS.Route.unpicked then NS.Route.unpicked() end
        A.unpinSaid = 'Let go of your pick: your list leads again.'
        had = true
    else
        if NS.Route and NS.Route.leading() then had = true end
        if NS.Route and NS.Route.hold then NS.Route.hold() end
        if NS.DungeonRun and NS.DungeonRun.trip and NS.DungeonRun.trip() then NS.DungeonRun.go(nil); had = true end
        A.unpinSaid = 'Stopped: nothing points until you pick a row or press the button.'
    end
    S.pin = nil
    S.dirty = true
    S.quiet = S.wpTag                    -- ROUTE-03b: without RestedXP, not put back until the arrow's next place
    G.trace('C_Map.ClearUserWaypoint')                                                    -- OTHER-14l
    if C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
    local quest = S.theirsQuest
    S.wp, S.wpTag, S.theirs, S.theirsQuest = nil, nil, nil, nil
    -- ROUTE-03c (11-26: the game's quest marker "floats or just slides"): the quest it tracked is not tracked again
    if A.frame then A.draw() end
    if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
    return had
end

-- A row's own place, worked out once per row (the arrow looks ten times a second: no garbage, Q-UI-07).
local function rowDest(row)
    if S.cacheRow == row and S.cacheDest ~= nil then return S.cacheDest or nil, S.cacheWhy end
    local dest, why = false, nil
    local p = row.place
    if p and (p.wx or (p.map and p.x)) then p = A.locate(p) end
    if p and p.wx then
        dest = {wx = p.wx, wy = p.wy, continent = p.continent, map = p.map, x = p.x, y = p.y, zone = p.zone,
            title = row.placeName or row.title}
    elseif row.stop == 'here' then why = 'Done where you stand'
    elseif row.place then why = 'No position known for ' .. tostring(row.placeName or 'this place')
    else why = 'No place known for this yet' end
    S.cacheRow, S.cacheDest, S.cacheWhy = row, dest, why
    return dest or nil, why
end

-- What the arrow points at for a row, or nil and why not (UI-14: a silent arrow is worse).
function A.destination(row)
    local now = G.now()
    local pin = S.pin
    if NS.Route and NS.Route.held and NS.Route.held() then return nil, 'Stopped: pick a row to go again' end   -- ROUTE-21
    if pin and pin.manual and now - (pin.at or 0) <= A.MANUAL_SECONDS then return pin end
    if not row then
        if pin and now - (pin.at or 0) <= A.FRESH_SECONDS then return pin end
        return nil, nil
    end
    local dest, why = rowDest(row)
    if dest then return dest end
    -- A row with no place: a pin only while it is fresh (UI-26).
    if pin and not row.place and now - (pin.at or 0) <= A.FRESH_SECONDS then return pin end
    return nil, why
end

---------------------------------------------------------------------------------------------------
-- Drawing: a box with three strokes (a shaft and a head), and two lines of words.

local function words(parent, size, color)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    fs:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size, '')
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetTextColor(color[1], color[2], color[3], 1)
    fs:SetJustifyH('LEFT')
    fs:SetWordWrap(false)
    return fs
end

function A.build(parent, width, height)
    if A.frame then return A.frame end
    local f = CreateFrame('Frame', nil, parent)
    f:SetSize(width, height)
    local box = CreateFrame('Frame', nil, f)
    box:SetSize(A.SIZE, A.SIZE)
    box:SetPoint('LEFT', 2, 0)
    local lines = {}
    for i = 1, 3 do
        -- Lines are a modern primitive (Q-UI-04): without them the words still tell the way.
        local l = box.CreateLine and box:CreateLine(nil, 'ARTWORK') or nil
        if l then
            if l.SetThickness then l:SetThickness(3) end
            l:Hide()
        end
        lines[i] = l or false
    end
    local dest = words(f, 13, WHITE)
    dest:SetPoint('TOPLEFT', box, 'TOPRIGHT', 8, -1)
    dest:SetPoint('RIGHT', f, 'RIGHT', -4, 0)
    local dist = words(f, 11, SOFT)
    dist:SetPoint('TOPLEFT', dest, 'BOTTOMLEFT', 0, -3)
    dist:SetPoint('RIGHT', f, 'RIGHT', -4, 0)
    A.frame, A.box, A.lines, A.destText, A.distText = f, box, lines, dest, dist
    -- UI-39: a right-click clears a pin; a left click goes on to what lies under (the companion's drag)
    f:EnableMouse(true)
    if f.SetPropagateMouseClicks then pcall(f.SetPropagateMouseClicks, f, true) end
    if f.SetPropagateMouseMotion then pcall(f.SetPropagateMouseMotion, f, true) end
    f:SetScript('OnMouseUp', function(_, button)
        if button == 'RightButton' and A.unpin() then
            local say = NS.Companion and NS.Companion.say or G.say
            say(A.unpinSaid or 'Stopped pointing there.')
        end
    end)
    f:SetScript('OnUpdate', function(_, elapsed)
        S.since = S.since + (elapsed or 0)
        if S.since < A.EVERY then return end
        S.since = 0
        A.draw()
    end)
    return f
end

-- UI-56 (11-25: "completely replace the arrow in our companion"): with the compass on, the companion keeps the two lines
-- of words and draws no arrow; the compass off, the arrow is back.
function A.setCompass(on)
    on = on and true or false
    if A.noStrokes == on or not A.frame then return end
    A.noStrokes = on
    if on then for _, l in ipairs(A.lines or {}) do if l then l:Hide() end end end
    if A.box then if on then A.box:Hide() else A.box:Show() end end
    if A.destText then
        A.destText:ClearAllPoints()
        if on then A.destText:SetPoint('TOPLEFT', A.frame, 'TOPLEFT', 4, -4)
        else A.destText:SetPoint('TOPLEFT', A.box, 'TOPRIGHT', 8, -1) end
        A.destText:SetPoint('RIGHT', A.frame, 'RIGHT', -4, 0)
    end
    S.dirty = true
end

-- The row the arrow follows (the picked row, else the button's row). nil clears it.
function A.follow(row)
    S.row = row
    S.dirty = true
    A.draw()
end

-- Point the strokes. rel: radians, left positive; the screen's up is straight ahead.
local function stroke(l, x1, y1, x2, y2, c)
    if not l then return end
    l:SetStartPoint('BOTTOMLEFT', A.box, x1, y1)
    l:SetEndPoint('BOTTOMLEFT', A.box, x2, y2)
    if l.SetColorTexture then l:SetColorTexture(c[1], c[2], c[3], 1) end
    l:Show()
end
local function hideStrokes()
    for _, l in ipairs(A.lines or {}) do if l then l:Hide() end end
end

-- Drawn again only when something it shows moved (Q-UI-07: no garbage standing still).
-- ROUTE-05 (11-18: "just keep OUR arrow but the engine behind it is the shortest path arrow"): the words while
-- Shortest Path Forever leads a trip of ours: walking to the place, the yards along its path and the time left; on
-- any other step (a flight, a boat, the Hearthstone, a walk to the flight master), its step and the time left. While
-- ours leads (a town's journey, a far trip in its town: ROUTE-03, ROUTE-12) straight at the place.
function A.guideText(g, aim)
    local R = NS.Route
    local top = g.title or 'Shortest Path'
    local left = g.left
    -- JOURNEY-09 (11-27: "says i'm close to my target but the todo says almost 4k yards away"): with our legs, the leg
    -- under way and its yards, as the compass says, then the whole trip's time
    local leg = R and R.legNow and R.legNow()
    if leg and leg.to and NS.Pos then
        local here = NS.Pos.read()
        local p = A.locate(leg.to) or leg.to
        local d = here and NS.Pos.distance(here, p)
        local trip = R.ourTrip and R.ourTrip()
        local secs = trip and trip.left or left
        return top, tostring(leg.text) .. (d and (' · ' .. math.floor(d + 0.5) .. ' yd') or '')
            .. (secs and secs > 0 and (', trip ' .. R.minutesText(secs)) or ''), d
    end
    if g.final and (g.point or not g.leg) then
        local yards = g.point and aim and not aim.far and ((aim.yards or 0) + (g.tail or 0)) or nil
        if not g.point or (yards and yards < A.HERE) then return top, 'Here', yards end
        -- ROUTE-03, ROUTE-12: ours leads, straight at the place
        if yards and g.straight then return top, math.floor(yards + 0.5) .. ' yd, ' .. R.minutesText(yards / A.YARDS_PER_SEC), yards end
        if yards then return top, math.floor(yards + 0.5) .. ' yd, ' .. R.minutesText(left or yards / A.YARDS_PER_SEC), yards end
    end
    if g.leg then return top, tostring(g.leg.text or 'On the way') .. ' · ' .. R.minutesText(left), nil end
    if g.why == 'loading' then return top, 'Shortest Path is finding the way...', nil end
    return top, '', nil
end

local function drawGuide(g, here, facing)
    local aim = g.point and A.aim(here, g.point, facing) or nil
    local top, bottom, yards = A.guideText(g, aim)
    local flying = G.flying()
    local px, py = g.point and g.point.wx, g.point and g.point.wy
    local l = S.last
    if l and l.guide and l.top == top and l.bottom == bottom and l.wx == here.wx and l.wy == here.wy
        and l.facing == facing and l.px == px and l.py == py and not S.dirty then return end
    S.last = {guide = true, top = top, bottom = bottom, wx = here.wx, wy = here.wy, facing = facing, px = px, py = py}
    S.dirty = nil
    A.destText:SetText(top)
    A.distText:SetText(bottom)
    A.shown = {top = top, bottom = bottom, aim = aim, guide = g, point = g.point, tail = g.tail, row = S.row}   -- UI-56
    -- ROUTE-05c (11-25: "when shortest paths marker is on screen, we lose the arrow in our companion"): ours always
    -- draws, its own arrow on or off (was: with its arrow on, no strokes, only the words)
    local show = aim and aim.rel and not aim.far and not flying and bottom ~= 'Here' and (aim.yards or 0) >= 1
    if not show then hideStrokes(); return end
    local c = A.color(aim.rel)
    A.shown.color = c
    if A.noStrokes then hideStrokes(); return end                       -- UI-56: the compass points instead
    local vx, vy = -math.sin(aim.rel), math.cos(aim.rel)
    local cx, cy, half, head = A.SIZE / 2, A.SIZE / 2, 13, 9
    local tx, ty = cx + vx * half, cy + vy * half
    stroke(A.lines[1], cx - vx * half, cy - vy * half, tx, ty, c)
    for k, side in ipairs({1, -1}) do
        local a = side * 0.55
        local bx, by = -vx, -vy
        stroke(A.lines[k + 1], tx, ty, tx + (bx * math.cos(a) - by * math.sin(a)) * head,
            ty + (bx * math.sin(a) + by * math.cos(a)) * head, c)
    end
end

function A.draw()
    if not A.frame then return end
    local R = NS.Route
    -- ROUTE-05: while Shortest Path Forever runs a route (ours, his own, a corpse run), our arrow is its arrow
    local g = R and R.guide and R.guide()
    if g and (g.point or g.leg or g.why == 'loading') then
        drawGuide(g, NS.Pos and NS.Pos.read() or {}, G.call('GetPlayerFacing'))
        return
    end
    local dest, why = A.destination(S.row)
    if G.flying() then dest, why = nil, 'On a flight: To do waits until you land' end   -- UI-45
    local here = NS.Pos and NS.Pos.read() or {}
    local facing = G.call('GetPlayerFacing')
    local l = S.last
    local manual = dest and dest.manual or nil
    if l and not l.route and l.dest == dest and l.why == why and l.wx == here.wx and l.wy == here.wy and l.facing == facing
        and l.manual == manual and not S.dirty then return end
    S.last = {dest = dest, why = why, wx = here.wx, wy = here.wy, facing = facing, manual = manual}
    S.dirty = nil
    A.shown = {}
    if not dest then
        A.destText:SetText('')
        A.distText:SetText(why or '')
        A.shown.top, A.shown.bottom, A.shown.row = '', why or '', S.row
        hideStrokes()
        return
    end
    -- ROUTE-20b (11-25, B: "It walks Shortest Path's path, corner to corner"): on his map, the next turn of the walking
    -- path; the yards are the path's
    local hop = R and R.hop and not dest.manual and R.hop(dest) or nil
    local aim = A.aim(here, hop and hop.point or dest, facing)
    if hop and aim and aim.yards then aim.yards = aim.yards + hop.tail; aim.minutes = aim.yards / A.YARDS_PER_SEC / 60 end
    A.followPin(dest, hop)
    -- ROUTE-06: the minutes are Shortest Path Forever's real travel time once it has answered
    local real = aim and R and R.minutes(dest) or nil
    if real then aim.minutes = real end
    local top, bottom = A.text(dest, aim)
    -- There: his own pin has done its work (UI-25); the next look points at the row's place.
    -- UI-25 (11-26: "maybe like 25 yards can count it as visited"): his pin is done within ROUTE-04's 25 yd (was: "Here")
    if dest.manual and aim and aim.yards and aim.yards < ((R and R.ARRIVE) or A.HERE) then dest.manual = nil end
    A.destText:SetText(top)
    A.distText:SetText(bottom)
    A.shown.top, A.shown.bottom, A.shown.aim = top, bottom, aim
    A.shown.point, A.shown.row, A.shown.hop = hop and hop.point or dest, S.row, hop     -- UI-56: the compass's stop
    A.shown.dest = dest                                                                 -- UI-59: the trail's end
    local show = aim and aim.rel and not aim.far and aim.yards >= A.HERE
    if not show then hideStrokes(); return end
    local c = A.color(aim.rel)
    A.shown.color = c
    if A.noStrokes then hideStrokes(); return end                       -- UI-56: the compass points instead
    local vx, vy = -math.sin(aim.rel), math.cos(aim.rel)
    local cx, cy, half, head = A.SIZE / 2, A.SIZE / 2, 13, 9
    local tx, ty = cx + vx * half, cy + vy * half
    stroke(A.lines[1], cx - vx * half, cy - vy * half, tx, ty, c)
    for k, side in ipairs({1, -1}) do
        local a = side * 0.55
        local bx, by = -vx, -vy
        stroke(A.lines[k + 1], tx, ty, tx + (bx * math.cos(a) - by * math.sin(a)) * head,
            ty + (bx * math.sin(a) + by * math.cos(a)) * head, c)
    end
end

-- ROUTE-20b: our waypoint on that place follows the path: on its next turn while one is left, back on the place after.
local function placeKey(p) return string.format('%s:%.4f:%.4f', tostring(p.map), tonumber(p.x) or 0, tonumber(p.y) or 0) end
function A.followPin(dest, hop)
    local wp = S.wp
    if not (wp and dest and dest.map and dest.x and dest.y) then return end
    local key = placeKey(dest)
    local onPlace = wp.map == dest.map and math.abs((wp.x or 0) - dest.x) < 0.0005 and math.abs((wp.y or 0) - dest.y) < 0.0005
    if not (onPlace or wp.dest == key) or not A.pinIsOurs() then return end
    -- ROUTE-20b, ROUTE-20c (11-26): on the place itself, never on a turn (each move had Shortest Path plan a trip to it)
    if not onPlace then A.movePin(dest, nil) end
end

-- Whether there is anything to show (a place, or a reason why not).
function A.hasSomething(row)
    local dest, why = A.destination(row)
    return dest ~= nil or why ~= nil
end
