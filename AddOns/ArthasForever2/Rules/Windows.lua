-- Windows: "Open your X window" (PROF-37). What a profession makes, its colours, its tools and its
-- Camping header are known only once its window has been read (Q-CRAFT-15, CAMP-02); until then the
-- `recipes` fact has no entry for it (unknown, not empty: docs/history/FACTS.md principle 3). A profession the
-- skills fact lists with no entry gets a row whose press opens that window (Game/ExecCraft.lua).
-- Pure: the tests load it with no game.
local _, NS = ...
local U = NS.U
local W = {}
NS.Windows = W

-- The professions with a window of their own, and the skill line that opens each (Q-CRAFT-15: Skinning
-- too on Forever; Q-CRAFT-20: a rogue's Poisons, line 40). Herbalism and Fishing have none (Q-CRAFT-16):
-- a row for them could never be done.
W.LINES = {Alchemy = 171, Blacksmithing = 164, Enchanting = 333, Engineering = 202, Leatherworking = 165,
    Mining = 186, Skinning = 393, Tailoring = 197, Cooking = 185, ['First Aid'] = 129, Poisons = 40}

-- The professions of this character whose window was never read, in name order.
function W.unread(ctx)
    local skills = ctx:mine('skills')
    if type(skills) ~= 'table' then return {} end
    local rec = ctx:mine('recipes') or {}
    local out = {}
    for _, prof in ipairs(U.keys(skills)) do
        local s = skills[prof]
        -- Q-CRAFT-17: a profession counts only with a skill above 0
        if W.LINES[prof] and type(s) == 'table' and (s.rank or 0) > 0 and rec[prof] == nil then
            out[#out + 1] = prof
        end
    end
    return out
end

-- PROF-37: every profession window is read once; an unread one gets "Open your X window", where he
-- stands, and the press opens it.
NS.Rules.add{id = 'PROF-37', title = 'Open your profession window once',
    wants = function(ctx)
        for _, prof in ipairs(W.unread(ctx)) do
            ctx:remind{kind = 'open-window', id = 'open-window:' .. prof, text = 'Open your ' .. prof .. ' window',
                profession = prof, skillLine = W.LINES[prof], tier = 'prof', where = 'any',
                why = 'What ' .. prof .. ' makes is read from its window (camp items among it): once is enough'}
        end
    end,
}
