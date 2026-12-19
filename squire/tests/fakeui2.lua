-- Text that fits (11-28, his first session: titles under the menu, rows past the window, a Find box he could not see).
-- A font string here measures its text the way the game roughly does: 6 px a character in the small fonts, 7 in the
-- normal ones; with a width and word wrap it breaks into lines (at most its max lines), without wrap it truncates.
local Frame = getmetatable(UIParent).__index
local Region = getmetatable(UIParent:CreateFontString()).__index

UISpecialFrames = UISpecialFrames or {}

local CHAR = {[GameFontHighlightSmall] = 6, [GameFontDisableSmall] = 6, [GameFontNormal] = 7, [GameFontNormalLarge] = 9}
local LINE = {[GameFontHighlightSmall] = 12, [GameFontDisableSmall] = 12, [GameFontNormal] = 14, [GameFontNormalLarge] = 17}

function Region:SetWordWrap(w) self.wrap = w and true or false end
function Region:GetWordWrap() return self.wrap ~= false end
function Region:SetNonSpaceWrap(w) self.nonSpace = w end
function Region:SetMaxLines(n) self.maxLines = n end
function Region:GetMaxLines() return self.maxLines or 0 end
function Region:GetWidth() return self.w or self:GetStringWidth() end
function Region:GetStringWidth() return #tostring(self.text or '') * (CHAR[self.font] or 7) end
function Region:GetLineHeight() return LINE[self.font] or 14 end
-- Lines the text takes at its width: one without a width or without wrap.
function Region:GetNumLines()
    local full = self:GetStringWidth()
    if full == 0 then return 0 end
    if not self.w or self.w <= 0 or self.wrap == false then return 1 end
    local n = math.ceil(full / self.w)
    if self.maxLines and self.maxLines > 0 and n > self.maxLines then n = self.maxLines end
    return n
end
function Region:GetStringHeight() return self:GetNumLines() * self:GetLineHeight() end
-- Whether the game would cut the text short: wider than its width on its lines.
function Region:IsTruncated()
    if not self.w or self.w <= 0 then return false end
    local full = self:GetStringWidth()
    local lines = (self.wrap == false) and 1 or (self.maxLines and self.maxLines > 0 and self.maxLines or math.huge)
    return full > self.w * lines
end

function Frame:SetToplevel(v) self.toplevel = v end
function Frame:Raise() self.raised = (self.raised or 0) + 1 end
function Frame:IsMouseOver() return self.mouseOver == true end
function Frame:SetFont(...) self.fontArgs = {...} end
function Frame:SetTextColor(...) self.textColor = {...} end
function Frame:HighlightText() end
