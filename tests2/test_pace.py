"""The pace log (Game/Pace.lua, RULES.md QUEST-04..04f) in the mock client: fights with their kills, experience and
mobs (no combat log, Q-SEC-21; nothing read during a fight, its numbers can be secret), the recovery stood still after
it, deaths, every experience gain filed, quest times in played time, the quest log's limit, and Send debug's summary."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()

# A level 12 mana user with a quest log, units he can attack, and the game's experience line's format.
CLIENT = r"""
T = {hp = 100, hpMax = 100, mp = 100, mpMax = 100, ptype = 0, speed = 0, xp = 0, xpMax = 1000, lvl = 12, dead = false,
     units = {}, log = {}, secret = {}}
UnitLevel = function(u) if u == 'player' then return T.lvl end local x = T.units[u]; return x and x.lvl end
UnitXP = function() return T.xp end
UnitXPMax = function() return T.xpMax end
UnitHealth = function(u) if u == 'player' then return T.hp end local x = T.units[u]; return x and x.hp end
UnitHealthMax = function(u) if u == 'player' then return T.hpMax end local x = T.units[u]; return x and x.hpMax end
UnitPower = function() return T.mp end
UnitPowerMax = function() return T.mpMax end
UnitPowerType = function() return T.ptype end
GetUnitSpeed = function() return T.speed end
UnitExists = function(u) if u == 'player' then return true end return T.units[u] ~= nil end
UnitIsPlayer = function(u) return u == 'player' end
UnitIsDead = function(u) local x = T.units[u]; return x and x.dead or false end
UnitCanAttack = function(a, u) local x = T.units[u]; return x ~= nil and not x.friend end
UnitClassification = function(u) local x = T.units[u]; return x and x.cls or 'normal' end
UnitIsDeadOrGhost = function(u) return u == 'player' and T.dead end
GetXPExhaustion = function() return T.rested end
local nameOf = UnitName
UnitName = function(u) local x = T.units[u]; if x then return x.name end return nameOf(u) end
issecretvalue = function(v) return T.secret[v] == true end
GetNumQuestLogEntries = function() return #T.log end
GetQuestLogTitle = function(i)
    local q = T.log[i]
    if q then return q.title, q.lvl, nil, false, false, q.done and 1 or nil, nil, q.id end
end
COMBATLOG_XPGAIN_FIRSTPERSON = '%s dies, you gain %d experience.'
MAX_QUESTLOG_QUESTS = 20
function T.gain(n) T.xp = T.xp + n; M.fire('PLAYER_XP_UPDATE', 'player') end
function T.target(name, lvl, cls) T.units.target = name and {name = name, lvl = lvl, cls = cls} or nil; M.fire('PLAYER_TARGET_CHANGED') end
function T.d() return NS2.Pace.db() end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class PaceCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(CLIENT)
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        self.lua.execute('M.settle(); M.settle()')

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def fight(self, secs, kills=(), after=''):
        """One fight: in combat, `secs` seconds, each kill an experience line and its gain, then out of combat."""
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED')")
        self.run_lua(f'M.advance({secs})')
        for name, xp in kills:
            self.run_lua(f"M.fire('CHAT_MSG_COMBAT_XP_GAIN', '{name} dies, you gain {xp} experience.'); T.gain({xp})")
        self.run_lua(after)
        self.run_lua("M.fire('PLAYER_REGEN_ENABLED')")


class FightTests(PaceCase):
    def test_a_fight_is_kept_with_its_seconds_kills_experience_and_mobs(self):
        """QUEST-04: no combat log; the experience line names the mob, the target read before the fight its level."""
        self.run_lua("T.target('Kobold Vermin', 10)")
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED'); M.advance(20)")
        self.run_lua("M.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Kobold Vermin dies, you gain 67 experience. (+22 exp Rested bonus)');"
                     " T.gain(67); M.fire('PLAYER_REGEN_ENABLED')")
        f = 'T.d().fights[1]'
        self.assertEqual(self.ev('#T.d().fights'), 1)
        self.assertEqual(self.ev(f'{f}.d'), 20)
        self.assertEqual(self.ev(f'{f}.k'), 1)
        self.assertEqual(self.ev(f'{f}.x'), 67)
        self.assertEqual(self.ev(f'{f}.lv'), 12)
        self.assertEqual(self.ev(f'{f}.m[1]'), 'Kobold Vermin:10')
        self.assertEqual(self.ev(f'{f}.tg'), 'Kobold Vermin:10')
        self.assertEqual(self.ev(f'{f}.rb'), 22)

    def test_nothing_of_a_fight_is_read_during_it_the_dead_target_is_read_after(self):
        """QUEST-04: a secret name in the fight is skipped; the mob is read once the fight is over."""
        self.run_lua("T.secret['Murloc Forager'] = true; T.target('Murloc Forager', 13, 'elite')")
        self.assertIsNone(self.ev("NS2.Pace.mobs['Murloc Forager']"))
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED'); M.advance(30)")
        self.run_lua("M.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Murloc Forager dies, you gain 90 experience.'); T.gain(90)")
        self.run_lua("T.secret['Murloc Forager'] = nil; M.fire('PLAYER_REGEN_ENABLED')")
        self.assertEqual(self.ev('T.d().fights[1].m[1]'), 'Murloc Forager:13e')
        self.assertIsNone(self.ev('T.d().fights[1].tg'))

    def test_a_kill_line_and_gain_just_after_the_fight_are_still_its_own(self):
        """QUEST-04c: within 2 s of the fight's end the kill is the fight's; later it is other experience."""
        self.run_lua("T.target('Defias Thug', 11)")
        self.fight(15)
        self.run_lua("M.advance(1); M.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Defias Thug dies, you gain 60 experience.'); T.gain(60)")
        self.assertEqual(self.ev('T.d().fights[1].k'), 1)
        self.assertEqual(self.ev('T.d().fights[1].x'), 60)
        self.assertEqual(self.ev('T.d().fights[1].m[1]'), 'Defias Thug:11')
        self.run_lua("M.advance(5); T.gain(40)")
        self.assertEqual(self.ev('#T.d().other'), 1)
        self.assertEqual(self.ev('T.d().other[1].x'), 40)

    def test_two_kills_in_one_fight(self):
        self.fight(40, kills=[('Gnoll Brute', 70), ('Gnoll Mystic', 75)])
        self.assertEqual(self.ev('T.d().fights[1].k'), 2)
        self.assertEqual(self.ev('T.d().fights[1].x'), 145)
        self.assertEqual(self.ev('#T.d().fights[1].m'), 2)

    def test_only_the_newest_thousand_fights_are_kept(self):
        self.run_lua("NS2.Pace.FIGHTS_KEEP = 3")
        for _ in range(5):
            self.fight(10)
        self.assertEqual(self.ev('#T.d().fights'), 3)


class RecoveryTests(PaceCase):
    def test_the_seconds_he_stands_still_below_ninety_percent_are_counted(self):
        """QUEST-04a: walking while healing is not counted; it ends when health and mana are back."""
        self.fight(20, after='T.hp = 40; T.mp = 30')
        self.run_lua("M.advance(10); T.speed = 7; M.advance(5); T.speed = 0; M.advance(8); T.hp = 95; T.mp = 95; M.advance(2)")
        r = self.ev('T.d().fights[1].r')
        self.assertGreaterEqual(r, 17)
        self.assertLessEqual(r, 20)
        self.assertIsNone(self.ev('NS2.Pace.ticker'))

    def test_the_next_fight_ends_it(self):
        self.fight(20, after='T.hp = 40')
        self.run_lua("M.advance(6)")
        self.fight(10)
        self.assertEqual(self.ev('T.d().fights[1].rn'), 1)
        self.assertGreaterEqual(self.ev('T.d().fights[1].r'), 5)

    def test_a_pet_below_ninety_percent_counts(self):
        self.fight(20, after="T.units.pet = {name = 'Wolf', hp = 30, hpMax = 100, friend = true}")
        self.run_lua("M.advance(12); T.units.pet.hp = 100; M.advance(2)")
        self.assertGreaterEqual(self.ev('T.d().fights[1].r'), 12)

    def test_full_after_the_fight_records_no_recovery(self):
        self.fight(20)
        self.assertIsNone(self.ev('T.d().fights[1].r'))
        self.assertIsNone(self.ev('NS2.Pace.ticker'))

    def test_it_stops_at_three_minutes(self):
        self.fight(20, after='T.hp = 10')
        self.run_lua("M.advance(400)")
        self.assertLessEqual(self.ev('T.d().fights[1].r'), 181)
        self.assertIsNone(self.ev('NS2.Pace.ticker'))


class DeathTests(PaceCase):
    def test_a_death_is_kept_with_its_fight_and_the_time_back(self):
        """QUEST-04b."""
        self.run_lua("T.target('Bloodscalp Warrior', 15)")
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED'); M.advance(25); T.dead = true; M.fire('PLAYER_DEAD'); M.fire('PLAYER_REGEN_ENABLED')")
        self.assertEqual(self.ev('T.d().fights[1].dd'), 1)
        self.assertEqual(self.ev('T.d().deaths[1].tg'), 'Bloodscalp Warrior:15')
        self.run_lua("M.advance(30); M.fire('PLAYER_ALIVE')")          # released: a ghost, not alive yet
        self.assertIsNone(self.ev('T.d().deaths[1].back'))
        self.run_lua("M.advance(60); T.dead = false; M.fire('PLAYER_UNGHOST')")
        self.assertEqual(self.ev('T.d().deaths[1].back'), 90)
        self.assertIsNone(self.ev('NS2.Pace.rest'))


class ExperienceTests(PaceCase):
    def test_a_level_crossed_counts_both_sides(self):
        """QUEST-04c: 950 of 1000 at 12, then 30 into 13 is 80 gained."""
        self.run_lua("T.xp = 950; NS2.Pace.xp = NS2.Pace.readXp()")
        self.run_lua("T.lvl = 13; T.xp = 30; T.xpMax = 1100; M.fire('PLAYER_XP_UPDATE', 'player')")
        self.assertEqual(self.ev('T.d().other[1].x'), 80)

    def test_the_bar_resetting_before_the_level_waits_for_the_level(self):
        self.run_lua("T.xp = 950; NS2.Pace.xp = NS2.Pace.readXp()")
        self.run_lua("T.xp = 30; M.fire('PLAYER_XP_UPDATE', 'player')")              # still 12 by UnitLevel
        self.assertEqual(self.ev('#T.d().other'), 0)
        self.run_lua("T.lvl = 13; T.xpMax = 1100; M.fire('PLAYER_LEVEL_UP', 13); M.advance(1)")
        self.assertEqual(self.ev('T.d().other[1].x'), 80)
        self.run_lua("M.fire('PLAYER_XP_UPDATE', 'player')")                          # no second count
        self.assertEqual(self.ev('#T.d().other'), 1)


class QuestTests(PaceCase):
    def accept(self, qid=100, lvl=10):
        self.run_lua(f"T.log[#T.log + 1] = {{id = {qid}, title = 'Quest {qid}', lvl = {lvl}}}; M.fire('QUEST_ACCEPTED', #T.log, {qid}); M.advance(1.1)")

    def test_a_quest_is_timed_in_played_time_and_its_turn_in_measured(self):
        """QUEST-04d: accepted, objectives done, turned in; the gain before or after the game's turn-in is the quest's."""
        self.accept()
        q = 'T.d().quests[100]'
        self.assertIsNotNone(self.ev(f'{q}.acc'))
        self.assertEqual(self.ev(f'{q}.ql'), 10)
        self.assertEqual(self.ev(f'{q}.lvA'), 12)
        self.run_lua("M.advance(300); T.log[1].done = true; M.fire('QUEST_LOG_UPDATE'); M.advance(1.1)")
        self.assertAlmostEqual(self.ev(f'{q}.done') - self.ev(f'{q}.acc'), 301, delta=12)
        self.run_lua("M.advance(60); T.rested = 500; T.gain(450); M.fire('QUEST_TURNED_IN', 100, 450, 75)")
        self.run_lua("table.remove(T.log, 1); M.fire('QUEST_LOG_UPDATE'); M.advance(1.1)")
        self.assertEqual(self.ev(f'{q}.xp'), 450)
        self.assertEqual(self.ev(f'{q}.xa'), 450)
        self.assertEqual(self.ev(f'{q}.ma'), 75)
        self.assertEqual(self.ev(f'{q}.rest'), 500)
        self.assertEqual(self.ev(f'{q}.my'), 12)
        self.assertIsNone(self.ev(f'{q}.ab'))
        self.assertEqual(self.ev('#T.d().other'), 0)

    def test_the_gain_after_the_turn_in_is_the_quests_too(self):
        self.accept()
        self.run_lua("M.fire('QUEST_TURNED_IN', 100, 0, 0); T.gain(300)")
        self.assertEqual(self.ev('T.d().quests[100].xp'), 300)
        self.assertEqual(self.ev('#T.d().other'), 0)

    def test_a_quest_gone_with_no_turn_in_is_abandoned(self):
        self.accept()
        self.run_lua("table.remove(T.log, 1); M.fire('QUEST_LOG_UPDATE'); M.advance(1.1)")
        self.assertIsNotNone(self.ev('T.d().quests[100].ab'))
        self.accept()                                                                 # taken again: a new record
        self.assertIsNone(self.ev('T.d().quests[100].ab'))

    def test_quests_in_the_log_before_we_watched_have_no_start(self):
        self.run_lua("T.log[1] = {id = 200, title = 'Old', lvl = 8}; NS2.Pace.inLog = nil; NS2.Pace.scan()")
        self.assertIsNone(self.ev('T.d().quests[200].acc'))
        self.assertEqual(self.ev('T.d().quests[200].ql'), 8)

    def test_the_log_is_read_after_a_fight_not_during_it(self):
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED')")
        self.accept()
        self.assertIsNone(self.ev('T.d().quests[100]'))
        self.run_lua("M.advance(5); M.fire('PLAYER_REGEN_ENABLED'); M.advance(1.1)")
        self.assertIsNotNone(self.ev('T.d().quests[100]'))

    def test_played_time_stops_while_away(self):
        self.run_lua("NS2.Pace.tickPlayed(); P0 = NS2.Pace.playedNow(); M.advance(60)")
        self.assertAlmostEqual(self.ev('NS2.Pace.playedNow() - P0'), 60, delta=1)
        self.run_lua("M.afk = true; M.advance(10); P1 = NS2.Pace.playedNow(); M.advance(600)")
        self.assertAlmostEqual(self.ev('NS2.Pace.playedNow() - P1'), 0, delta=1)

    def test_the_quest_logs_limit_is_kept(self):
        """QUEST-04e."""
        self.assertEqual(self.ev('T.d().logMax'), 20)


class DebugTests(PaceCase):
    def test_send_debug_carries_the_summary_by_level_gap(self):
        """QUEST-04f: fights by the mobs' level less his, with seconds and experience a kill and recovery a fight."""
        self.run_lua("T.target('Riverpaw Gnoll', 14)")
        self.fight(30, kills=[('Riverpaw Gnoll', 100)], after='T.hp = 50')
        self.run_lua("M.advance(10); T.hp = 100; M.advance(2)")
        self.run_lua("T.target('Kobold Vermin', 10)")
        self.fight(12, kills=[('Kobold Vermin', 40)])
        self.run_lua("R = NS2.Debug.collect('test')")
        self.assertEqual(self.ev("R.pace.byGap['+2'].secsPerKill"), 30)
        self.assertEqual(self.ev("R.pace.byGap['+2'].xpPerKill"), 100)
        self.assertGreaterEqual(self.ev("R.pace.byGap['+2'].restPerFight"), 9)
        self.assertEqual(self.ev("R.pace.byGap['-2'].fights"), 1)
        self.assertEqual(self.ev('R.pace.fights'), 2)
        self.assertEqual(self.ev('#R.pace.newestFights'), 2)


if __name__ == '__main__':
    unittest.main()
