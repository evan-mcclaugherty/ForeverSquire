"""Crafting (step D): the profession window reader (the `recipes` fact), the craft, learn and open-window
presses, and "Open your X window" (RULES.md PROF-28, PROF-31..37, PROF-53, CAMP-02, UI-11, BAG-30), in the
mock client with the quirks that shape them (QUIRKS.md Q-CRAFT-*). The mock (tests/wow_mock.lua) is
extended here, before the addon loads: a profession window that crafts, its frame, spells and stops."""
import unittest

from base import CoreCase, ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
WINDOWS = (ADDON / 'Rules' / 'Windows.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'

CLIENT = r"""
M.items[1251] = {name = 'Linen Bandage', sell = 10, class = 0, stack = 20}
M.items[2581] = {name = 'Heavy Linen Bandage', sell = 20, class = 0, stack = 20}
M.items[2996] = {name = 'Bolt of Linen Cloth', sell = 25, class = 7, stack = 10}
M.items[279981] = {name = 'Basic Campfire', sell = 0, class = 15, stack = 20}
M.items[4471] = {name = 'Flint and Tinder', sell = 1, class = 15, stack = 1}
M.items[2862] = {name = 'Rough Sharpening Stone', sell = 5, class = 7, stack = 20}
M.items[2852] = {name = 'Copper Chain Pants', sell = 50, class = 4, stack = 1}
M.items[6947] = {name = 'Instant Poison', sell = 5, class = 0, stack = 20}
M.items[2928] = {name = 'Dust of Decay', sell = 5, class = 7, stack = 20}
M.items[3371] = {name = 'Empty Vial', sell = 1, class = 7, stack = 20}
M.items[2598] = {name = 'Pattern: Red Linen Robe', sell = 10, class = 9, stack = 1}
M.items[2389] = {name = 'Red Linen Robe', sell = 30, class = 4, stack = 1}
M.items[90501] = {name = 'Camp Chair', sell = 0, class = 15, stack = 20}
M.items[90502] = {name = 'Field Guide', sell = 0, class = 15, stack = 20}
M.items[2304] = {name = 'Light Armor Kit', sell = 10, class = 0, stack = 10}
M.items[279990] = {name = 'Forever Awl', sell = 1, class = 15, stack = 1}

M.crafted, M.selects, M.stops, M.knownSpells, M.recipeCalls = {}, {}, 0, {}, 0
M.castTime, M.craftMode = 1, 'all'
M.spellNames = {[2842] = 'Poisons', [3273] = 'First Aid', [3908] = 'Tailoring', [2018] = 'Blacksmithing',
    [2550] = 'Cooking', [2656] = 'Smelting'}
C_Spell = {GetSpellName = function(id) return M.spellNames[id] end}
function IsPlayerSpell(id) return M.knownSpells[id] or false end
function InCombatLockdown() return M.combat or false end

-- The window's frame (Q-CRAFT-02): every selection is written down, in order.
TradeSkillFrame = {
    IsShown = function() return M.tsShown or false end,
    SearchBox = {SetText = function(_, t) M.selects[#M.selects + 1] = 'search:' .. tostring(t) end},
    RecipeList = {SetSelectedRecipeID = function(_, id) M.selects[#M.selects + 1] = 'list:' .. id end,
        ScrollToRecipe = function() end},
    DetailsFrame = {SetSelectedRecipeID = function(_, id) M.selects[#M.selects + 1] = 'details:' .. id end},
}
C_TradeSkillUI.OpenRecipe = function(id) M.openRecipe = id end
local schematic = C_TradeSkillUI.GetRecipeSchematic
C_TradeSkillUI.GetRecipeSchematic = function(id, ...)
    M.recipeCalls = M.recipeCalls + 1
    local s = schematic(id, ...)
    local r = M.tradeskill and M.tradeskill.recipes[id]
    if s and r and r.linkOnly then s.outputItemID = nil end
    return s
end
local base = C_TradeSkillUI.GetBaseProfessionInfo
C_TradeSkillUI.GetBaseProfessionInfo = function()
    if M.clientSays then return {professionName = M.clientSays, skillLevel = 1, maxSkillLevel = 75, professionID = 1} end
    return base()
end

-- A craft as the game does it: a cast a craft (unless the recipe is one a press, or nothing casts), the
-- reagents used, the product in the bags, the events.
C_TradeSkillUI.CraftRecipe = function(id, n)
    M.crafted[#M.crafted + 1] = {id, n, M.clock}
    local r = M.tradeskill and M.tradeskill.recipes[id]
    if not r or M.craftMode == 'none' then return end
    local count = M.craftMode == 'one' and 1 or n
    M.stopRepeat = false
    local i = 0
    local function one()
        i = i + 1
        if i > count or M.stopRepeat then return end
        M.fire('UNIT_SPELLCAST_START', 'player', 'cast' .. i, id)
        M.fire('TRADE_SKILL_CRAFT_BEGIN', id)
        C_Timer.After(M.castTime, function()
            if M.interrupt == i then M.fire('UNIT_SPELLCAST_INTERRUPTED', 'player', 'cast' .. i, id); return end
            for _, g in ipairs(r.reagents or {}) do M.give(g[1], -g[2]) end
            M.give(r.item, r.qty or 1)
            if M.afterCraft then M.afterCraft(i) end                -- a skill point may turn it grey
            M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast' .. i, id)
            M.fire('TRADE_SKILL_ITEM_CRAFTED_RESULT', {recipeID = id})
            M.fire('BAG_UPDATE_DELAYED')
            M.fire('TRADE_SKILL_LIST_UPDATE')
            C_Timer.After(0.1, one)
        end)
    end
    one()
end
C_TradeSkillUI.StopRecipeRepeat = function()
    M.stops = M.stops + 1
    M.stopRepeat = true
    if M.stopBlocked then M.fire('ADDON_ACTION_BLOCKED', 'ArthasForever2', 'StopRecipeRepeat()') end
end

function M.openWindow(t) M.tradeskill = t; M.tsShown = true; M.fire('TRADE_SKILL_SHOW'); M.advance(1.5) end
function M.closeWindow() M.tsShown = false; M.fire('TRADE_SKILL_CLOSE'); M.advance(0.5) end
function M.fillBags(n, id) for s = 1, 16 do if not M.bags[0][s] and n > 0 then M.bags[0][s] = {itemID = id or 2862, count = 1}; n = n - 1 end end end

-- Windows, as the game shows them.
function M.firstAid(extra)
    local t = {name = 'First Aid', skill = 40, max = 75, recipes = {
        [3275] = {name = 'Linen Bandage', item = 1251, qty = 1, learned = true, diff = 1, reagents = {{2589, 1}}, category = 20},
        [3276] = {name = 'Heavy Linen Bandage', item = 2581, qty = 1, learned = false, diff = 0, reagents = {{2589, 2}}, category = 20},
    }}
    for k, v in pairs(extra or {}) do t.recipes[k] = v end
    return t
end
M.categories = {[20] = {name = 'Bandages', parentCategoryID = 21}, [21] = {name = 'First Aid'},
    [30] = {name = 'Kits', parentCategoryID = 31}, [31] = {name = 'Camping', parentCategoryID = 32}, [32] = {name = 'Cooking'}}
"""

HELP = r"""
T = {plans = 0}
function T.fact(kind, key) local f = ArthasForever2DB.facts[kind]; return f and f[key or '""" + KEY + r"""'] and f[key or '""" + KEY + r"""'].v end
function T.rec(prof, spell) local r = T.fact('recipes'); return r and r[prof] and r[prof][spell] end
function T.craftRow(steps, extra)
    for _, s in ipairs(steps) do s.kind = s.kind or 'craft'; s.name = s.name or NS2.Act.name(s.item) end
    local row = {id = 'here|craft:' .. steps[1].item, kind = 'craft', stop = 'here', title = 'Make', steps = steps}
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end
function T.bandages(n, tier, more)
    local steps = {{item = '1251', count = n, spell = 3275, profession = 'First Aid', reminder = true, tier = tier or 'prof'}}
    for _, s in ipairs(more or {}) do steps[#steps + 1] = s end
    return T.craftRow(steps)
end
function T.press(row, secured) local res, text = NS2.Act.press(row, secured); return tostring(res) .. '|' .. tostring(text) end
function T.label(row) local text, state = NS2.Act.label(row); return tostring(text) .. '|' .. tostring(state) end
function T.secure(row)
    local a = NS2.Act.secure(row)
    if not a then return 'none' end
    return tostring(a.type) .. ':' .. tostring(a.spell or a.item)
end
function T.crafts() local o = {}; for _, c in ipairs(M.crafted) do o[#o + 1] = c[1] .. 'x' .. tostring(c[2]) end; return table.concat(o, ',') end
function T.said() return table.concat(M.printed, '\n') end
function T.status() return table.concat(T.told or {}, '\n') end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class CraftCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(HELP)

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
            M.printed = {}
            NS2.Sched.onPlan(function() T.plans = T.plans + 1 end)
            T.told = {}
            if NS2.Companion then NS2.Companion.say = function(t) T.told[#T.told + 1] = t end end
        """)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)


class ReaderTests(CraftCase):
    def test_a_window_read_records_each_recipe(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Mining', skill = 30, max = 75, recipes = {"
                     "[2657] = {name = 'Smelt Copper', item = 2840, qty = 1, learned = true, diff = 0, reagents = {{2770, 1}}}}})")
        r = 'T.rec("Mining", 2657)'
        self.assertEqual(self.ev(f'{r}.name'), 'Smelt Copper')
        self.assertEqual(self.ev(f'{r}.item'), '2840')                       # the product's key
        self.assertEqual(self.ev(f'{r}.qty'), 1)
        self.assertEqual(self.ev(f'{r}.reagents[1].item'), '2770')           # Q-CRAFT-07: 1 Copper Ore in
        self.assertEqual(self.ev(f'{r}.reagents[1].count'), 1)
        self.assertTrue(self.ev(f'{r}.learned'))
        self.assertEqual(self.ev(f'{r}.diff'), 'orange')                     # Q-CRAFT-04
        self.assertEqual(self.ev(f'{r}.skillUps'), 1)
        self.assertEqual(self.ev(f'#{r}.tools'), 0)
        self.assertEqual(self.ev('T.fact("recipes").Mining._skill'), 30)
        self.assertIsNotNone(self.ev('T.fact("recipes").Mining._at'))

    def test_a_recipe_two_levels_under_camping_is_marked_camping(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Cooking', skill = 50, max = 75, recipes = {"
                     "[90010] = {name = 'Basic Campfire', item = 279981, learned = true, diff = 1, category = 30},"
                     "[90011] = {name = 'Spiced Wolf Meat', item = 2680, learned = true, diff = 2, category = 99}}})")
        self.assertEqual(self.ev('T.rec("Cooking", 90010).header'), 'Camping')     # CAMP-02, Q-CRAFT-09
        self.assertIsNone(self.ev('T.rec("Cooking", 90011).header'))

    def test_tools_and_the_anvil_come_from_requires(self):
        self.login("C_Item.GetItemInfo = (function(f) return function(x) if x == 'Forever Awl' then return 'Forever Awl', '|Hitem:279990|h[Forever Awl]|h' end return f(x) end end)(C_Item.GetItemInfo)")
        self.run_lua("M.openWindow({name = 'Blacksmithing', skill = 10, max = 75, recipes = {"
                     "[2662] = {name = 'Copper Chain Pants', item = 2852, learned = true, diff = 0, reagents = {{2840, 4}},"
                     "  requires = {{name = 'Blacksmith Hammer', met = true, type = 1}, {name = 'Anvil', met = false, type = 0}}},"
                     "[2663] = {name = 'Rough Sharpening Stone', item = 2862, learned = true, diff = 1, reagents = {{2835, 1}},"
                     "  requires = {{name = 'Forever Awl', met = true, type = 1}}}}})")
        self.assertEqual(self.ev('T.rec("Blacksmithing", 2662).tools[1]'), 5956)  # PROF-53, Q-CRAFT-08
        self.assertEqual(self.ev('T.rec("Blacksmithing", 2662).station'), 'Anvil')
        self.assertEqual(self.ev('T.rec("Blacksmithing", 2663).tools[1]'), 279990)  # a tool only the window names
        self.assertIsNone(self.ev('T.rec("Blacksmithing", 2663).station'))

    def test_the_campfire_kit_needs_flint_and_tinder_though_the_window_does_not_say(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Cooking', skill = 5, max = 75, recipes = {"
                     "[90010] = {name = 'Basic Campfire', item = 279981, learned = true, diff = 0, category = 30}}})")
        self.assertEqual(self.ev('T.rec("Cooking", 90010).tools[1]'), 4471)       # Q-CRAFT-08

    def test_a_product_with_no_output_item_comes_from_the_link(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Tailoring', skill = 5, max = 75, recipes = {"
                     "[2963] = {name = 'Bolt of Linen Cloth', item = 2996, learned = true, diff = 0, reagents = {{2589, 2}}, linkOnly = true}}})")
        self.assertEqual(self.ev('T.rec("Tailoring", 2963).item'), '2996')        # Q-CRAFT-07

    def test_an_empty_window_never_replaces_the_list(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid())")
        self.run_lua("M.tradeskill = {name = 'First Aid', skill = 40, max = 75, recipes = {}}; M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev('T.rec("First Aid", 3275).name'), 'Linen Bandage')   # Q-CRAFT-19

    def test_a_burst_of_list_updates_reads_once_and_an_unchanged_window_is_not_read_again(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid()); M.recipeCalls = 0")
        self.run_lua("for i = 1, 10 do M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(0.1) end; M.advance(1)")
        self.assertEqual(self.ev('M.recipeCalls'), 0)                             # Q-EVT-06, Q-CRAFT-10
        self.run_lua("M.tradeskill.skill = 41; M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev('M.recipeCalls'), 2)                             # a skill point: one full read
        self.assertEqual(self.ev('T.fact("recipes")["First Aid"]._skill'), 41)

    def test_opening_leatherworking_then_skinning_gives_each_its_own_recipes(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Leatherworking', skill = 20, max = 75, recipes = {"
                     "[2152] = {name = 'Light Armor Kit', item = 2304, learned = true, diff = 1}}})")
        # Q-CRAFT-05: the client still names the last window while the list is already Skinning's
        self.run_lua("M.clientSays = 'Leatherworking'; M.openWindow({name = 'Skinning', skill = 20, max = 75, recipes = {"
                     "[90601] = {name = 'Camp Chair', item = 90501, learned = true, diff = 2},"
                     "[90602] = {name = 'Field Guide', item = 90502, learned = true, diff = 2}}})")
        self.assertIsNone(self.ev('T.rec("Leatherworking", 90601)'))              # held while the name settles
        self.run_lua("M.clientSays = nil; M.advance(4)")
        self.assertEqual(self.ev('T.rec("Skinning", 90601).name'), 'Camp Chair')
        self.assertEqual(self.ev('T.rec("Leatherworking", 2152).name'), 'Light Armor Kit')
        self.assertIsNone(self.ev('T.rec("Leatherworking", 90601)'))

    def test_a_recipe_learned_with_the_window_shut_is_marked_at_once(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid()); M.closeWindow()")
        self.assertFalse(self.ev('T.rec("First Aid", 3276).learned'))
        self.run_lua("M.fire('NEW_RECIPE_LEARNED', 3276)")
        self.assertTrue(self.ev('T.rec("First Aid", 3276).learned'))              # Q-EVT-08
        self.assertIn('First Aid: learned Heavy Linen Bandage.', self.ev('T.said()'))

    def test_a_trainer_lesson_is_marked_a_second_after_the_trainer_closes(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid()); M.closeWindow()")
        self.run_lua("M.fire('TRAINER_CLOSED'); M.knownSpells[3276] = true")     # the client reports it late
        self.assertFalse(self.ev('T.rec("First Aid", 3276).learned'))
        self.run_lua("M.advance(1.5)")
        self.assertTrue(self.ev('T.rec("First Aid", 3276).learned'))              # Q-EVT-09, Q-CRAFT-11

    def test_a_cooldown_recipe_says_when_it_is_ready(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Alchemy', skill = 200, max = 225, recipes = {"
                     "[11479] = {name = 'Transmute: Iron to Gold', item = 3577, learned = true, diff = 1, cooldown = 3600}}})")
        ready = self.ev('T.rec("Alchemy", 11479).cooldown')
        self.assertGreaterEqual(ready - self.ev('M.server'), 3600 - 60)          # Q-CRAFT-24
        self.assertLessEqual(ready - self.ev('M.server'), 3600 + 60)

    def test_the_poisons_window_is_read_as_poisons(self):
        self.login()
        self.run_lua("M.openWindow({name = 'Poisons', skill = 8, max = 110, recipes = {"
                     "[8681] = {name = 'Instant Poison', item = 6947, learned = true, diff = 0, reagents = {{2928, 1}, {3371, 1}}}}})")
        self.assertEqual(self.ev('T.rec("Poisons", 8681).item'), '6947')         # Q-CRAFT-20

    def test_a_window_still_loading_drops_nothing_and_says_nothing(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid()); M.printed = {}")
        self.run_lua("T.full = M.tradeskill.recipes; M.tradeskill.recipes = {[3276] = T.full[3276]};"
                     "M.tradeskill.skill = 41; M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev('T.rec("First Aid", 3275).name'), 'Linen Bandage')   # Q-CRAFT-06
        self.run_lua("M.tradeskill.recipes = T.full; M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev('T.rec("First Aid", 3275).name'), 'Linen Bandage')
        self.assertEqual(self.ev('T.said()'), '')                                  # nothing new learned

    def test_the_colours_seen_are_kept_with_their_skill(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid())")
        self.assertEqual(self.ev("ArthasForever2DB.facts.bands['First Aid'].v[3275].yellowMin"), 40)   # Q-CRAFT-04
        self.run_lua("M.tradeskill.skill = 59; M.tradeskill.recipes[3275].diff = 3; M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev("ArthasForever2DB.facts.bands['First Aid'].v[3275].greyMin"), 59)
        self.assertEqual(self.ev("ArthasForever2DB.facts.bands['First Aid'].v[3275].yellowMax"), 40)

    def test_chat_says_a_first_look_once_and_then_only_a_recipe_learned(self):
        self.login()
        self.run_lua("M.openWindow(M.firstAid()); M.closeWindow(); M.openWindow(M.firstAid())")
        said = self.ev('T.said()')
        self.assertEqual(said.count('First Aid: 1 learned recipes read'), 1)
        self.run_lua("M.printed = {}; M.tradeskill.recipes[3276].learned = true; M.tradeskill.skill = 41;"
                     "M.fire('TRADE_SKILL_LIST_UPDATE'); M.advance(1)")
        said = self.ev('T.said()')
        self.assertIn('First Aid: learned Heavy Linen Bandage.', said)
        self.assertEqual(len(said.splitlines()), 1)


class CraftTests(CraftCase):
    def first_aid(self, after='', bags='M.give(2589, 20)'):
        self.login(bags)
        self.run_lua(after)
        self.run_lua("M.openWindow(M.firstAid())")

    def test_one_press_makes_all_that_is_left_across_the_rows_steps(self):
        self.first_aid()
        row = "T.bandages(2, 'prof', {{item = '1251', count = 1, spell = 3275, profession = 'First Aid', reminder = true, tier = 'gear'}})"
        self.run_lua(f'T.row = {row}')
        self.assertEqual(self.ev('T.label(T.row)'), 'Make 3 Linen Bandage|ready')
        self.assertEqual(self.ev('T.press(T.row)').split('|')[0], 'acting')
        self.assertEqual(self.ev('T.crafts()'), '3275x3')                        # PROF-34: one press, all three
        self.run_lua('M.advance(5)')
        self.assertEqual(self.ev('NS2.Act.count("1251")'), 3)
        self.assertIsNone(self.ev('NS2.Exec.busy'))

    def test_the_recipe_is_selected_before_the_craft(self):
        self.first_aid()
        self.run_lua("M.selects = {}; T.press(T.bandages(1))")
        self.assertEqual(list(self.ev('M.selects').values()),
                         ['search:Linen Bandage', 'list:3275', 'details:3275'])   # Q-CRAFT-02
        self.assertIsNone(self.ev('M.openRecipe'))

    def test_a_shut_window_is_opened_at_the_recipe(self):
        self.first_aid()
        self.run_lua("M.closeWindow(); M.selects = {}")
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Open First Aid: make Linen Bandage|ready')
        self.assertEqual(self.ev('T.press(T.bandages(2))').split('|')[0], 'shown')
        self.assertEqual(self.ev('M.openedSkillLine'), 129)                       # Q-CRAFT-15
        self.assertEqual(self.ev('#M.crafted'), 0)
        self.run_lua("M.openWindow(M.firstAid())")
        self.assertEqual(list(self.ev('M.selects').values()),
                         ['search:Linen Bandage', 'list:3275', 'details:3275'])   # PROF-35: at that recipe
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Make 2 Linen Bandage|ready')

    def test_with_its_spell_known_the_button_casts_the_window_open(self):
        self.first_aid("NS2.store:set('spells', '" + KEY + "', {known = {['First Aid'] = true}})")
        self.run_lua("M.closeWindow()")
        self.assertEqual(self.ev('T.secure(T.bandages(2))'), 'spell:First Aid')
        self.assertEqual(self.ev('T.press(T.bandages(2), true)').split('|')[0], 'secure')
        self.assertIsNone(self.ev('M.openedSkillLine'))
        self.run_lua("M.openWindow(M.firstAid())")
        self.assertEqual(self.ev('T.secure(T.bandages(2))'), 'none')              # open: the press crafts

    def test_a_profession_he_has_is_cast_open_though_the_spellbook_misses_it(self):
        # PROF-35a (11-19: "the enchanting window doesn't open when i press the button"; Forever's spellbook read
        # lists no profession spell)
        self.first_aid("NS2.store:set('spells', '" + KEY + "', {known = {['Lightning Bolt'] = true}})")
        self.run_lua("M.closeWindow(); NS2.store:set('skills', '" + KEY + "', {['First Aid'] = {rank = 40, max = 75}})")
        self.assertEqual(self.ev('T.secure(T.bandages(2))'), 'spell:First Aid')
        self.assertEqual(self.ev('T.press(T.bandages(2), true)').split('|')[0], 'secure')

    def test_with_a_window_up_and_no_old_frame_the_craft_never_reopens_it(self):
        # PROF-35b (11-19: "when you do the enchant it closes the window again"): no OpenRecipe with a window up
        self.first_aid()
        self.run_lua("M.openRecipe = nil; T.savedFrame = TradeSkillFrame; TradeSkillFrame = nil")
        self.assertEqual(self.ev('T.press(T.bandages(2))').split('|')[0], 'acting')
        self.assertIsNone(self.ev('M.openRecipe'))
        self.assertEqual(self.ev('T.crafts()'), '3275x2')
        trace = self.ev("(function() local o = {} for _, e in ipairs(NS2.Craft.traceDebug()) do o[#o + 1] = e.ev .. ': ' .. tostring(e.d) end return table.concat(o, ' | ') end)()")
        self.assertIn('craft press: Linen Bandage x2', trace)
        self.assertIn('select: none', trace)
        self.assertIn('craft call: ok', trace)
        self.run_lua("TradeSkillFrame = T.savedFrame")

    def test_an_enchant_opens_its_window_at_it_and_is_cast_by_hand(self):
        # PROF-01i (11-28, Ashgrove at "Make 1 Enchant Bracer - Minor Spirit", the button "Nothing to make" and nothing
        # else to do: "he's not crafting anything and is stuck doing nothing")
        ench = ("{[9999] = {name = 'Enchant Bracer - Minor Spirit', learned = true, diff = 1, reagents = {{2589, 1}}, "
                "category = 20}}")
        self.login('M.give(2589, 20)')
        self.run_lua(f"M.openWindow(M.firstAid({ench}))")
        self.run_lua("""T.row = {id = 'here|craft:e', kind = 'craft', stop = 'here', title = 'Make', steps = {{kind = 'craft',
            count = 1, spell = 9999, profession = 'First Aid', reminder = true, tier = 'prof', name = 'Enchant Bracer - Minor Spirit'}}}""")
        self.assertEqual(self.ev('T.label(T.row)'),
                         'By hand: cast Enchant Bracer - Minor Spirit from your First Aid window onto your own gear|grey')
        self.run_lua("M.selects = {}")
        self.assertEqual(self.ev('T.press(T.row)').split('|')[0], 'skip')
        self.assertIn('list:9999', list(self.ev('M.selects').values()))           # selected for his own cast
        self.assertEqual(self.ev('#M.crafted'), 0)
        self.run_lua("M.closeWindow(); M.selects = {}")
        self.assertEqual(self.ev('T.label(T.row)'), 'Open First Aid: Enchant Bracer - Minor Spirit (cast by hand)|ready')
        self.assertEqual(self.ev('T.press(T.row)').split('|')[0], 'shown')
        self.run_lua(f"M.openWindow(M.firstAid({ench}))")
        self.assertIn('list:9999', list(self.ev('M.selects').values()))           # opened at it
        self.assertEqual(self.ev('#M.crafted'), 0)

    def test_an_unlearned_recipe_is_never_pressed(self):
        self.first_aid()
        row = "T.craftRow({{item = '2581', count = 2, spell = 3276, profession = 'First Aid', reminder = true, tier = 'gear'}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Heavy Linen Bandage is not learned yet|grey')
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'skip')       # PROF-32, Q-CRAFT-03
        self.assertEqual(self.ev('#M.crafted'), 0)

    def test_a_grey_recipe_is_never_pressed_for_skill_but_still_makes_gear(self):
        self.first_aid()
        self.run_lua("M.tradeskill.recipes[3275].diff = 3")
        self.assertEqual(self.ev('T.label(T.bandages(4))'), 'No skill from it now: the plan moves on|grey')
        self.assertEqual(self.ev('T.press(T.bandages(4))').split('|')[0], 'skip')  # PROF-31
        self.assertEqual(self.ev('#M.crafted'), 0)
        row = "T.bandages(4, 'prof', {{item = '1251', count = 1, spell = 3275, profession = 'First Aid', reminder = true, tier = 'gear'}})"
        self.run_lua(f"T.press({row})")
        self.assertEqual(self.ev('T.crafts()'), '3275x1')                        # the gear one only

    def test_a_part_for_another_craft_is_made_grey_or_not(self):
        # PROF-31a, 11-17: 44 Bolt of Linen Cloth for 14 Simple Kilts said "No skill from it now"
        self.first_aid(bags='M.give(2589, 20)')
        self.run_lua("M.tradeskill.recipes[3275].diff = 3")
        row = "T.craftRow({{item = '1251', count = 4, spell = 3275, profession = 'First Aid', reminder = true, tier = 'prof', part = true}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Make 4 Linen Bandage|ready')
        self.run_lua(f"T.press({row}); M.advance(10)")
        self.assertEqual(self.ev('T.crafts()'), '3275x4')
        self.assertEqual(self.ev('M.stops'), 0)                                  # never stopped for its colour

    def test_a_chain_gone_grey_is_stopped(self):
        self.first_aid()
        self.run_lua("M.afterCraft = function(i) if i == 2 then M.tradeskill.recipes[3275].diff = 3 end end")
        self.run_lua("T.press(T.bandages(6)); M.advance(10)")
        self.assertEqual(self.ev('M.stops'), 1)                                  # PROF-31, Q-CRAFT-04
        self.assertEqual(self.ev('NS2.Act.count("1251")'), 2)
        self.assertIsNone(self.ev('NS2.Exec.busy'))

    YELLOW = "T.craftRow({{item = '1251', count = %d, spell = 3275, profession = 'First Aid', reminder = true, tier = 'prof', colour = '%s'}})"

    def test_a_chain_picked_yellow_stops_when_it_turns_green(self):
        # PROF-14a, 11-17: Simple Kilt picked yellow at 90 went green at 95 and all 14 were made
        self.first_aid()
        self.run_lua("M.afterCraft = function(i) if i == 2 then M.tradeskill.recipes[3275].diff = 2 end end")
        self.run_lua(f"T.press({self.YELLOW % (6, 'yellow')}); M.advance(10)")
        self.assertEqual(self.ev('M.stops'), 1)
        self.assertEqual(self.ev('NS2.Act.count("1251")'), 2)
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Linen Bandage turned green after 2', self.ev('T.status()') + self.ev('T.said()'))
        self.assertEqual(self.ev(f"T.label({self.YELLOW % (4, 'yellow')})"), 'Green now: the plan picks again|grey')
        self.assertEqual(self.ev(f"T.press({self.YELLOW % (4, 'yellow')})").split('|')[0], 'skip')

    def test_a_green_the_plan_picked_is_made(self):
        # PROF-14: "obviously green if its necessary": a green picked because nothing orange or yellow gives the point
        self.first_aid()
        self.run_lua("M.tradeskill.recipes[3275].diff = 2")
        self.assertEqual(self.ev(f"T.label({self.YELLOW % (4, 'green')})"), 'Make 4 Linen Bandage|ready')
        self.run_lua(f"T.press({self.YELLOW % (4, 'green')}); M.advance(10)")
        self.assertEqual(self.ev('T.crafts()'), '3275x4')
        self.assertEqual(self.ev('M.stops'), 0)

    def test_a_skill_craft_of_any_tier_stops_at_green(self):
        # a skill craft to reach gear (tier 'gear') or getting ahead is still for skill
        self.first_aid()
        self.run_lua("M.tradeskill.recipes[3275].diff = 2")
        row = "T.craftRow({{item = '1251', count = 4, spell = 3275, profession = 'First Aid', reminder = true, tier = 'ahead', colour = 'orange'}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Green now: the plan picks again|grey')

    def test_a_refused_stop_is_never_asked_again(self):
        self.first_aid()
        self.run_lua("M.stopBlocked = true; M.afterCraft = function(i) if i == 1 then M.tradeskill.recipes[3275].diff = 3 end end")
        self.run_lua("T.press(T.bandages(3)); M.advance(10)")
        self.assertEqual(self.ev('M.stops'), 1)
        self.assertIn('Stop crafting: press Esc or move.', self.ev('T.said()'))  # Q-SEC-06
        self.assertEqual(self.ev("ArthasForever2DB.observed['Q-SEC-06'].v"), 'refused')
        self.run_lua("M.tradeskill.recipes[3275].diff = 1; M.afterCraft = function(i) if i == 1 then M.tradeskill.recipes[3275].diff = 3 end end")
        self.run_lua("M.advance(7); T.press(T.bandages(3)); M.advance(10)")
        self.assertEqual(self.ev('M.stops'), 1)

    def test_an_anvil_craft_waits_for_the_anvil(self):
        self.login("M.give(2840, 8)")
        self.run_lua("M.openWindow({name = 'Blacksmithing', skill = 10, max = 75, recipes = {"
                     "[2662] = {name = 'Copper Chain Pants', item = 2852, learned = true, diff = 0, reagents = {{2840, 4}},"
                     "  requires = {{name = 'Anvil', met = false, type = 0}}}}})")
        row = "T.craftRow({{item = '2852', count = 1, spell = 2662, profession = 'Blacksmithing', reminder = true, tier = 'gear'}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Make it at the anvil|grey')  # PROF-33
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'skip')
        self.run_lua("M.tradeskill.recipes[2662].requires[1].met = true")
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'acting')
        self.assertEqual(self.ev('T.crafts()'), '2662x1')

    def test_a_fire_craft_with_no_fire_near_places_a_campfire_kit_first(self):
        # PROF-33a (11-16: "how can i make it here? there is no fire here?")
        window = ("M.openWindow({name = 'Cooking', skill = 119, max = 150, recipes = {"
                  "[2545] = {name = 'Cooked Crab Claw', item = 2682, learned = true, diff = 0, reagents = {{2675, 1}, {2678, 1}},"
                  "  requires = {{name = 'Cooking Fire', met = false, type = 0}}}}})")
        self.login("M.items[2675] = {name = 'Crab Meat', sell = 1, class = 7, stack = 20}; "
                   "M.items[2678] = {name = 'Mild Spices', sell = 1, class = 7, stack = 20}; "
                   "M.items[2682] = {name = 'Cooked Crab Claw', sell = 1, class = 0, stack = 20}; "
                   "M.give(2675, 1); M.give(2678, 1); M.give(279981, 5)")
        self.run_lua(window)
        row = "T.craftRow({{item = '2682', count = 1, spell = 2545, profession = 'Cooking', reminder = true, tier = 'prof'}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Place a campfire to make Cooked Crab Claw|ready')
        self.assertTrue(self.ev(f'T.secure({row})').startswith('item:0 '))          # his own press uses the kit
        self.assertEqual(self.ev(f'T.press({row}, true)').split('|')[0], 'secure')
        self.assertEqual(self.ev('#M.crafted'), 0)
        self.run_lua("M.tradeskill.recipes[2545].requires[1].met = true")              # the fire burns
        self.assertEqual(self.ev(f'T.label({row})'), 'Make 1 Cooked Crab Claw|ready')
        self.assertEqual(self.ev(f'T.secure({row})'), 'none')

    def test_in_a_capital_a_fire_craft_goes_to_a_fire_never_a_kit(self):
        # PROF-33b (11-16: "you can't place a campfire in a city")
        window = ("M.openWindow({name = 'Cooking', skill = 119, max = 150, recipes = {"
                  "[2545] = {name = 'Cooked Crab Claw', item = 2682, learned = true, diff = 0, reagents = {{2675, 1}, {2678, 1}},"
                  "  requires = {{name = 'Cooking Fire', met = false, type = 0}}}}})")
        self.login("M.mapID = 1453; M.items[2675] = {name = 'Crab Meat', sell = 1, class = 7, stack = 20}; "
                   "M.items[2678] = {name = 'Mild Spices', sell = 1, class = 7, stack = 20}; "
                   "M.items[2682] = {name = 'Cooked Crab Claw', sell = 1, class = 0, stack = 20}; "
                   "M.give(2675, 1); M.give(2678, 1); M.give(279981, 5)")
        self.run_lua(window)
        row = ("T.craftRow({{item = '2682', count = 1, spell = 2545, profession = 'Cooking', reminder = true, tier = 'prof'}},"
               " {placeName = 'Stephen Ryback'})")
        # 11-21 (his partner: the button held a greyed fishing reminder while this was stop 1): the press is the trip there
        self.assertEqual(self.ev(f'T.label({row})'), 'Cook it at a fire: go to Stephen Ryback|ready')
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'away')
        self.assertEqual(self.ev(f'T.secure({row})'), 'none')                         # no kit used in a city
        self.run_lua("M.tradeskill.recipes[2545].requires[1].met = true")              # at a fire now
        self.assertEqual(self.ev(f'T.label({row})'), 'Make 1 Cooked Crab Claw|ready')
        self.assertEqual(self.ev("#NS2.store:get('place', 'fire')"), 1)               # remembered for next time

    def test_a_fire_craft_with_no_kit_says_so(self):
        self.login("M.items[2675] = {name = 'Crab Meat', sell = 1, class = 7, stack = 20}; "
                   "M.items[2678] = {name = 'Mild Spices', sell = 1, class = 7, stack = 20}; "
                   "M.items[2682] = {name = 'Cooked Crab Claw', sell = 1, class = 0, stack = 20}; "
                   "M.give(2675, 1); M.give(2678, 1)")
        self.run_lua("M.openWindow({name = 'Cooking', skill = 119, max = 150, recipes = {"
                     "[2545] = {name = 'Cooked Crab Claw', item = 2682, learned = true, diff = 0, reagents = {{2675, 1}, {2678, 1}},"
                     "  requires = {{name = 'Cooking Fire', met = false, type = 0}}}}})")
        row = "T.craftRow({{item = '2682', count = 1, spell = 2545, profession = 'Cooking', reminder = true, tier = 'prof'}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Cook it at a fire: no campfire kit in your bags|grey')

    def test_an_anvil_craft_far_from_its_trainer_says_where_to_go(self):
        self.login("M.give(2840, 8)")
        self.run_lua("M.openWindow({name = 'Blacksmithing', skill = 10, max = 75, recipes = {"
                     "[2662] = {name = 'Copper Chain Pants', item = 2852, learned = true, diff = 0, reagents = {{2840, 4}},"
                     "  requires = {{name = 'Anvil', met = false, type = 0}}}}}); M.closeWindow()")
        row = ("T.craftRow({{item = '2852', count = 1, spell = 2662, profession = 'Blacksmithing', reminder = true, tier = 'gear'}},"
               " {placeName = 'Tharynn', place = {wx = 0, wy = 0, continent = 0}})")
        self.assertEqual(self.ev(f'T.label({row})'), 'Go to Tharynn|ready')            # PROF-33: the press goes there
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'away')
        self.assertIsNone(self.ev('M.openedSkillLine'))

    def test_a_window_just_shown_is_never_cast_shut(self):
        self.first_aid("NS2.store:set('spells', '" + KEY + "', {known = {['First Aid'] = true}})")
        self.run_lua("M.closeWindow(); M.tsShown = true; M.fire('TRADE_SKILL_SHOW')")    # read a beat later
        self.assertEqual(self.ev('T.secure(T.bandages(2))'), 'none')
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Reading the window...|busy')    # PROF-35b: the button stays
        self.run_lua("M.advance(1.5)")
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Make 2 Linen Bandage|ready')

    def test_flint_and_tinder_in_the_bank_stops_the_campfire(self):
        self.login("M.bank[6] = {[1] = {itemID = 4471, count = 1}}")
        self.run_lua("M.openWindow({name = 'Cooking', skill = 5, max = 75, recipes = {"
                     "[90010] = {name = 'Basic Campfire', item = 279981, learned = true, diff = 0, category = 30,"
                     "  requires = {{name = 'Flint and Tinder', type = 1}}}}})")
        row = "T.craftRow({{item = '279981', count = 4, spell = 90010, profession = 'Cooking', reminder = true, tier = 'fight'}})"
        self.assertEqual(self.ev(f'T.label({row})'), 'Flint and Tinder is not in your bags|grey')   # Q-CRAFT-08
        self.run_lua("M.give(4471, 1)")
        self.assertEqual(self.ev(f'T.label({row})'), 'Make 4 Basic Campfire|ready')

    def test_campfires_are_made_all_at_once(self):
        # Q-UNSURE-17 settled (11-16: "campfires repeat just fine")
        self.login("M.give(4471, 1)")
        self.run_lua("M.openWindow({name = 'Cooking', skill = 5, max = 75, recipes = {"
                     "[90010] = {name = 'Basic Campfire', item = 279981, learned = true, diff = 0, category = 30}}})")
        row = "T.craftRow({{item = '279981', count = 4, spell = 90010, profession = 'Cooking', reminder = true, tier = 'fight'}})"
        self.run_lua(f"T.r = {row}; T.press(T.r)")
        self.assertEqual(self.ev('T.crafts()'), '90010x4')

    def test_reagents_in_the_bank_leave_the_craft_waiting(self):
        self.first_aid(bags="M.bank[6] = {[1] = {itemID = 2589, count = 20}}")
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Its reagents are not in your bags|grey')   # Q-CRAFT-13
        self.assertEqual(self.ev('T.press(T.bandages(2))').split('|')[0], 'skip')

    def test_the_bags_hold_fewer_reagents_than_the_row_so_the_press_makes_what_they_allow(self):
        self.first_aid(bags="M.give(2589, 3)")
        self.assertEqual(self.ev('T.label(T.bandages(5))'), 'Make 3 Linen Bandage|ready')

    def test_full_bags_wait_unless_the_product_stacks_on_one_held(self):
        self.first_aid(bags="M.give(2589, 20); M.fillBags(15)")
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Bags full: make room first|grey')   # BAG-30
        self.assertEqual(self.ev('T.press(T.bandages(2))').split('|')[0], 'skip')
        self.run_lua("M.bags[0][16] = nil; M.bags[0][2] = {itemID = 1251, count = 3}")
        self.run_lua("M.bags[0][16] = {itemID = 2862, count = 1}")
        self.assertEqual(self.ev('T.label(T.bandages(2))'), 'Make 2 Linen Bandage|ready')   # Q-CRAFT-14

    def test_no_cast_in_two_seconds_makes_the_next_press_ask_for_one(self):
        self.first_aid()
        self.run_lua("M.craftMode = 'none'; T.press(T.bandages(9)); M.advance(3)")
        self.assertEqual(self.ev('T.crafts()'), '3275x9')
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.run_lua("M.craftMode = 'all'; T.press(T.bandages(9))")
        self.assertEqual(self.ev('T.crafts()'), '3275x9,3275x1')                 # Q-CRAFT-12

    def test_no_timer_ever_crafts(self):
        self.first_aid()
        # what a timer would do: the action without his press (Q-SEC-05)
        self.run_lua("NS2.Exec.press('craft', {spell = 3275, item = '1251', name = 'Linen Bandage', product = 'Linen Bandage',"
                     " prof = 'First Aid', n = 2, total = 2}); M.advance(2)")
        self.assertEqual(self.ev('#M.crafted'), 0)
        self.assertIsNone(self.ev('NS2.Exec.busy'))

    def test_a_poison_from_its_source_finds_its_recipe_by_the_product(self):
        self.login("M.give(2928, 5); M.give(3371, 5)")
        row = "T.craftRow({{item = '6947', count = 5, tier = 'fight'}})"                 # a craft source: no spell
        self.assertEqual(self.ev(f'T.label({row})'), 'Open Poisons: make Instant Poison|ready')
        self.assertEqual(self.ev(f'T.secure({row})'), 'spell:Poisons')                # Q-SEC-18
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'secure')
        self.assertIsNone(self.ev('M.openedSkillLine'))
        self.run_lua("M.openWindow({name = 'Poisons', skill = 8, max = 110, recipes = {"
                     "[8681] = {name = 'Instant Poison', item = 6947, learned = true, diff = 0, reagents = {{2928, 1}, {3371, 1}}}}})")
        self.assertEqual(self.ev(f'T.press({row})').split('|')[0], 'acting')
        self.assertEqual(self.ev('T.crafts()'), '8681x5')                           # Q-CRAFT-20: all five at once

    def test_rows_hold_still_and_the_count_ticks_down(self):
        self.first_aid()
        self.run_lua("NS2.Sched.buildNow(); T.r = T.bandages(4); T.r.title = 'Make 4 Linen Bandage'; NS2.errands.rows = {T.r}")
        self.run_lua("T.plans = 0; T.press(T.r); M.advance(1.05)")
        self.assertEqual(self.ev('T.r.title'), 'Make 3 Linen Bandage')               # UI-11: the count ticks down
        self.run_lua("M.advance(3.5)")
        self.assertEqual(self.ev('T.r.title'), 'Make 0 Linen Bandage')
        self.assertEqual(self.ev('T.plans'), 0)                                      # no new plan while crafting
        self.assertTrue(self.ev('NS2.Craft.holding()'))
        self.run_lua("M.advance(7); M.advance(1)")
        self.assertFalse(self.ev('NS2.Craft.holding()'))
        self.assertGreaterEqual(self.ev('T.plans'), 1)                               # one plan once it settles

    def test_a_press_again_while_the_rows_are_held_makes_only_what_is_left(self):
        self.first_aid()
        self.run_lua("M.interrupt = 3; T.r = T.bandages(5); T.press(T.r); M.advance(6); M.interrupt = nil")
        self.assertTrue(self.ev('NS2.Craft.holding()'))                             # the plan still says 5
        self.assertEqual(self.ev('T.label(T.r)'), 'Make 3 Linen Bandage|ready')
        self.run_lua("T.press(T.r)")
        self.assertEqual(self.ev('T.crafts()'), '3275x5,3275x3')

    def test_a_planned_craft_reminder_becomes_a_row_the_press_makes(self):
        self.first_aid()
        self.run_lua("""
            NS2.Rules.add{id = 'T-CRAFT', title = 'test craft', wants = function(ctx)
                if not ctx.current then return end
                ctx:remind{kind = 'craft', text = 'Make 2 Linen Bandage', item = '1251', count = 2, spell = 3275,
                    profession = 'First Aid', parts = {{item = '2589', count = 2}}, tier = 'prof', why = 'for skill'}
            end}
            NS2.Sched.buildNow()
            for _, r in ipairs(NS2.errands.rows) do if r.kind == 'craft' then T.r = r end end
        """)
        self.assertEqual(self.ev('T.r.title'), 'Make 2 Linen Bandage')
        self.assertEqual(self.ev('T.label(T.r)'), 'Make 2 Linen Bandage|ready')
        self.run_lua('T.press(T.r)')
        self.assertEqual(self.ev('T.crafts()'), '3275x2')

    def test_an_interrupted_craft_says_how_many_are_left(self):
        self.first_aid()
        self.run_lua("M.interrupt = 3; T.r = T.bandages(5); T.press(T.r); M.advance(6)")
        self.assertEqual(self.ev('NS2.Act.count("1251")'), 2)
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Stopped making Linen Bandage: 2 of 5 made', self.ev('T.status()'))


class LearnAndOpenTests(CraftCase):
    def test_a_recipe_in_the_bags_is_learned_through_the_secure_button(self):
        self.login("M.bags[0][5] = {itemID = 2598, count = 1}")
        self.run_lua("M.openWindow({name = 'Tailoring', skill = 40, max = 75, recipes = {"
                     "[2389] = {name = 'Red Linen Robe', item = 2389, learned = false, diff = 0, reagents = {{2996, 3}}}}}); M.closeWindow()")
        self.run_lua("T.row = {id = 'here|learn', kind = 'learn', title = 'Learn Red Linen Robe', steps = {"
                     "{kind = 'learn', stack = '" + KEY + "|bags|0|5', item = '2598', name = 'Pattern: Red Linen Robe'}}}")
        self.assertEqual(self.ev('T.secure(T.row)'), 'item:0 5')                    # PROF-28, Q-SEC-12
        self.assertEqual(self.ev('T.press(T.row, true)').split('|')[0], 'secure')
        self.assertEqual(self.ev('#M.sold'), 0)                                     # no use from addon code
        self.run_lua("M.bags[0][5] = nil; M.fire('NEW_RECIPE_LEARNED', 2389)")
        self.assertTrue(self.ev('T.rec("Tailoring", 2389).learned'))
        self.assertEqual(self.ev('T.rec("Tailoring", 2389).recipe'), '2598')        # what taught it

    def test_a_sorted_bag_moves_the_aim_to_the_recipe(self):
        self.login("M.bags[0][9] = {itemID = 2598, count = 1}")
        self.run_lua("T.row = {id = 'here|learn', kind = 'learn', title = 'Learn Red Linen Robe', steps = {"
                     "{kind = 'learn', stack = '" + KEY + "|bags|0|5', item = '2598', name = 'Pattern: Red Linen Robe'}}}")
        self.assertEqual(self.ev('T.secure(T.row)'), 'item:0 9')                    # Q-SEC-16

    def test_open_your_window_opens_it_by_its_skill_line(self):
        self.login()
        self.run_lua("T.row = {id = 'here|open', kind = 'open-window', title = 'Open your Skinning window', steps = {"
                     "{kind = 'open-window', profession = 'Skinning', skillLine = 393}}}")
        self.assertEqual(self.ev('T.secure(T.row)'), 'none')
        self.assertEqual(self.ev('T.press(T.row)').split('|')[0], 'shown')
        self.assertEqual(self.ev('M.openedSkillLine'), 393)                         # PROF-37, Q-CRAFT-15

    def test_the_poisons_window_opens_only_by_his_press(self):
        self.login()
        self.run_lua("T.row = {id = 'here|open', kind = 'open-window', title = 'Open your Poisons window', steps = {"
                     "{kind = 'open-window', profession = 'Poisons', skillLine = 40}}}")
        self.assertEqual(self.ev('T.secure(T.row)'), 'spell:Poisons')               # Q-SEC-18
        self.assertEqual(self.ev('T.press(T.row)').split('|')[0], 'secure')
        self.assertIsNone(self.ev('M.openedSkillLine'))
        self.assertEqual(self.ev('T.press(T.row, true)'), 'secure|Opening your Poisons window')


WINDOW_RULE = r"""
local function skills(list) T.s:set('skills', 'A-R', list) end
T.skills = skills
"""


class WindowsRuleTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{WINDOWS}"))("ArthasForever2", NS)')
        self.run_lua(WINDOW_RULE + "T.char('A', 100, {})")

    def rows(self):
        self.run_lua("T.plan('A-R'); T.e = NS.Errands.build(T.p, T.view, {char = 'A-R', here = {}, dist = function() return nil end})")
        out = []
        for i in range(1, int(self.ev('#T.e.rows')) + 1):
            out.append(self.ev(f'T.e.rows[{i}].title'))
        return out

    def test_a_window_never_read_gets_open_your_window(self):
        self.run_lua("T.skills({Tailoring = {rank = 12, max = 75}, Herbalism = {rank = 20, max = 75},"
                     " Fishing = {rank = 3, max = 75}, Swords = {rank = 30, max = 100}})")
        self.assertEqual(self.rows(), ['Open your Tailoring window'])               # PROF-37; no window: none
        self.assertEqual(self.ev('T.e.rows[1].kind'), 'open-window')
        self.assertEqual(self.ev('T.e.rows[1].steps[1].skillLine'), 197)

    def test_a_window_read_once_has_no_row(self):
        self.run_lua("T.skills({Tailoring = {rank = 12, max = 75}, Cooking = {rank = 1, max = 75}})"
                     "; T.s:set('recipes', 'A-R', {Tailoring = {_at = 1, [2963] = {name = 'Bolt of Linen Cloth', item = '2996', learned = true}}})")
        self.assertEqual(self.rows(), ['Open your Cooking window'])

    def test_skinning_and_poisons_windows_are_asked_for_too(self):
        self.run_lua("T.skills({Skinning = {rank = 20, max = 75}, Poisons = {rank = 8, max = 110}, Mining = {rank = 0, max = 75}})")
        self.assertEqual(sorted(self.rows()), ['Open your Poisons window', 'Open your Skinning window'])

    def test_an_empty_read_still_counts_as_read(self):
        self.run_lua("T.skills({Skinning = {rank = 20, max = 75}}); T.s:set('recipes', 'A-R', {Skinning = {_at = 1}})")
        self.assertEqual(self.rows(), [])


if __name__ == '__main__':
    unittest.main()
