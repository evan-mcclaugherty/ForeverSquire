-- ForeverSquire service: Bag sort (squire/spec/items.md; ArthasForever2's Game/BagSort.lua, BAG-18, BAG-18a, Q-BAG-12,
-- Q-BAG-13; memory bag-sort-calm: "we need to take a chill pill on the bag sort").
-- The game's Clean Up, calmly: only when what the bags hold changed (how many of each item, not where it sits). A
-- counter closing sorts a moment later, and tries again 2 s and 5 s later when the bags were busy (BAG-18a); a bag
-- opening sorts at most once a minute (ours, adjustable); part stacks of one item that would fit fewer slots sort once
-- the bags settle, once for the same contents, at most once a minute (BAG-18a: the gamepad's bags open through none of
-- the game's bag functions). Never in a fight, with an item on the cursor, a slot locked, a counter open, or while a
-- module moves things (its `moving` ask).
local _, FS = ...
local S = FS.module('Bag sort', {
    job = "The game's Clean Up, only when what the bags hold changed: never on a timer, never in a fight.",
    settings = {
        {key = 'on', default = true, words = "Sort the bags with the game's Clean Up when what they hold changed (BAG-18)"},
        {key = 'openGap', default = 60, min = 10, max = 600, step = 10,
         words = 'Seconds between sorts when you open the bags (BAG-18)'},
    },
})
S.RETRY = {2, 5}              -- BAG-18a: a counter's close that finds the bags busy tries again 2 s and 5 s later
S.CLOSE_AFTER = 0.5           -- a beat after a counter closes
S.MERGE_AFTER = 1             -- BAG-18a: once the bags settle
S.OPEN_AFTER = 0.2
S.BASELINE_AFTER = 4          -- the first look after login is the baseline, not a change
S.COUNTERS = {MERCHANT_SHOW = 'MERCHANT_CLOSED', BANKFRAME_OPENED = 'BANKFRAME_CLOSED', MAIL_SHOW = 'MAIL_CLOSED',
              AUCTION_HOUSE_SHOW = 'AUCTION_HOUSE_CLOSED', TRAINER_SHOW = 'TRAINER_CLOSED'}

local lastSig, mergeSig, lastOpenSort = nil, nil, nil
local counterOpen = {}
local sorts, waits = 0, {}

-- What the bags hold, by item and count: a sort only when this changed.
function S.signature()
    local bags = FS.ask('Characters', 'bags')
    if not bags then return nil end
    local counts, keys = {}, {}
    for _, c in pairs(bags) do
        for _, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
            if not counts[e.item] then keys[#keys + 1] = e.item end
            counts[e.item] = (counts[e.item] or 0) + (e.count or 1)
        end
    end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. 'x' .. counts[k] end
    return table.concat(parts, ',')
end

-- BAG-18a: some item sits in more part stacks than it needs slots (8 stacks of 2 where one of 20 holds them).
function S.mergeable()
    local stacks, total, max = {}, {}, {}
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for _, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
            local k = e.item
            if max[k] == nil then
                local it = FS.ask('Item data', 'item', FS.game.itemId(k))
                max[k] = tonumber(it and it.stack) or 1
            end
            local n = e.count or 1
            if max[k] > 1 and n < max[k] then
                stacks[k] = (stacks[k] or 0) + 1
                total[k] = (total[k] or 0) + n
            end
        end
    end
    for k, n in pairs(stacks) do
        if n > math.ceil(total[k] / max[k]) then return true end
    end
    return false
end

function S.blocked()
    if FS.game.inCombat() then return 'combat' end
    if FS.game.cursorHas() then return 'cursor' end
    for _, on in pairs(counterOpen) do if on then return 'counter' end end
    for _, name in ipairs(FS.answering('moving')) do
        if FS.ask(name, 'moving') then return 'job: ' .. name end
    end
    if FS.game.bagsLocked() then return 'locked' end
    return nil
end

local function note(text)
    waits[#waits + 1] = {at = FS.game.now(), text = text}
    if #waits > 20 then table.remove(waits, 1) end
end

-- why: 'counter' (a counter closed), 'open' (a bag opened, at most once a minute) or 'merge' (the bags changed and part
-- stacks would fit fewer slots, at most once a minute: BAG-18a).
local lastMergeLook, lastMergeKinds       -- OTHER-11n: when the bags were last looked over for part stacks
function S.maybe(why)
    if not S:setting('on') or not FS.game.canSort() then return false end
    local gap = S:setting('openGap') or 60
    if (why == 'open' or why == 'merge') and lastOpenSort and FS.game.now() - lastOpenSort < gap then return false end
    -- OTHER-11n (12-02: every bag change, an arrow shot too, wrote out all his bags' contents and looked them over for part
    -- stacks, ~46 KB a time): a change that only moved counts (OTHER-11m) looks them over at most once a minute, as
    -- BAG-18a sorts at most once a minute; a new kind of item at once
    if why == 'merge' then
        local kinds = FS.ask('Characters', 'bagKinds')
        if lastMergeLook and FS.game.now() - lastMergeLook < gap and kinds == lastMergeKinds then return false end
        lastMergeLook, lastMergeKinds = FS.game.now(), kinds
    end
    local sig = S.signature()
    if not sig then return false end
    local merge = sig ~= mergeSig and S.mergeable()                    -- BAG-18a: once for these contents
    if why == 'merge' and not merge then return false end
    if sig == lastSig and not merge then return false end
    local blocked = S.blocked()
    if blocked then
        if why ~= 'merge' then note('waits: ' .. blocked) end
        return false, blocked
    end
    lastSig = sig
    if merge then mergeSig = sig end
    if why == 'open' or why == 'merge' then lastOpenSort = FS.game.now() end
    FS.game.sortBags()
    sorts = sorts + 1
    note('sorted (' .. why .. (merge and ', part stacks merged' or '') .. ')')
    return true
end

for show, closed in pairs(S.COUNTERS) do
    S:listen(show, function() counterOpen[show] = true end)
    S:listen(closed, function()
        counterOpen[show] = false
        local function try(i)                                             -- BAG-18a: again at 2 s and 5 s
            if S.maybe('counter') then return end
            local d = S.RETRY[i]
            if d then S:after(d, function() try(i + 1) end, 'clean up') end
        end
        S:after(S.CLOSE_AFTER, function() try(1) end, 'clean up')
    end)
end
-- BAG-18a: part stacks that would fit fewer slots sort once the bags settle.
S:listen('Characters.bags', function() S:after(S.MERGE_AFTER, function() S.maybe('merge') end, 'clean up') end)
S:listen('PLAYER_ENTERING_WORLD', function()
    S:after(S.BASELINE_AFTER, function() lastSig = lastSig or S.signature() end, 'clean up')
end)
-- Q-BAG-13: bag opens have no event of their own: the game's bag functions, hooked once every addon has loaded.
S:listen('PLAYER_LOGIN', function()
    FS.game.onBagsOpened(function() S:after(S.OPEN_AFTER, function() S.maybe('open') end, 'clean up') end)
end)

S:answer('debug', function() return {sorts = sorts, last = waits[#waits] and waits[#waits].text, waits = #waits} end)
