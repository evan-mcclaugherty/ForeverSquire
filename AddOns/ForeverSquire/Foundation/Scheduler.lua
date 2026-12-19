-- ForeverSquire foundation: Scheduler (squire/spec/foundation.md).
-- Runs work within a time budget a frame, never in a fight unless the task says it may. Its frame handler is on only
-- while tasks wait. Every repeating timer is listed by owner and label, so nothing runs on a clock unseen.
local _, FS = ...
local Sched = {}
FS.sched = Sched

local tasks = {}
local parked = {}              -- OTHER-11e: the town's work, waiting while he is out of a town
local running = false
-- OTHER-11e: the modules (or a module's labels) whose work is the town's
Sched.REST = {Professions = true, Tailoring = true, ['Craft routes'] = true, Buying = true, Potions = true,
              ['First Aid'] = true, Cooking = true, Camping = true, Crafting = true, ['Crafts to sell'] = true,
              Enchanting = true, Gold = true, Bank = true, ["Merchant's Favor"] = true, ['Job board'] = true,
              Gear = {['house gear'] = true, ['crafted gear'] = true}}
-- A town entered or left: for Sched.GRACE seconds nothing rests (the rows of the town he left go, the new one's come).
Sched.GRACE = 2
local graceUntil = 0
local function rests(t)
    local r = Sched.REST[t.m.name]
    if not r or (FS.game and FS.game.now() < graceUntil) or not (FS.fieldRest and FS.fieldRest()) then return false end
    return r == true or (type(r) == 'table' and r[t.label] == true)
end
-- The town's work back in the queue (a town entered, a vendor opened, a press, a mode changed).
function Sched.unpark()
    if #parked == 0 then return end
    for i = 1, #parked do tasks[#tasks + 1] = parked[i] end
    parked = {}
    Sched.wake()
end
function Sched.parked() return #parked end
Sched.used = {}                -- milliseconds of task work, by module, this session
Sched.repeaters = {}           -- id -> {owner, label, seconds}
local nextId = 0

local function anyRunnable(fight)
    for i = 1, #tasks do
        if not fight or tasks[i].combat then return true end
    end
    return false
end

local function stopFrame()
    if running then
        running = false
        FS.game.offFrame()
    end
end

function Sched.wake()
    if running or #tasks == 0 or not FS.game then return end
    if not anyRunnable(FS.game.inCombat()) then return end
    running = true
    FS.game.onFrame(Sched.frame)
end

-- fn is called once a frame, within the budget, until it returns nothing.
function Sched.task(m, fn, opts)
    assert(type(fn) == 'function', 'a task is a function')
    tasks[#tasks + 1] = {m = m, fn = fn, label = opts and opts.label or 'task', combat = opts and opts.combat or false,
                         first = opts and opts.first or false}
    Sched.wake()
end

-- OTHER-11h (12-01: "why is there such a delay in the companion? selling, mailing, auction house? when i press the todo
-- button.... it takes so long before it changes to the next thing"): the frame's budget went to the tasks in the order
-- they were queued, so a long one at the front (the house's gear pass, hundreds of frames in a town) had it every frame
-- and the bags' claims the To do waits on sat behind it for seconds. Now the tasks marked `first` (the claims, the To
-- do's list) run before the rest, and the rest take turns: whoever ran goes to the back of the line.
function Sched.frame()
    local game = FS.game
    local budget = FS.setting('Core', 'frameBudget') or 4
    local fight = game.inCombat()
    local start = game.ms()
    local current = tasks
    local n = #current
    local order = {}
    for i = 1, n do if current[i].first then order[#order + 1] = current[i] end end
    for i = 1, n do if not current[i].first then order[#order + 1] = current[i] end end
    local waited, ran = {}, {}
    for i = 1, n do
        local t = order[i]
        if t.m.state ~= 'ready' then
            -- a stopped, switched-off or halted module's work goes with it
        elseif rests(t) then
            parked[#parked + 1] = t                                   -- OTHER-11e: it waits for the town
        elseif fight and not t.combat then
            waited[#waited + 1] = t
        elseif game.ms() - start >= budget then
            waited[#waited + 1] = t
        else
            local t0 = game.ms()
            local more = FS.guard(t.m, 'task ' .. t.label, t.fn)
            Sched.used[t.m.name] = (Sched.used[t.m.name] or 0) + (game.ms() - t0)
            if more and t.m.state == 'ready' then ran[#ran + 1] = t end
        end
    end
    local kept = waited
    for i = 1, #ran do kept[#kept + 1] = ran[i] end                  -- who ran goes to the back of the line
    for i = n + 1, #current do kept[#kept + 1] = current[i] end     -- added while this frame ran
    tasks = kept
    if #tasks == 0 or not anyRunnable(game.inCombat()) then stopFrame() end
end

function Sched.waiting() return #tasks end
-- What waits, in order (Send debug, the stutter finder): {'Module: label', ...}
function Sched.labels()
    local out = {}
    for i = 1, #tasks do out[i] = tostring(tasks[i].m.name) .. ': ' .. tostring(tasks[i].label) end
    return out
end
function Sched.isRunning() return running end

function Sched.after(m, seconds, fn, label)
    FS.game.after(seconds, function()
        if m.state == 'ready' then FS.guard(m, 'after ' .. (label or '?'), fn) end
    end)
end

function Sched.every(m, seconds, fn, label)
    nextId = nextId + 1
    local id = nextId
    local r = {owner = m.name, label = label or '?', seconds = seconds}
    Sched.repeaters[id] = r
    local handle
    local function stop()
        if handle then FS.game.cancel(handle) end
        handle = nil
        Sched.repeaters[id] = nil
    end
    handle = FS.game.ticker(seconds, function()
        if m.state ~= 'ready' then stop() return end
        FS.guard(m, 'every ' .. r.label, fn)
    end)
    return {stop = stop}
end

function Sched.repeaterList()
    local out = {}
    for _, r in pairs(Sched.repeaters) do out[#out + 1] = {owner = r.owner, label = r.label, seconds = r.seconds} end
    table.sort(out, function(a, b) return a.owner .. a.label < b.owner .. b.label end)
    return out
end

-- Tasks waiting out a fight start again when it ends.
FS.core:listen('PLAYER_REGEN_ENABLED', function() Sched.wake() end)
-- OTHER-11e: the town's work comes back when the rest ends
for _, e in ipairs({'Travel.town', 'Director.mode', 'MERCHANT_SHOW', 'BANKFRAME_OPENED', 'MAIL_SHOW', 'AUCTION_HOUSE_SHOW',
                    'TRADE_SKILL_SHOW', 'TRAINER_SHOW'}) do
    FS.core:listen(e, function()
        -- the grace only when he comes into or leaves a city (a hub's edge walked in and out changes nothing here)
        if e == 'Travel.town' then
            local city = FS.inCapital and FS.inCapital() == true                    -- 11-30 later: a capital
            -- 11-30 later ("town is extremely choppy" after a reload): the first town after a load is no change
            if Sched.lastCity ~= nil and city ~= Sched.lastCity then graceUntil = FS.game.now() + Sched.GRACE end
            Sched.lastCity = city
        end
        Sched.unpark()
    end)
end
-- 11-30 later: a counter open ends the rest while it stays open (FS.fieldRest)
for open, close in pairs({BANKFRAME_OPENED = 'BANKFRAME_CLOSED', MAIL_SHOW = 'MAIL_CLOSED',
                          AUCTION_HOUSE_SHOW = 'AUCTION_HOUSE_CLOSED', TRADE_SKILL_SHOW = 'TRADE_SKILL_CLOSE',
                          TRAINER_SHOW = 'TRAINER_CLOSED', MERCHANT_SHOW = 'MERCHANT_CLOSED'}) do
    FS.core:listen(open, function()
        if FS.counterSeen then FS.counterSeen(open, true) end
        local here = FS.ask('Travel', 'here')
        FS.counterAt = here and here.map and {map = here.map, x = here.x, y = here.y} or nil      -- FS.nearCounter
        Sched.unpark()
    end)
    FS.core:listen(close, function() if FS.counterSeen then FS.counterSeen(open, false) end end)
end
