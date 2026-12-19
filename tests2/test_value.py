"""The gear values (Game/Value.lua) in the mock client: OneForAll's stat weights, for the class, its talent tree
and level, weigh every piece into score facts (GEAR-10, 14); the spec OneForAll sees becomes a fact (GEAR-09a);
without OneForAll the stats are read for GEAR-13's fallback; and the rules turn a better held piece into "Put on".
(11-18: "do it i don't like pawn": Pawn's reader, Game/Pawn.lua, is gone.)"""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'

# A level 12 rogue with 5 points in Combat. OneForAll's data as it publishes it (FLT = the global OneForAll):
# weights by class, tree and level (a curve of {level, weights} keyframes), the stat keys and the ratings per 1 %.
CLIENT = """
UnitClass = function() return 'Rogue', 'ROGUE' end
M.items[301] = {name = 'Curved Dagger', sell = 100, class = 2, sub = 15, equip = 'INVTYPE_WEAPON', ilvl = 15, lvl = 10, q = 2}
M.items[302] = {name = 'Fisherman Knife', sell = 20, class = 2, sub = 15, equip = 'INVTYPE_WEAPON', ilvl = 8, lvl = 3, q = 1}
M.items[101] = {name = 'Old Vest', sell = 10, class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 10, lvl = 5, q = 1}
M.items[102] = {name = 'Good Vest', sell = 50, class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 15, lvl = 10, q = 2}
M.items[304] = {name = 'Greatsword', sell = 90, class = 2, sub = 8, equip = 'INVTYPE_2HWEAPON', ilvl = 18, lvl = 12, q = 2}
local info = C_Item.GetItemInfo
C_Item.GetItemInfo = function(x)
    local r = {info(x)}
    local id = M.parseItem(x)
    local it = id and M.items[id]
    if r[1] and it and it.equip then r[9] = it.equip end
    return unpack(r, 1, 14)
end
GetInventoryItemLink = function(unit, slot) local id = M.equipped[slot]; return id and M.link(id) end
STATS = {[101] = {ITEM_MOD_AGILITY_SHORT = 2}, [102] = {ITEM_MOD_AGILITY_SHORT = 4, ITEM_MOD_STAMINA_SHORT = 2},
    [301] = {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 7.2, ITEM_MOD_AGILITY_SHORT = 1},
    [302] = {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 4.3},
    [304] = {ITEM_MOD_STRENGTH_SHORT = 6, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10}}
M.statReads = 0
C_Item.GetItemStats = function(link)
    local id = M.parseItem(link)
    M.statReads = M.statReads + 1
    local out = {}
    for k, v in pairs(STATS[id] or {}) do out[k] = v end
    return out
end
local function flat(w) return {{1, w}, {60, w}} end
T_TALENTS = {0, 5, 0}
OneForAll = {
    GEAR_STAT_KEYS = {ITEM_MOD_AGILITY_SHORT = 'agi', ITEM_MOD_STAMINA_SHORT = 'sta', ITEM_MOD_STRENGTH_SHORT = 'str',
        ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 'dps', ITEM_MOD_CRIT_RATING_SHORT = 'crit', ITEM_MOD_SPELL_CRIT_RATING_SHORT = 'scrit',
        ITEM_MOD_SPELL_POWER_SHORT = 'sp'},
    GEAR_RATING = {crit = 14, scrit = 14},
    GEAR_WEIGHTS = {
        ROGUE = {specs = {{name = 'Assassination', curve = 'Assassination', raid = {agi = 9}},
                          {name = 'Combat', curve = 'Combat', raid = {agi = 9}},
                          {name = 'Subtlety', curve = 'Subtlety', raid = {agi = 9}}},
            curves = {Leveling = flat({agi = 1, sta = 0.5}),
                      Combat = flat({agi = 2, sta = 1, dpsmelee = 10, dpsoh = 3}),
                      Assassination = {{10, {agi = 1}}, {20, {agi = 3, crit = 14, scrit = 28}}},
                      Subtlety = flat({agi = 2})}},
        PALADIN = {specs = {{name = 'Holy', curve = 'Leveling', raid = {}}, {name = 'Protection', curve = 'Leveling', raid = {}},
                            {name = 'Retribution', curve = 'Ret', raid = {}}},
            curves = {Leveling = flat({str = 1}), Ret = flat({str = 2, dpsmelee = 5})}},
    },
    TalentPointsPerTree = function() return T_TALENTS end,
    GearValue = {SetSpec = function(i) OneForAllCharDB.gearSpec = i end},
}
OneForAllCharDB = {}
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ValueCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

    def login(self, before=''):
        self.lua.execute(CLIENT + before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')
        """)
        self.settle()

    def settle(self, n=3):
        for _ in range(n):
            self.lua.execute('M.settle()')

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def score(self, item, char=KEY, field='value'):
        return self.ev(f"(function() local r = ArthasForever2DB.facts.score and ArthasForever2DB.facts.score['{char}|{item}']"
                       f" return r and r.v.{field} end)()")

    @staticmethod
    def bare(scale):
        # a scale without OneForAll's weights fingerprint (GEAR-10a)
        return scale.split(':W')[0] if isinstance(scale, str) else scale

    def spec(self, field, char=KEY):
        return self.ev(f"(function() local r = ArthasForever2DB.facts.gearSpec and ArthasForever2DB.facts.gearSpec['{char}']"
                       f" return r and r.v.{field} end)()")


class ScoreTests(ValueCase):
    def test_worn_and_held_gear_is_weighed_on_oneforalls_weights(self):
        # Combat's weights: agi 2, sta 1
        self.login('M.equipped[5] = 101; M.give(102, 1)')
        self.assertEqual(self.score(101), 4)
        self.assertEqual(self.score(102), 10)
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:2:12')

    def test_a_dual_wielders_one_hander_is_weighed_for_the_off_hand_too(self):
        """GEAR-14: the off hand on its own weapon weight (dpsoh), the main hand on dpsmelee."""
        self.login('M.give(301, 1); M.give(302, 1)')
        self.assertAlmostEqual(self.score(301), 74)              # 7.2 x 10 + 1 x 2
        self.assertAlmostEqual(self.score(301, field='off'), 23.6)   # 7.2 x 3 + 2
        self.assertAlmostEqual(self.score(302, field='off'), 12.9)
        self.assertEqual(self.bare(self.score(301, field='offScale')), 'ofa:ROGUE:2:12')

    def test_a_weapons_speed_counts_as_oneforall_counts_it(self):
        # spdmh: 10 % of the weapon DPS value a second off a dagger's normal 1.7: 72 x 0.1 x (1.6 - 1.7) = -0.72
        self.login("""OneForAll.GEAR_WEIGHTS.ROGUE.curves.Combat = {{1, {agi = 2, dpsmelee = 10, spdmh = 10}}, {60, {agi = 2, dpsmelee = 10, spdmh = 10}}}
            C_TooltipInfo = {GetItemByID = function(id) return {lines = {{leftText = 'One-Hand', rightText = 'Speed 1.60'}}} end}
            M.give(301, 1)""")
        self.assertAlmostEqual(self.score(301), 73.28)
        self.assertEqual(self.ev("ArthasForever2DB.facts.stats['301'].v.speed"), 1.6)

    def test_a_weapons_blast_counts_once_a_minute(self):
        # GEAR-13b (11-19: the Ironforge Greathammer's 42 Fire damage blast counted as nothing by OneForAll)
        self.login("""C_TooltipInfo = {GetItemByID = function(id)
                if id == 301 then return {lines = {{leftText = 'Chance on hit: Blasts a target for 42 Fire damage.'}}} end
                return {lines = {}}
            end}
            M.give(301, 1)""")
        self.assertAlmostEqual(self.score(301), 74 + 42 / 60 * 10)             # 0.7 DPS on dpsmelee's 10
        self.assertEqual(self.ev("ArthasForever2DB.facts.stats['301'].v.proc"), 42)
        self.assertEqual(self.ev("NS2.Value and select(1, NS2.Value.procOf(1)) or 'none'"), 'none')

    def test_after_a_fight_the_damage_meter_is_read_for_the_debug(self):
        # GEAR-13d (11-20: "can we get data from that while it runs?")
        self.login("""
            UnitGUID = function(u) return u == 'player' and 'Player-1' or nil end
            C_Spell = C_Spell or {}
            C_Spell.GetSpellName = function(id) return ({[403] = 'Lightning Bolt', [9999] = 'Fire Blast'})[id] end
            C_DamageMeter = {
                GetCombatSessionFromType = function(st, dm) if st == 1 then return {durationSeconds = 60} end end,
                GetCombatSessionSourceFromType = function(st, dm, guid)
                    if st == 1 and guid == 'Player-1' then
                        return {combatSpells = {{spellID = 403, totalAmount = 300}, {spellID = 9999, totalAmount = 84}}}
                    end
                end}
        """)
        self.run_lua("NS2.Value.readFight()")
        f = "NS2.Value.fights[#NS2.Value.fights].sessions[1]"
        self.assertEqual(self.ev(f + ".type"), 1)
        self.assertEqual(self.ev(f + ".dur"), 60)
        self.assertEqual(self.ev(f + ".spells[2].name"), 'Fire Blast')
        self.assertEqual(self.ev(f + ".spells[2].total"), 84)
        self.assertEqual(self.ev(f + ".spells[1].keys"), 'spellID,totalAmount')

    # GEAR-13e: a damage meter whose whole session (type 0) a test moves on: T_DUR seconds, T_SPELLS damage by spell id
    METER = """
        UnitGUID = function(u) return u == 'player' and 'Player-1' or nil end
        C_Spell = C_Spell or {}
        C_Spell.GetSpellName = function(id) return ({[6603] = 'Attack', [8045] = 'Earth Shock', [1322295] = 'Firebolt',
            [8026] = 'Flametongue Attack', [7777] = 'Mystery Bolt'})[id] end
        T_DUR, T_SPELLS = 0, {}
        C_DamageMeter = {
            GetCombatSessionFromType = function(st, dm) if st == 0 then return {durationSeconds = T_DUR} end end,
            GetCombatSessionSourceFromType = function(st, dm, guid)
                if st == 0 and guid == 'Player-1' then
                    local l = {}
                    for id, n in pairs(T_SPELLS) do l[#l + 1] = {spellID = id, totalAmount = n} end
                    return {combatSpells = l}
                end
            end}
        C_TooltipInfo = {GetItemByID = function(id)
            if id == 301 then return {lines = {{leftText = 'One-Hand', rightText = 'Speed 2.00'},
                {leftText = 'Chance on hit: Blasts a target for 42 Fire damage.'}}} end
            return {lines = {}}
        end}
        M.equipped[16] = 301"""
    FIGHT = """
        T_DUR = T_DUR + %d
        for id, n in pairs({%s}) do T_SPELLS[id] = (T_SPELLS[id] or 0) + n end
        NS2.Value.meterProcs()"""

    def meter_login(self):
        self.login(self.METER)
        self.settle()
        self.run_lua("NS2.Value.retrack(); NS2.store:set('spells', '%s', {known = {['Earth Shock'] = true}})" % KEY)
        self.run_lua("NS2.Value.lastOverall = NS2.Value.readOverall()")

    def test_the_damage_meter_measures_the_blast_rate_and_it_replaces_the_guess(self):
        # GEAR-13e (11-20: the Ironforge Greathammer's blast is "Firebolt" in the meter; "once we 'establish' a proc rate")
        self.meter_login()
        self.assertAlmostEqual(self.score(301), 74 + 42 / 60 * 10)              # the guess: once a minute
        # his swings, his Earth Shock and Flametongue never count; the one damage of no spell of his is the blast
        self.run_lua(self.FIGHT % (60, '[6603] = 600, [8045] = 200, [8026] = 40, [1322295] = 84'))
        seen = "ArthasForever2DB.facts.procSeen['301'].v"
        self.assertEqual(self.ev(seen + ".spell"), 1322295)
        self.assertEqual(self.ev(seen + ".spellName"), 'Firebolt')
        self.assertEqual(self.ev(seen + ".secs"), 60)
        self.assertEqual(self.ev(seen + ".dmg"), 84)
        self.assertIsNone(self.ev("NS2.Value.measuredPpm('301')"))               # 2 blasts: not yet
        self.assertEqual(self.ev("NS2.Tip.procLine('301')"),
                         'Blast (Firebolt): 2.0 a minute over 60 s of fighting (2 blasts; used in its value from 20)')
        self.run_lua(self.FIGHT % (540, '[6603] = 5000, [1322295] = 756'))
        self.assertEqual(self.ev("NS2.Value.measuredPpm('301')"), 2)              # 20 blasts in 10 minutes
        self.assertEqual(self.ev("NS2.Tip.procLine('301')"),
                         'Blast (Firebolt): 2.0 a minute over 10 min of fighting (20 blasts; used in its value)')
        self.settle()
        self.assertAlmostEqual(self.score(301), 74 + 42 * 2 / 60 * 10)

    def test_two_strange_damages_teach_nothing_and_a_quiet_fight_counts_its_time(self):
        # GEAR-13e: which one is the blast is not known: the fight waits; no blast at all: its time counts
        self.meter_login()
        self.run_lua(self.FIGHT % (60, '[6603] = 600, [7777] = 50, [1322295] = 42'))
        self.assertIsNone(self.ev("ArthasForever2DB.facts.procSeen and ArthasForever2DB.facts.procSeen['301']"))
        self.run_lua(self.FIGHT % (30, '[6603] = 300'))
        self.assertEqual(self.ev("ArthasForever2DB.facts.procSeen['301'].v.secs"), 30)
        self.assertIsNone(self.ev("ArthasForever2DB.facts.procSeen['301'].v.spell"))

    def test_a_settled_rate_is_no_longer_counted(self):
        # GEAR-13e: 100 blasts settle it
        self.meter_login()
        self.run_lua("NS2.store:set('procSeen', '301', {secs = 3000, dmg = 4200, proc = 42, speed = 2, spell = 1322295, spellName = 'Firebolt'})")
        self.run_lua(self.FIGHT % (60, '[1322295] = 420'))
        self.assertEqual(self.ev("ArthasForever2DB.facts.procSeen['301'].v.secs"), 3000)
        self.assertEqual(self.ev("NS2.Value.procInfo('301').state"), 'settled')
        self.assertEqual(self.ev("NS2.Value.procList()[1].blasts"), 100)

    def test_nothing_registers_the_combat_log(self):
        # Q-SEC-21 (11-19: 12 ADDON_ACTION_FORBIDDEN "UNKNOWN()" at a reload): Forever forbids it
        self.login("""C_TooltipInfo = {GetItemByID = function(id)
                if id == 301 then return {lines = {{leftText = 'Chance on hit: Blasts a target for 42 Fire damage.'}}} end
                return {lines = {}}
            end}
            local made = CreateFrame
            CreateFrame = function(...)
                local f = made(...)
                local reg = f.RegisterEvent
                f.RegisterEvent = function(self, e, ...) if e == 'COMBAT_LOG_EVENT_UNFILTERED' then T_CLEU = true end return reg(self, e, ...) end
                return f
            end
            M.equipped[16] = 301""")
        self.settle()
        self.run_lua("NS2.Value.retrack()")
        self.assertIsNone(self.ev('T_CLEU'))

    def test_a_blast_of_a_range_counts_its_middle_and_a_heal_counts_nothing(self):
        self.login("""C_TooltipInfo = {GetItemByID = function(id)
                if id == 301 then return {lines = {{leftText = 'Chance on hit: Causes 20 to 30 Nature damage.'}}} end
                if id == 302 then return {lines = {{leftText = 'Chance on hit: Heals you for 30.'}}} end
                return {lines = {}}
            end}""")
        self.assertEqual(self.ev("(NS2.Value.procOf(301))"), 25)
        self.assertIsNone(self.ev("(NS2.Value.procOf(302))"))

    def test_a_piece_weighed_once_is_not_read_again(self):
        """Q-OTHER-08: kept by its weights; a bag change reads nothing again."""
        self.login('M.give(102, 1)')
        reads = self.ev('M.statReads')
        self.run_lua('M.give(2589, 5); M.bagChanged()')
        self.settle()
        self.assertEqual(self.ev('M.statReads'), reads)

    def test_new_weights_in_a_oneforall_update_weigh_again(self):
        # GEAR-10a (11-21, OneForAll 6.2.13: "The Gear Value uses new stat weights for every class and spec")
        self.login('M.give(102, 1)')
        self.assertEqual(self.score(102), 10)
        old = self.score(102, field='scale')
        self.assertIn(':W', old)
        # its update loads new tables
        self.run_lua("""local was = OneForAll.GEAR_WEIGHTS
            OneForAll.GEAR_WEIGHTS = {PALADIN = was.PALADIN, ROGUE = {specs = was.ROGUE.specs, curves = {
                Leveling = was.ROGUE.curves.Leveling, Combat = {{1, {agi = 3, sta = 1}}, {60, {agi = 3, sta = 1}}}}}}""")
        self.run_lua("M.give(2589, 1); M.bagChanged()")
        self.settle()
        self.assertNotEqual(self.score(102, field='scale'), old)
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:2:12')
        self.assertEqual(self.score(102), 14)                                           # agi 4 x 3 + sta 2 x 1

    def test_a_level_up_weighs_again(self):
        self.login('M.give(102, 1)')
        self.run_lua("UnitLevel = function() return 13 end; M.fire('PLAYER_LEVEL_UP', 13)")
        self.settle()
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:2:13')

    def test_a_piece_still_loading_is_weighed_when_it_comes(self):
        """Q-ITEM-02: asked for, and weighed once the client has it."""
        self.login('M.uncached[102] = true; M.give(102, 1)')
        self.assertIsNone(self.score(102))
        self.run_lua("M.fire('GET_ITEM_INFO_RECEIVED', 102, true); M.advance(4)")
        self.settle()
        self.assertEqual(self.score(102), 10)

    def test_nothing_is_weighed_in_combat(self):
        self.login()
        self.run_lua("InCombatLockdown = function() return true end; M.give(102, 1); M.bagChanged()")
        self.settle()
        self.assertIsNone(self.score(102))
        self.run_lua("InCombatLockdown = function() return false end; M.fire('PLAYER_REGEN_ENABLED')")
        self.settle()
        self.assertEqual(self.score(102), 10)

    def test_another_characters_spare_is_weighed_on_its_own_tree_and_level(self):
        """MAIL-09: the paladin's Retribution weights (read at its own login) weigh the rogue's spare greatsword."""
        self.login("""M.give(304, 1)
            ArthasForever2DB = {facts = {}}
            ArthasForever2DB.facts.identity = {['Corwin Tidwell-Normal'] = {v = {name = 'Corwin Tidwell', class = 'PALADIN', level = 20}, at = 0, src = 'live'}}
            ArthasForever2DB.facts.gearSpec = {['Corwin Tidwell-Normal'] = {v = {tree = 3, name = 'Retribution'}, at = 0, src = 'live'}}""")
        self.assertEqual(self.score(304, 'Corwin Tidwell-Normal'), 62)        # 6 x 2 + 10 x 5
        self.assertEqual(self.bare(self.score(304, 'Corwin Tidwell-Normal', 'scale')), 'ofa:PALADIN:3:20')


class WeightTests(ValueCase):
    def test_a_curve_is_straight_between_its_levels_and_held_at_its_ends(self):
        self.login()
        self.assertAlmostEqual(self.ev("NS2.Value.weights('ROGUE', 12, 1).agi"), 1.4)
        self.assertAlmostEqual(self.ev("NS2.Value.weights('ROGUE', 5, 1).agi"), 1)
        self.assertAlmostEqual(self.ev("NS2.Value.weights('ROGUE', 25, 1).agi"), 3)

    def test_one_hit_and_one_crit_the_higher_weight(self):
        # Forever has one crit rating: 1 % of it is worth the higher of the melee and spell weights
        self.login()
        self.assertAlmostEqual(self.ev("NS2.Value.weights('ROGUE', 20, 1).crit"), 28)

    def test_at_60_the_raid_weights(self):
        self.login()
        self.assertEqual(self.ev("NS2.Value.weights('ROGUE', 60, 2).agi"), 9)


class SpecTests(ValueCase):
    def test_the_spec_is_read_from_the_talents(self):
        """GEAR-09a: the tree with the most points, as OneForAll reads it."""
        self.login()
        self.assertEqual(self.spec('tree'), 2)
        self.assertEqual(self.spec('name'), 'Combat')
        self.assertTrue(self.ev("ArthasForever2DB.facts.gearWeights.account.v.loaded"))

    def test_no_talents_yet_is_the_leveling_curve(self):
        self.login('T_TALENTS = {0, 0, 0}; M.give(102, 1)')
        self.assertIsNone(self.spec('tree'))
        self.assertEqual(self.spec('name'), 'Leveling')
        self.assertEqual(self.score(102), 5)                    # agi 1, sta 0.5
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:L:12')

    def test_oneforalls_own_pick_wins_over_the_talents(self):
        self.login('OneForAllCharDB.gearSpec = 3')
        self.assertEqual(self.spec('name'), 'Subtlety')

    def test_its_own_weights_are_weighed_too(self):
        self.login("OneForAllCharDB = {gearSpec = 'custom', gearCustom = {agi = 10}}; M.give(102, 1)")
        self.assertEqual(self.spec('name'), 'Custom')
        self.assertEqual(self.score(102), 40)

    def test_a_spec_picked_here_wins(self):
        self.login("ArthasForever2DB = {facts = {settings = {['Corwin Idlewood-Normal'] = {v = {spec = 'Subtlety'}, at = 0, src = 'live'}}}}"
                   "; M.give(102, 1)")
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:3:12')
        self.assertEqual(self.score(102), 8)

    def test_a_new_pick_in_oneforall_weighs_again(self):
        self.login('M.give(102, 1)')
        self.run_lua('OneForAll.GearValue.SetSpec(3); M.advance(1)')
        self.settle()
        self.assertEqual(self.spec('name'), 'Subtlety')
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:3:12')

    def test_talents_spent_weigh_again(self):
        self.login('M.give(102, 1)')
        self.run_lua("T_TALENTS = {6, 5, 0}; M.fire('CHARACTER_POINTS_CHANGED'); M.advance(1)")
        self.settle()
        self.assertEqual(self.spec('name'), 'Assassination')
        self.assertEqual(self.bare(self.score(102, field='scale')), 'ofa:ROGUE:1:12')

    def test_without_oneforall_the_fact_says_so_and_stats_are_read(self):
        """GEAR-12, GEAR-13: its weights missing is a fact; the fallback reads stats from the link (Q-ITEM-12)."""
        self.login('OneForAll = nil; M.give(102, 1)')
        self.assertFalse(self.ev("ArthasForever2DB.facts.gearWeights.account.v.loaded"))
        self.assertEqual(self.ev("ArthasForever2DB.facts.stats['102'].v.agi"), 4)
        self.assertEqual(self.ev("ArthasForever2DB.facts.stats['102'].v.sta"), 2)
        self.assertIsNone(self.score(102))

    def test_weapon_skills_known_become_a_fact(self):
        """GEAR-07: read from the spells known; none known yet is no fact at all."""
        self.login("IsPlayerSpell = function(id) return M.known and M.known[id] or false end")
        self.assertIsNone(self.ev("ArthasForever2DB.facts.proficiency"))
        self.run_lua("M.known = {[1180] = true, [674] = true}; M.fire('SPELLS_CHANGED')")
        self.settle()
        weapons = f"ArthasForever2DB.facts.proficiency['{KEY}'].v.weapons"
        self.assertTrue(self.ev(f"{weapons}['Daggers']"))
        self.assertTrue(self.ev(f"{weapons}['Dual Wield']"))
        self.assertIsNone(self.ev(f"{weapons}['One-Handed Swords']"))


class CraftedScoreTests(ValueCase):
    def test_a_piece_a_crafter_can_make_is_weighed_for_who_would_wear_it(self):
        """GEAR-24: nobody holds the Good Vest, but the rogue's recipes make it: it is weighed for the rogue."""
        self.login("""
            ArthasForever2DB = {facts = {recipes = {['Corwin Idlewood-Normal'] = {v = {Leatherworking = {
                [9000] = {name = 'Good Vest', item = '102', learned = true},
                [9001] = {name = 'Old Vest', item = '101', learned = false}}}, at = 0, src = 'live'}}}}""")
        self.run_lua('NS2.Value.scan(); M.settle(); M.settle()')
        self.assertEqual(self.score(102), 10)
        self.assertIsNone(self.score(101))           # not learned: not weighed


# The house's pieces (GEAR-22): the price feed's rows for this market, and the pieces themselves.
FEED = """
M.items[401] = {name = 'House Vest', class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 18, lvl = 11, q = 2}
M.items[402] = {name = 'Cloth Robe', class = 4, sub = 1, equip = 'INVTYPE_ROBE', ilvl = 20, lvl = 11, q = 2}
M.items[403] = {name = 'Ancient Vest', class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 20, lvl = 11, q = 2}
M.items[404] = {name = 'Grey Vest', class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 20, lvl = 11, q = 0}
M.items[405] = {name = 'Small Vest', class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 12, lvl = 3, q = 2}
M.items[406] = {name = 'Later Vest', class = 4, sub = 2, equip = 'INVTYPE_CHEST', ilvl = 22, lvl = 14, q = 2}
M.items[410] = {name = 'Bard Boots', class = 4, sub = 2, equip = 'INVTYPE_FEET', ilvl = 18, lvl = 11, q = 2,
    rolls = {[1001] = 'of the Monkey', [1002] = 'of the Owl'}}
STATS[401] = {ITEM_MOD_AGILITY_SHORT = 10}; STATS[406] = {ITEM_MOD_AGILITY_SHORT = 15}
local stats = C_Item.GetItemStats
C_Item.GetItemStats = function(link)
    local _, roll = M.parseItem(link)
    if roll == 1001 then return {ITEM_MOD_AGILITY_SHORT = 3} end
    if roll == 1002 then return {ITEM_MOD_INTELLECT_SHORT = 3} end
    return stats(link)
end
local function row(id, o)
    local it = M.items[id]
    local r = {low7 = 1000, last = 1000, qty = 1, at = M.server, lvl = it.lvl, ilvl = it.ilvl, q = it.q, cls = it.class}
    for k, v in pairs(o or {}) do r[k] = v end
    return r
end
ArthasForever2Data = {generated = M.server, prices = {['US:Normal:Alliance'] = {
    ['401'] = row(401), ['402'] = row(402), ['403'] = row(403, {at = M.server - 3 * 86400}), ['404'] = row(404),
    ['405'] = row(405), ['406'] = row(406), ['410:1001'] = row(410), ['410:1002'] = row(410), ['101'] = row(101, {qty = 0})}}}
M.equipped[5] = 101
"""


class HouseCandidateTests(ValueCase):
    """GEAR-22: the cheap pass picks, from the price feed, the house pieces worth weighing for each buyer;
    then OneForAll's weights weigh them."""

    def cands(self, char=KEY):
        return self.ev(f"(function() local r = ArthasForever2DB.facts.gearCands and ArthasForever2DB.facts.gearCands['{char}']"
                       " return r and table.concat(r.v.items, ' ') or '' end)()")

    def test_the_pieces_worth_weighing_come_from_the_feed(self):
        # its own armor type only, white or better, listed at a recent scan, at most 5 levels under it, better
        # than what it wears: the House Vest now, the Later Vest for level 14, the boots' rolls
        self.login(FEED)
        self.settle(2)
        self.assertEqual(self.cands(), '401 406 410:1001 410:1002')
        self.assertEqual(self.score(401), 20)                         # weighed as a candidate: agi 10 x 2
        self.assertEqual(self.score(406), 30)

    def test_of_the_rolls_the_best_on_its_weights(self):
        self.login(FEED + 'NS2.Value.CAND_NOW = 1')
        self.settle(2)
        self.assertIn('410:1001', self.cands())
        self.assertNotIn('410:1002', self.cands())

    def test_the_pass_is_spread_over_frames(self):
        self.login(FEED + 'NS2.Value.CAND_ROWS = 2')
        self.settle(2)
        self.assertEqual(self.cands(), '401 406 410:1001 410:1002')

    def test_a_house_piece_weighed_becomes_a_buy_to_wear(self):
        # the whole way: the feed, the cheap pass, the weights, the rules: "Buy House Vest to wear (+400%, chest)"
        self.login(FEED)
        self.settle(3)
        self.run_lua('NS2.Sched.buildNow()')
        found = self.ev("""(function() local o = {} for _, w in ipairs(NS2.plan.wants) do
            if w.rule == 'GEAR-22' then o[#o + 1] = w.rowTitle .. ' ' .. w.sources[1].kind end end
            return table.concat(o, ' | ') end)()""")
        # the empty feet first (GEAR-22's order), then the chest
        self.assertEqual(found, 'Buy Bard Boots to wear (empty feet) house | Buy House Vest to wear (+400%, chest) house')
        self.assertEqual(self.ev("(function() for _, w in ipairs(NS2.plan.wants) do if w.rule == 'GEAR-22' then return w.items[1] end end end)()"),
                         '410:1001')


class GearBoughtTests(ValueCase):
    """GEAR-29: a gear buy landing records the slots it was bought for and the piece's level."""

    def bought(self, item, field):
        expr = f'#b.{field[1:]}' if field.startswith('#') else f'b.{field}'
        return self.ev(f"(function() local r = ArthasForever2DB.facts.gearBought and ArthasForever2DB.facts.gearBought['{KEY}']"
                       f" local b = r and r.v['{item}'] return b and {expr} end)()")

    def test_a_house_gear_buy_is_recorded_with_its_slot(self):
        self.login(FEED)
        self.run_lua(f"""NS2.plan = {{wants = {{{{char = '{KEY}', items = {{'406'}}, rule = 'GEAR-22', tier = 'ahead',
            equipSlot = 5, gearSlots = {{5}}, gearReq = 14}}}}}}
            NS2.Act.boughtNow('406', 'GEAR-22')""")
        self.assertEqual(self.bought(406, 'slots[1]'), 5)
        self.assertEqual(self.bought(406, 'req'), 14)

    def test_a_dual_wielders_second_copy_rests_the_other_hand(self):
        self.login(FEED)
        self.run_lua(f"""NS2.plan = {{wants = {{{{char = '{KEY}', items = {{'301'}}, rule = 'GEAR-22', tier = 'gear',
            equipSlot = 16, gearSlots = {{16, 17}}, gearReq = 30}}}}}}
            NS2.Act.boughtNow('301', 'GEAR-22')""")
        self.assertEqual(self.bought(301, '#slots'), 1)
        self.run_lua("M.server = M.server + 5; NS2.Act.boughtNow('301', 'GEAR-22')")
        self.assertEqual(self.bought(301, '#slots'), 2)
        self.assertEqual(self.bought(301, 'slots[2]'), 17)

    def test_other_buys_are_not_gear(self):
        self.login(FEED)
        self.run_lua(f"""NS2.plan = {{wants = {{{{char = '{KEY}', items = {{'2589'}}, rule = 'PROF-01', tier = 'prof'}}}}}}
            NS2.Act.boughtNow('2589', 'PROF-01')""")
        self.assertIsNone(self.ev("ArthasForever2DB.facts.gearBought"))

    def test_forgotten_once_its_rest_is_over_and_none_is_held(self):
        self.login(FEED)
        self.run_lua(f"""NS2.plan = {{wants = {{{{char = '{KEY}', items = {{'406'}}, rule = 'GEAR-22', tier = 'gear',
            equipSlot = 5, gearSlots = {{5}}, gearReq = 10}}}}}}
            NS2.Act.boughtNow('406', 'GEAR-22')""")
        self.assertIsNone(self.bought(406, 'req'))                      # level 12 is 2 past 10, and none is held


class PlanTests(ValueCase):
    def test_a_better_vest_in_the_bags_shows_put_on(self):
        self.login('M.equipped[5] = 101; M.give(102, 1)')
        titles = [r['title'] for r in self.ev('NS2.errands.rows').values()]
        self.assertIn('Put on Good Vest', titles)
        self.assertEqual(self.ev("(NS2.Gear.slotFor(NS2.store:view(), 'Corwin Idlewood-Normal', '102'))"), 5)

    def test_the_equip_action_asks_for_the_slot_by_link(self):
        """Q-ITEM-21: Game/ExecItems.lua calls NS.Gear.slotFor(item, link) on the live facts."""
        self.login('M.equipped[11] = 101; M.give(102, 1)')
        self.run_lua("""
            M.items[201] = {name = 'Ring A', class = 4, sub = 0, equip = 'INVTYPE_FINGER', ilvl = 10, lvl = 1, q = 2}
            M.items[202] = {name = 'Ring B', class = 4, sub = 0, equip = 'INVTYPE_FINGER', ilvl = 10, lvl = 1, q = 2}
            M.items[203] = {name = 'Ring C', class = 4, sub = 0, equip = 'INVTYPE_FINGER', ilvl = 10, lvl = 1, q = 2}
            STATS[201] = {ITEM_MOD_AGILITY_SHORT = 5}; STATS[202] = {ITEM_MOD_AGILITY_SHORT = 2}; STATS[203] = {ITEM_MOD_AGILITY_SHORT = 4}
            M.equipped[11] = 201; M.equipped[12] = 202; M.give(203, 1)
            M.fire('PLAYER_EQUIPMENT_CHANGED'); M.bagChanged()
        """)
        self.settle()
        self.assertEqual(self.ev("(NS2.Gear.slotFor(M.link(203)))"), 12)
        self.assertEqual(self.ev("(NS2.Gear.slotFor('203'))"), 12)


class BusyTests(ValueCase):
    # UI-46a (11-18: a 466 ms frame and 3 ms of every frame on Ashgrove, disenchanting and opening mail in Ironforge)
    def counted(self):
        self.run_lua("T_SCANS = 0; NS2.Value.scan = function() T_SCANS = T_SCANS + 1 end")

    def test_no_rescan_while_casting_it_runs_once_he_stops(self):
        self.login()
        self.counted()
        self.run_lua("T_CAST = 'Disenchant'; UnitCastingInfo = function() return T_CAST end; NS2.Value.soon(2); M.advance(2.5)")
        self.assertEqual(self.ev('T_SCANS'), 0)
        self.run_lua("T_CAST = nil; M.advance(2.5)")
        self.assertEqual(self.ev('T_SCANS'), 1)

    def test_no_rescan_while_the_mailbox_is_open(self):
        self.login()
        self.counted()
        self.run_lua("NS2.Readers.mailOpen = true; NS2.Value.soon(2); M.advance(5)")
        self.assertEqual(self.ev('T_SCANS'), 0)
        self.run_lua("NS2.Readers.mailOpen = false; M.advance(2.5)")
        self.assertEqual(self.ev('T_SCANS'), 1)

    def test_the_timers_and_ticks_are_timed_too(self):
        self.login()
        self.run_lua("NS2.Readouts.start()")                                   # off unless started (11-28)
        self.run_lua("NS2.Value.scan()")
        self.assertIsNotNone(self.ev("NS2.Readouts.timing['gear scan']"))
        self.run_lua("NS2.Companion.tick()")
        self.assertIsNotNone(self.ev("NS2.Readouts.timing['companion']"))


if __name__ == '__main__':
    unittest.main()
