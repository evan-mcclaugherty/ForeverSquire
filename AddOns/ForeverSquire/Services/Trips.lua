-- ForeverSquire service: Trips (squire/spec/travel.md).
-- A far trip (another map, more than 500 yd) is worked out by Shortest Path Forever and led by us: JOURNEY-09 (11-27,
-- "can't we list those in our companion and just set our own way points to complete each step?"; his decision 11-29):
-- Shortest Path only plans the legs (walks, the tram, flights, boats, teleports, its PlanRoute, no journey of its own
-- started but for a moment, for a walk's road, ROUTE-26a), and our compass, waypoint and minimap trail lead each leg; the To do does a leg's action (the Hearthstone, a
-- teleport, ROUTE-05) and the flight is taken at the flight master (ROUTE-17). Its own arrow and map marks stand down
-- while ours lead. Switched to Shortest Path's part (the setting), it guides far trips itself as before (ROUTE-12) and our
-- compass shows its step (UI-23). A near place stays on our arrow, with the game's map pin where nobody stands there
-- (ROUTE-03b, ROUTE-20g). Without Shortest Path, or with its journeys off, every trip is ours (ROUTE-01a/b), its legs
-- our own when a flight saves time (ROUTE-01c). Nothing runs
-- between announcements: it acts when what the way leads to changes, when he walks (Travel), when a fight ends, at the
-- flight map, and when Shortest Path answers or tells its subscribers its guidance changed.
local _, FS = ...
local Tr = FS.module('Trips', {
    job = 'Far trips: Shortest Path works out the legs and our compass leads each one; near ones stay on our arrow.',
    saved = {version = 1, limit = 80000},
    logs = {who = 60},
    settings = {
        {key = 'farYards', default = 500, min = 100, max = 3000, step = 50,
         words = 'Yards in a straight line under which a trip is always ours'},
        {key = 'legsOurs', default = true,
         words = 'Far trips: our compass and waypoint lead every leg, Shortest Path only works out the route (off: its own arrow guides them) (JOURNEY-09)'},
        {key = 'pinYards', default = 25, min = 10, max = 60, step = 5,
         words = "Yards from our pin or a walk's end that count as there (ROUTE-04)"},
        {key = 'flights', default = true,
         words = 'Flights: at the flight master the flight your trip takes is taken by itself; Shift held, you pick (ROUTE-17)'},
        {key = 'teleportMinutes', default = 10, min = 0, max = 30, step = 1,
         words = "Minutes a class teleport must save before a trip spends a rune: Shortest Path's Minimum teleport saving (ROUTE-05d)"},
    },
})
Tr.OWNER = 'ForeverSquire'
Tr.REPAUSE = 2               -- ROUTE-12a: seconds between pauses of its guidance while ours leads in its town (ours)
Tr.RIDE_YARDS = 200          -- JOURNEY-09: a ride's landing reached (a flight, a boat, the tram, a teleport; ArthasForever2's)
Tr.FLIGHT_MATCH = 300        -- ROUTE-17: yd, a flight point this near a flight leg's end is its point (ArthasForever2's)
Tr.KEEP_FOR = 1800           -- UI-47: seconds a trip, its "he ended it" mark and the pin are taken back after a reload (ours)
Tr.REPLAN = 20               -- seconds between two plans of one trip (ours)
Tr.NO_WAY = 30               -- seconds before a trip it found no way for is planned again (ROUTE-01b's 30 s)
Tr.LOG_SHOWN = 30            -- ROUTE-15: the last changes Send debug shows
Tr.WAY_EVERY = 0.5           -- seconds between two reads of its guidance for the compass (its own trips, UI-23; ours)
Tr.BEND_YARDS = 25           -- ROUTE-26: yd, a walk's bend this near is passed and the next leads (ours)
Tr.BEND_LOOK = 12            -- ROUTE-26: bends looked at past the one aimed at (ours)
Tr.BEND_LOST = 120           -- ROUTE-26: yd, farther than this from every bend looked at, all of them are (ours)
Tr.ROAD_WAIT = 10            -- ROUTE-26a: seconds its journey has to find a walk's road before the walk keeps its bends (ours)
Tr.ROAD_END = 60             -- ROUTE-26a: yd, the road it found ends this near the walk's end, else it is another way (ours)
Tr.ROAD_SHORT = 50           -- ROUTE-26a: yd, a walk's end this near needs no road (ours)
Tr.ROAD_POLL = 0.5           -- ROUTE-26a: seconds between two looks at its guidance while it finds the road (ours)
Tr.SETTLE = 10               -- UI-47: seconds after a reload the needs have to come back before nothing leads (ours)
Tr.HEARTHSTONE = 6948
-- Our place kinds as its map icons (UI/Looks.lua there).
Tr.KINDS = {vendor = 'vendor', trainer = 'trainer', inn = 'innkeeper', innkeeper = 'innkeeper', flight = 'flightmaster'}
-- The legs he rides (their end is a landing, within RIDE_YARDS); the rest he walks.
Tr.RIDES = {flight = true, boat = true, zeppelin = true, tram = true, lift = true, portal = true, passage = true,
            teleport = true}

local trip                   -- the trip under way: {id, sig, title, place, mode = 'legs'|'spf', legs, legI, handed, ...}
local given                  -- the row whose trip it ended or replaced itself: not sent again until the way moves on
local pinned, pinnedPlace    -- our map pin: the place's sig and spot
local pinnedRow              -- the row our pin is for: {id, owner, words, look, place} (the beacon's words, ROUTE-20)
local replaced               -- ROUTE-03a: the game's waypoint ours replaced, given back when ours comes off
local reached                -- the row he arrived at: no trip or pin for it again while it leads
local reachedPin             -- ROUTE-04: the pin he came within 25 yd of: {id, sig}, not set again while it leads
local repausedAt
local planToken, planCancel = 0, nil
local hidden = false         -- its arrow and map marks held back while our legs lead
local road                   -- ROUTE-26a: the walk its journey finds the road of: {trip, leg, to, at}
local restoredAt             -- UI-47: when the trip was taken back after a reload
local refusedFor             -- the row a refused send was logged for (once, not at every try)

local function now() return FS.game.now() end
local function sigOf(p) return string.format('%s:%.2f:%.2f', tostring(p.map), p.x or 0, p.y or 0) end
local function spf(fn, ...) return FS.game.spfCall(fn, ...) end
local function yards(p) return p and FS.ask('Travel', 'yards', p) end
-- ROUTE-20l (12-02, Darkshire, The Legend of Stalvan's turn-in at Innkeeper Farley in Goldshire: "like at least bring me to
-- the flight path person here in darkshire or soemthing, give me a direction please for where to turn this in"): an NPC's
-- place gets the disc over its head only near him (ROUTE-20g); farther off it takes our pin, so the game's own waypoint
-- shows the way (the compass is off, UI-56c)
Tr.NPC_PIN_FAR = 300
-- ROUTE-20n (12-02, Darkshire: "my todo doesn't do anything", Councilman Millstipe indoors): near counts only while his
-- disc can be seen (his nameplate in view); else our pin shows the way to him.
local function npcNear(p)
    if not (p and p.npc) then return false end
    local d = yards(p)
    return d ~= nil and d <= Tr.NPC_PIN_FAR and FS.ask('Head marks', 'shown', p.npc) == true
end
local function world(p)
    if not p then return nil end
    if p.wx then return p.continent, p.wx, p.wy end
    return FS.game.toWorld(p.map, p.x, p.y)
end
local function dist(a, b)
    local c1, x1, y1 = world(a)
    local c2, x2, y2 = world(b)
    if not (x1 and x2) or c1 ~= c2 then return nil end
    return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
end
-- ROUTE-20m (12-02, Ironforge, "Travel to Duskwood? where? how? there's nothing on my screen": the walk to Gryth Thurden
-- for the flight on was done, no pin (a flight master's place never had one) and no disc over him (no row of the list
-- goes to him)): the flight master a flight leg starts at, the nearest of his side's to its start
local fmMemo = {}
function Tr.flightMasterOf(l)
    if not (l and l.mode == 'flight' and l.from) then return nil end
    local k = string.format('%s:%.1f:%.1f', tostring(l.from.map), l.from.x or 0, l.from.y or 0)
    if fmMemo[k] ~= nil then return fmMemo[k] or nil end
    local best, bd
    for _, fm in ipairs(FS.ask('Travel', 'flightMasters') or {}) do
        local d = fm.npc and dist(l.from, fm)
        if d and d <= Tr.FLIGHT_MATCH and (not bd or d < bd) then best, bd = fm, d end
    end
    fmMemo[k] = best and {npc = tonumber(best.npc), name = best.name, map = best.map, x = best.x, y = best.y} or false
    return fmMemo[k] or nil
end
-- The flight the leg under way leads to: itself, or the one after a walk to its flight master.
local function flightAhead(t, i)
    local l = t.legs and t.legs[i]
    if not l then return nil end
    if l.mode == 'flight' then return l end
    local nxt = t.legs[i + 1]
    if l.mode == 'walk' and nxt and nxt.mode == 'flight' then return nxt end
    return nil
end
local function fmPlace(fm)
    return fm and {map = fm.map, x = fm.x, y = fm.y, name = fm.name, npc = fm.npc} or nil
end
-- ROUTE-20o (12-03, Moonglade, the trip to Llana in Astranaar: "can't tell what you are having me do the message gets
-- cut off on the todo button, and it just says 'walk to moonglade' but ? where is that?": Shortest Path names a walk
-- after the flight point it ends at, and Nighthaven's is "Moonglade"): a flight reads "Fly from Sindrayl to
-- Astranaar, Ashenvale", and the disc over the flight master "Flight master: fly to Astranaar, Ashenvale"
local function flightWords(fm, f)
    local dest = tostring(f and f.text or ''):match('^Fly to (.+)$')
    if dest then return 'Fly from ' .. tostring(fm.name) .. ' to ' .. dest, dest end
    return 'Fly from ' .. tostring(fm.name) .. (((f and f.text) or '') ~= '' and (' · ' .. f.text) or ''), nil
end
Tr.flightWords = flightWords

----------------------------------------------------------------------------------------------- who leads (ROUTE-15)
-- ROUTE-15 (11-22: Ashgrove's waypoints flip-flopping into Ironforge, and the report had only the state at its end): each
-- change of who leads the way is kept with where he stood and whether its guidance was on; Send debug shows the last 30.
local function note(what, why)
    local h = FS.ask('Travel', 'here') or {}
    local guided = FS.game.spf() and spf('Active') == true or nil
    Tr:log('who', {at = FS.game.time(), what = tostring(what), why = why ~= nil and tostring(why) or nil, map = h.map,
                   x = h.x and math.floor(h.x * 10 + 0.5) / 10, y = h.y and math.floor(h.y * 10 + 0.5) / 10,
                   zone = h.zone, guided = guided, trip = trip and trip.title or nil})
end

-- ROUTE-12 (11-18: "over 500 yards"), 12f (11-24: "if i have to leave a zone, major city, travel to another zone or
-- cross continents... just activate shortest path"), 12h (11-25, an entrance the game puts on the continent's map):
-- far is another map than his and more than farYards in a straight line (or across the sea); his own map is ours
-- however far.
function Tr.far(place)
    local here = FS.ask('Travel', 'here')
    if not (place and place.map and place.x and here and here.map) or here.instance then return false end
    local d = FS.ask('Travel', 'yards', place)
    if d and d <= Tr:setting('farYards') then return false end
    return place.map ~= here.map
end

--------------------------------------------------------------------------------------------------------- the pin
local function sameSpot(a, b)
    return a ~= nil and b ~= nil and a.map == b.map and math.abs((a.x or 0) - (b.x or 0)) < 0.05
        and math.abs((a.y or 0) - (b.y or 0)) < 0.05
end

-- ROUTE-03c (11-30 later: Lenna led toward Stranglethorn for half an hour by "Your map pin": the pin of an old plan's
-- travel leg, given back or left there by Shortest Path's journey, read as her own): every place ours put on the map
-- (our pin, a trip sent to Shortest Path) is remembered Tr.OURS_FOR, over reloads, so the game's pin there is never
-- taken for his own, nor given back as one of his.
-- ROUTE-03e (12-03, Ironforge: "confused, what am i doing here hud and waypoint are 2 different things?": the trip to
-- Bartleby's first leg, the Deeprun Tram, came on the Eastern Kingdoms map and our pin went on Ironforge's (ROUTE-03d);
-- kept as the continent's spot, it was not taken off when the trip ended a second later, and was read as his own "Your
-- map pin" while the To do led to Senator Mehr Stonehallow): a pin of ours is known by the spot the game holds it on.
Tr.OURS_FOR, Tr.OURS_KEPT = 4 * 3600, 30
local function pinSpot(p)
    local m, x, y = FS.game.pinSpot(p.map, p.x, p.y)
    return {map = m or p.map, x = x or p.x, y = y or p.y}
end
local function remember(p)
    if not (type(p) == 'table' and p.map and p.x) then return end
    local s = Tr:charSaved()
    if not s then return end
    s.ours = type(s.ours) == 'table' and s.ours or {}
    table.insert(s.ours, {map = p.map, x = p.x, y = p.y, at = FS.game.time()})
    local z = pinSpot(p)                                                                   -- ROUTE-03e
    if z.map ~= p.map then table.insert(s.ours, {map = z.map, x = z.x, y = z.y, at = FS.game.time()}) end
    while #s.ours > Tr.OURS_KEPT do table.remove(s.ours, 1) end
end
function Tr.isOurs(p)
    if type(p) ~= 'table' then return false end
    local s = Tr:charSaved()
    for _, o in ipairs(s and type(s.ours) == 'table' and s.ours or {}) do
        if FS.game.time() - (tonumber(o.at) or 0) <= Tr.OURS_FOR and sameSpot(o, p) then return true end
    end
    return false
end
Tr:answer('isOurs', Tr.isOurs)

-- ROUTE-03a (11-18: "if i'm 'Caught up' in a town then ... flip it back ... so i know where i'm going to leave the
-- town"): the waypoint ours replaced is given back when ours comes off for good; never while Shortest Path guides a trip
-- of ours (it would plan a trip of its own there, ROUTE-20k).
local function giveBack()
    if not replaced or pinned then return end
    if trip and trip.mode == 'spf' and not trip.handed then return end
    local r = replaced
    replaced = nil
    if FS.game.userWaypoint() then return end                      -- another's stands: the newest is the one he sees
    if FS.game.setWaypoint(r.map, r.x, r.y) then note('waypoint given back', 'the one ours replaced') end
end

-- Ours comes off, when it is still ours (ROUTE-13: another addon's is never cleared, nor ours put back over it).
local function clearPin(back)
    if pinned then
        local cur = FS.game.userWaypoint()
        if cur == nil or sameSpot(cur, pinnedPlace) then
            FS.game.clearWaypoint()
        else
            replaced = nil                                         -- the newest set while ours led stands
        end
        note('our pin off', pinnedRow and pinnedRow.words)
        pinned, pinnedPlace, pinnedRow = nil, nil, nil
        Tr:announce('pinned', nil)
    end
    if back then giveBack() end
end

-- Q-MAP-08, ROUTE-03b (11-26: "upon reload, the first todo doesn't place a waypoint"): the game's pin on the place the way
-- leads to, by itself, in his town and out of it, but only where nobody stands (ROUTE-20g: an NPC's stop gets the disc
-- over its head instead); a greyed row only on his click (ROUTE-03a); none inside.
local function pinFor(r, p, words)
    local here = FS.ask('Travel', 'here') or {}
    local ok = p and p.map and p.x and not npcNear(p) and not here.instance and (not r.wait or r.picked)   -- ROUTE-20l
    if not ok then clearPin(true); return end
    local sig = sigOf(p)
    if pinned == sig then return end
    if reachedPin and reachedPin.id == r.id and reachedPin.sig == sig then return end
    local had = pinned ~= nil
    clearPin(false)
    if not had then
        local cur = FS.game.userWaypoint()
        if cur and not sameSpot(cur, p) and not Tr.isOurs(cur) then replaced = cur end     -- ROUTE-03c: never ours
    end
    if FS.game.setWaypoint(p.map, p.x, p.y) then
        remember(p)                                                                     -- ROUTE-03c
        pinned, pinnedPlace = sig, pinSpot(p)                                           -- ROUTE-03e
        pinnedRow = {id = r.id, owner = r.owner, words = words or r.words, look = r.look, place = p}
        note('our pin on', words or r.words)
        Tr:announce('pinned', r.id)
    end
end

-- ROUTE-04 (11-26: "maybe like 25 yards can count it as visited"): a pin of ours ends at its place, within 25 yd.
local function pinReached()
    if not (pinned and pinnedPlace and pinnedRow) then return end
    local d = yards(pinnedPlace)
    if d and d <= Tr:setting('pinYards') then
        reachedPin = {id = pinnedRow.id, sig = pinned}
        note('at our pin', pinnedRow.words)
        clearPin(false)
    end
end

-------------------------------------------------------------------------------------------- Shortest Path's part
-- JOURNEY-09: its arrow stands down beside ours and its map marks are held back while our legs lead (where its API
-- allows: SetArrowShown, SuspendMapPins; memory only there, so they are asked again after a reload).
local function spfHide(on)
    on = on and true or false
    if hidden == on or not FS.game.spf() then hidden = on and FS.game.spf() ~= nil; return end
    hidden = on
    FS.game.spfArrow(Tr.OWNER, not on)
    FS.game.spfMapPins(Tr.OWNER, on)
end

-- ROUTE-26a: its journey for a walk's road ends (found, given up, or the walk is over).
local function roadEnd(why)
    if not road then return end
    road = nil
    spf('Cancel', Tr.OWNER)
    if why then note('road not read', why) end
end

local function cancel(why)
    if not trip then return end
    local t = trip
    trip = nil
    roadEnd()
    if planCancel then pcall(planCancel); planCancel = nil end
    if t.mode == 'spf' then spf('Cancel', Tr.OWNER) end
    spfHide(false)
    note('trip ends', why)
    Tr:announce('ended', t.id, why)
end

-- A character's class teleports (spell names starting "Teleport"), for the To do's teleport leg (ROUTE-05d). Shortest
-- Path's own settings that work against our legs (its "Route to your map pin", its "Minimum teleport saving" at the
-- teleportMinutes setting here) are the setup check's (OTHER-16, UI/SettingsPanel.lua).
local function teleports()
    local out = {}
    local book = FS.ask('Characters', 'spells')
    for name in pairs(type(book) == 'table' and type(book.known) == 'table' and book.known or {}) do
        if tostring(name):find('^Teleport') then out[#out + 1] = tostring(name) end
    end
    table.sort(out)
    return out
end
------------------------------------------------------------------------------------------- our legs (JOURNEY-09)
local function plan(t)
    if t.own then                       -- ROUTE-01c: ours again from where he stands (the flight, else a walk on)
        local p = FS.ask('Travel', 'flightPlan', t.place, t.fly or nil)                        -- ROUTE-28
        t.legs = p and p.legs or {{mode = 'walk', text = 'On to ' .. tostring(t.title), seconds = 0, to = t.place}}
        t.legI, t.seconds, t.plannedAt = 1, p and p.seconds or nil, now()
        Tr:announce('legs', t.id)
        return true
    end
    planToken = planToken + 1
    if planCancel then pcall(planCancel); planCancel = nil end
    local cancelFn, why = FS.game.spfPlan(Tr.OWNER .. ':legs', t.place, planToken)
    if not cancelFn then return false, why end
    planCancel = cancelFn
    t.planning, t.plannedAt, t.noWay = planToken, now(), nil
    return true
end

local function send(r)
    clearPin(false)                    -- ROUTE-20k: it journeys to any map pin, ours too, so ours comes off first
    local p = r.place
    local title = p.name or r.words
    if Tr:setting('legsOurs') and FS.game.spfCanPlan() then
        local t = {id = r.id, sig = sigOf(p), title = title, place = p, mode = 'legs'}
        local ok, why = plan(t)
        if not ok then                                                   -- a fight, loading: asked again on the next change
            if refusedFor ~= r.id .. tostring(why) then refusedFor = r.id .. tostring(why); note('plan refused', why) end
            return false
        end
        refusedFor = nil
        trip = t
        spfHide(true)
        note('planning our legs', title)
        Tr:announce('started', r.id, title)
        return true
    end
    local ok = spf('Navigate', Tr.OWNER, p.map, p.x / 100, p.y / 100, title, Tr.KINDS[p.kind or ''])
    if not ok then
        if refusedFor ~= r.id then refusedFor = r.id; note('send refused', title) end
        return false
    end
    refusedFor = nil
    trip = {id = r.id, sig = sigOf(p), title = title, place = p, mode = 'spf'}
    remember(p)                                                                          -- ROUTE-03c
    repausedAt = nil
    FS.game.spfWatch()
    note('sent to Shortest Path', title)
    Tr:announce('started', r.id, title)
    return true
end

-- ROUTE-01c: without Shortest Path's planning, a far trip a flight makes quicker is ours, its legs Travel's.
local function ownLegs(r)
    if given == r.id then return false end
    local p = FS.ask('Travel', 'flightPlan', r.place)
    if not p then return false end
    if trip then cancel('the way moved on') end
    clearPin(false)
    local place = r.place
    trip = {id = r.id, sig = sigOf(place), title = place.name or r.words, place = place, mode = 'legs', own = true,
            legs = p.legs, legI = 1, seconds = p.seconds, plannedAt = now()}
    note('our own flight legs', string.format('%s to %s, %d min (walking %d)', tostring(p.from), tostring(p.dest),
                                              math.floor(p.seconds / 60 + 0.5), math.floor(p.walk / 60 + 0.5)))
    Tr:announce('started', r.id, trip.title)
    Tr:announce('legs', r.id)
    return true
end

-- What leads during a leg: a walk's end (the last walk: the trip's own place, its NPC with it); a flight or a teleport
-- where it starts (he takes it there); a boat, the tram or a portal at its start until he is away on it, then where it
-- lands.
local function legPlace(t, i)
    local l = t.legs[i]
    if not l then return t.place end
    local f = flightAhead(t, i)                                                          -- ROUTE-20m: at his flight master
    local fm = f and Tr.flightMasterOf(f)
    if fm then return fmPlace(fm) end
    if l.mode == 'walk' then
        if i == #t.legs then return t.place end
        return l.to or t.place
    end
    if l.mode == 'flight' or l.mode == 'teleport' then return l.from or l.to end
    local d = l.from and yards(l.from)
    if d and d <= Tr.RIDE_YARDS then return l.from end
    return l.to or t.place
end
-- ROUTE-26 (12-08, Ironforge, the To do's walk to Arathi Highlands: "now that i'm in ironforge my marker is 1400
-- yards again???": the HUD's arc and the trail pointed straight at the walk's end, through the mountains): a walk Shortest
-- Path searched keeps its bends; the bend ahead leads the arc and the trail (the nearest one looked at, the next once he
-- is within Tr.BEND_YARDS of it or nearer the next than the two are apart), never one behind him. Read at most every
-- Tr.WAY_EVERY s. {p = the bend, rest = the bends after it}, nothing when the walk has none or the last bend is next
-- (the leg's own place then).
local function bendAhead(t, i)
    local l = t.legs and t.legs[i]
    local b = l and l.mode == 'walk' and l.bends
    if not (b and #b > 1) then return nil end
    if t.bendLeg == i and t.bendAt and now() - t.bendAt < Tr.WAY_EVERY then return t.bendOut end
    if t.bendLeg ~= i then t.bendLeg, t.bendI = i, 1 end
    t.bendAt = now()
    local from = t.bendI or 1
    local best, bestD
    for j = from, math.min(#b, from + Tr.BEND_LOOK) do
        local d = yards(b[j])
        if d and (not bestD or d < bestD) then best, bestD = j, d end
    end
    if not bestD or bestD > Tr.BEND_LOST then                       -- off the bends looked at: all of them, once
        for j = from, #b do
            local d = yards(b[j])
            if d and (not bestD or d < bestD) then best, bestD = j, d end
        end
    end
    if not best then t.bendOut = nil; return nil end
    if best < #b then
        local apart, dn = dist(b[best], b[best + 1]), yards(b[best + 1])
        if bestD <= Tr.BEND_YARDS or (apart and dn and dn <= apart) then best = best + 1 end
    end
    t.bendI = best
    if best >= #b then t.bendOut = nil; return nil end
    local rest = {}
    for j = best + 1, #b do rest[#rest + 1] = b[j] end
    t.bendOut = {p = b[best], rest = rest}
    return t.bendOut
end
Tr.bendAhead = bendAhead

-- ROUTE-26a (12-08: "why is shortest path so far off of the road? i have it set at 200 %"; his pick "3.a."): PlanRoute's
-- walks follow no road (its API searches them without a journey's preferences), so a walk of ours borrows the road
-- from its journey: with its Follow roads on, a journey of ours to the walk's end runs (its arrow and map marks are
-- held back already, JOURNEY-09) until its guidance gives the walk it found, at most Tr.ROAD_WAIT s; that walk, when it
-- ends within Tr.ROAD_END yd of ours, becomes the walk's bends (ROUTE-26 leads along them), and the journey is cancelled.
-- Once a walk (l.roads); none for a walk's end within Tr.ROAD_SHORT yd.
local function walkEnd(t, i)
    local l = t.legs and t.legs[i]
    if not (l and l.mode == 'walk') then return nil end
    return l.to or (i == #t.legs and t.place) or nil
end
local function roadsStep(t)
    if road and (road.trip ~= trip or road.leg ~= (t.legs and t.legs[t.legI])) then roadEnd('the walk is over') end
    if road then
        local l = road.leg
        local g = FS.game.spfRoad()
        local w = g and g.owner == Tr.OWNER and g.waypoints
        if w and #w > 1 then
            local d = dist(w[#w], road.to)
            if d and d <= Tr.ROAD_END then
                local b = {}
                for j = math.max(1, math.min(#w, g.index or 1)), #w do b[#b + 1] = w[j] end
                l.bends, l.roads = b, 'read'
                t.bendLeg, t.bendI, t.bendAt, t.bendOut = nil, nil, nil, nil
                roadEnd()
                note('walk on its roads', #b .. ' bends')
                Tr:announce('bend', t.id)
            else
                l.roads = 'elsewhere'
                roadEnd(d and string.format('its road ends %d yd from the walk\'s', math.floor(d + 0.5))
                        or 'its road ends elsewhere')
            end
        elseif now() - road.at >= Tr.ROAD_WAIT then
            l.roads = 'none'
            roadEnd('no road in time')
        end
        return
    end
    local l = t.legs and t.legs[t.legI]
    if not (l and l.mode == 'walk' and not l.roads) or FS.game.spfSetting('followRoads') ~= true then return end
    if l.roadAt and now() - l.roadAt < Tr.REPLAN then return end
    local to = walkEnd(t, t.legI)
    local d = to and yards(to)
    if not d then return end
    if d <= Tr.ROAD_SHORT then l.roads = 'short'; return end
    l.roadAt = now()
    local r = {trip = t, leg = l, to = to, at = now()}
    road = r                                                  -- before it starts: its change notice may come at once
    if not spf('Navigate', Tr.OWNER, to.map, to.x / 100, to.y / 100, (l.text ~= '' and l.text) or t.title) then
        if road == r then road = nil end
        return
    end
    FS.game.spfWatch()
    note('reading its road', l.text)
    local function look()                            -- its guidance looked at until this read ends, standing still too
        if road ~= r or trip ~= t then return end
        roadsStep(t)
        if road == r then Tr:after(Tr.ROAD_POLL, look, 'road') end
    end
    Tr:after(Tr.ROAD_POLL, look, 'road')
end

-- Whether nobody stands at a leg's place (our pin goes there): a walk's end but a flight master's.
local function legPinnable(t, i)
    local l = t.legs[i]
    if not l then return not npcNear(t.place) end                                    -- ROUTE-20l
    if l.mode ~= 'walk' then return false end
    if i == #t.legs then return not npcNear(t.place) end
    local nxt = t.legs[i + 1]
    if not (nxt and nxt.mode == 'flight') then return true end
    local fm = Tr.flightMasterOf(nxt)                       -- ROUTE-20m: a flight master far off takes our pin (20l)
    return fm == nil or not npcNear(fmPlace(fm))
end
local function legsLeft(t)
    local s = 0
    for i = t.legI or 1, #(t.legs or {}) do s = s + (t.legs[i].seconds or 0) end
    return s
end

-- The leg under way done: the next one leads; a later one's end reached first (he went on himself), the one after it.
local function legsStep()
    local t = trip
    if not (t and t.mode == 'legs') then return end
    if t.noWay and not t.planning and now() - (t.plannedAt or 0) >= Tr.NO_WAY then plan(t) end
    if not t.legs then return end
    local pinY = Tr:setting('pinYards')
    for k = #t.legs, t.legI, -1 do
        local l = t.legs[k]
        local d = l.to and yards(l.to)
        if d and d <= (Tr.RIDES[l.mode] and Tr.RIDE_YARDS or pinY) then
            for i = t.legI, k do note('leg done', t.legs[i].text) end
            t.legI = k + 1
            Tr:announce('legs', t.id)
            break
        end
    end
    -- he went another way (another continent than the leg under way starts and ends on, or away from both ends of a
    -- ride: a flight to another point, the teleport not cast): its route is worked out again
    local l = t.legs[t.legI]
    local here = FS.ask('Travel', 'here')
    if l and here and here.continent and not t.planning and now() - (t.plannedAt or 0) >= Tr.REPLAN then
        local cf, ct = world(l.from), world(l.to)
        local off = (cf or ct) and cf ~= here.continent and ct ~= here.continent
        if not off and Tr.RIDES[l.mode] then
            local df, dt = l.from and yards(l.from), l.to and yards(l.to)
            off = (df or dt) ~= nil and (not df or df > 2 * Tr.RIDE_YARDS) and (not dt or dt > 2 * Tr.RIDE_YARDS)
        end
        if off then
            note('planned again', 'he is off the route')
            plan(t)
        end
    end
end

-- ROUTE-28 (12-15, Grimsby in Ironforge, Shortest Path's way to the Wetlands' Fen Creepers a 4.4 min ride out of the
-- gate and over the mountains: "why is it having me run out of iron forge to get to the wetlands when i have the flight
-- path for the 1 millionth time"; JOURNEY-13e's "fly from where he stands into the zone's own flight point" for every
-- trip): a way Shortest Path works out that only walks, to a place on another map than he stands on, flies instead when
-- he knows a flight point on the place's own map (Travel's flight legs: the walk to the flight master, the flight, the
-- walk on), unless its walk takes less than Tr.FLY_OVER_WALK of the flight's time (a step over a zone's border).
Tr.FLY_OVER_WALK = 0.5
function Tr.flyInstead(t, legs, seconds)
    if not (t and t.place and t.place.map and #legs > 0) then return nil end
    for _, l in ipairs(legs) do if l.mode ~= 'walk' then return nil end end
    local here = FS.ask('Travel', 'here')
    if not (here and here.map) or here.map == t.place.map then return nil end
    local p = FS.ask('Travel', 'flightPlan', t.place, true)
    if not (p and p.seconds and p.legs) then return nil end
    if (tonumber(seconds) or 0) < p.seconds * Tr.FLY_OVER_WALK then return nil end
    return p
end

Tr:listen('Game.spfPlanned', function(tok, route, reason)
    local t = trip
    if not (t and t.planning == tok) then return end
    t.planning, planCancel = nil, nil
    if not (route and route.legs and #route.legs > 0) then
        t.noWay = reason or 'none'
        note('no way found', reason)
        -- UI-14b (11-20: "nothing happens at all"): no way yet: the arrow points straight at it, and says so
        FS.game.say(string.format('Shortest Path found no way to %s yet: the arrow points straight at it.', tostring(t.title)))
        Tr:announce('legs', t.id)
        Tr.update()
        return
    end
    local legs = {}
    for _, l in ipairs(route.legs) do if l.to or l.from then legs[#legs + 1] = l end end
    local fly = Tr.flyInstead(t, legs, route.seconds)                                       -- ROUTE-28
    if fly then
        note('flies instead', string.format('%s to %s, %d min, its walk %d min', tostring(fly.from), tostring(fly.dest),
                                            math.floor(fly.seconds / 60 + 0.5), math.floor((route.seconds or 0) / 60 + 0.5)))
        legs, t.own, t.fly = fly.legs, true, true
        t.legs, t.legI, t.seconds = legs, 1, fly.seconds
    else
        t.legs, t.legI, t.seconds = legs, 1, route.seconds
    end
    roadEnd()                                                                                -- ROUTE-26a
    note('our legs lead', #legs .. ' legs')
    Tr:announce('legs', t.id)
    Tr.update()
end)

-------------------------------------------------------------------------------- the big button's leg (ROUTE-05)
-- Its journey under way, read twice a second at most (a copy each read).
local journeyMemo, journeyAt
local function journey()
    if not (journeyAt and now() - journeyAt < Tr.WAY_EVERY) then journeyAt, journeyMemo = now(), FS.game.spfJourney() end
    return journeyMemo
end

-- The leg under way: ours, or the first of its journey when it guides a trip of ours.
local function legNow()
    if not trip then return nil end
    if trip.mode == 'legs' then return trip.legs and trip.legs[trip.legI] or nil end
    local j = journey()
    if j and j.owner == Tr.OWNER then return j.legs[1] end
    return nil
end

local function hearthSlot()
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if FS.game.itemId(e.item) == Tr.HEARTHSTONE then return bag, slot end
        end
    end
    return nil
end
-- ROUTE-05b (11-23: every press "Item is not ready yet"): off its cooldown as the client reads it; one that cannot say
-- counts as ready.
function Tr.hearthReady()
    local start, dur = FS.game.itemCooldown(Tr.HEARTHSTONE)
    if start == nil then return true end
    if start > 0 and dur > 2 and start + dur > now() then return false end
    return true
end

-- JOURNEY-13c (12-02, Darkshire: "my hearth is in iron forge why is it having me fly there", the plan's way to the
-- Wetlands a flight to Ironforge from Felicia Maline): whether his Hearthstone, in the bags, off its cooldown and bound
-- nearer a place than he is, starts the quicker way there by our minutes (ROUTE-06c), a minute counted for its cast and
-- the loading (ours); the minutes it saves and the bind's name. Never when Shortest Path's trips may not take it.
-- JOURNEY-13h: `planWay`, the plan's own minutes for the leg, is the way from here where ours have none (across the sea).
Tr.HEARTH_MINUTES = 1
function Tr.hearthHelps(dest, planWay)
    if not (dest and dest.map and dest.x) then return nil end
    -- 13h asks it more often (a leg short of its start too): the held count (one shared read), never a walk of the bags
    if (FS.ask('Characters', 'count', Tr.HEARTHSTONE, 'bags') or 0) <= 0 or not Tr.hearthReady() then return nil end
    local db = FS.game.addonDB('ShortestPathForeverDB')
    if db and db.useHearthstone == false then return nil end
    local bind, name = FS.ask('Travel', 'bindPlace')
    if not (bind and bind.map) then return nil end
    local fromBind = FS.ask('Travel', 'minutesBetween', bind, dest)
    local fromHere = FS.ask('Travel', 'minutes', dest) or tonumber(planWay)
    if not (fromBind and fromHere) then return nil end
    local saves = fromHere - (fromBind + Tr.HEARTH_MINUTES)
    if saves <= 0 then return nil end
    return saves, name
end
Tr:answer('hearthHelps', function(dest, planWay) return Tr.hearthHelps(dest, planWay) end)

-- ROUTE-05a (11-18: "hearthstone is a good addition"): when the leg under way is the Hearthstone the To do uses it;
-- ROUTE-05d (11-27: "shortest path already uses teleport"): when it is one of his teleports, the To do casts it. Both take
-- the button over his pick (`button`), as the leg is the trip's own.
function Tr.actRows()
    local l = legNow()
    local want
    if l and l.mode == 'teleport' and not FS.ask('Travel', 'flying') then
        local text = tostring(l.text or '')
        local stone = FS.ask('Item data', 'name', Tr.HEARTHSTONE) or 'Hearthstone'
        if text:find(stone, 1, true) then
            local bag, slot = hearthSlot()
            if bag and Tr.hearthReady() then
                want = {key = 'hearth', need = {words = 'Use your Hearthstone', urgency = 'now', button = true, look = 'inn',
                    act = {type = 'item', item = 'item:' .. tostring(Tr.HEARTHSTONE)},   -- OTHER-19
                    why = string.format('The quickest way to %s starts with your Hearthstone (ROUTE-05a)', tostring(trip.title))}}
            end
        else
            local name
            for _, n in ipairs(teleports()) do if text:find(n, 1, true) and (not name or #n > #name) then name = n end end
            if name then
                local busy = FS.game.casting and FS.game.casting()
                local left = trip.mode == 'legs' and legsLeft(trip) or nil
                want = {key = 'teleport', need = {words = 'Cast ' .. name, urgency = 'now', button = true, look = 'inn',
                    act = (not busy) and {type = 'spell', spell = name} or nil, wait = busy and 'Casting' or nil,
                    why = string.format('The quickest way to %s starts with %s%s (ROUTE-05d)', tostring(trip.title), name,
                        left and left > 0 and string.format(', about %d min in all', math.floor(left / 60 + 0.5)) or '')}}
            end
        end
    end
    for _, k in ipairs({'hearth', 'teleport'}) do if not (want and want.key == k) then Tr:drop(k) end end
    if want then Tr:need(want.key, want.need) end
end

------------------------------------------------------------------------------- Shortest Path's own guidance
-- ROUTE-12a/12g (Shortest Path's part): in the destination's town (the same capital, or within farYards of it in a
-- town) ours takes over: its guidance is paused, again whenever it comes back; one that will not pause ends, and our
-- arrow leads.
local function handOver()
    if not (trip and trip.mode == 'spf') then return end
    local d = FS.ask('Travel', 'yards', trip.place)
    local here = FS.ask('Travel', 'here') or {}
    local capital = FS.game.CAPITALS[here.map or 0] and here.map == trip.place.map
    if not (FS.ask('Travel', 'inTown') and (capital or (d and d <= Tr:setting('farYards')))) then return end
    local t = now()
    if trip.handed and repausedAt and t - repausedAt < Tr.REPAUSE then return end
    if trip.handed and spf('Active') ~= true then return end
    repausedAt = t
    if spf('Pause', Tr.OWNER) then
        if not trip.handed then note('handed over in its town', 'its guidance paused') else note('paused again') end
        trip.handed = true
        Tr:announce('handed', trip.id)
    elseif not trip.handed and not FS.game.fighting then
        note('it would not pause in its town')
        cancel('would not pause in its town')
    end
end

-- Its guidance changed: a trip of ours it no longer runs ended there (he cleared it, or another guide took over), and
-- is not sent again for the same row.
local function itChanged()
    if trip and trip.mode == 'legs' then                                                     -- ROUTE-26a
        if road then roadsStep(trip)
        elseif spf('CurrentStop', Tr.OWNER) ~= nil then spf('Cancel', Tr.OWNER); note('road not read', 'its journey left over') end
        return
    end
    if not (trip and trip.mode == 'spf') then return end
    local stop, why = spf('CurrentStop', Tr.OWNER)
    if stop ~= nil or why == 'loading' then return end
    local reason = spf('Ended', Tr.OWNER)
    given = trip.id
    local id = trip.id
    trip = nil
    note('lost', reason or 'ended there')
    Tr:announce('ended', id, reason or 'ended there')
end

-------------------------------------------------------------------------------------------- what leads now
-- The way the trip leads now (the compass, the minimap trail, the beacon's words): {id, place, words, mode, left
-- (minutes), n, of, goal}; nothing when no trip of ours runs or ours leads its last stretch as any near place.
-- UI-23 (11-11: "while Shortest Path Forever leads a trip of ours ... ours shows its step") for its own guidance.
local wayMemo, wayAt
function Tr.way()
    local cw = FS.ask('Circuits', 'way')                   -- ROUTE-09: round the picked farm spot, its point
    if cw then return cw end
    local t = trip
    if not t then return nil end
    if t.mode == 'legs' then
        if t.planning and not t.legs then
            return {id = t.id, place = t.place, words = 'Shortest Path is finding the way...', finding = true, goal = t.title}
        end
        if t.noWay or not t.legs then return {id = t.id, place = t.place, words = t.title, noWay = t.noWay, goal = t.title} end
        local l = t.legs[t.legI]
        if not l then return {id = t.id, place = t.place, words = t.title, left = 0, goal = t.title} end
        local text = (l.text ~= '' and l.text) or t.title
        local f = flightAhead(t, t.legI)                                                      -- ROUTE-20m
        local fm = f and Tr.flightMasterOf(f)
        if fm then text = flightWords(fm, f) end                                            -- ROUTE-20o
        local bend = bendAhead(t, t.legI)                                                     -- ROUTE-26
        local last = legPlace(t, t.legI)
        local rest
        if bend then
            rest = {}
            for _, p in ipairs(bend.rest) do rest[#rest + 1] = p end
            rest[#rest + 1] = last
        end
        return {id = t.id, place = bend and bend.p or last, bends = rest, words = text, mode = l.mode, n = t.legI,
                of = #t.legs, left = legsLeft(t) / 60, goal = t.title, npc = fm and fm.npc or nil}
    end
    if t.handed then return nil end
    if not (wayAt and now() - wayAt < Tr.WAY_EVERY and wayMemo and wayMemo.id == t.id) then
        wayAt = now()
        local j = journey()
        local l = j and j.owner == Tr.OWNER and j.legs[1] or nil
        local bend = FS.game.spfBend()
        wayMemo = {id = t.id, place = bend or (l and l.to) or t.place, words = (l and l.text ~= '' and l.text) or t.title,
                   mode = l and l.mode, left = j and j.left and j.left / 60 or nil, goal = t.title, spf = true}
    end
    return wayMemo
end

local function progress(r)
    local t = trip
    if not t then return end
    if t.mode == 'spf' then
        handOver()
        if t.handed and trip then pinFor(r, t.place, r.words) end         -- the trip's own place in its town keeps its pin
        return
    end
    legsStep()
    if trip ~= t then return end
    if t.legs and not t.noWay then
        roadsStep(t)                                                                         -- ROUTE-26a
        local was = t.bendI                                                                -- ROUTE-26: the HUD's arc
        bendAhead(t, t.legI)
        if t.bendI ~= was and t.bendLeg == t.legI then Tr:announce('bend', t.id) end
        local p = legPlace(t, t.legI)
        if legPinnable(t, t.legI) then
            local l = t.legs[t.legI]
            local f = flightAhead(t, t.legI)
            local fm = f and Tr.flightMasterOf(f)
            local words = l and l.text ~= '' and l.text or r.words
            if fm then                                                                         -- ROUTE-20o
                local full, dest = flightWords(fm, f)
                words = dest and ('Flight master: fly to ' .. dest) or full
            end
            pinFor(r, p, words)
        else
            clearPin(false)
        end
        -- ROUTE-04: the trip's own place reached, its legs done: it ends there
        if t.legI > #t.legs then
            local d = yards(t.place)
            if d and d <= Tr:setting('pinYards') then
                reached = t.id
                cancel('arrived')
                clearPin(false)
            end
        end
    elseif t.noWay then
        pinFor(r, t.place, r.words)
    end
end

function Tr.update()
    if FS.ask('Travel', 'flying') then return end          -- UI-45a: nothing asked on a flight; landing runs this again
    local r = FS.ask('Director', 'leading')
    if r and r.owner == Tr.name then                       -- its own row (the Hearthstone, a teleport) leads: the trip runs on
        -- ROUTE-05e (12-05, "why does the only thing lennas companion say is to hearth when we are right in the middle of questing"; her debug: a trip planned for her
        -- own Party step while Level a friend was off a minute, its row gone when she followed again, and its Hearthstone
        -- row leading her To do on its own for 15 min): only while the row it was planned for is still on the list
        local settling = restoredAt and now() - restoredAt < Tr.SETTLE                -- UI-47: the list comes back a beat later
        if trip and not settling and FS.ask('Director', 'hasRow', trip.id) == false then
            cancel('its row is gone')
            clearPin(true)
            given, reached, reachedPin = nil, nil, nil
        end
        if trip then progress(r) end
        Tr.actRows()
        return
    end
    if not (r and r.place and r.place.map and r.place.x) then
        if restoredAt and now() - restoredAt < Tr.SETTLE then return end     -- UI-47: the list comes back a beat later
        cancel('nothing leads')
        clearPin(true)
        given, reached, reachedPin = nil, nil, nil
        Tr.actRows()
        return
    end
    -- ROUTE-09: at the picked farm spot its circuit leads (our pin on its point); Shortest Path's trip there ends
    local cw = r.id == 'Farming:pick' and FS.ask('Circuits', 'way')
    if cw then
        if trip then cancel('the circuit leads') end
        pinFor(r, cw.place, cw.words)
        Tr.actRows()
        return
    end
    -- FARM-33: a far trip to the pick ends at its circuit's spot nearest him
    local entry = r.id == 'Farming:pick' and FS.ask('Circuits', 'entry')
    if entry then r.place = entry end
    if given and given ~= r.id then given = nil end
    if reachedPin and reachedPin.id ~= r.id then reachedPin = nil end
    if reached then
        if reached == r.id then
            cancel('arrived')
            clearPin(false)
            Tr.actRows()
            return
        end
        reached = nil
    end
    if trip and trip.id == r.id and trip.sig == sigOf(r.place) then
        progress(r)
    elseif FS.game.spf() and Tr.far(r.place) then
        if given ~= r.id then
            if trip then cancel('the way moved on') end
            if send(r) then progress(r) end
        end
    elseif not FS.game.spfCanPlan() and Tr.far(r.place) and ownLegs(r) then                      -- ROUTE-01c
        progress(r)
    else
        cancel('near')                     -- ROUTE-12i: a near place leads now; its trip ends, ours shows the way
        pinFor(r, r.place, r.words)
    end
    Tr.actRows()
end

-------------------------------------------------------------------------------- the flight at the flight master
-- The flight the trip takes next: {slot, name, seconds} of the flight map's node he has (REACHABLE) nearest that
-- flight's end (ROUTE-17, ROUTE-23). Ours: the leg under way or the next; its own: the first two of its journey.
local function flightLeg()
    if not trip then return nil end
    if trip.mode == 'legs' then
        for i = trip.legI or 1, math.min((trip.legI or 1) + 1, #(trip.legs or {})) do
            if trip.legs[i].mode == 'flight' then return trip.legs[i] end
        end
        return nil
    end
    local j = FS.game.spfJourney()
    if not (j and j.owner == Tr.OWNER) then return nil end              -- a trip of another addon's is left to him
    for i = 1, math.min(2, #j.legs) do if j.legs[i].mode == 'flight' then return j.legs[i] end end
    return nil
end
function Tr.flightNode()
    local l = flightLeg()
    if not (l and l.to) then return nil end
    local best, bd
    for _, n in ipairs(FS.game.taxiMapNodes()) do
        if n.type == 'REACHABLE' and n.map and n.x then
            local d = dist(l.to, n)
            if d and d <= Tr.FLIGHT_MATCH and (not bd or d < bd) then best, bd = n, d end
        end
    end
    if not best then return nil end
    return {slot = best.slot, name = best.name, seconds = l.seconds}
end
-- ROUTE-17 (11-24: "can you automatically take flight paths you recommend?"): at the flight master the flight of our trip
-- is taken. ROUTE-17a: the switch, on at first. Never with Shift held (his choice), in the gamepad style (OTHER-14f) or
-- in a fight.
function Tr.takeFlight()
    if not Tr:setting('flights') then return nil end
    if FS.game.shiftDown() or FS.game.inCombat() or FS.game.gamepad() then return nil end
    local node = Tr.flightNode()
    if not node then return nil end
    FS.game.takeTaxi(node.slot)
    note('flight taken', node.name)
    return node.slot
end
Tr:listen('TAXIMAP_OPENED', function() Tr:after(0.6, Tr.takeFlight, 'flight') end)

------------------------------------------------------------------------------- kept over a reload (UI-47)
-- UI-47 (11-23, the whole-process review): the trip (the row it is for, its legs), the row whose trip he ended there (not
-- sent again by itself), our pin and the waypoint it replaced are kept over a /reload or a logout and taken back at that
-- character's next login within 30 minutes. A trip of Shortest Path's own guidance is taken back only while it still runs
-- ours; our pin only while the game still shows it.
local function copyOf(t)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copyOf(v) end
    return out
end
-- ROUTE-26, DATA-30 (the saved file's constant limit): a walk's bends are kept as one string, "map:x:y;..."
local function packBends(legs)
    for _, l in ipairs(legs or {}) do
        if type(l.bends) == 'table' then
            local parts = {}
            for _, p in ipairs(l.bends) do parts[#parts + 1] = string.format('%d:%.2f:%.2f', p.map, p.x, p.y) end
            l.bends, l.bendsPacked = nil, table.concat(parts, ';')
        end
    end
    return legs
end
local function unpackBends(legs)
    for _, l in ipairs(type(legs) == 'table' and legs or {}) do
        if type(l) == 'table' and type(l.bendsPacked) == 'string' then
            local b = {}
            for m, x, y in l.bendsPacked:gmatch('(%d+):([%d%.%-]+):([%d%.%-]+)') do
                b[#b + 1] = {map = tonumber(m), x = tonumber(x), y = tonumber(y)}
            end
            l.bends, l.bendsPacked = (#b > 0) and b or nil, nil
        end
    end
end
Tr.packBends, Tr.unpackBends = packBends, unpackBends
Tr.def.beforeSave = function(m)
    local s = m:charSaved()
    if not s then return end
    local t = trip and {id = trip.id, sig = trip.sig, title = trip.title, place = copyOf(trip.place), mode = trip.mode,
                        handed = trip.handed, legs = packBends(copyOf(trip.legs)), legI = trip.legI, seconds = trip.seconds,
                        own = trip.own, fly = trip.fly} or nil                                -- ROUTE-01c, ROUTE-28
    s.keep = {at = FS.game.time(), trip = t, given = given, reached = reached, replaced = copyOf(replaced),
              pinned = pinned, pinnedPlace = copyOf(pinnedPlace), pinnedRow = copyOf(pinnedRow)}
end
local function restore()
    local s = Tr:charSaved()
    local k = s and s.keep
    if type(k) ~= 'table' or FS.game.time() - (tonumber(k.at) or 0) > Tr.KEEP_FOR then return end
    given, reached, replaced = k.given, k.reached, k.replaced
    if k.pinned and k.pinnedPlace and sameSpot(FS.game.userWaypoint(), k.pinnedPlace) then
        pinned, pinnedPlace, pinnedRow = k.pinned, k.pinnedPlace, k.pinnedRow
    end
    local t = k.trip
    if type(t) == 'table' and t.id and t.place then
        if t.mode == 'legs' then
            trip = t
            unpackBends(t.legs)                                                            -- ROUTE-26
            if not t.legs then t.noWay, t.plannedAt = 'not planned before the reload', 0 end
            spfHide(true)
            FS.game.spfWatch()                                    -- ROUTE-26a: a journey of ours it resumes is ended
        elseif t.mode == 'spf' then
            local stop, why = spf('CurrentStop', Tr.OWNER)
            if stop ~= nil or why == 'loading' then trip = t; FS.game.spfWatch() end
        end
    end
    restoredAt = now()
    note('taken back after a reload', trip and trip.title)
end
Tr.def.init = function() restore() end
Tr.def.off = function() cancel('switched off'); clearPin(true); Tr:drop('hearth'); Tr:drop('teleport') end

--------------------------------------------------------------------------------------------------------- asks
Tr:answer('trip', function()
    if not trip then return nil end
    return {id = trip.id, title = trip.title, handed = trip.handed or nil, mode = trip.mode,
            guided = (trip.mode == 'spf' and not trip.handed) or nil, legs = trip.legs and #trip.legs or nil, leg = trip.legI,
            own = trip.own or nil}                                                     -- ROUTE-01c
end)
Tr:answer('way', Tr.way)
-- UI-58's strip: the legs from the one under way, the last two done struck through, the time left and how far in.
-- UI-58b (12-07, Brightwell's trip to Darnassus: "it started wiht "Hearth"..... then "run to the docks"..... then "Take a boat".... then "f***ing run thousands of yards".... this has to END. you have to tell me somewhere the FINAL destination so i can decide whether or not to take the full trip"): the strip names the trip's final place (its zone)
-- and what waits there, from its first leg; Shortest Path's legs too, when it guides a far trip of ours.
Tr:answer('strip', function()
    local t = trip
    if not t then return nil end
    local where = t.place and FS.game.mapName(t.place.map) or nil
    if t.mode == 'spf' then
        if t.handed then return nil end
        local j = journey()
        local out = {goal = t.title, where = where, id = t.id, legs = {}, done = {}, part = 0}
        if j and j.owner == Tr.OWNER then
            for _, l in ipairs(j.legs or {}) do out.legs[#out.legs + 1] = {mode = l.mode, text = l.text, seconds = l.seconds} end
            out.left = j.left
            t.spfMost = math.max(tonumber(t.spfMost) or 0, tonumber(j.left) or 0)
            if t.spfMost > 0 and j.left then out.part = math.max(0, math.min(1, 1 - j.left / t.spfMost)) end
        end
        return out
    end
    if not (t.legs and t.legI) then return nil end
    local out = {goal = t.title, where = where, id = t.id, legs = {}, done = {}, left = legsLeft(t)}
    local total = 0
    for i, l in ipairs(t.legs) do
        total = total + (l.seconds or 0)
        local e = {mode = l.mode, text = l.text, seconds = l.seconds}
        if i >= t.legI then out.legs[#out.legs + 1] = e elseif i >= t.legI - 2 then out.done[#out.done + 1] = e end
    end
    out.part = total > 0 and math.max(0, math.min(1, 1 - out.left / total)) or 0
    return out
end)
Tr:answer('flightNode', Tr.flightNode)
-- Our map pin and the row it is for (the beacon's words); nothing while the game's pin is not ours.
Tr:answer('pin', function()
    if not pinnedRow then return nil end
    local out = {}
    for k, v in pairs(pinnedRow) do out[k] = v end
    return out
end)
Tr:answer('log', function(n)
    local s = Tr.section and Tr.section.logs and Tr.section.logs.who or {}
    local out = {}
    for i = math.max(1, #s - (n or Tr.LOG_SHOWN) + 1), #s do out[#out + 1] = s[i] end
    return out
end)
Tr:answer('debug', function()
    local legs
    if trip and trip.legs then
        legs = {}
        for i, l in ipairs(trip.legs) do
            legs[i] = string.format('%s%s: %s, %d s', i == trip.legI and '> ' or '', tostring(l.mode), tostring(l.text),
                                    tonumber(l.seconds) or 0)
                .. (l.bends and string.format(', %d bends', #l.bends) or '') .. (l.roads and (', road ' .. l.roads) or '')  -- ROUTE-26a
        end
    end
    local lines = {}
    for _, e in ipairs(FS.ask('Trips', 'log') or {}) do
        lines[#lines + 1] = string.format('%s %s%s%s', tostring(e.at), e.what, e.why and (' (' .. e.why .. ')') or '',
            e.zone and (' · ' .. e.zone) or '') .. (e.guided and ' · its guidance on' or '')
    end
    return {spf = FS.game.spf() ~= nil, plans = FS.game.spfCanPlan(), legsOurs = Tr:setting('legsOurs'),
            trip = trip and {id = trip.id, title = trip.title, mode = trip.mode, handed = trip.handed, planning = trip.planning ~= nil,
                             noWay = trip.noWay, legs = legs, road = road and true or nil} or nil,
            given = given, pinned = pinned, replaced = replaced and sigOf(replaced) or nil, held = hidden, who = lines}
end)

for _, e in ipairs({'Director.list', 'Travel.changed', 'PLAYER_REGEN_ENABLED'}) do Tr:listen(e, function() Tr.update() end) end
Tr:listen('Travel.moved', function()
    pinReached()
    if trip and FS.ask('Director', 'leading') then Tr.update() end
end)
Tr:listen('Game.spfChanged', itChanged)
Tr:listen('Circuits.point', function() Tr.update() end)
Tr:listen('Head marks.shown', function() FS.queue(Tr, 'disc shown', Tr.update) end)          -- ROUTE-20n
Tr:listen('Travel.arrived', function(owner, key)
    local id = tostring(owner) .. ':' .. tostring(key)
    reached = id
    if trip and trip.id == id then cancel('arrived') end
    clearPin(false)
end)
for _, e in ipairs({'Characters.bags', 'Characters.spells', 'BAG_UPDATE_COOLDOWN', 'UNIT_SPELLCAST_STOP'}) do
    Tr:listen(e, function() Tr.actRows() end)
end
-- ROUTE-21: his Stop ends a trip taken back after a reload at once
Tr:listen('Companion.stop', function() restoredAt = nil end)
Tr:listen('Core.ready', function() if trip and trip.mode == 'legs' then spfHide(true) end end)
