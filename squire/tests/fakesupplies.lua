-- Fakes for Vendor, Mail, Supplies and Experience food's tests (test_vendor.py, test_mail.py, test_supplies.py,
-- test_xpfood.py), loaded after fakegame.lua. Nothing here changes what fakegame.lua already fakes.

-- an item's use spell (Q-ITEM-24): fake.itemSpells[id] = 'Nutritious Food', 'Drink', ...
fake.itemSpells = {}
C_Item.GetItemSpell = function(id)
    local s = fake.itemSpells[tonumber(id)]
    if s then return s, 1000 + tonumber(id) end
end

-- the player's buffs (Q-SPELL-17): fake.buffs = {'Well Fed', ...}; one with stacks and its end on the GetTime clock:
-- {'Well-Rested', 2, 4000} (FIELD-14a)
fake.buffs = {}
C_UnitAuras = C_UnitAuras or {}
C_UnitAuras.GetAuraDataByIndex = function(unit, i)
    local b = unit == 'player' and fake.buffs[i]
    if type(b) == 'table' then return {name = b[1], applications = b[2], expirationTime = b[3]} end
    if b then return {name = b} end
end

-- the new-mail flag (MAIL-23, Q-MAIL-11): fake.newMail, and who sent it (fake.senders)
fake.newMail = false
function HasNewMail() return fake.newMail end
function GetLatestThreeSenders() if fake.newMail and fake.senders then return unpack(fake.senders) end end
