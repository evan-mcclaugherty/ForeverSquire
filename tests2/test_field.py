"""The field's poison reminder and its chooser (RULES.md FIELD-05..10, Q-SPELL-10/11, Q-MAP-01/02, Q-SEC-13/18):
the rule in a Lua with no game, then the reader, the row's press, the chooser and the companion's border in
the mock client."""
import unittest

from base import CoreCase, ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

FIELD = (ADDON / 'Rules' / 'Field.lua').as_posix()
MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'

# A level 24 rogue out in Elwynn with a dagger in each hand; `field` and `where` as the reader writes them.
HELP = r"""
T.info = function(id, name, class, sub, req, stack)
    T.s:set('iteminfo', tostring(id), {name = name, class = class, sub = sub, req = req, stack = stack or 20, sell = 1})
end
T.info(6947, 'Instant Poison', 0, 0, 20); T.info(6949, 'Instant Poison II', 0, 0, 28)
T.info(3775, 'Crippling Poison', 0, 0, 20); T.info(2092, 'Worn Dagger', 2, 15, 1, 1)
T.hands = function(main, off)
    local h = {}
    if main ~= nil then h.main = {slot = 16, weapon = '2092', on = main} end
    if off ~= nil then h.off = {slot = 17, weapon = '2092', on = off} end
    return h
end
T.rogue = function(opts)
    opts = opts or {}
    local k = T.char('A', 5000, opts.bags or {{'6947', 20}, {'3775', 20}}, opts.bank)
    T.s:set('identity', k, {name = 'A', class = opts.class or 'ROGUE', level = opts.level or 24, money = 5000})
    T.s:set('where', k, opts.where or {zone = 'Elwynn Forest'})
    if opts.field ~= false then
        T.s:set('field', k, opts.field or {armed = true, hands = T.hands(false, false)})
    end
    return k
end
T.reminder = function(rule)
    for _, r in ipairs(T.p.reminders) do if r.rule == rule then return r end end
end
T.text = function(rule) local r = T.reminder(rule); return r and r.text end
T.rows = function()
    T.e = NS.Errands.build(T.p, T.view, {char = 'A-R', here = {}, dist = function() return nil end})
    local out = {}
    for _, r in ipairs(T.e.rows) do out[#out + 1] = r.title end
    return table.concat(out, ' | ')
end
"""


class PoisonRuleTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{FIELD}"))("ArthasForever2", NS)')
        self.run_lua(HELP)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")

    def test_a_bare_weapon_after_the_first_fight_is_the_first_row(self):
        # FIELD-05: an urgent field row, kind 'poison', that leads the list out of town
        self.run_lua("NS.Rules.add{id = 'AAA-01', title = 'a field line', wants = function(ctx) "
                     "ctx:remind{text = 'Gather Copper Ore', where = 'field', tier = 'prof'} end}")
        self.plan("T.rogue{field = {armed = true, hands = T.hands(false)}}")
        r = "T.reminder('FIELD-05')"
        self.assertEqual(self.ev(f'{r}.text'), 'Poison your main hand')
        self.assertEqual(self.ev(f'{r}.kind'), 'poison')
        self.assertTrue(self.ev(f'{r}.urgent'))
        self.assertEqual(self.ev(f'{r}.where'), 'field')
        self.assertEqual(self.ev(f'{r}.tier'), 'fight')
        self.assertEqual(self.ev('T.rows()'), 'Poison your main hand | Gather Copper Ore')
        self.assertEqual(self.ev('T.e.rows[1].kind'), 'poison')
        self.assertTrue(self.ev('T.e.rows[1].urgent'))
        self.assertIn('hand by hand', self.ev('T.e.rows[1].why'))      # UI-03: the how is in the tooltip

    def test_it_waits_for_the_first_fight(self):
        self.plan("T.rogue{field = {hands = T.hands(false, false)}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.plan("T.rogue{field = false}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))

    def test_any_town_says_nothing(self):
        self.plan("T.rogue{where = {zone = 'Elwynn Forest', town = 'Goldshire'}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.assertIsNone(self.ev("T.reminder('FIELD-10')"))

    def test_a_dungeon_is_never_a_town(self):
        # FIELD-03, FIELD-06: inside an instance there is no town, even one left behind in the fact
        self.plan("T.rogue{where = {zone = 'The Deadmines', town = 'Moonbrook', instance = 'party'}}")
        self.assertEqual(self.ev("T.text('FIELD-05')"), 'Poison your main hand and off hand')

    def test_both_hands_bare_are_named_main_hand_first(self):
        self.plan("T.rogue()")
        self.assertEqual(self.ev("T.text('FIELD-05')"), 'Poison your main hand and off hand')
        self.assertEqual(self.ev("T.reminder('FIELD-05').hands[1]"), 'main')
        self.assertEqual(self.ev("T.reminder('FIELD-05').hands[2]"), 'off')

    def test_one_poison_falling_off_brings_the_row_back_for_that_hand(self):
        # FIELD-07: each hand on its own
        self.plan("T.rogue{field = {armed = true, hands = T.hands(true, true)}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.plan("T.rogue{field = {armed = true, hands = T.hands(true, false)}}")
        self.assertEqual(self.ev("T.text('FIELD-05')"), 'Poison your off hand')

    def test_a_hand_with_no_weapon_asks_nothing(self):
        self.plan("T.rogue{field = {armed = true, hands = {}}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.assertIsNone(self.ev("T.reminder('FIELD-10')"))

    def test_a_skipped_hand_stays_bare_until_the_next_town(self):
        # FIELD-08: Skip
        self.plan("T.rogue{field = {armed = true, hands = T.hands(false, false), skip = {main = true}}}")
        self.assertEqual(self.ev("T.text('FIELD-05')"), 'Poison your off hand')
        self.plan("T.rogue{field = {armed = true, hands = T.hands(false, false), skip = {main = true, off = true}}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.assertIsNone(self.ev("T.reminder('FIELD-10')"))

    def test_no_poison_in_the_bags_is_a_greyed_next_town_line(self):
        # FIELD-10: never the flashing row; greyed, "next town"
        self.plan("T.rogue{bags = {{'6948', 1}}, bank = {{'6947', 20}}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        r = "T.reminder('FIELD-10')"
        self.assertEqual(self.ev(f'{r}.text'), 'No poison in your bags')
        self.assertEqual(self.ev(f'{r}.kind'), 'poison-none')
        self.assertEqual(self.ev(f'{r}.where'), 'field')
        self.assertFalse(self.ev(f'{r}.urgent'))
        self.assertTrue(self.ev(f'{r}.grey').startswith('Next town'))
        self.assertIn('next visit to a town', self.ev(f'{r}.why'))

    def test_a_poison_above_the_level_does_not_count(self):
        self.plan("T.rogue{bags = {{'6949', 20}}}")                    # Instant Poison II is for 28
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.assertEqual(self.ev("T.text('FIELD-10')"), 'No poison in your bags')

    def test_only_a_rogue_from_level_20(self):
        self.plan("T.rogue{class = 'WARRIOR'}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.plan("T.rogue{level = 18, bags = {}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))
        self.assertIsNone(self.ev("T.reminder('FIELD-10')"))

    def test_only_for_the_character_being_played(self):
        self.plan("T.rogue(); T.char('B', 0, {})", current='B-R')
        self.assertIsNone(self.ev("T.reminder('FIELD-05')"))

    def test_the_reminder_claims_and_changes_no_stack(self):
        self.plan("T.rogue()")
        self.assertEqual(self.ev("#T.p.errors"), 0)
        self.assertEqual(self.ev("#T.p.violations"), 0)


FIGHT = (ADDON / 'Rules' / 'Fight.lua').as_posix()
FOOD = r"""
T.nut = function(id, name, req)
    T.s:set('iteminfo', tostring(id), {name = name, class = 0, sub = 5, req = req, stack = 20, sell = 1, spell = 'Nutritious Food'})
end
T.nut(2680, 'Spiced Wolf Meat', 1); T.nut(724, 'Goretusk Liver Pie', 5); T.nut(3664, 'Crocolisk Gumbo', 15)
T.nut(4594, 'Rockscale Cod', 25)
T.info(4540, 'Tough Hunk of Bread', 0, 5, 1)
T.s:set('iteminfo', '4540', {name = 'Tough Hunk of Bread', class = 0, sub = 5, req = 1, stack = 20, sell = 1, spell = 'Food'})
T.eater = function(opts)
    opts = opts or {}
    return T.rogue{class = opts.class or 'WARRIOR', level = opts.level or 20, where = opts.where,
        bags = opts.bags or {{'2680', 5}, {'724', 8}, {'4594', 20}, {'4540', 20}},
        field = opts.field or {armed = true, fed = false}}
end
"""


class FoodRuleTests(CoreCase):
    # FIELD-11/12 (11-17): "can you have the todo button go red like the rogue as a reminder to sit and eat
    # when the buff falls off?"
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{FIGHT}"))("ArthasForever2", NS)')
        self.run_lua(f'assert(loadfile("{FIELD}"))("ArthasForever2", NS)')
        self.run_lua(HELP + FOOD)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")

    def test_well_fed_gone_after_a_fight_is_a_missing_buff_never_a_row(self):
        # UI-43 (11-17: "instead of this big red line and big flashing red todo button ... a 'missing buff' section")
        self.plan("T.eater()")
        r = "T.reminder('FIELD-11')"
        self.assertEqual(self.ev(f'{r}.text'), 'Eat Goretusk Liver Pie')    # the best it can eat; the cod is for 25
        self.assertEqual(self.ev(f'{r}.kind'), 'eat')
        self.assertEqual(self.ev(f'{r}.buff'), 'Well Fed')
        self.assertIsNone(self.ev(f'{r}.urgent'))                           # no red
        self.assertEqual(self.ev(f'{r}.stack'), 'A-R|bags|0|2')
        self.assertIn('5% more experience', self.ev(f'{r}.why'))
        self.assertNotIn('Eat Goretusk Liver Pie', self.ev('T.rows()'))      # the bar's, never the companion's
        self.assertEqual(self.ev("#T.p.errors"), 0)

    def test_nothing_while_fed_eating_dead_or_unread(self):
        for field in ("{armed = true, fed = true}", "{armed = true, fed = false, eating = true}",
                      "{armed = true, fed = false, dead = true}", "{armed = true}"):
            self.plan(f"T.eater{{field = {field}}}")
            self.assertIsNone(self.ev("T.reminder('FIELD-11')"), field)
            self.assertIsNone(self.ev("T.reminder('FIELD-12')"), field)

    def test_it_waits_for_the_first_fight_and_never_in_a_town(self):
        self.plan("T.eater{field = {fed = false}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-11')"))
        self.plan("T.eater{where = {zone = 'Elwynn Forest', town = 'Goldshire'}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-11')"))

    def test_no_experience_at_the_cap_no_reminder(self):
        self.plan("T.eater{level = 60}")
        self.assertIsNone(self.ev("T.reminder('FIELD-11')"))
        self.assertIsNone(self.ev("T.reminder('FIELD-12')"))

    def test_a_mage_gets_the_experience_food_line_too(self):
        # FIGHT-05g (11-27: "i meant food for health not food for experience")
        self.plan("T.eater{class = 'MAGE', bags = {{'4540', 20}}}")
        self.assertEqual(self.ev("T.text('FIELD-12')"), 'No experience food in your bags')

    def test_plain_food_is_no_experience_food(self):
        # FIELD-12: only bread in the bags: a greyed next-town line, never the button
        self.plan("T.eater{bags = {{'4540', 20}}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-11')"))
        r = "T.reminder('FIELD-12')"
        self.assertEqual(self.ev(f'{r}.text'), 'No experience food in your bags')
        self.assertEqual(self.ev(f'{r}.kind'), 'eat-none')
        self.assertFalse(self.ev(f'{r}.urgent'))
        self.assertTrue(self.ev(f'{r}.grey').startswith('Next town'))

    def test_only_for_the_character_being_played(self):
        self.plan("T.eater(); T.char('B', 0, {})", current='B-R')
        self.assertIsNone(self.ev("T.reminder('FIELD-11')"))

    def test_the_spec_picks_what_to_eat_first(self):
        # FIGHT-05b: a Combat rogue eats its Agility food before the higher Strength pie
        for rel in ('Data/XpFood.lua', 'Rules/Gear.lua'):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.plan("T.eater{class = 'ROGUE'}; T.s:set('settings', 'A-R', {spec = 'Combat'})")
        self.assertEqual(self.ev("T.text('FIELD-11')"), 'Eat Spiced Wolf Meat')
        self.plan("T.eater{class = 'WARRIOR'}; T.s:set('settings', 'A-R', {spec = 'Arms'})")
        self.assertEqual(self.ev("T.text('FIELD-11')"), 'Eat Goretusk Liver Pie')

    COOK = """
        T.s:set('iteminfo', '2681', {name = 'Roasted Boar Meat', class = 0, sub = 5, req = 1, stack = 20, sell = 1, spell = 'Nutritious Food'})
        T.info(769, 'Chunk of Boar Meat', 7, 8, 0); T.info(279981, 'Basic Campfire Kit', 0, 8, 0)
        T.s:set('recipes', 'A-R', {Cooking = {[2795] = {item = '2681', name = 'Roasted Boar Meat', learned = true,
            station = 'Cooking Fire', reagents = {{item = '769', count = 1}}}}})
    """

    def cook_setup(self):
        self.run_lua(f'assert(loadfile("{(ADDON / "Rules" / "Camp.lua").as_posix()}"))("ArthasForever2", NS)')

    def test_none_to_eat_but_the_bags_cook_some_is_a_red_cook_row(self):
        # FIELD-13 (11-17, Tidwell looting Chunks of Boar Meat in Redridge: "this is all i see")
        self.cook_setup()
        self.plan(self.COOK + "T.eater{bags = {{'769', 2}, {'279981', 5}}}")
        r = "T.reminder('FIELD-13')"
        self.assertEqual(self.ev(f'{r}.text'), 'Make 2 Roasted Boar Meat')
        self.assertEqual(self.ev(f'{r}.kind'), 'craft')
        self.assertEqual(self.ev(f'{r}.tier'), 'fight')                    # made at any colour (PROF-31)
        self.assertTrue(self.ev(f'{r}.urgent'))
        self.assertEqual(self.ev(f'{r}.spell'), 2795)
        self.assertIsNone(self.ev("T.reminder('FIELD-12')"))
        self.assertEqual(self.ev('T.rows()').split(' | ')[0], 'Make 2 Roasted Boar Meat')

    def test_with_a_cook_chosen_another_character_cooks_nothing_in_the_field(self):
        # FIGHT-05e (11-23: "no, no other cook is designated for this")
        self.cook_setup()
        self.plan(self.COOK + "T.s:set('settings', 'account', {cook = 'B-R'}); T.eater{bags = {{'769', 2}, {'279981', 5}}}")
        self.assertIsNone(self.ev("T.reminder('FIELD-13')"))
        self.assertEqual(self.ev("T.text('FIELD-12')"), 'No experience food in your bags')

    def test_no_fire_to_hand_or_only_a_quests_meat_is_the_grey_line(self):
        self.cook_setup()
        self.plan(self.COOK + "T.eater{bags = {{'769', 2}}}")                   # no campfire kit
        self.assertIsNone(self.ev("T.reminder('FIELD-13')"))
        self.assertEqual(self.ev("T.text('FIELD-12')"), 'No experience food in your bags')
        self.plan(self.COOK + """T.eater{bags = {{'769', 2}, {'279981', 5}}}
            T.s:set('quests', 'A-R', {quests = {{title = 'Boar Hunt', items = {{name = 'Chunk of Boar Meat', need = 2}}}}})""")
        self.assertIsNone(self.ev("T.reminder('FIELD-13')"))                   # a quest's objectives are never cooked

    def test_a_nutritious_drink_is_experience_food_too(self):
        self.plan("""
            T.s:set('iteminfo', '249865', {name = 'Peace Tea', class = 0, sub = 5, req = 5, stack = 20, sell = 1, spell = 'Nutritious Drink'})
            T.eater{bags = {{'249865', 5}}}
        """)
        self.assertEqual(self.ev("T.text('FIELD-11')"), 'Eat Peace Tea')


# The mock client: a level 24 rogue with a Worn Dagger in each hand, Instant and Crippling Poison in the
# bags, out in Dun Morogh (map 27, no town). What the mock lacks is added before the addon loads.
CLIENT = r"""
M.combat = false
InCombatLockdown = function() return M.combat end
GetPlayerFacing = function() return 0 end
STANDARD_TEXT_FONT = 'Fonts\\FRIZQT__.TTF'
UnitClass = function() return 'Rogue', 'ROGUE' end
UnitLevel = function() return 24 end
M.inst = nil
IsInInstance = function() if M.inst then return true, M.inst end return false, 'none' end
M.ench = {main = false, off = false}
GetWeaponEnchantInfo = function()
    local e = M.ench
    return e.main, e.main and 1200000 or nil, e.main and 40 or nil, nil, e.off, e.off and 900000 or nil, e.off and 30 or nil
end
M.items[6947] = {name = 'Instant Poison', class = 0, sub = 0, sell = 5, stack = 20, lvl = 20}
M.items[3775] = {name = 'Crippling Poison', class = 0, sub = 0, sell = 5, stack = 20, lvl = 20}
M.items[6949] = {name = 'Instant Poison II', class = 0, sub = 0, sell = 5, stack = 20, lvl = 28}
M.items[2092] = {name = 'Worn Dagger', class = 2, sub = 15, sell = 1, stack = 1}
M.items[6256] = {name = 'Fishing Pole', class = 2, sub = 20, sell = 1, stack = 1}
M.equipped[16], M.equipped[17] = 2092, 2092
"""

GAME = r"""
F = NS2.Field
P = NS2.Poisons
function T_fact() local f = ArthasForever2DB.facts.field; return f and f['KEY'] and f['KEY'].v or {} end
function T_row(kind)
    for _, r in ipairs(NS2.errands and NS2.errands.rows or {}) do if r.kind == kind then return r end end
end
function T_first() local r = NS2.errands and NS2.errands.rows[1]; return r and r.title end
function T_button(i) return P.widgets.buttons[i].button end
function T_label(i) return P.widgets.buttons[i].label:GetText() end
-- A fight out here: REGEN_DISABLED fires just before the lock (Q-SEC-14), and the plan waits for its end.
function T_fight()
    M.fire('PLAYER_REGEN_DISABLED'); M.combat = true; M.settle()
    M.combat = false; M.fire('PLAYER_REGEN_ENABLED'); M.settle()
end
function T_town() M.mapID = 1453; M.settle() end
-- The newest chat line holding a phrase (the /af dispatcher may add its help line after it).
function T_said(phrase)
    for i = #M.printed, 1, -1 do if M.printed[i]:find(phrase, 1, true) then return M.printed[i] end end
end
""".replace('KEY', KEY)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class FieldCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)

    def login(self, before='M.give(6947, 20); M.give(3775, 20)'):
        self.lua.execute(before)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); "
                         "M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute(GAME)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)


class ReminderGameTests(FieldCase):
    def test_travelling_asks_nothing_until_the_first_fight(self):
        self.login()
        self.assertIsNone(self.ev("T_row('poison')"))
        self.assertIsNone(self.ev('T_fact().armed'))
        self.run_lua('T_fight()')
        self.assertTrue(self.ev('T_fact().armed'))
        self.assertEqual(self.ev('T_first()'), 'Poison your main hand and off hand')
        self.assertIsNone(self.ev("T_said('error in')"))
        mine = "(function() for _, e in ipairs(NS2.plan.errors) do if e.rule:find('FIELD') then return e.err end end end)()"
        self.assertIsNone(self.ev(mine))

    def test_the_row_comes_after_the_fight_never_during_it(self):
        self.login()
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED'); M.combat = true; M.settle()")
        self.assertTrue(self.ev('T_fact().armed'))
        self.assertIsNone(self.ev("T_row('poison')"))                  # OTHER-11: no plan in combat
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED'); M.settle()")
        self.assertIsNotNone(self.ev("T_row('poison')"))

    def test_a_fight_in_a_town_arms_nothing(self):
        self.login()
        self.run_lua('T_town(); T_fight()')
        self.assertIsNone(self.ev('T_fact().armed'))
        self.assertIsNone(self.ev("T_row('poison')"))

    def test_any_town_resets_it(self):
        self.login()
        self.run_lua('T_fight()')
        self.assertIsNotNone(self.ev("T_row('poison')"))
        self.run_lua('T_town()')
        self.assertIsNone(self.ev('T_fact().armed'))
        self.assertIsNone(self.ev("T_row('poison')"))
        self.run_lua('M.mapID = 27; M.settle()')                        # back out: waits for a fight again
        self.assertIsNone(self.ev("T_row('poison')"))

    def test_entering_a_dungeon_arms_it_at_once(self):
        # FIELD-06, Q-MAP-02: ZONE_CHANGED_NEW_AREA with IsInInstance; Q-MAP-01: no position, nothing raises
        self.login()
        self.run_lua("M.inst = 'party'; M.fire('ZONE_CHANGED_NEW_AREA')")
        self.assertTrue(self.ev('T_fact().armed'))
        self.assertEqual(self.ev('T_fact().armedBy'), 'dungeon')
        self.run_lua('M.settle()')
        self.assertIsNone(self.ev("ArthasForever2DB.facts.where['%s'].v.map" % KEY))
        self.assertEqual(self.ev('T_first()'), 'Poison your main hand and off hand')

    def test_a_poison_running_out_by_time_is_caught_within_a_second(self):
        # Q-SPELL-10: no event when it runs out by time; FIELD-07: the row comes back for that hand
        self.login("M.give(6947, 20); M.ench.main, M.ench.off = true, true")
        self.run_lua('T_fight()')
        self.assertIsNone(self.ev("T_row('poison')"))
        self.assertTrue(self.ev('T_fact().hands.main.on'))
        self.run_lua('M.ench.off = false; M.advance(1)')
        self.assertFalse(self.ev('T_fact().hands.off.on'))
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('T_first()'), 'Poison your off hand')

    def test_the_fact_does_not_change_as_the_time_runs_down(self):
        self.login("M.give(6947, 20); M.ench.main = true")
        self.run_lua('T_fight(); M.advance(1)')
        rev = self.ev('ArthasForever2DB.kindRev.field')
        self.run_lua('M.advance(5)')
        self.assertEqual(self.ev('ArthasForever2DB.kindRev.field'), rev)

    def test_a_fishing_pole_is_no_weapon_to_poison(self):
        self.login("M.give(6947, 20); M.equipped[16], M.equipped[17] = 6256, nil")
        self.run_lua('T_fight()')
        self.assertIsNone(self.ev("T_row('poison')"))
        self.assertIsNone(self.ev('(T_fact().hands or {}).main'))

    def test_no_poison_in_the_bags_is_a_greyed_line_the_button_never_does(self):
        self.login('M.give(6948, 1)')
        self.run_lua('T_fight()')
        self.assertIsNone(self.ev("T_row('poison')"))
        row = "T_row('poison-none')"
        self.assertEqual(self.ev(f'{row}.title'), 'No poison in your bags')
        self.assertEqual(self.ev(f'select(2, NS2.Act.label({row}))'), 'grey')

    def test_a_fresh_login_starts_clean_and_a_reload_keeps_it(self):
        self.login()
        self.run_lua("T_fight(); M.fire('PLAYER_ENTERING_WORLD', false, true)")
        self.assertTrue(self.ev('T_fact().armed'))
        self.run_lua("M.fire('PLAYER_ENTERING_WORLD', true, false)")
        self.assertIsNone(self.ev('T_fact().armed'))

    def test_a_druids_hands_are_not_watched(self):
        # every class is armed now (FIELD-11's experience food), but the hands are read only for a rogue's poisons
        # and a warrior's or paladin's weapon stones (OTHER-08); a druid's forms take neither
        self.run_lua("UnitClass = function() return 'Druid', 'DRUID' end")
        self.login()
        self.run_lua('T_fight()')
        self.assertTrue(self.ev('T_fact().armed'))
        self.assertIsNone(self.ev('T_fact().hands'))
        self.assertIsNone(self.ev("T_row('poison')"))
        self.assertIsNone(self.ev("T_row('poison-none')"))


class ChooserTests(FieldCase):
    def open_from_the_row(self):
        self.run_lua('T_fight()')
        return self.ev("NS2.Act.press(T_row('poison'))")

    def test_the_press_opens_the_chooser_on_the_main_hand(self):
        self.login()
        self.assertIsNone(self.ev("T_row('poison')"))                  # no row before the first fight
        self.run_lua('T_fight()')
        self.assertEqual(self.ev("(NS2.Act.label(T_row('poison')))"), 'Choose a poison: main hand')
        self.assertIsNone(self.ev("NS2.Act.secure(T_row('poison'))"))  # the chooser's buttons are the secure ones
        self.assertEqual(self.ev("(NS2.Act.press(T_row('poison')))"), 'shown')
        self.assertTrue(self.ev('P.isShown()'))
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Your main hand: which poison?')
        # Q-SEC-18: one secure macro button per poison held, the poison then the hand's slot
        self.assertEqual(self.ev("T_button(1):GetAttribute('type')"), 'macro')
        self.assertEqual(self.ev("T_button(1):GetAttribute('macrotext')"), '/use Instant Poison\n/use 16')
        self.assertEqual(self.ev("T_button(2):GetAttribute('macrotext')"), '/use Crippling Poison\n/use 16')
        self.assertIsNone(self.ev("T_button(3):GetAttribute('type')"))
        self.assertEqual(self.ev("P.widgets.skipText:GetText()"), 'Skip the main hand')

    def test_after_a_choice_the_off_hand_is_asked_half_a_second_after_the_cast(self):
        # Q-SPELL-11: SUCCEEDED for 'player' moves to the off hand 0.5 s later
        self.login()
        self.open_from_the_row()
        self.run_lua('P.chosen(1, true); P.chosen(1, false)')          # Q-SEC-15: down and up act once
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Putting Instant Poison on your main hand...')
        self.run_lua("M.ench.main = true; M.fire('UNIT_SPELLCAST_SUCCEEDED', 'target')")
        self.run_lua('M.advance(1)')
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Putting Instant Poison on your main hand...')
        self.run_lua("M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player'); M.advance(0.4)")
        self.assertIn('Putting', self.ev('P.widgets.title:GetText()'))
        self.run_lua('M.advance(0.2)')
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Your off hand: which poison?')
        self.assertEqual(self.ev("T_button(1):GetAttribute('macrotext')"), '/use Instant Poison\n/use 17')

    def test_with_no_word_from_the_game_the_next_hand_comes_5_seconds_later(self):
        # FIELD-09 (ours)
        self.login()
        self.open_from_the_row()
        self.run_lua('M.ench.main = true; P.chosen(2, true); M.advance(4.9)')
        self.assertIn('Putting Crippling Poison', self.ev('P.widgets.title:GetText()'))
        self.run_lua('M.advance(0.2)')
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Your off hand: which poison?')

    def test_the_last_hand_done_closes_it_and_the_row_goes(self):
        self.login()
        self.open_from_the_row()
        self.run_lua("M.ench.main = true; P.chosen(1, true); M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player'); M.advance(0.6)")
        self.run_lua("M.ench.off = true; P.chosen(2, true); M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player'); M.advance(0.6)")
        self.assertFalse(self.ev('P.isShown()'))
        self.run_lua('M.settle()')
        self.assertIsNone(self.ev("T_row('poison')"))

    def test_last_times_pick_is_marked(self):
        self.login()
        self.open_from_the_row()
        self.run_lua("P.chosen(2, true); P.close()")
        self.assertEqual(self.ev("T_fact().last.main"), '3775')
        self.run_lua("P.open()")
        self.assertEqual(self.ev('T_label(2)'), 'Crippling Poison   last time')
        self.assertEqual(self.ev('T_label(1)'), 'Instant Poison')

    def test_skip_leaves_the_hand_bare_until_the_next_town(self):
        self.login()
        self.open_from_the_row()
        self.run_lua('P.skip()')
        self.assertTrue(self.ev('T_fact().skip.main'))
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Your off hand: which poison?')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('T_first()'), 'Poison your off hand')
        self.run_lua('P.skip(); M.settle()')
        self.assertFalse(self.ev('P.isShown()'))
        self.assertIsNone(self.ev("T_row('poison')"))
        self.run_lua('T_town()')
        self.assertIsNone(self.ev('T_fact().skip'))
        self.run_lua('M.mapID = 27; M.settle(); T_fight()')
        self.assertEqual(self.ev('T_first()'), 'Poison your main hand and off hand')

    def test_later_closes_it_and_the_row_stays(self):
        self.login()
        self.open_from_the_row()
        self.run_lua('P.close(); M.settle()')
        self.assertFalse(self.ev('P.isShown()'))
        self.assertEqual(self.ev('T_first()'), 'Poison your main hand and off hand')

    def test_pressed_in_a_fight_it_asks_after(self):
        # Q-SEC-18: in combat the chooser waits for PLAYER_REGEN_ENABLED
        self.login()
        self.run_lua('T_fight(); T_r = T_row("poison"); M.combat = true')
        res = self.lua.eval('{NS2.Act.press(T_r)}')
        self.assertEqual(res[1], 'nothing')
        self.assertIn('after this fight', res[2])
        self.assertFalse(self.ev('P.isShown()'))
        self.assertIsNone(self.ev("P.widgets.buttons[1] and T_button(1):GetAttribute('type')"))
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED')")
        self.assertTrue(self.ev('P.isShown()'))
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Your main hand: which poison?')

    def test_nothing_secure_changes_in_a_fight(self):
        # Q-SEC-13: the next hand's buttons wait for the fight's end
        self.login()
        self.open_from_the_row()
        self.run_lua('M.ench.main = true; P.chosen(1, true); M.combat = true; M.advance(6)')
        self.assertEqual(self.ev("T_button(1):GetAttribute('macrotext')"), '/use Instant Poison\n/use 16')
        self.run_lua('P.close()')
        self.assertTrue(self.ev('P.isShown()'))                         # a frame with secure buttons: no hide
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED')")
        self.assertFalse(self.ev('P.isShown()'))

    def test_af_poisons_opens_it_and_why_says_what_it_sees(self):
        self.login()
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('poisons why')")
        line = self.ev("T_said('Poisons:')")
        self.assertIn('not armed', line)
        self.assertIn('main hand: bare', line)
        self.assertIn('Instant Poison 20', line)
        self.run_lua("M.printed = {}; M.ench.main = true; T_fight(); SlashCmdList.ARTHASFOREVERTWO('poisons why')")
        line = self.ev("T_said('Poisons:')")
        self.assertIn('armed (a fight out of a town)', line)
        self.assertIn('on your journey', line)
        self.assertIn('main hand: poisoned (40 charges, 20 min)', line)
        self.assertIn('off hand: bare', line)
        self.assertIn('the row: "Poison your off hand"', line)
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('poisons')")
        self.assertTrue(self.ev('P.isShown()'))
        self.assertEqual(self.ev('P.widgets.title:GetText()'), 'Your off hand: which poison?')

    def test_af_poisons_with_both_hands_poisoned_says_so(self):
        self.login("M.give(6947, 20); M.ench.main, M.ench.off = true, true")
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('poisons')")
        self.assertFalse(self.ev('P.isShown()'))
        self.assertIsNotNone(self.ev("T_said('Your weapons carry poison')"))

    def test_a_rank_above_the_level_is_not_offered(self):
        self.login('M.give(6949, 20); M.give(3775, 5)')
        self.run_lua('T_fight(); P.open()')
        self.assertEqual(self.ev("T_button(1):GetAttribute('macrotext')"), '/use Crippling Poison\n/use 16')
        self.assertIsNone(self.ev("T_button(2):GetAttribute('type')"))


class FoodGameTests(FieldCase):
    # FIELD-11 in the mock client: a level 24 warrior with Goretusk Liver Pie, its buffs a list (Q-SPELL-17)
    def login_eater(self):
        self.run_lua("""
            UnitClass = function() return 'Warrior', 'WARRIOR' end
            M.items[724] = {name = 'Goretusk Liver Pie', class = 0, sub = 5, sell = 1, stack = 20, lvl = 5}
            local spellOf = C_Item.GetItemSpell
            C_Item.GetItemSpell = function(id) if id == 724 then return 'Nutritious Food', 6290 end return spellOf(id) end
            M.auras, M.dead = {}, false
            C_UnitAuras = {GetAuraDataByIndex = function(unit, i) local n = M.auras[i]; return n and {name = n} or nil end}
            UnitIsDeadOrGhost = function() return M.dead end
        """)
        self.login('M.give(724, 8)')

    BAR = 'NS2.BuffBar.buttons[1]'

    def buff(self):
        b = self.BAR
        return self.ev(f'{b}:IsShown() and {b}.row and {b}.row.title or nil')

    def test_drinking_while_well_fed_writes_nothing(self):
        # OTHER-14 (11-27, his stutter report: 40 of 177 plan builds from the field fact, a mage drinking after his
        # fights): with no experience food line in the plan, starting to eat or drink is not written (no rebuild)
        self.login_eater()
        self.run_lua("T_fight(); M.auras = {'Well Fed'}; M.fire('UNIT_AURA', 'player'); M.settle()")
        self.assertTrue(self.ev('T_fact().fed'))
        self.run_lua("T_rev = NS2.store:rev(); M.auras = {'Well Fed', 'Drink'}; M.fire('UNIT_AURA', 'player'); M.settle()")
        self.assertIsNone(self.ev('T_fact().eating'))
        self.assertFalse(self.ev('NS2.Field.foodLines()'))

    def test_the_buff_falling_off_shows_its_button_in_the_bar_and_a_click_eats(self):
        # UI-43 (11-17): a square button under the companion, never a red row or a flashing button
        self.login_eater()
        self.assertIsNone(self.buff())                                  # travelling: waits for a fight
        self.run_lua('T_fight()')
        self.assertFalse(self.ev('T_fact().fed'))
        self.assertEqual(self.buff(), 'Eat Goretusk Liver Pie')
        self.assertIsNone(self.ev("T_row('eat')"))                      # no row
        st = 'NS2.Companion.state'
        self.assertNotEqual(self.ev(f'{st}.glowColor'), 'red')
        self.assertFalse(self.ev(f'{st}.flashing'))
        self.assertEqual(self.ev(f"{self.BAR}:GetAttribute('type')"), 'item')   # his click eats (Q-SEC-12)
        self.assertEqual(self.ev(f"{self.BAR}:GetAttribute('item')"), '0 1')
        # sitting and eating: nothing asked; Well Fed on: the button goes
        self.run_lua("M.auras = {'Nutritious Food'}; M.fire('UNIT_AURA', 'player'); M.settle()")
        self.assertIsNone(self.buff())
        self.run_lua("M.auras = {'Well Fed'}; M.fire('UNIT_AURA', 'player'); M.settle()")
        self.assertTrue(self.ev('T_fact().fed'))
        self.assertIsNone(self.buff())
        self.assertFalse(self.ev('NS2.BuffBar.frame:IsShown()'))        # nothing missing: no bar
        # 15 minutes later it wears off (caught by the ticker, FIELD-11a: still gone 1.5 s later): back
        self.run_lua("M.auras = {}; M.advance(1)")
        self.assertTrue(self.ev('T_fact().fed'))
        self.run_lua("M.advance(2); M.settle()")
        self.assertEqual(self.buff(), 'Eat Goretusk Liver Pie')

    def test_a_fight_never_changes_the_bar(self):
        # Q-SEC-13: secure buttons change only out of combat; the change waits for the fight's end
        self.login_eater()
        self.run_lua("M.auras = {'Well Fed'}; M.fire('UNIT_AURA', 'player'); T_fight(); M.settle()")
        self.assertIsNone(self.buff())
        self.run_lua("M.combat = true; M.auras = {}; local f = NS2.store:get('field', NS2.Game.charKey()); "
                     "f = NS2.U.copy(f); f.fed = false; NS2.store:set('field', NS2.Game.charKey(), f); M.settle()")
        self.assertIsNone(self.buff())
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED'); M.settle()")
        self.assertEqual(self.buff(), 'Eat Goretusk Liver Pie')

    def test_one_read_that_misses_well_fed_never_flashes_the_row(self):
        # FIELD-11a (11-17): "every time i kill something now it flashes for a second that i need to eat something"
        self.login_eater()
        self.run_lua("M.auras = {'Well Fed'}; M.fire('UNIT_AURA', 'player'); T_fight()")
        self.assertTrue(self.ev('T_fact().fed'))
        rev = self.ev('ArthasForever2DB.kindRev.field')
        self.run_lua("M.auras = {'Seal of Righteousness'}; M.fire('UNIT_AURA', 'player')")   # the one read that misses it
        self.assertTrue(self.ev('T_fact().fed'))
        self.run_lua("M.auras = {'Seal of Righteousness', 'Well Fed'}; M.advance(1); M.settle()")
        self.assertTrue(self.ev('T_fact().fed'))
        self.assertEqual(self.ev('ArthasForever2DB.kindRev.field'), rev)            # never written
        self.assertIsNone(self.ev("T_row('eat')"))
        self.assertEqual(self.ev("ArthasForever2DB.observed['FIELD-11a'].v"), 'Seal of Righteousness')

    def test_buffs_are_not_read_in_a_fight(self):
        self.login_eater()
        self.run_lua("M.auras = {'Well Fed'}; M.fire('UNIT_AURA', 'player'); T_fight()")
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED'); M.combat = true; M.auras = {}; M.fire('UNIT_AURA', 'player'); M.advance(3)")
        self.assertTrue(self.ev('T_fact().fed'))
        self.run_lua("M.auras = {'Well Fed'}; M.combat = false; M.fire('PLAYER_REGEN_ENABLED'); M.settle()")
        self.assertIsNone(self.ev("T_row('eat')"))

    def test_dead_asks_nothing_until_alive(self):
        self.login_eater()
        self.run_lua("T_fight(); M.dead = true; M.fire('PLAYER_DEAD'); M.settle()")
        self.assertIsNone(self.ev("T_row('eat')"))
        self.run_lua("M.dead = false; M.fire('PLAYER_ALIVE'); M.settle()")
        self.assertEqual(self.buff(), 'Eat Goretusk Liver Pie')

    def shown(self):
        return [self.ev(f'NS2.BuffBar.buttons[{i}].row and NS2.BuffBar.buttons[{i}]:IsShown() and NS2.BuffBar.buttons[{i}].row.title or nil')
                for i in (1, 2)]

    def test_a_sleeping_bag_off_its_cooldown_is_a_button_in_the_bar(self):
        # FIELD-14 (11-17: "i also want to add the sleeping bag buff if the character has it in their bags")
        self.run_lua("""
            M.items[251000] = {name = 'Cozy Sleeping Bag', class = 15, sub = 0, sell = 1717, stack = 1}
            M.cooldowns = {}
            C_Container.GetItemCooldown = function(id) local c = M.cooldowns[id]; if c then return c[1], c[2], 1 end return 0, 0, 1 end
        """)
        self.login_eater()
        self.run_lua("M.give(251000, 1); M.fire('BAG_UPDATE_DELAYED'); M.settle(); M.advance(6); M.settle()")
        self.assertTrue(self.ev('T_fact().sleep.ready'))
        titles = [self.ev(f'NS2.BuffBar.buttons[{i}].row and NS2.BuffBar.buttons[{i}]:IsShown() and NS2.BuffBar.buttons[{i}].row.title or nil')
                  for i in (1, 2)]
        self.assertIn('Sleep in your Cozy Sleeping Bag', titles)
        self.assertNotIn('Sleep in your Cozy Sleeping Bag', self.ev("(function() local o = {} for _, r in ipairs(NS2.errands.rows) do o[#o+1] = r.title end return table.concat(o, '|') end)()"))
        # FIELD-14a: its buff, Well-Rested (his screenshot: 3 stacks, 82 minutes): full, no button; 2 stacks or near
        # its end, the button again
        self.run_lua("""
            C_UnitAuras = {GetAuraDataByIndex = function(unit, i)
                local n = M.auras[i]; if type(n) == 'table' then return n end; return n and {name = n} or nil end}
            M.auras = {{name = 'Well-Rested', applications = 3, expirationTime = GetTime() + 4920}}
            M.fire('UNIT_AURA', 'player'); M.settle()
        """)
        self.assertNotIn('Sleep in your Cozy Sleeping Bag', self.shown())
        self.run_lua("M.auras = {{name = 'Well-Rested', applications = 2, expirationTime = GetTime() + 4920}}; M.fire('UNIT_AURA', 'player'); M.settle()")
        self.assertIn('Sleep in your Cozy Sleeping Bag', self.shown())
        self.run_lua("M.auras = {{name = 'Well-Rested', applications = 3, expirationTime = GetTime() + 300}}; M.fire('UNIT_AURA', 'player'); M.settle()")
        self.assertIn('Sleep in your Cozy Sleeping Bag', self.shown())
        self.run_lua("M.auras = {}; M.fire('UNIT_AURA', 'player'); M.settle()")
        # used: on its cooldown for an hour, the button goes
        self.run_lua("M.cooldowns[251000] = {GetTime(), 3600}; M.fire('BAG_UPDATE_COOLDOWN'); M.settle()")
        self.assertFalse(self.ev('T_fact().sleep.ready'))
        titles = [self.ev(f'NS2.BuffBar.buttons[{i}].row and NS2.BuffBar.buttons[{i}]:IsShown() and NS2.BuffBar.buttons[{i}].row.title or nil')
                  for i in (1, 2)]
        self.assertNotIn('Sleep in your Cozy Sleeping Bag', titles)

    def test_a_town_resets_it(self):
        self.login_eater()
        self.run_lua('T_fight(); T_town()')
        self.assertIsNone(self.ev("T_row('eat')"))

    def test_with_no_way_to_read_buffs_it_says_nothing(self):
        # never a guess: no aura API, no fed fact, no row
        self.run_lua("UnitClass = function() return 'Warrior', 'WARRIOR' end")
        self.login('M.give(6948, 1)')
        self.run_lua('T_fight()')
        self.assertIsNone(self.ev('T_fact().fed'))
        self.assertIsNone(self.ev("T_row('eat')"))
        self.assertIsNone(self.ev("T_row('eat-none')"))


class BorderTests(FieldCase):
    def test_the_poison_row_pulses_the_button_border_orange(self):
        self.login()
        self.run_lua('T_fight()')
        st = 'NS2.Companion.state'
        # UI-61 (11-26): on the quick button, pulsing orange
        self.assertEqual(self.ev(f'{st}.quickGlow'), 'orange')
        self.assertTrue(self.ev('NS2.Companion.widgets.quick.glow:IsShown()'))
        self.assertEqual(self.ev(f'{st}.quickText'), 'Choose a poison: main hand')
        self.run_lua('T_town()')                                        # the row gone: no border
        self.assertIsNone(self.ev(f'{st}.quickGlow'))
        self.assertFalse(self.ev('NS2.Companion.widgets.quick.glow:IsShown()'))

    def test_the_ammo_row_pulses_it_red(self):
        # FIGHT-18a: "the same thing we do with rogues", in red
        self.login()
        self.run_lua("""
            NS2.Companion.update({town = nil, inTown = false, left = 1, caughtUp = false, header = 'On your journey',
                rows = {{id = 'a', kind = 'ammo', title = 'Ammo: 1 stack left', urgent = true, stop = 'here', steps = {}}}})
        """)
        st = 'NS2.Companion.state'
        self.assertEqual(self.ev(f'{st}.glowColor'), 'red')
        self.assertTrue(self.ev(f'{st}.flashing'))
        self.assertTrue(self.ev(f'{st}.urgent'))


class AfkAlarmTests(FieldCase):
    """OTHER-12, Q-OTHER-04: ten sounds in the last 30 s before Forever's idle logout (30 minutes after the
    last input; the AFK flag comes at 5, so 25 minutes after the flag)."""

    def away(self):
        self.run_lua("M.afk = true; M.fire('PLAYER_FLAGS_CHANGED', 'player')")

    def sounds(self):
        return self.ev('#M.sounds')

    def test_the_alarm_starts_24_and_a_half_minutes_after_the_afk_flag(self):
        self.login()
        self.away()
        self.run_lua('M.advance(24 * 60 + 29)')
        self.assertEqual(self.sounds(), 0)
        self.run_lua('M.advance(1)')
        self.assertEqual(self.sounds(), 1)
        self.assertEqual(self.ev('M.sounds[1]'), 12889)                    # SOUNDKIT.ALARM_CLOCK_WARNING_3
        self.assertIsNotNone(self.ev("T_said('AFK: logged out in 30 s. Move to stay in.')"))

    def test_ten_sounds_three_seconds_apart_then_quiet(self):
        self.login()
        self.away()
        self.run_lua('M.advance(24 * 60 + 30)')
        self.assertEqual(self.sounds(), 1)
        self.run_lua('M.advance(2)')
        self.assertEqual(self.sounds(), 1)
        self.run_lua('M.advance(1)')
        self.assertEqual(self.sounds(), 2)
        self.run_lua('M.advance(25)')                                       # 3 s left: the tenth
        self.assertEqual(self.sounds(), 10)
        self.run_lua('M.advance(60)')
        self.assertEqual(self.sounds(), 10)
        self.assertIsNotNone(self.ev("T_said('AFK: logged out in 3 s.')"))

    def test_moving_clears_it_and_the_next_flag_counts_from_its_own_start(self):
        self.login()
        self.away()
        self.run_lua('M.advance(24 * 60 + 33)')
        self.assertEqual(self.sounds(), 2)
        self.run_lua("M.afk = false; M.fire('PLAYER_FLAGS_CHANGED', 'player'); M.advance(30)")
        self.assertEqual(self.sounds(), 2)
        self.assertIsNone(self.ev('NS2.Field.afk.since'))
        self.away()
        self.run_lua('M.advance(24 * 60 + 29)')
        self.assertEqual(self.sounds(), 2)
        self.run_lua('M.advance(1)')
        self.assertEqual(self.sounds(), 3)

    def test_the_flag_event_without_a_unit_counts_and_another_units_does_not(self):
        # Q-OTHER-04: PLAYER_FLAGS_CHANGED's unit may be 'player' or nil
        self.login()
        self.run_lua("M.afk = true; M.fire('PLAYER_FLAGS_CHANGED', 'party1')")
        self.assertIsNone(self.ev('NS2.Field.afk.since'))
        self.run_lua("M.fire('PLAYER_FLAGS_CHANGED')")
        self.assertIsNotNone(self.ev('NS2.Field.afk.since'))

    def test_a_missed_event_is_caught_by_the_ticker(self):
        self.login()
        self.run_lua('M.afk = true; M.advance(1)')
        self.assertIsNotNone(self.ev('NS2.Field.afk.since'))
        self.run_lua('M.afk = false; M.advance(1)')
        self.assertIsNone(self.ev('NS2.Field.afk.since'))

    def test_af_afk_turns_it_off_and_on(self):
        self.login()
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('afk')")
        self.assertIsNotNone(self.ev("T_said('AFK alarm off')"))
        self.assertIs(self.ev("ArthasForever2DB.facts.settings.account.v.afkAlarm"), False)
        self.away()
        self.run_lua('M.advance(25 * 60)')
        self.assertEqual(self.sounds(), 0)
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('afk')")
        self.assertIsNotNone(self.ev("T_said('AFK alarm on')"))
        self.assertIsNone(self.ev("ArthasForever2DB.facts.settings.account.v.afkAlarm"))

    def test_nothing_else_in_the_addon_makes_a_sound(self):
        # OTHER-12: "the only sound the addon makes"
        callers = []
        for path in ADDON.rglob('*.lua'):
            text = path.read_text(encoding='utf-8', errors='replace')
            if 'PlaySound' in text:
                callers.append(path.relative_to(ADDON).as_posix())
        self.assertEqual(callers, ['Game/Field.lua'])


# OTHER-08 with UI-43: a weapon with nothing on it while a stone it takes is in the bags is a button in the
# missing-buffs bar; his click puts the stone on (Q-SEC-18: a secure macro, as a poison's).
STONES = r"""
T.info(2131, 'Shiny Sword', 2, 7, 10, 1); T.info(2132, 'Heavy Mace', 2, 4, 10, 1)
T.info(2862, 'Rough Sharpening Stone', 0, 8, 1); T.info(2863, 'Coarse Sharpening Stone', 0, 8, 5)
T.info(3239, 'Rough Weightstone', 0, 8, 1)
T.swordsman = function(opts)
    opts = opts or {}
    local k = T.rogue{class = opts.class or 'WARRIOR', level = opts.level or 20, where = opts.where,
        bags = opts.bags or {{'2862', 3}, {'2863', 2}},
        field = opts.field or {hands = {main = {slot = 16, weapon = '2131', on = false}}}}
    T.s:set('equipped', k, opts.worn or {[16] = {item = '2131'}})
    if opts.skills then T.s:set('skills', k, opts.skills) end
    return k
end
"""


class StoneRuleTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{FIGHT}"))("ArthasForever2", NS)')
        self.run_lua(f'assert(loadfile("{FIELD}"))("ArthasForever2", NS)')
        self.run_lua(HELP + STONES)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('#T.p.errors'), 0)

    def test_a_bare_sword_with_a_stone_in_the_bags_is_a_button_never_a_row(self):
        self.plan('T.swordsman()')
        r = "T.reminder('OTHER-08-stone')"
        self.assertEqual(self.ev(f'{r}.text'), 'Use Coarse Sharpening Stone on your main hand')    # the best it can use
        self.assertEqual(self.ev(f'{r}.kind'), 'stone')
        self.assertEqual(self.ev(f'{r}.buff'), 'Sharpening stone')
        self.assertEqual(self.ev(f'{r}.slot'), 16)
        self.assertEqual(self.ev(f'{r}.stack'), 'A-R|bags|0|2')
        self.assertIsNone(self.ev(f'{r}.urgent'))                                                # never red
        self.assertIn('30 minutes', self.ev(f'{r}.why'))
        self.assertNotIn('Coarse Sharpening Stone', self.ev('T.rows()'))                        # the bar's, never a row

    def test_in_a_town_too(self):
        self.plan("T.swordsman{where = {zone = 'Stormwind City', town = 'Stormwind City', capital = true}}")
        self.assertIsNotNone(self.ev("T.reminder('OTHER-08-stone')"))

    def test_a_stone_on_already_or_none_it_can_use_asks_nothing(self):
        self.plan("T.swordsman{field = {hands = {main = {slot = 16, weapon = '2131', on = true}}}}")
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))
        self.plan("T.swordsman{level = 3, bags = {{'2863', 2}}}")                              # Coarse is for 5
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))
        self.plan("T.swordsman{bags = {{'3239', 2}}}")                                           # a weightstone: no edge
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))

    def test_each_hand_its_own_kind(self):
        self.plan("""T.swordsman{bags = {{'3239', 2}}, worn = {[16] = {item = '2131'}, [17] = {item = '2132'}},
            field = {hands = {main = {slot = 16, weapon = '2131', on = false}, off = {slot = 17, weapon = '2132', on = false}}}}""")
        self.assertEqual(self.ev("T.reminder('OTHER-08-stone').text"), 'Use Rough Weightstone on your off hand')
        self.assertEqual(self.ev("T.reminder('OTHER-08-stone').slot"), 17)

    def test_a_rogue_that_poisons_and_a_hand_not_read_ask_nothing(self):
        self.plan("T.swordsman{class = 'ROGUE', level = 24, skills = {Poisons = {rank = 120, max = 120}}}")
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))
        self.plan("T.swordsman{class = 'ROGUE', level = 18}")
        self.assertIsNotNone(self.ev("T.reminder('OTHER-08-stone')"))
        self.plan("T.swordsman{field = {armed = true}}")                                        # no hands read
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))
        self.plan("T.swordsman{field = {hands = {main = {slot = 16, weapon = '9999', on = false}}}}")   # a swap not read yet
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))

    def test_only_for_the_character_being_played(self):
        self.plan('T.swordsman(); T.char("B", 0)', 'B-R')
        self.assertIsNone(self.ev("T.reminder('OTHER-08-stone')"))


class StoneGameTests(FieldCase):
    """In the mock client: a level 24 warrior with a Shiny Sword and Rough Sharpening Stones."""

    def login_warrior(self, before='M.give(2862, 5)'):
        self.run_lua("""
            UnitClass = function() return 'Warrior', 'WARRIOR' end
            M.items[2131] = {name = 'Shiny Sword', class = 2, sub = 7, sell = 100, stack = 1, lvl = 10}
            M.items[2862] = {name = 'Rough Sharpening Stone', class = 0, sub = 8, sell = 1, stack = 20, lvl = 1}
            M.equipped[16], M.equipped[17] = 2131, nil
        """)
        self.login(before)

    BAR = 'NS2.BuffBar.buttons[1]'

    def shown(self):
        b = self.BAR
        return self.ev(f'{b}:IsShown() and {b}.row and {b}.row.title or nil')

    def test_a_bare_sword_shows_the_stone_and_his_click_puts_it_on(self):
        self.login_warrior()
        self.assertEqual(self.ev("T_fact().hands.main.weapon"), '2131')         # a warrior's hands are read too
        self.assertEqual(self.shown(), 'Use Rough Sharpening Stone on your main hand')
        self.assertIsNone(self.ev("T_row('stone')"))                            # never a row
        self.assertEqual(self.ev(f"{self.BAR}:GetAttribute('type')"), 'macro')  # Q-SEC-18: a secure macro, his click
        self.assertEqual(self.ev(f"{self.BAR}:GetAttribute('macrotext')"), '/use Rough Sharpening Stone\n/use 16')
        self.assertEqual(self.ev(f"(NS2.Act.press({self.BAR}.row, true))"), 'secure')
        # on: the hand's read (Q-SPELL-10) takes the button away
        self.run_lua('M.ench.main = true; M.advance(1); M.settle()')
        self.assertIsNone(self.shown())

    def test_a_counter_open_or_a_fight_never_aims_it(self):
        self.login_warrior()
        self.run_lua("M.fire('MERCHANT_SHOW'); NS2.BuffBar.refresh()")
        self.assertIsNone(self.ev(f"{self.BAR}:GetAttribute('type')"))          # UI-41: the use would sell it
        self.assertIn('Close the vendor first', self.ev(f"select(2, NS2.Act.press({self.BAR}.row))"))
        self.run_lua("M.fire('MERCHANT_CLOSED'); NS2.BuffBar.refresh()")
        self.assertEqual(self.ev(f"{self.BAR}:GetAttribute('type')"), 'macro')
        self.run_lua("M.combat = true; M.ench.main = true; M.advance(1); M.settle(); NS2.BuffBar.refresh()")
        self.assertEqual(self.ev(f"{self.BAR}:GetAttribute('type')"), 'macro')  # Q-SEC-13: nothing changes in a fight
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED'); M.settle()")
        self.assertIsNone(self.shown())                                         # after it, the stone on: gone

    def test_no_stone_in_the_bags_no_button(self):
        self.login_warrior('M.give(6948, 1)')
        self.assertIsNone(self.shown())



# OTHER-08 with UI-43 (11-17: "yes armor kits should also get a click button"): a bare chest, legs, hands or feet
# piece with a kit in the bags is a button in the missing-buffs bar; his click puts it on (a secure macro, as a stone's).
KITS = r"""
T.info(2313, 'Medium Armor Kit', 0, 8, 5); T.info(4000, 'Padded Vest', 4, 2, 10, 1); T.info(4001, 'Padded Pants', 4, 2, 10, 1)
T.kitWearer = function(chest, legs)
    local k = T.swordsman{bags = {{'2313', 2}}}
    T.s:set('equipped', k, {[16] = {item = '2131'}, [5] = {item = '4000', link = chest}, [7] = {item = '4001', link = legs}})
    return k
end
"""


class KitRuleTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{FIGHT}"))("ArthasForever2", NS)')
        self.run_lua(f'assert(loadfile("{FIELD}"))("ArthasForever2", NS)')
        self.run_lua(HELP + STONES + KITS)

    def plan(self, setup):
        self.run_lua(setup)
        self.run_lua("T.plan('A-R')")
        self.assertEqual(self.ev('#T.p.errors'), 0)

    def test_a_bare_piece_with_a_kit_in_the_bags_is_a_button_one_at_a_time(self):
        self.plan("T.kitWearer('item:4000:0:0', 'item:4001:0:0')")
        r = "T.reminder('OTHER-08-kit')"
        self.assertEqual(self.ev(f'{r}.text'), 'Use Medium Armor Kit on your chest')
        self.assertEqual(self.ev(f'{r}.kind'), 'kit')
        self.assertEqual(self.ev(f'{r}.buff'), 'Armor kit')
        self.assertEqual(self.ev(f'{r}.slot'), 5)
        self.assertIn('Then 1 more piece.', self.ev(f'{r}.why'))
        self.assertNotIn('Medium Armor Kit on your chest', self.ev('T.rows()'))                   # the bar's, never a row

    def test_an_enchanted_piece_or_an_unread_link_asks_nothing(self):
        self.plan("T.kitWearer('item:4000:15:0', 'item:4001:15:0')")
        self.assertIsNone(self.ev("T.reminder('OTHER-08-kit')"))
        self.plan("T.kitWearer('item:4000:15:0', nil)")                                           # unknown: nothing
        self.assertIsNone(self.ev("T.reminder('OTHER-08-kit')"))
        self.plan("T.kitWearer('item:4000:15:0', 'item:4001:0:0')")
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your legs')


    def test_a_piece_his_click_is_putting_a_kit_on_is_passed_over(self):
        # OTHER-08a (11-19: "its still trying to replace the armor kit that i had just put on prior")
        self.plan("T.k = T.kitWearer('item:4000:0:0', 'item:4001:0:0'); T.s:set('kitPending', T.k, {[5] = {at = T.s:view().now, item = '4000'}})")
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your legs')
        self.plan("T.s:set('kitPending', T.k, {[5] = {at = T.s:view().now - 60, item = '4000'}})")   # long ago: still bare
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your chest')
        # the kit went from the bags after his click: that piece has it while worn, whatever its link says
        self.plan("T.s:set('kitPending', T.k, {[5] = {at = T.s:view().now - 60, item = '4000', done = true}})")
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your legs')
        self.plan("T.s:set('kitPending', T.k, {[5] = {at = T.s:view().now - 60, item = '9999', done = true}})")   # another piece
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your chest')

    def test_a_piece_that_did_not_take_the_kit_is_passed_over_for_a_while(self):
        # OTHER-08b (11-23, the whole-process review: a kit the game did not put on came back on that piece every 15 s)
        self.plan("T.k = T.kitWearer('item:4000:0:0', 'item:4001:0:0'); "
                  "T.s:set('kitPending', T.k, {[5] = {at = T.s:view().now - 60, item = '4000', refused = T.s:view().now - 60}})")
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your legs')
        self.plan("T.s:set('kitPending', T.k, {[5] = {at = T.s:view().now - 4000, item = '4000', refused = T.s:view().now - 4000}})")
        self.assertEqual(self.ev("T.reminder('OTHER-08-kit').text"), 'Use Medium Armor Kit on your chest')   # asked again


class KitGameTests(StoneGameTests):
    def test_his_click_uses_the_kit_on_the_piece(self):
        self.run_lua("M.items[2313] = {name = 'Medium Armor Kit', class = 0, sub = 8, sell = 50, stack = 10, lvl = 5}")
        self.login_warrior('M.give(2313, 2)')
        row = "{kind = 'kit', title = 'Use Medium Armor Kit on your chest', steps = {{item = '2313', slot = 5}}}"
        self.assertEqual(self.ev(f'NS2.Act.secure({row}).type'), 'macro')
        self.assertEqual(self.ev(f'NS2.Act.secure({row}).macrotext'), '/use Medium Armor Kit\n/use 5')
        self.assertEqual(self.ev(f'(NS2.Act.press({row}, true))'), 'secure')
        self.assertEqual(self.ev("NS2.store:get('kitPending', NS2.Game.charKey())[5].kit"), '2313')  # OTHER-08a


class SecureClickTests(unittest.TestCase):
    def test_every_secure_button_listens_for_the_down_click(self):
        # Q-SEC-15 (11-17: "i was clicking on the sleeping bag buff button and it didn't do anything"): with the
        # game's ActionButtonUseKeyDown a secure button acts on the down click; one registered for 'AnyUp' alone
        # does nothing
        import re
        bad = []
        for f in sorted((ADDON).rglob('*.lua')):
            lines = f.read_text(encoding='utf-8').splitlines()
            for i, line in enumerate(lines):
                if 'SecureActionButtonTemplate' in line and 'CreateFrame' in line:
                    near = '\n'.join(lines[i:i + 16])
                    if not re.search(r"RegisterForClicks\('AnyUp', 'AnyDown'\)", near):
                        bad.append(f'{f.relative_to(ADDON)}:{i + 1}')
        self.assertEqual(bad, [])

if __name__ == '__main__':
    unittest.main()
