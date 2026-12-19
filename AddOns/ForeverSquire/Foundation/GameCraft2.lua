-- ForeverSquire foundation: the game adapter for the profession extras (squire/spec/professions.md): the spells the
-- secure buttons cast on a bag slot (Disenchant, Comprehend Scroll) or where he stands (Study), a spell's cooldown, a
-- quest's completed flag (the library books) and an item's "Requires <skill> (n)" line. Like Game.lua, this file
-- touches WoW; the extras' modules read and act through what it names here. Every quirk is named by its QUIRKS.md id.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num = Game.num

Game.DISENCHANT_SPELL = 13262        -- Q-SPELL-14
Game.COMPREHEND_SPELL = 1296017      -- BAG-37: Forever's mage spell (ArthasForever2's I.COMPREHEND)
Game.STUDY_NAME = 'Study'            -- BAG-38a: Forever's own spell, cast by its name as ArthasForever2 did

-- Q-SPELL-09: a spell's name from the client, else the literal one.
function Game.disenchantName() return Game.spellName(Game.DISENCHANT_SPELL) or 'Disenchant' end
function Game.comprehendName() return Game.spellName(Game.COMPREHEND_SPELL) or 'Comprehend Scroll' end

-- BAG-35: whether a quest is flagged completed on this character (a library book turned in); nil when the client
-- cannot say.
function Game.questFlagged(id)
    local f = rawget(_G, 'C_QuestLog') and C_QuestLog.IsQuestFlaggedCompleted
    if type(f) ~= 'function' then return nil end
    local ok, v = pcall(f, id)
    if not ok then return nil end
    return v and true or false
end

-- BAG-38a: a spell's cooldown by its name: start and duration on the GetTime clock (0, 0 when ready); nothing when the
-- game says nothing, or hands a secret (OTHER-14n: read again later).
function Game.spellCooldown(name)
    local cd = call('C_Spell.GetSpellCooldown', name)
    local start, dur
    if type(cd) == 'table' then start, dur = cd.startTime, cd.duration else start, dur = call('GetSpellCooldown', name) end
    if start == nil and dur == nil then return nil end
    if Game.secretValue(start) or Game.secretValue(dur) then return nil end
    return num(start) or 0, num(dur) or 0
end

-- Q-ITEM-13: an item's "Requires <Profession> (<n>)" line (a lure's Fishing, a camp item's craft), {prof, n}; the level
-- line is not one. Nothing while the client has not loaded its tooltip.
function Game.itemSkillNeed(id)
    local lines = Game.itemLines and Game.itemLines(id)
    if not lines then return nil end
    for i = 2, #lines do
        local prof, n = tostring(lines[i][1] or ''):match('^Requires (.-) %((%d+)%)$')
        if prof and prof ~= 'Level' then return {prof = prof, n = tonumber(n)} end
    end
    return false
end
