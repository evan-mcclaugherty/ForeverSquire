-- ForeverSquire foundation: the game adapter, the item tooltip and alt-click on an item (squire/spec/director.md,
-- "Tooltip"). Like Game.lua, this file touches WoW; the Tooltip module reads and writes the item tooltip only here.
local _, FS = ...
local Game = FS.game
local call = Game.call

-- Q-ITEM-09: the hovered stack: the tooltip's own source (GetPrimaryTooltipInfo: GetBagItem's bag and slot), else its
-- owner's bag and slot (a bag button: GetBagID, else its parent's id, and its own id). Nothing for a link, a vendor's
-- list, the house or a character sheet.
local function hoveredSlot(tt)
    local bag, slot
    if tt.GetPrimaryTooltipInfo then
        local ok, info = pcall(tt.GetPrimaryTooltipInfo, tt)
        if ok and type(info) == 'table' and info.getterName == 'GetBagItem' and type(info.getterArgs) == 'table' then
            bag, slot = info.getterArgs[1], info.getterArgs[2]
        end
    end
    if not (bag and slot) and tt.GetOwner then
        local ok, owner = pcall(tt.GetOwner, tt)
        if ok and type(owner) == 'table' then
            local okb, b = pcall(function()
                if owner.GetBagID then return owner:GetBagID() end
                local p = owner.GetParent and owner:GetParent()
                return p and p.GetID and p:GetID()
            end)
            local oks, s = pcall(function() return owner.GetID and owner:GetID() end)
            if okb and oks and type(b) == 'number' and type(s) == 'number' then bag, slot = b, s end
        end
    end
    return bag, slot
end

-- The item a tooltip shows: {key, link, count, bag, slot, bound}; bag, slot, count and bound only when it is a stack in
-- his bags (checked against the slot's own item, so a stale owner is never taken for it). Nothing for anything else.
function Game.tipItem(tt, data)
    local link
    if tt.GetItem then
        local ok, _, l = pcall(tt.GetItem, tt)
        if ok then link = l end
    end
    if not link and type(data) == 'table' then link = data.hyperlink or (data.id and ('item:' .. data.id)) end
    if type(link) ~= 'string' or not link:find('item:', 1, true) then return nil end
    local key = Game.itemKey(link)
    if not key then return nil end
    local out = {key = key, link = link, count = 1}
    local bag, slot = hoveredSlot(tt)
    if bag and slot then
        local info = call('C_Container.GetContainerItemInfo', bag, slot)
        if type(info) == 'table' and info.itemID and (Game.itemKey(info.hyperlink) or tostring(info.itemID)) == key then
            out.bag, out.slot, out.count, out.bound = bag, slot, info.stackCount or 1, info.isBound and true or false
        end
    end
    return out
end

-- A wall-clock time as the game's own clock shows it, "14:05".
function Game.clockText(t)
    local d = rawget(_G, 'date') or (rawget(_G, 'os') and os.date)
    return (d and t) and d('%H:%M', t) or ''
end

local function hex(c)
    return string.format('|cff%02x%02x%02x', math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end
local GOLD, WHITE, SOFT = {1, 0.82, 0}, {1, 1, 1}, {0.80, 0.83, 0.88}

-- UI-50: our lines after a blank line, each one of: {left, right, lc, rc} two sides (a short value: never wraps),
-- {label, body, lc, color} a label and its wrapped text, {text, color} a plain wrapped line. Colours are {r, g, b}.
function Game.tipLines(tt, lines)
    tt:AddLine(' ')
    for _, l in ipairs(lines) do
        if l.right then
            local lc, rc = l.lc or GOLD, l.rc or WHITE
            if tt.AddDoubleLine then
                tt:AddDoubleLine(l.left, l.right, lc[1], lc[2], lc[3], rc[1], rc[2], rc[3])
            else
                tt:AddLine(l.left .. ': ' .. l.right, rc[1], rc[2], rc[3], true)
            end
        elseif l.label then
            local c = l.color or SOFT
            tt:AddLine(hex(l.lc or GOLD) .. l.label .. ':|r ' .. tostring(l.body), c[1], c[2], c[3], true)
        else
            local c = l.color or WHITE
            tt:AddLine(tostring(l.text), c[1], c[2], c[3], true)
        end
    end
    tt:Show()
end

-- Q-ITEM-08: the item tooltip gets our lines once a fill: TooltipDataProcessor's post-call for items where the client
-- has it, else OnTooltipSetItem (never both: the lines would go on twice); a tooltip filled again with the same item
-- while shown keeps them, and OnTooltipCleared lets the next fill have them. fn(item) returns the lines (Game.tipLines).
local added = setmetatable({}, {__mode = 'k'})
local hooked = false
function Game.hookItemTips(fn)
    if hooked then return true end
    local tips = {}
    for _, name in ipairs({'GameTooltip', 'ItemRefTooltip'}) do
        local tt = rawget(_G, name)
        if type(tt) == 'table' then tips[#tips + 1] = tt end
    end
    if #tips == 0 then return false end
    hooked = true
    local function run(tt, data)
        local item = Game.tipItem(tt, data)
        if not item then return end
        if added[tt] == item.link then return end
        added[tt] = item.link
        local lines = fn(item)
        if type(lines) == 'table' and #lines > 0 then Game.tipLines(tt, lines) end
    end
    local TDP, E = rawget(_G, 'TooltipDataProcessor'), rawget(_G, 'Enum')
    local viaData = type(TDP) == 'table' and type(TDP.AddTooltipPostCall) == 'function' and type(E) == 'table'
        and type(E.TooltipDataType) == 'table' and E.TooltipDataType.Item ~= nil
    for _, tt in ipairs(tips) do
        if tt.HookScript then
            pcall(tt.HookScript, tt, 'OnTooltipCleared', function(t) added[t] = nil end)
            if not viaData then pcall(tt.HookScript, tt, 'OnTooltipSetItem', function(t) pcall(run, t) end) end
        end
    end
    if viaData then
        pcall(TDP.AddTooltipPostCall, E.TooltipDataType.Item, function(tt, data)
            for _, t in ipairs(tips) do if tt == t then pcall(run, tt, data) end end
        end)
    end
    return true
end

-- Q-ITEM-10: alt-click on an item (a bag slot, a chat link, a vendor's or the house's list: the game's
-- HandleModifiedItemClick) tells fn its link, after the game's own handling.
local altHooked = false
function Game.onAltItemClick(fn)
    if altHooked then return true end
    local hook, handler = rawget(_G, 'hooksecurefunc'), rawget(_G, 'HandleModifiedItemClick')
    if type(hook) ~= 'function' or type(handler) ~= 'function' then return false end
    altHooked = true
    hook('HandleModifiedItemClick', function(link)
        local alt = rawget(_G, 'IsAltKeyDown')
        if type(alt) == 'function' and alt() and type(link) == 'string' and link:find('item:', 1, true) then fn(link) end
    end)
    return true
end
