"""How far above your own level a quest can be when you pick it up: quest level (l) minus the level needed to take it (r),
for the quests open to Alliance, events left out."""
import sys
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay

lua = replay.core_runtime(quest_data=True, strict=False)
print(lua.eval(r"""(function()
    local QD, D = NS.QData, NS.QuestieData
    local hist, n, noReq = {}, 0, 0
    local byBand = {}
    for id in pairs(D.quests) do
        local q = QD.quest(id)
        if q and not QD.isEvent(q) and q.rp ~= 1 and (q.l or 0) > 0 then
            if (q.r or 0) <= 0 then noReq = noReq + 1 else
                local gap = q.l - q.r
                hist[gap] = (hist[gap] or 0) + 1
                n = n + 1
                local band = math.floor((q.l - 1) / 10) * 10 + 1
                byBand[band] = byBand[band] or {}
                byBand[band][gap] = (byBand[band][gap] or 0) + 1
            end
        end
    end
    local out = {'quests with a level and a required level: ' .. n .. ' (no required level: ' .. noReq .. ')'}
    local keys = {}
    for g in pairs(hist) do keys[#keys + 1] = g end
    table.sort(keys)
    local cum = 0
    for _, g in ipairs(keys) do
        cum = cum + hist[g]
        out[#out + 1] = string.format('  quest level - required level = %3d: %5d  (%4.1f%%, up to here %5.1f%%)', g, hist[g], 100 * hist[g] / n, 100 * cum / n)
    end
    for _, b in ipairs({1, 11, 21, 31, 41, 51}) do
        local t, m, best, bestN = byBand[b] or {}, 0, nil, 0
        for g, c in pairs(t) do m = m + c; if c > bestN then best, bestN = g, c end end
        out[#out + 1] = string.format('  quests of level %d-%d: most common gap %s (%d of %d)', b, b + 9, tostring(best), bestN, m)
    end
    return table.concat(out, string.char(10))
end)()"""))
