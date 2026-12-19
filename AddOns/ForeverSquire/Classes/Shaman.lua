-- ForeverSquire class module: Shaman (squire/spec/characters.md; ArthasForever2's Rules/Bag.lua BAG-39).
-- A shaman's totems stay in its bags so it can cast its totem spells: one each, never banked, sold, mailed or destroyed
-- (FIGHT-35). Shiny Fish Scales go to the shaman: one stack in his bags, the others mail theirs to him (BAG-39).
local _, FS = ...
local S = FS.module('Shaman', {
    job = 'Totems, and the Shiny Fish Scales for Water Breathing.',
})
S.TOTEMS = {5175, 5176, 5177, 5178}          -- Earth, Fire, Water and Air Totem
-- BAG-39 (11-23: "Shiny Fish scales are used by the Shaman class to breath underwater, they should be sent to to him.
-- Shaman should keep at most 1 stack in bags."): the shaman (the highest-level one not resting) keeps one stack in his
-- bags, out of the bank or the mail when his bags hold fewer. Every other character mails its scales to him while he holds
-- less than a stack (bags, bank and on their way counted), once 5 wait or what he lacks (5 ours: MAIL-04's 30c a letter),
-- keeping them meanwhile; past that they follow the other rules.
S.SCALES = 17057
S.BATCH = 5
S.STACK = 20                                 -- only while the client has not said its stack size

local function me() return FS.game.me() end
local function charOf(key) return FS.ask('Characters', 'char', key) or {} end
local function short(key) return charOf(key).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function stackOf()
    local it = FS.ask('Item data', 'item', S.SCALES)
    return (it and (it.stack or 0) > 0) and it.stack or S.STACK
end

-- The shaman the scales go to: the highest level one not resting, of the holder's side (mail crosses no faction).
function S.shamanFor(from)
    local side = charOf(from).side
    local best, bestLevel
    for key, c in pairs(FS.ask('Characters', 'all') or {}) do
        if c.class == 'SHAMAN' and not c.resting and (not side or not c.side or c.side == side) then
            local level = c.level or 0
            if not best or level > bestLevel or (level == bestLevel and key < best) then best, bestLevel = key, level end
        end
    end
    return best
end
-- What a character holds of them: its bags and bank (as last seen), and what is on its way to it by mail.
local function holds(key)
    local n = (FS.ask('Characters', 'count', S.SCALES, 'bags', key) or 0) + (FS.ask('Characters', 'count', S.SCALES, 'bank', key) or 0)
    for _, t in ipairs(FS.ask('Mail', 'transit', key) or {}) do
        if FS.game.itemId(t.item) == S.SCALES then n = n + (t.count or 0) end
    end
    return n
end
S.holds = holds

S:answer('claims', function(key)
    key = key or me()
    local c = charOf(key)
    local out = {}
    if c.class == 'SHAMAN' then
        for _, id in ipairs(S.TOTEMS) do
            out[#out + 1] = {item = id, count = 1, where = 'bags', never = {'sell', 'mail', 'bank', 'destroy'},
                             why = 'A totem stays in the shaman\'s bags (FIGHT-35)'}
        end
    end
    -- BAG-39
    local shaman = S.shamanFor(key)
    local mine = (FS.ask('Characters', 'count', S.SCALES, 'bags', key) or 0) + (FS.ask('Characters', 'count', S.SCALES, 'bank', key) or 0)
    if not shaman or mine <= 0 then return out end
    local stack = stackOf()
    if shaman == key then
        out[#out + 1] = {item = S.SCALES, count = math.min(mine, stack), where = 'bags', never = {'sell', 'mail', 'destroy'},
                         why = 'Shiny Fish Scales: Water Breathing uses them, one stack in your bags (BAG-39)'}
        return out
    end
    local lack = stack - holds(shaman)
    if lack <= 0 then return out end                                           -- he has his stack: the other rules
    local batch = math.min(S.BATCH, lack)
    if mine >= batch then
        out[#out + 1] = {item = S.SCALES, count = 0, where = 'bags', never = {'sell', 'bank', 'destroy'},
                         why = string.format("Shiny Fish Scales for %s's Water Breathing: mailed to him (BAG-39)", short(shaman))}
    else
        out[#out + 1] = {item = S.SCALES, where = 'any', never = {'sell', 'destroy'},
                         why = string.format("Shiny Fish Scales for %s's Water Breathing: mailed once %d wait (BAG-39)",
                             short(shaman), batch)}
    end
    return out
end)

-- BAG-39: the shaman's stack in his bags, out of the bank, and by mail from the others (Mail asks it for him, and sends
-- whole stacks up to what he lacks).
S:answer('stock', function(key)
    key = key or me()
    if S.shamanFor(key) ~= key and S.shamanFor(me()) ~= key then return {} end
    if key ~= me() and (FS.ask('Characters', 'count', S.SCALES, 'bags', me()) or 0) <= 0 then return {} end
    return {{item = S.SCALES, bags = stackOf(), bank = 0, get = key == me() and {'bank', 'mail'} or {'mail'}, urgency = 'soon',
             why = 'Shiny Fish Scales: one stack in ' .. (key == me() and 'your' or (short(key) .. "'s")) ..
                 ' bags, for Water Breathing (BAG-39)'}}
end)

S:answer('debug', function()
    local shaman = S.shamanFor(me())
    return {scalesTo = shaman and short(shaman), scalesHeld = shaman and holds(shaman)}
end)
