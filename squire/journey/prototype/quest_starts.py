"""How the quests open to Alliance start, in our QuestieDB build: NPC, object, item (and where the item comes from), or no
starter at all; and what else gates a quest being offered. Samples of each, Duskwood's lost spirits checked."""
import sys
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay

lua = replay.core_runtime(quest_data=True, strict=False)
print(lua.eval(r"""(function()
    local QD, D = NS.QData, NS.QuestieData
    local NL = string.char(10)
    local function n(t) return type(t) == 'table' and #t or 0 end
    local function has(t) return n(t) > 0 end
    local count, sample = {}, {}
    local function add(k, q, id)
        count[k] = (count[k] or 0) + 1
        sample[k] = sample[k] or {}
        if #sample[k] < 6 then sample[k][#sample[k] + 1] = tostring(q.n) .. ' (' .. id .. ')' end
    end
    local total = 0
    for id in pairs(D.quests) do
        local q = QD.quest(id)
        if q and not QD.isEvent(q) then
            total = total + 1
            local kinds = {}
            if has(q.sn) then kinds[#kinds + 1] = 'npc' end
            if has(q.so) then kinds[#kinds + 1] = 'object' end
            if has(q.si) then kinds[#kinds + 1] = 'item' end
            add('start: ' .. (#kinds > 0 and table.concat(kinds, '+') or 'NO STARTER'), q, id)
            if has(q.so) then
                local o = QD.object(q.so[1])
                add('object starter names', {n = tostring(o and o.n)}, id)
                add('object starter with spots: ' .. tostring(o and o.sp ~= nil and next(o.sp) ~= nil), q, id)
            end
            if has(q.si) then
                local it = QD.item(q.si[1])
                local from = {}
                if it then
                    if has(it.nd) or it.many then from[#from + 1] = 'mob drop' end
                    if has(it.od) then from[#from + 1] = 'object' end
                    if has(it.cd) then from[#from + 1] = 'container' end
                    if has(it.v) then from[#from + 1] = 'vendor' end
                end
                add('item comes from: ' .. (#from > 0 and table.concat(from, '+') or 'NO SOURCE IN DATA'), q, id)
                if not it then add('item missing from data', q, id) end
            end
            if q.tr then add('gate: an area to reach (trigger)', q, id) end
            if q.rs and has(q.rs) then add('gate: items needed to be offered', q, id) end
            if q.src and q.src ~= 0 then add('given an item at the start', q, id) end
            if q.sk then add('gate: a profession skill', q, id) end
            if q.rep then add('gate: reputation minimum', q, id) end
            if q.xrep then add('gate: reputation maximum', q, id) end
            if q.spl and q.spl ~= 0 then add('gate: a spell known', q, id) end
            if q.c and q.c ~= 0 then add('gate: class', q, id) end
            if q.ra and q.ra ~= 0 and q.ra ~= 77 and q.ra ~= 1101 then add('gate: race', q, id) end
            if has(q.p1) or has(q.pg) then add('gate: earlier quests first', q, id) end
            if has(q.bc) then add('has breadcrumbs leading to it', q, id) end
            if q.bf and q.bf ~= 0 then add('is a breadcrumb', q, id) end
            if q.ml and q.ml ~= 0 then add('gate: a maximum level', q, id) end
            if q.rp == 1 then add('repeatable', q, id) end
            if q.pa and q.pa ~= 0 then add('child of another quest', q, id) end
        end
    end
    local keys = {}
    for k in pairs(count) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = {'quests open to Alliance (no holiday or event quests): ' .. total}
    for _, k in ipairs(keys) do
        out[#out + 1] = string.format('%-48s %5d   e.g. %s', k, count[k], table.concat(sample[k], '; '))
    end
    -- Duskwood's lost spirits
    for _, qid in ipairs({96137, 96138}) do
        local q = QD.quest(qid)
        if q and has(q.si) then
            local it = QD.item(q.si[1])
            for _, m in ipairs(it and it.nd or {}) do
                local mob = QD.mob(m)
                local spots = 0
                for _, list in pairs(mob and mob.sp or {}) do spots = spots + #list end
                out[#out + 1] = string.format('%s: item %s dropped by %s, spawn spots %d', tostring(q.n), tostring(it.n), tostring(mob and mob.n), spots)
            end
        end
    end
    return table.concat(out, NL)
end)()"""))
