-- Exec: every action has one shape (docs/history/REDESIGN.md, round 2): check -> one action -> wait for the game's
-- confirming event (with a timeout) -> retry a set number of times -> give up with a chat line.
-- One action is in flight at a time. The game parts (clock, chat, events) come in through X.env,
-- so this file stays free of game calls and is tested on its own.
--
--   NS.Exec.define{
--       name = 'bank-take',
--       check = function(step) return true end,         -- still right? (false, 'why') skips it
--       act = function(step) ... end,                    -- exactly one game action
--       events = {'BAG_UPDATE_DELAYED'},
--       confirm = function(step, event, ...) return true end,  -- true: done; false, 'why': failed now
--       timeout = 3, retries = 2,
--       press = false,       -- true: the game needs a press for each try, so a retry waits for one
--       say = function(step, why) return 'Could not take ...: ' .. why end,
--   }
local _, NS = ...
local X = {defs = {}, events = {}, busy = nil}
NS.Exec = X

X.env = {now = function() return 0 end, say = function() end}

function X.define(def)
    assert(def.name and def.act, 'an action needs a name and act')
    X.defs[def.name] = def
    for _, e in ipairs(def.events or {}) do X.events[e] = true end
    return def
end

function X.reset() X.defs = {}; X.events = {}; X.busy = nil end

local function finish(result, why)
    local b = X.busy
    X.busy = nil
    if b and b.def.after then pcall(b.def.after, b.step, result, why) end
    return result, why
end

local function giveUp(why)
    local b = X.busy
    local text = b.def.say and b.def.say(b.step, why) or (b.def.name .. ' gave up: ' .. tostring(why))
    X.env.say(text)
    if X.env.onGiveUp then pcall(X.env.onGiveUp, b.def.name, b.step, why, b) end
    return finish('gave up', why)
end

local function try()
    local b = X.busy
    b.tries = b.tries + 1
    b.waitingPress = nil
    b.deadline = X.env.now() + (b.def.timeout or 3)
    local ok, err = pcall(b.def.act, b.step)
    if not ok then return giveUp('error: ' .. tostring(err)) end
    return 'acting'
end

local function retry(why)
    local b = X.busy
    b.lastWhy = why
    if b.tries > (b.def.retries or 2) then return giveUp(why) end
    if b.def.check then
        local ok, w = b.def.check(b.step)
        if not ok then return finish('skip', w) end
    end
    if b.def.press then
        b.waitingPress = true
        b.deadline = nil
        return 'retry on press', why
    end
    return try()
end

-- A press. Returns 'acting', 'skip' (+why), 'busy', or 'retry on press' results.
function X.press(name, step)
    local b = X.busy
    if b then
        if b.waitingPress and b.def.name == name then
            if b.def.check then
                local ok, why = b.def.check(b.step)
                if not ok then return finish('skip', why) end
            end
            return try()
        end
        return 'busy'
    end
    local def = X.defs[name]
    if not def then return 'skip', 'no action ' .. tostring(name) end
    if def.check then
        local ok, why = def.check(step)
        if not ok then return 'skip', why end
    end
    X.busy = {def = def, step = step, tries = 0}
    return try()
end

function X.event(event, ...)
    local b = X.busy
    if not b or b.waitingPress or not b.def.confirm then return end
    local listens = false
    for _, e in ipairs(b.def.events or {}) do if e == event then listens = true; break end end
    if not listens then return end
    local ok, done, why = pcall(b.def.confirm, b.step, event, ...)
    if not ok then return giveUp('error: ' .. tostring(done)) end
    if done then return finish('done') end
    if why then return retry(why) end
end

-- Called often (a ticker): an answer that never came becomes a retry, then a give-up (Q-MAIL-06).
function X.update()
    local b = X.busy
    if b and b.deadline and X.env.now() >= b.deadline then return retry('no answer') end
end

-- Leaving the place (the mailbox shut, the bank closed) ends what was in flight without a retry.
function X.cancel(why)
    if X.busy then return finish('cancelled', why) end
end
