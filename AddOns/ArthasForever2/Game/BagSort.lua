-- BagSort: the game's Clean Up, calmly (BAG-18, Q-BAG-12, Q-BAG-13). Only when the bags' contents
-- changed (count per item, not position); a counter closing sorts; a bag opening sorts at most once a
-- minute; never in combat, with something on the cursor, a slot locked, a counter open, or one of our
-- own actions moving things.
local _, NS = ...
local G = NS.Game
local S = {lastSig = nil, lastOpenSort = 0}
NS.BagSort = S

S.OPEN_GAP = 60                 -- seconds between sorts from bag opens (ours, adjustable)
S.counterOpen = {}
-- BAG-18a (11-22, his partner on the gamepad: 18 Refreshing Spring Water in 8 stacks of 2, 2 slots free of 50, no sort since:
-- "the game has a built in bag cleanup function use that"; "the bag cleanup function stacks things that can be stacked"):
-- a counter's close that finds the bags busy, or not read yet, tries again 2 s and 5 s later; and stacks of one item
-- that would fit fewer slots sort after the bags change (at most once a minute, as a bag opening), for the gamepad's
-- bags open through none of the game's bag functions we hook
S.RETRY = {2, 5}

-- What the bags hold, by item and count: a sort only when this changed.
function S.signature()
    local bags = NS.store and NS.store:get('bags', G.charKey())
    if not bags then return nil end
    local counts = {}
    for _, c in pairs(bags) do
        if type(c) == 'table' then
            for _, it in pairs(c.items or {}) do counts[it.item] = (counts[it.item] or 0) + (it.count or 1) end
        end
    end
    local parts = {}
    for _, k in ipairs(NS.U.keys(counts)) do parts[#parts + 1] = k .. 'x' .. counts[k] end
    return table.concat(parts, ',')
end

local function sortFn()
    return (C_Container and C_Container.SortBags) or SortBags
end

-- BAG-18a: some item sits in more part stacks than it needs slots (8 stacks of 2 where one of 20 holds them).
function S.mergeable()
    local stacks, total, max = {}, {}, {}
    for _, bag in ipairs(NS.Readers.bagIds()) do
        for slot = 1, (G.call('C_Container.GetContainerNumSlots', bag) or 0) do
            local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
            if type(info) == 'table' and info.itemID then
                local key = (NS.U.itemKey and info.hyperlink and NS.U.itemKey(info.hyperlink)) or tostring(info.itemID)
                if max[key] == nil then
                    local i = NS.Act and NS.Act.info and NS.Act.info(info.itemID)
                    max[key] = tonumber(i and i.stack) or 1
                end
                local n = info.stackCount or 1
                if max[key] > 1 and n < max[key] then
                    stacks[key] = (stacks[key] or 0) + 1
                    total[key] = (total[key] or 0) + n
                end
            end
        end
    end
    for key, k in pairs(stacks) do
        if k > math.ceil(total[key] / max[key]) then return true end
    end
    return false
end

-- What Clean Up did or waited for goes in the craft trace, for Send debug.
local function note(text)
    if NS.Craft and NS.Craft.note then pcall(NS.Craft.note, 'Clean Up', text) end
end

function S.blocked()
    if G.inCombat() then return 'combat' end
    if G.call('CursorHasItem') then return 'cursor' end
    -- UI-10a: the game's "will bind to you" box waits for his answer: a sort would move the piece from under it
    if NS.ExecItems and NS.ExecItems.bindUp and NS.ExecItems.bindUp() then return 'bind box' end
    for _, open in pairs(S.counterOpen) do if open then return 'counter' end end
    if NS.Exec and NS.Exec.busy then return 'job' end
    if NS.Act and NS.Act.cur then return 'job' end
    for _, bag in ipairs(NS.Readers.bagIds()) do
        for slot = 1, (G.call('C_Container.GetContainerNumSlots', bag) or 0) do
            local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
            if type(info) == 'table' and info.isLocked then return 'locked' end
        end
    end
    return nil
end

-- why: 'counter' (a counter closed), 'open' (a bag opened, at most once a minute) or 'merge' (the bags changed and
-- part stacks would fit fewer slots, at most once a minute: BAG-18a).
function S.maybe(why)
    local fn = sortFn()
    if not fn then return false end
    local sig = S.signature()
    if not sig then return false end
    if (why == 'open' or why == 'merge') and G.clock() - S.lastOpenSort < S.OPEN_GAP then return false end
    local merge = sig ~= S.mergeSig and S.mergeable()                 -- BAG-18a: once for these contents
    if why == 'merge' and not merge then return false end
    if sig == S.lastSig and not merge then return false end
    local blocked = S.blocked()
    if blocked then
        if why ~= 'merge' then note('waits: ' .. blocked) end
        return false, blocked
    end
    S.lastSig = sig
    if merge then S.mergeSig = sig end
    if why == 'open' or why == 'merge' then S.lastOpenSort = G.clock() end
    pcall(fn)
    note('sorted (' .. why .. (merge and ', part stacks merged' or '') .. ')')
    return true
end

local COUNTERS = {
    MERCHANT_SHOW = 'MERCHANT_CLOSED', BANKFRAME_OPENED = 'BANKFRAME_CLOSED', MAIL_SHOW = 'MAIL_CLOSED',
    AUCTION_HOUSE_SHOW = 'AUCTION_HOUSE_CLOSED', TRAINER_SHOW = 'TRAINER_CLOSED',
}

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function()
    for show, closed in pairs(COUNTERS) do
        G.on(show, function() S.counterOpen[show] = true end)
        G.on(closed, function()
            S.counterOpen[show] = false
            local function try(i)                                   -- BAG-18a: again at 2 s and 5 s
                if S.maybe('counter') then return end
                local d = S.RETRY[i]
                if d then C_Timer.After(d, function() try(i + 1) end) end
            end
            C_Timer.After(0.5, function() try(1) end)
        end)
    end
    -- BAG-18a: part stacks that would fit fewer slots sort once the bags settle
    G.on('BAG_UPDATE_DELAYED', function() C_Timer.After(1, function() S.maybe('merge') end) end)
    -- the first look at login is the baseline, not a change
    G.on('PLAYER_ENTERING_WORLD', function() C_Timer.After(4, function() S.lastSig = S.lastSig or S.signature() end) end)
end)

-- Bag opens have no event of their own: hook the game's bag functions once every addon has loaded.
G.on('PLAYER_LOGIN', function()
    local function opened() C_Timer.After(0.2, function() S.maybe('open') end) end
    for _, name in ipairs({'OpenAllBags', 'ToggleAllBags', 'OpenBackpack', 'ToggleBackpack', 'OpenBag', 'ToggleBag'}) do
        if type(_G[name]) == 'function' then hooksecurefunc(name, opened) end
    end
end)
