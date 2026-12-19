"""Quests started by an item (QuestieDB's si) in the Forever data: the four Duskwood spirits, and how many such quests there are."""
import sys
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay

lua = replay.core_runtime(quest_data=True, strict=False)
print(lua.eval(r"""(function()
    local QD, D = NS.QData, NS.QuestieData
    local out, n, nAlliance = {}, 0, 0
    for id in pairs(D.quests) do
        local q = QD.quest(id)
        if q and q.si and #q.si > 0 then
            n = n + 1
            local title = tostring(q.n)
            if title:find("Ira") or title:find("Merrick") or title:find("Grant") or title:find("Silvia") or title:find("Lost ") then
                local it = QD.item(q.si[1])
                local drops = {}
                for _, m in ipairs(it and it.nd or {}) do
                    local mob = QD.mob and QD.mob(m)
                    drops[#drops + 1] = tostring(mob and mob.n or m) .. ' (' .. tostring(mob and mob.l1 or '?') .. ')'
                end
                local fin = q.fn and q.fn[1] and D.npcs[q.fn[1]]
                out[#out + 1] = string.format('%d %s: level %s, needs %s, starts from item %s (%s), dropped by %s, turned in to %s, new in Forever %s',
                    id, title, tostring(q.l), tostring(q.r), tostring(q.si[1]), tostring(it and it.n), table.concat(drops, ', '),
                    tostring(fin and fin[1]), tostring(QD.isNew and QD.isNew(id)))
            end
        end
    end
    table.sort(out)
    return 'quests started by an item: ' .. n .. string.char(10) .. table.concat(out, string.char(10))
end)()"""))
