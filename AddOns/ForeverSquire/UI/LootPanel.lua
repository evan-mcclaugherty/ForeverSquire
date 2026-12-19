-- ForeverSquire UI: the loot window (squire/spec/items.md, BAG-19). Shows only what Looting offers, in the middle of the
-- screen, and sends his clicks back: "Destroy & loot", "Keep instead", "Move on".
local _, FS = ...
local P = FS.module('Loot panel', {
    job = 'Shows the offer to make room for loot, and sends his choice.',
})
local ui = FS.game.ui
local W = {}

local function build()
    local f = ui.frame('ForeverSquireLoot')
    f:SetSize(340, 86)
    f:SetPoint('CENTER', ui.root(), 'CENTER', 0, 120)
    f:SetFrameStrata('DIALOG')
    local bg = ui.texture(f)
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.07, 0.1, 0.94)
    W.text = ui.text(f, 'normal', 320, 3)            -- 11-28: three lines at most, inside the window
    W.text:SetPoint('TOPLEFT', f, 'TOPLEFT', 10, -8)
    local function button(label, x, event)
        local b = ui.button(f)
        b:SetSize(100, 22)
        b:SetPoint('BOTTOMLEFT', f, 'BOTTOMLEFT', x, 8)
        b.text = ui.text(b, 'small')
        b.text:SetPoint('CENTER', b, 'CENTER', 0, 0)
        b.text:SetText(label)
        b:SetScript('OnClick', function() P:announce(event) end)
        return b
    end
    W.destroy = button('Destroy & loot', 10, 'destroy')
    W.keep = button('Keep instead', 120, 'keep')
    W.move = button('Move on', 230, 'move')
    f:Hide()
    W.frame = f
end

P:listen('Core.ready', build)
P:listen('Looting.offer', function(o)
    if not W.frame then return end
    W.text:SetText(o.words or '')
    if o.left then W.destroy:Hide(); W.keep:Hide()                            -- BAG-19c: opened again, "Move on" only
    else W.destroy:Show(); W.keep:Show() end
    W.frame:Show()
end)
P:listen('Looting.clear', function() if W.frame then W.frame:Hide() end end)
