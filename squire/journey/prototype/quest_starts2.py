"""The two gaps: item-started quests whose item has no source in the data, and quests with no starter at all."""
import sys
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay

lua = replay.core_runtime(quest_data=True, strict=False)
print(lua.eval(r"""(function()
    local QD, D = NS.QData, NS.QuestieData
    local NL = string.char(10)
    local function has(t) return type(t) == 'table' and #t > 0 end
    local nosrc, none = {}, {}
    local tally = {}
    local function bump(k) tally[k] = (tally[k] or 0) + 1 end
    for id in pairs(D.quests) do
        local q = QD.quest(id)
        if q and not QD.isEvent(q) then
            if not has(q.sn) and not has(q.so) and not has(q.si) then
                none[#none + 1] = string.format('%d %s (lvl %s, new in Forever %s, repeatable %s)', id, tostring(q.n), tostring(q.l), tostring(QD.isNew(id)), tostring(q.rp == 1))
                bump('no starter: ' .. (QD.isNew(id) and 'Forever' or 'Classic') .. (q.rp == 1 and ', repeatable' or ''))
            elseif has(q.si) then
                local it = QD.item(q.si[1])
                if it and not (has(it.nd) or it.many or has(it.od) or has(it.cd) or has(it.v)) then
                    local name = tostring(q.n)
                    local kind = name:find("Craftsman's Writ") and 'Writ' or 'other'
                    bump('no item source: ' .. kind .. ', ' .. (QD.isNew(id) and 'Forever' or 'Classic'))
                    if kind == 'other' then nosrc[#nosrc + 1] = string.format('%d %s <- %s', id, name, tostring(it.n)) end
                end
            end
        end
    end
    local keys = {}
    for k in pairs(tally) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = k .. ': ' .. tally[k] end
    table.sort(none); table.sort(nosrc)
    out[#out + 1] = '--- no starter (first 40)'
    for i = 1, math.min(40, #none) do out[#out + 1] = none[i] end
    out[#out + 1] = '--- item with no source, not Writs (first 40)'
    for i = 1, math.min(40, #nosrc) do out[#out + 1] = nosrc[i] end
    return table.concat(out, NL)
end)()"""))
