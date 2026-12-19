-- ForeverSquire foundation: the game adapter's part for the big window (squire/spec/bigwindow.md). Like Game.lua, this
-- file touches WoW; the window (UI/BigWindow.lua) reads the game only through what it adds to the UI kit here.
local _, FS = ...
local UI = FS.game.ui

-- UI-15: at the auction house the big window sits beside the game's own house window (ArthasForever2's Window.lua
-- restorePosition): that window while it shows, else nothing (the window then sits where he left it).
function UI.houseFrame()
    local f = rawget(_G, 'AuctionHouseFrame')
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' or type(f.GetObjectType) ~= 'function' then return nil end
    local ok, shown = pcall(f.IsShown, f)
    if ok and shown then return f end
    return nil
end

-- UI-47, UI-38: an Alt-click (the Three Corners page leads to an item's Favor vendor on one): the game's own key state.
function UI.altDown()
    local f = rawget(_G, 'IsAltKeyDown')
    if type(f) ~= 'function' then return false end
    local ok, down = pcall(f)
    return ok and down and true or false
end
