-- ForeverSquire foundation: Desktop link (squire/spec/foundation.md).
-- The round trip to the ForeverSquire app. What goes out rides in the saved file, which the game writes only at a
-- reload (Q-SV-01); what comes back is Data/FromApp.lua, which the game reads only at a reload too. So one question
-- to the app takes two reloads, the Sync: "1 of 2" sends it, "2 of 2" brings the answer in (Q-APP-02).
local _, FS = ...
local Link = FS.module('Desktop link', {
    job = 'The round trip to the ForeverSquire app: what goes out at a reload, what comes back, and the Sync.',
    always = true,
    saved = {version = 1, limit = 200000},
    settings = {
        {key = 'waitSeconds', default = 45, min = 15, max = 600, step = 5,
         words = 'Seconds to give the app before Sync 2 of 2, until it has measured its own time'},
    },
})
FS.link = Link

local loginAt = 0
local tickDue = false
Link.TICK = 10
local state = {step = 'idle'}
local RANK = {reload1 = 1, reload2 = 2, waiting = 3, noApp = 4}

local function fromApp() return type(FS.fromApp) == 'table' and FS.fromApp or {} end

local function outbox()
    local s = Link:saved()
    if not s then return nil end
    s.requests = s.requests or {}
    return s.requests
end

local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

-- JOURNEY-19p: the wait in steps of 5 s, so its words change only at the 10 s ticks
function Link.aboutSecs(seconds) return math.max(5, math.ceil((seconds or 0) / 5) * 5) end
local function wordsFor(step, request, seconds)
    if step == 'reload1' then return 'Sync 1 of 2: reload so the app can ' .. (request and request.words or 'answer') end
    if step == 'reload2' then return 'Sync 2 of 2: reload to bring it in' end
    if step == 'waiting' then return 'The app is working on it: Sync 2 of 2 in about ' .. Link.aboutSecs(seconds) .. ' s' end
    if step == 'noApp' then return 'The ForeverSquire app has not answered. Is it running on this PC?' end
    return nil
end

-- Where every open question stands, and the one Sync to show for all of them.
function Link.refresh()
    local requests = outbox()
    if not requests then return end
    local s = Link:saved()
    local app = fromApp()
    local answered, took = app.answered or {}, app.took or {}
    local now = FS.game.now()
    local best, bestReq, bestWait
    local askedAt = {}                                  -- QUEST-13y: a step with a question he asked
    for id, r in pairs(requests) do
        if answered[id] then
            requests[id] = nil
            Link:announce('answered', r.kind, id)
        else
            local step, wait
            if r.session == s.session then
                step = 'reload1'
            elseif (r.tries or 0) >= 2 then
                step = 'noApp'
            else
                wait = (took[r.kind] or Link:setting('waitSeconds')) - (now - loginAt)
                step = wait > 0 and 'waiting' or 'reload2'
            end
            if r.asked then askedAt[step] = true end
            if not best or RANK[step] < RANK[best] or (RANK[step] == RANK[best] and id < bestReq.id) then
                best, bestReq, bestWait = step, r, wait
            end
        end
    end
    local next = {step = best or 'idle', kind = bestReq and bestReq.kind, words = wordsFor(best, bestReq, bestWait),
                  seconds = bestWait and math.max(0, bestWait) or nil, asked = best and askedAt[best] or nil}
    local changed = next.step ~= state.step or next.words ~= state.words or next.asked ~= state.asked
    state = next
    if changed then
        Link:announce('sync', copy(state))
        Link.showSync()
    end
    -- JOURNEY-19p: while the app works, its wait is counted down on the Quick button every Link.TICK seconds, and the
    -- reload is ready the moment the wait is up (one tick waiting at a time)
    if state.step == 'waiting' and state.seconds and not tickDue then
        tickDue = true
        Link:after(math.min(Link.TICK, state.seconds + 0.5), function() tickDue = false; Link.refresh() end, 'sync wait')
    end
end

-- The Sync on the To do: a Now row whose press reloads (a secure /reload, as ArthasForever2's buttons did); greyed while
-- the app works or when it has not answered.
function Link.showSync()
    if state.step == 'idle' then Link:drop('sync'); return end
    local reload = state.step == 'reload1' or state.step == 'reload2'
    -- JOURNEY-19h (12-07, Brightwell: "why is Reload not in the 2nd todo?": a prices question's Sync in the journey's list): a Sync for
    -- anything but his leveling path (prices, plans) is a right-here thing, the Quick button's; the path's stays the To
    -- do's (JOURNEY-18c)
    -- JOURNEY-19i (12-07, Corwin Grimsby at level 9: "why am i not getting the 2nd todo to reload for new plan?": the
    -- journey's own new path, its Sync greyed in the journey's list): every Sync of the addon's own asking is the Quick
    -- button's, the journey's own path too
    -- JOURNEY-19k (12-07, asked "should a new path you ask for from the Menu also put its reload on the 2nd todo?":
    -- "yes the second todo"): a path he asked for too; the To do keeps the journey's step (was: JOURNEY-18c, QUEST-13y)
    -- JOURNEY-19p (12-13, a new leveling path asked in Stormwind, the Quick button "Collect your mail" while the app
    -- worked: "on a sync the 2nd todo needs to show some kind of waiting action button for the 2nd sync"): the wait
    -- says how long, on the Quick button (Director: JOURNEY-19p)
    local words = reload and state.words
        or (state.step == 'waiting' and state.seconds and ('Sync 2 of 2: ready in about ' .. Link.aboutSecs(state.seconds) .. ' s'))
        or 'Sync 2 of 2: reload once the app has answered'
    Link:need('sync', {asErrand = true, words = words,
                       why = 'The app is asked to ' .. tostring(state.kind or 'answer') .. '; the game reads its answer only at a reload',
                       urgency = 'now', act = reload and {type = 'macro', macrotext = '/reload'} or nil,
                       wait = (not reload) and state.words or nil,
                       overShares = nil})                               -- JOURNEY-19k: no Sync leads the To do
end

-- A module's question for the app. Its words finish "reload so the app can ...". Returns the question's id.
-- QUEST-13y (12-03, Party: "i grouped with lenna and the todo won't turn into the sync for a new route": three shares
-- held the To do, QUEST-13r; his pick: "Asked path first"): asked = true for a question he asked by hand
-- (a new path from where he stands): its Sync takes the To do over the share rows.
function Link.request(kind, words, by, asked)
    local requests = outbox()
    if not requests then return nil end
    local s = Link:saved()
    s.nextId = (s.nextId or 0) + 1
    local id = FS.game.me() .. '#' .. s.nextId
    requests[id] = {id = id, kind = kind, words = words or kind, by = by, at = FS.game.time(), session = s.session,
                    asked = asked and true or nil}
    Link.refresh()
    return id
end

-- JOURNEY-10c: a question no longer wanted, taken back before the app has answered it (nothing if already answered).
function Link.withdraw(id)
    local requests = outbox()
    if not (requests and id and requests[id]) then return false end
    requests[id] = nil
    Link.refresh()
    return true
end

-- QUEST-40x: every open question of one kind taken back (nothing of those already answered). Returns how many.
function Link.withdrawKind(kind)
    local requests = outbox()
    if not requests then return 0 end
    local n = 0
    for id, r in pairs(requests) do
        if r.kind == kind then requests[id] = nil; n = n + 1 end
    end
    if n > 0 then Link.refresh() end
    return n
end

Link:answer('sync', function() return copy(state) end)
Link:answer('answer', function(id) local a = fromApp().answers; return a and a[id] end)
Link:answer('data', function(key) local d = fromApp().data; return d and d[key] end)
Link:answer('debug', function()
    local app = fromApp()
    local open = {}
    for id, r in pairs(outbox() or {}) do open[#open + 1] = id .. ' ' .. tostring(r.kind) .. ' tries ' .. tostring(r.tries or 0) end
    table.sort(open)
    return {sync = copy(state), open = open, appStamp = app.stamp, appVersion = app.app, appWrote = app.wrote}
end)

Link.def.init = function()
    local s = Link:saved()
    s.session = (s.session or 0) + 1
    loginAt = FS.game.now()
    for _, r in pairs(outbox()) do
        if r.session ~= s.session then r.tries = (r.tries or 0) + 1 end
    end
    local acked = fromApp().acked
    if type(acked) == 'table' then
        for what, at in pairs(acked) do Link:announce('acked', what, at) end
    end
    Link.refresh()                                                     -- JOURNEY-19p: it ticks the wait itself
end
