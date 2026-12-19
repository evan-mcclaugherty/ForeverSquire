-- ForeverSquire service: Walks (ROUTE-27). Where each character of his walks on the ground, kept for the app: the ground
-- he has really walked shows where a pit, a hilltop camp or a cave has its one way in, which the straight line the
-- planners measure (ROUTE-06c: a quarter more) cannot know (12-14: "i'm in wetlands and there is this massive hole you
-- can get in and the entrance and exit are in one spot, there are hills you have only one way to get in and i think the
-- quest engine doesn't account for all this traveling"; his "yes build the recorder": Whelgar's Excavation Site, the
-- Angerfang Encampment up in the hills).
-- A point every W.STEP yards while he moves (Travel's reads), never on a flight, dead or a ghost, or in a dungeon; with
-- the height when the game gives one (UnitPosition's third value) and indoors and swimming marked. A walk breaks at a
-- jump (a hearth, a teleport, a summons) and starts a new chunk when the place he is led to changes. Up to W.PER points
-- are packed into one string (DATA-30: the saved file's constants), the oldest chunks dropped past W.MAX; the app keeps
-- every chunk it reads (forever/squire_link.py keep_walks), so the game's own list only bridges the saves.
local _, FS = ...
local W = FS.module('Walks', {
    job = 'Where each character walks on the ground, kept for the app to learn the ways in and around.',
    saved = {version = 1, limit = 700000},
})
W.STEP = 8          -- yd between points (ours)
W.JUMP = 60         -- yd between two reads: a hearth, a teleport, a summons; the walk breaks (ours)
W.PER = 50          -- points in a chunk (ours)
W.MAX = 600         -- chunks kept in the game, the oldest dropped first (the app keeps them all)

-- The walk under way: {key, c, map, t0, tid, tx, ty, hasZ, pts = {point strings}, last = {x, y, z, now, wx, wy}}
local cur

local function round(v) return math.floor(v + 0.5) end

local function store()
    local s = W:saved()
    if not s then return nil end
    s.chunks = s.chunks or {}
    return s
end

-- Where the To do leads him (the arrival place), in world yards on his continent: its id, x, y.
local function target(continent)
    local id, _, _, place = FS.ask('Director', 'arrival')
    if not (id and type(place) == 'table') then return nil end
    local c, x, y = place.continent, place.wx, place.wy
    if not x and place.map and place.x then c, x, y = FS.game.toWorld(place.map, place.x, place.y) end
    if c ~= continent or not x then return id end
    return id, round(x), round(y)
end

-- One chunk: "1|seq|key|continent|map|t0|tx|ty|" then its points, space-separated: the first "x,y[,z]" (yards; the
-- height in tenths), each next "dt,dx,dy[,dz]" from the one before (dt in tenths of a second); a point he made indoors
-- ends in "i", one swimming in "s".
function W.close()
    local c = cur
    cur = nil
    if not c or #c.pts < 2 then return end                                     -- a single point is no walk
    local s = store()
    if not s then return end
    s.seq = (s.seq or 0) + 1
    s.chunks[#s.chunks + 1] = table.concat({'1', s.seq, c.key, c.c, c.map or '', c.t0, c.tx or '', c.ty or ''}, '|')
        .. '|' .. table.concat(c.pts, ' ')
    while #s.chunks > W.MAX do table.remove(s.chunks, 1) end
end

local function flags() return (FS.game.indoors() and 'i' or '') .. (FS.game.swimming() and 's' or '') end

local function start(p, tid, tx, ty, now)
    local z = FS.game.height()
    local x, y = round(p.wx), round(p.wy)
    local zt = z and round(z * 10) or nil
    cur = {key = FS.game.me(), c = p.continent, map = p.map, t0 = FS.game.time(), tid = tid, tx = tx, ty = ty,
           hasZ = zt ~= nil, pts = {x .. ',' .. y .. (zt and (',' .. zt) or '') .. flags()},
           last = {x = x, y = y, z = zt, now = now, wx = p.wx, wy = p.wy}}
end

-- Each of Travel's reads while he moves.
function W.read()
    if FS.game.onTaxi() or FS.game.dead() then W.close(); return end
    local p = FS.game.position()
    if not (p and p.wx and p.continent) then W.close(); return end                 -- a dungeon, no place given
    local now = FS.game.now()
    local tid, tx, ty = target(p.continent)
    if cur and (cur.c ~= p.continent or cur.map ~= p.map or cur.tid ~= tid) then W.close() end
    if cur then
        local l = cur.last
        local d = math.sqrt((p.wx - l.wx) ^ 2 + (p.wy - l.wy) ^ 2)
        if d > W.JUMP then W.close()
        elseif d < W.STEP then return end
    end
    if not cur then start(p, tid, tx, ty, now); return end
    local l = cur.last
    local x, y = round(p.wx), round(p.wy)
    local s = round((now - l.now) * 10) .. ',' .. (x - l.x) .. ',' .. (y - l.y)
    local zt
    if cur.hasZ then
        local z = FS.game.height()
        zt = z and round(z * 10) or l.z
        s = s .. ',' .. (zt - l.z)
    end
    cur.pts[#cur.pts + 1] = s .. flags()
    cur.last = {x = x, y = y, z = zt, now = now, wx = p.wx, wy = p.wy}
    if #cur.pts >= W.PER then                    -- full: the next chunk starts where this one ends, the walk unbroken
        local keep = cur
        W.close()
        start(p, keep.tid, keep.tx, keep.ty, now)
    end
end
W:listen('Travel.moved', W.read)
W:listen('PLAYER_LOGOUT', W.close)                -- Q-SV-02: a reload too; the walk so far is written

W:answer('debug', function()
    local s = store() or {}
    local last = s.chunks and s.chunks[#s.chunks]
    return {chunks = s.chunks and #s.chunks or 0, seq = s.seq, open = cur and #cur.pts or nil,
            height = FS.game.height(), last = last and last:sub(1, 120) or nil}
end)
