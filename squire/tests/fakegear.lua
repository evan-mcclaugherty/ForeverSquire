-- Gear and training for ForeverSquire's tests (Foundation/GameGear.lua), run after fakegame.lua and steered through:
--   fake.items[id]      as fakegame's: {name, link, quality, ilvl, req, type, subtype, stack, equipLoc, texture, sellPrice,
--                       classId, subclassId}; GetItemInfo also answers an item string ("item:25", a roll's string)
--   fake.stats[key]     an item's (or a roll's, "id:roll") GetItemStats, {ITEM_MOD_*_SHORT = n}
--   fake.itemTips[id]   its tooltip lines, {{left, right}} or {'left'}
--   fake.bindOnEquip[id] the game's bind box rises when it is put on
--   fake.classTrainer   the open trainer window's list, {{name, category, level, cost}}, and .tradeskill
--   fake.spellNames[id] what C_Spell.GetSpellName answers
-- Putting on (EquipCursorItem) and learning (BuyTrainerService) go to fake.acts.
fake.stats, fake.itemTips, fake.bindOnEquip, fake.spellNames = {}, {}, {}, {}

local function idOf(x)
    if type(x) == 'number' then return x end
    return tonumber(tostring(x or ''):match('item:(%d+)') or tostring(x or ''):match('^(%d+)'))
end
local function keyOf(x)
    local s = tostring(x or '')
    local id, roll = s:match('item:(%d+)' .. string.rep(':', 12) .. '1:(%-?%d+)')
    if id then return id .. ':' .. roll end
    id = idOf(x)
    return id and tostring(id) or nil
end

C_Item.GetItemInfo = function(x)
    local i = fake.items[idOf(x)]
    if not i then return nil end
    local out = {unpack(i, 1, 13)}
    if type(x) == 'string' and x:find('^item:') then out[2] = x end
    return unpack(out, 1, 13)
end
C_Item.GetItemStats = function(link)
    local k = keyOf(link)
    return k and (fake.stats[k] or fake.stats[tonumber(k:match('^(%d+)'))]) or nil
end
C_Item.GetItemInfoInstant = function(x)
    local id = idOf(x)
    local i = fake.items[id]
    if not i then return nil end
    return id, i[6], i[7], i[9], i[10], i[12], i[13]
end
C_TooltipInfo.GetItemByID = function(id)
    local t = fake.itemTips[id]
    local i = fake.items[id]
    if not i then return nil end
    local lines = {{leftText = i[1]}}
    for _, l in ipairs(t or {'A thing'}) do
        if type(l) == 'table' then lines[#lines + 1] = {leftText = l[1], rightText = l[2]}
        else lines[#lines + 1] = {leftText = l} end
    end
    return {lines = lines}
end
ITEM_UNIQUE, ITEM_CLASSES_ALLOWED, SPEED, ITEM_SPELL_TRIGGER_ONPROC = 'Unique', 'Classes: %s', 'Speed', 'Chance on hit:'
LOCALIZED_CLASS_NAMES_MALE = {WARRIOR = 'Warrior', PALADIN = 'Paladin', HUNTER = 'Hunter', ROGUE = 'Rogue', PRIEST = 'Priest',
                              SHAMAN = 'Shaman', MAGE = 'Mage', WARLOCK = 'Warlock', DRUID = 'Druid'}

-- the game's bind box (Q-ITEM-28a): shown with the slot as its data (EQUIP_BIND_CONFIRM's), its OnShow and OnHide hooks
-- run (UI-10a's trace); EquipPendingItem lays the cursor's piece in that slot (UI-10), CancelPendingEquip leaves it
StaticPopup1 = {which = nil, shown = false, hooks = {}}
function StaticPopup1:IsShown() return self.shown end
function StaticPopup1:HookScript(ev, fn) self.hooks[ev] = self.hooks[ev] or {}; table.insert(self.hooks[ev], fn) end
local function popup(show)
    if StaticPopup1.shown == show then return end
    StaticPopup1.shown = show
    for _, fn in ipairs(StaticPopup1.hooks[show and 'OnShow' or 'OnHide'] or {}) do fn(StaticPopup1) end
end
local function lay(slot)
    local cur = fake.cursor
    if not cur then return end
    local old = fake.equip[slot]
    local bag = fake.bags[cur.b]
    fake.equip[slot] = {id = cur.e.id, link = cur.e.link}
    bag.items[cur.slot] = old and {id = old.id, count = 1} or nil
    fake.cursor = nil
end

-- EquipCursorItem lays the cursor's piece in the slot; what was worn goes where the piece came from
function EquipCursorItem(slot)
    local cur = fake.cursor
    if not cur then return end
    local id = cur.e.id
    fake.acts[#fake.acts + 1] = {'equip', id, slot}
    if fake.bindOnEquip[id] then
        StaticPopup1.which, StaticPopup1.data = 'EQUIP_BIND', slot
        popup(true)
        return
    end
    lay(slot)
end
function EquipPendingItem(slot)
    fake.acts[#fake.acts + 1] = {'equipPending', slot}
    lay(slot)
    popup(false)
end
function CancelPendingEquip(slot)
    fake.acts[#fake.acts + 1] = {'cancelPending', slot}
    popup(false)
end
if not StaticPopup_Hide then
    function StaticPopup_Hide(which) if StaticPopup1.which == which then popup(false) end end
end

-- the trainer's window: fake.classTrainer while one of ours is open; another fake's trainer (a profession's) answers else
ClassTrainerFrame = ClassTrainerFrame or {IsShown = function() return fake.windows.trainer == true end}
local prev = {n = GetNumTrainerServices, info = GetTrainerServiceInfo, level = GetTrainerServiceLevelReq,
              cost = GetTrainerServiceCost, trade = IsTradeskillTrainer, buy = BuyTrainerService}
local function ours() return fake.classTrainer end
function GetNumTrainerServices()
    if ours() then return #fake.classTrainer end
    return prev.n and prev.n() or 0
end
function GetTrainerServiceInfo(i)                                                    -- Q-SPELL-01: (name, category, icon)
    if not ours() then if prev.info then return prev.info(i) end return nil end
    local s = fake.classTrainer[i]
    if s then return s[1], s[2], 'icon' end
end
function GetTrainerServiceLevelReq(i)
    if not ours() then return prev.level and prev.level(i) end
    local s = fake.classTrainer[i]
    return s and s[3]
end
-- Q-SPELL-01, DATA-13b: (skill name, rank asked, has a requirement): a service's 5th field, its skill line the 6th
local prevSkill = GetTrainerServiceSkillReq
function GetTrainerServiceSkillReq(i)
    if not ours() then if prevSkill then return prevSkill(i) end return nil end
    local s = fake.classTrainer[i]
    if s and s[5] then return s[6] or '', s[5], true end
    return nil, 0, false
end
function GetTrainerServiceCost(i)                                                    -- Forever answers (cost, flag)
    if not ours() then if prev.cost then return prev.cost(i) end return nil end
    local s = fake.classTrainer[i]
    if s then return s[4], false end
end
function IsTradeskillTrainer()
    if not ours() then return prev.trade and prev.trade() or false end
    return fake.classTrainer.tradeskill or false
end
function BuyTrainerService(i)
    if not ours() then if prev.buy then return prev.buy(i) end return end
    local s = fake.classTrainer[i]
    if not s then return end
    fake.acts[#fake.acts + 1] = {'train', s[1]}
    fake.me.money = fake.me.money - (s[4] or 0)
    table.remove(fake.classTrainer, i)
end
function fake.openTrainer(id, name, list)
    fake.classTrainer = list or {}
    fake.windows.trainer = true
    fake.npc(id, name)
    fake.fire('TRAINER_SHOW')
end
function fake.closeTrainer()
    fake.windows.trainer = false
    fake.classTrainer = nil
    fake.fire('TRAINER_CLOSED')
end

C_Spell = C_Spell or {}
C_Spell.GetSpellName = function(id) return fake.spellNames[id] end
-- a spell's name by either of the game's calls (GameFarm.lua's Game.spellName asks C_Spell.GetSpellInfo)
local spellInfo = C_Spell.GetSpellInfo
C_Spell.GetSpellInfo = function(id)
    local n = fake.spellNames[id]
    if n then return {name = n, spellID = id} end
    return spellInfo and spellInfo(id) or nil
end
