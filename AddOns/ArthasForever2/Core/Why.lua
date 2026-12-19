-- Why: the plan in words. The tooltip, the companion and /af why all call these, so an item gets the
-- same sentence everywhere (UI-05).
local _, NS = ...
local U = NS.U
local W = {}
NS.Why = W

local MOVE = {take = 'take it from the bank', bank = 'put it in the bank', collect = 'collect it from the mail',
    equip = 'put it on'}
local FATE = {keep = 'Keep', wear = 'Wear', bank = 'Bank', mail = 'Mail', open = 'Open', sell = 'Sell at the house',
    vendor = 'Vendor', disenchant = 'Disenchant', destroy = 'Destroy', hold = 'Hold'}

function W.part(plan, part)
    local w = part.want and plan.wants[part.want]
    if part.fate == 'keep' then
        return 'Keep' .. (part.move and (', ' .. MOVE[part.move]) or '') .. ': ' .. tostring(w and w.why or part.why)
    elseif part.fate == 'mail' then
        return 'Mail to ' .. NS.Planner.short(part.to) .. ': ' .. tostring(w and w.why or part.why)
    end
    -- open and destroy carry ranking values, not money: no worth shown
    local worth = part.value and part.value > 0 and part.fate ~= 'open' and part.fate ~= 'destroy'
        and (' (' .. U.money(part.value) .. ')') or ''
    return (FATE[part.fate] or part.fate) .. worth .. ': ' .. tostring(part.why)
end

-- One sentence for a stack: its one fate, or each part with its count.
function W.stack(plan, id)
    local s = plan.stacks[id]
    if not s then return nil end
    if #s.parts == 1 then return W.part(plan, s.parts[1]) end
    local out = {}
    for _, p in ipairs(s.parts) do out[#out + 1] = p.count .. ': ' .. W.part(plan, p) end
    return table.concat(out, '; ')
end

-- The whole chain for an item: every want of it, every claim, every source and every spare stack.
function W.item(plan, item)
    local t = plan.trace[item]
    if not t or #t == 0 then return {'Nothing in the plan touches ' .. tostring(item) .. '.'} end
    local out = {}
    for i, l in ipairs(t) do out[i] = l end
    return out
end
