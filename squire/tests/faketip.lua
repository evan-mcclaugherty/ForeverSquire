-- The game's item tooltip and alt-click on an item, for the Tooltip module (UI-33..38, 48, 50): what the client fills,
-- what an addon's post-call adds, and the modified click the game hands to HandleModifiedItemClick.

local function scripts(tt)
    tt.scripts = tt.scripts or {}
    return tt.scripts
end
local function tip(t)
    t.lines = t.lines or {}
    function t:HookScript(what, fn)
        local s = scripts(self)
        s[what] = s[what] or {}
        table.insert(s[what], fn)
    end
    function t:GetItem() if self.item then return 'item', self.item end end
    function t:GetOwner() return self.owner end
    function t:GetPrimaryTooltipInfo() return self.info end
    function t:AddDoubleLine(l, r) table.insert(self.lines, tostring(l) .. '  ' .. tostring(r)) end
    function t:ClearLines() self.lines = {} end
    return t
end
tip(GameTooltip)
ItemRefTooltip = tip({lines = {}, SetOwner = GameTooltip.SetOwner, SetText = GameTooltip.SetText, AddLine = GameTooltip.AddLine,
                      Show = GameTooltip.Show, Hide = GameTooltip.Hide})

Enum.TooltipDataType = {Item = 0, Spell = 1}
fake.tipCalls = {}
TooltipDataProcessor = {AddTooltipPostCall = function(kind, fn)
    fake.tipCalls[kind] = fake.tipCalls[kind] or {}
    table.insert(fake.tipCalls[kind], fn)
end}

-- The game fills a tooltip with an item: a bag slot's (bag, slot) or a link's; the post-calls run after its own lines.
function fake.hoverItem(link, bag, slot, tt)
    tt = tt or GameTooltip
    for _, fn in ipairs(scripts(tt).OnTooltipCleared or {}) do fn(tt) end
    tt.lines, tt.item = {}, link
    tt.info = bag and {getterName = 'GetBagItem', getterArgs = {bag, slot}} or nil
    for _, fn in ipairs(fake.tipCalls[Enum.TooltipDataType.Item] or {}) do fn(tt, {hyperlink = link}) end
    tt.shown = true
    return tt.lines
end

-- A click with a modifier on an item: the game's handler, alt held or not.
fake.alt = false
function IsAltKeyDown() return fake.alt == true end
function HandleModifiedItemClick(link) return false end
function fake.altClick(link)
    fake.alt = true
    HandleModifiedItemClick(link)
    fake.alt = false
end
