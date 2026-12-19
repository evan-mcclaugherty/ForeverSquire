-- ForeverSquire test fakes for the class modules (Classes/*.lua), loaded after fakegame.lua:
--   fake.slotTipsAt['bag:slot'] = {lines}   a bag slot's own tooltip by its slot, before fakegame's by item (BAG-32a: a
--                                           picked box beside a locked one of its kind)
fake.slotTipsAt = {}
local byItem = C_TooltipInfo.GetBagItem
C_TooltipInfo.GetBagItem = function(b, slot)
    local t = fake.slotTipsAt[b .. ':' .. slot]
    if not t then return byItem(b, slot) end
    local lines = {{leftText = 'a slot'}}
    for _, l in ipairs(t) do lines[#lines + 1] = {leftText = l} end
    return {lines = lines}
end
