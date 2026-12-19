-- Lib: what several rule areas share about items, on the rule context. One place for each list, so
-- two areas never disagree about what a tool or a camp item is (docs/history/REDESIGN.md, why 1).
local _, NS = ...
local U = NS.U
local L = {}
NS.Lib = L
local Ctx = NS.Rules.Ctx

-- Profession tools (PROF-50): never vendored, sold or destroyed on any character; one each kept.
L.TOOLS = {[5956] = 'Blacksmithing and Engineering', [2901] = 'Mining', [7005] = 'Skinning', [6219] = 'Engineering',
    [10498] = 'Engineering', [6218] = 'Enchanting', [6339] = 'Enchanting', [11130] = 'Enchanting', [11145] = 'Enchanting',
    [16207] = 'Enchanting', [9149] = 'Alchemy', [13503] = 'Alchemy', [6256] = 'Fishing', [6365] = 'Fishing',
    [6366] = 'Fishing', [6367] = 'Fishing', [12225] = 'Fishing', [19970] = 'Fishing', [19022] = 'Fishing'}
L.FLINT = 4471                                  -- Flint and Tinder (CAMP-10, CAMP-11)
L.THIEVES_TOOLS = 5060
L.FLASH_POWDER = 5140
L.HEARTHSTONE = 6948
L.FIELD_KIT = {[6948] = true, [211527] = true} -- Hearthstone, Cozy Sleeping Bag (BANK-04)
L.FIELD_PROFESSIONS = {Mining = true, Skinning = true, Fishing = true}   -- their tools ride in the bags
-- Forever's camp items by id (Q-ITEM-13; the Lodestone never says "campfire"); the tooltip and the
-- profession windows' Camping header find the rest (CAMP-01, CAMP-02).
L.CAMP_IDS = {[279981] = true, [279961] = true, [279974] = true, [279967] = true, [279962] = true, [279978] = true,
    [279246] = true, [279960] = true, [279973] = true}
-- Merchant's Favor items, known by name (CRATE-02, CRATE-03).
-- CRATE-02a (11-22, Bumblewit posted a Sealed Journeyman's Writ at the house): the writs drop sealed ("Sealed
-- Journeyman's Writ", Expert's, Artisan's) and open into a Craftsman's Writ order; both are kept.
L.FAVOR_PATTERNS = {'^Waylaid Crate', '^Notarized Shipping Container', "^Craftsman's Writ", '^Sealed .*Writ$',
    '^Shipping Label', '^Forged Delivery Receipt'}
-- A sealed crate counts only among Forever's crate ids: Classic has crates of its own (fishing).
L.CRATE_RANGE = {248640, 248800}
-- Neutral auction houses are not tracked at all (AH-63, the player 11-16: "i really don't want to track
-- those"): Booty Bay, Gadgetzan, Everlook, Valanaar on Zephras Isle, and the weekend auctioneers at
-- the Commerce Authority (Three Corners) and Durotar Supply camps. Known by place and by auctioneer.
L.NEUTRAL_HOUSE_PLACES = {['Booty Bay'] = true, ['Gadgetzan'] = true, ['Everlook'] = true, ['Valanaar'] = true,
    ['Zephras Isle'] = true, ['Three Corners'] = true, ['Durotar Supply and Logistics'] = true}
L.NEUTRAL_AUCTIONEERS = {['Auctioneer Kresky'] = true, ['Auctioneer Graves'] = true, ["Auctioneer O'reely"] = true,
    ['Auctioneer Beardo'] = true, ['Auctioneer Grizzlin'] = true, ['Zelena Favorbreeze'] = true,
    ['Auctioneer Quickcoin'] = true}
function L.neutralPlace(p)
    return p ~= nil and (L.NEUTRAL_HOUSE_PLACES[p.sub or ''] or L.NEUTRAL_HOUSE_PLACES[p.zone or '']) or false
end
-- BAG-35 (11-19: "there is like a bunch of books in the game that require collecting, one of the addons i believe is
-- oneforall has the list"): Forever's library books, {[item id] = its turn-in quest id} (OneForAll's Data.lua FLT.BOOKS,
-- 40 books), and who takes them (QuestieDB Forever's turn-in spot; the spot he talks to them at wins, 'place' 'books').
L.BOOKS = {[203755] = 79092, [203754] = 79091, [209845] = 78142, [208860] = 79093, [209849] = 78147,
    [209850] = 78148, [209848] = 78146, [209844] = 78127, [208185] = 79095, [210177] = 79096, [209843] = 78124,
    [209847] = 78145, [208800] = 79097, [209846] = 78143, [209851] = 78149, [207972] = 79094, [213165] = 79535,
    [215815] = 79948, [215816] = 79949, [215820] = 79951, [215824] = 79953, [215683] = 79947, [215817] = 79950,
    [215822] = 79952, [220345] = 81947, [220349] = 81953, [220350] = 81954, [220352] = 81955, [220353] = 81956,
    [220346] = 81949, [220348] = 81952, [220347] = 81951, [228132] = 84395, [228141] = 84402, [228135] = 84398,
    [228138] = 84400, [228140] = 84401, [228133] = 84396, [228134] = 84397, [228136] = 84399}
L.BOOK_TURN_IN = {
    Alliance = {who = 'Garion Wendell', where = 'at the top of the Mage Tower in Stormwind', zone = 'Stormwind City',
        map = 1453, x = 0.489, y = 0.866},
    Horde = {who = 'Owen Thadd', where = 'in the Magic Quarter of Undercity', zone = 'Undercity', map = 1458, x = 0.736, y = 0.330},
}
-- BAG-38b (11-25, Sparkwright in Ironforge's Library: "76.0, and 11.0 are where I study in ironforge"): where Study is cast,
-- by faction; the spots he casts it in since are learned (Game/Readers.lua, 'studySpots').
L.STUDY_SPOTS = {
    Alliance = {
        {name = 'the Ironforge Library', zone = 'Ironforge', map = 1455, x = 0.760, y = 0.110},
        {name = "Stormwind's library (Garion Wendell)", zone = 'Stormwind City', map = 1453, x = 0.489, y = 0.866},
    },
    Horde = {{name = "Undercity's library (Owen Thadd)", zone = 'Undercity', map = 1458, x = 0.736, y = 0.330}},
}
-- BAG-36a (11-25: "once i have 5 books that's when we actually go and turn them in no sooner")
L.BOOK_BATCH = 5
L.TOTEMS = {[5175] = 'Earth Totem', [5176] = 'Fire Totem', [5177] = 'Water Totem', [5178] = 'Air Totem'}

local K = NS.Know

-- This character's stacks (optionally at one place), and its count of an item.
function Ctx:stacks(place)
    local out = {}
    for _, h in ipairs(self.out.holdingsOf(self.char)) do
        if not place or h.place == place then out[#out + 1] = h end
    end
    return out
end
function Ctx:count(item, place) return self:held(item, place) end

local function cls(ctx, item)
    local i = ctx:info(item)
    return i and i.class, i and i.sub, i
end

function Ctx:isGear(item)
    local c = cls(self, item)
    local id = U.itemId(item)
    return (c == K.CLASS.weapon or c == K.CLASS.armor) and not L.TOOLS[id or 0]   -- tools are never gear (GEAR-34, Q-ITEM-20)
end
function Ctx:isBag(item) return (cls(self, item)) == K.CLASS.container end
function Ctx:isRecipe(item) return (cls(self, item)) == K.CLASS.recipe end
function Ctx:isFoodOrDrink(item)
    local c, s = cls(self, item)
    return c == K.CLASS.consumable and s == K.SUB.food
end
function Ctx:isGrey(item)
    local i = self:info(item)
    return i and i.quality == K.QUALITY.poor or false
end
function Ctx:isOpenable(item) return self:flags(item).open or false end
function Ctx:isCamp(item)
    local id = U.itemId(item) or 0
    if L.CAMP_IDS[id] or self:flags(item).camp then return true end
    local fromWindows = self.view:get('campItems', 'account')          -- CAMP-02: a window's Camping header
    return fromWindows and fromWindows[tostring(id)] or false
end
function Ctx:isTool(item) return L.TOOLS[U.itemId(item) or 0] ~= nil or U.itemId(item) == L.FLINT end
function Ctx:isFavorItem(item)
    local i = self:info(item)
    if not i or not i.name then return false end
    for _, pat in ipairs(L.FAVOR_PATTERNS) do if i.name:find(pat) then return true end end
    local id = U.itemId(item) or 0
    if i.name:find('Crate') and i.name:find('Sealed') and id >= L.CRATE_RANGE[1] and id <= L.CRATE_RANGE[2] then
        return true
    end
    return false
end
-- A quest item the log asks for, or one that starts a quest (BAG-05, BAG-06).
function Ctx:isQuestItem(item) return self:questNeed(item) > 0 or self:flags(item).questStart or false end

-- This visit's clicks (SELL-09, MAIL-20): an item taken out of the vendor list or the mail for this
-- visit only. kind is 'sell' or 'mail'.
function Ctx:skipped(kind, item)
    local v = self:mine('visit')
    return v and v.skip and v.skip[kind] and v.skip[kind][tostring(item)] or false
end
