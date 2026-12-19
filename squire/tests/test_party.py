"""Step 13 (squire/spec/party.md): the Party mode, two copies in one party: it takes over and gives back, one journey for
two (the leader's own until the app's arrives, then the app's with its "Help" rows), only the leader asks the app, the
shares between them, and leaving town together (QUEST-13a..q, the design of 11-28)."""
import unittest

from harness import SquireCase
from test_party_link import HER, ME, Pair

PLUGS = ['QuestieData', 'GuideData', 'TaxiData']

# Leveling's journey for him (squire/tests/test_leveling.py's): A Threat Within, Kobold Camp Cleanup, Echo Ridge.
JOURNEY = """
NS.journeys = {['%s'] = {stamp = 11, made = 1, from = {level = 2, xp = 100}, to = 4, visits = {
  {map = 1429, zone = 'Elwynn Forest', lvlIn = 2, lvlOut = 4, mins = 30, steps = {
    {kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 20},
    {kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 30},
    {kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, t = 400},
    {kind = 'turn', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 500},
    {kind = 'pick', q = 15, title = 'Investigate Echo Ridge', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 510},
  }},
}}}
""" % ME

# The app's journey for the two (forever/squire_journey.py compile_pair): he is the lower one; A Threat Within is his
# alone (she did it), the rest is for both.
PAIR = ME + ' + ' + HER if ME < HER else HER + ' + ' + ME
JOURNEY2 = """
NS.journeys2 = {['%s'] = {stamp = 21, made = 1, low = '%s', high = '%s', pair = {'%s', '%s'},
  from = {level = 2, xp = 100, high = {level = 5, xp = 0}}, to = 4, visits = {
  {map = 1429, zone = 'Elwynn Forest', steps = {
    {kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'low'},
    {kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},
    {kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, ['for'] = 'both'},
    {kind = 'turn', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},
  }},
}}}
""" % (PAIR, ME, HER, ME, HER)

AT_MCBRIDE = 'fake.pos = {map = 1429, x = 0.4892, y = 0.4161}'
LOG_783 = "fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}}"


def rows(s):
    return s.pyev("(NS.ask('Director', 'list'))") or []


def words(s):
    return [r['words'] for r in rows(s)]


def mode(s, name):
    s.run(f"NS.bus.publish('Companion.mode', '{name}')")
    s.frame(3)


class Base(SquireCase):
    me_setup = AT_MCBRIDE + '; ' + LOG_783 + '; ' + JOURNEY
    her_setup = AT_MCBRIDE + '; fake.completed = {783}'

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=3,
                      login=False)
        self.p.me.login()
        self.p.me.advance(4)
        mode(self.p.me, 'Leveling')                                   # he was leveling alone
        self.p.her.login()
        self.p.her.advance(4)
        self.no_app_question(self.p.her)                              # MODE-01: her Leveling journey's question
        self.p.relay()
        self.settle()

    def settle(self):
        for s in (self.p.me, self.p.her):
            s.frame(3)
        self.p.relay()
        for s in (self.p.me, self.p.her):
            s.frame(3)


class TakeOverTests(Base):
    def test_party_takes_over_from_his_mode_and_leaving_the_party_gives_it_back(self):
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Party')
        self.assertEqual(self.p.her.ev("NS.ask('Director', 'mode')"), 'Party')
        self.p.me.run('fake.leaveParty()')
        self.p.me.fire('GROUP_ROSTER_UPDATE')
        self.p.me.frame(3)
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Leveling')

    def test_end_gives_his_mode_back_and_resume_returns(self):
        mode(self.p.me, 'Party')                                      # End: the Party button (MODE-03)
        self.assertEqual(self.p.me.ev("NS.ask('Party', 'debug').ended.name"), 'Lenna Marvel')
        self.p.her.fire('ZONE_CHANGED_NEW_AREA')                      # she is heard again: still ended
        self.p.relay()
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Leveling')
        mode(self.p.me, 'Party')                                      # Resume
        self.assertIsNone(self.p.me.pyev("NS.ask('Party', 'debug').ended"))
        self.p.me.run("SlashCmdList.FOREVERSQUIRE_FSPARTY('end')")
        self.p.me.frame(3)
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Leveling')
        self.p.me.run("SlashCmdList.FOREVERSQUIRE_FSPARTY('resume')")
        self.p.me.frame(3)
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Party')


# OTHER-14t (12-04, his debug: "why did i get kicked out of party mode?"): a system message the game hands over as a
# secret; indexing it raises, as the game's does ("attempt to index local 'msg' (a secret string value ...)")
SECRET = """
SECRET_MSG = 'Lenna Bumblewit has joined the secret'
issecretvalue = function(v) return v == SECRET_MSG end
local mt = getmetatable('')
local plain = mt.__index
mt.__index = function(s, k)
  if s == SECRET_MSG then error("attempt to index local 'msg' (a secret string value)") end
  return type(plain) == 'table' and plain[k] or plain(s, k)
end
"""


class SecretMessageTests(Base):
    def test_a_secret_system_message_is_read_as_nothing_and_party_keeps_running(self):
        me = self.p.me
        me.run(SECRET)
        me.run("NS.__heard = {}; local pub = NS.bus.publish; NS.bus.publish = function(e, ...) "
               "if e == 'CHAT_MSG_SYSTEM' then NS.__heard[#NS.__heard + 1] = tostring((...)) end return pub(e, ...) end")
        me.fire('CHAT_MSG_SYSTEM', me.pyev('SECRET_MSG'))
        me.frame(3)
        self.assertEqual(me.pyev('NS.__heard'), ['nil'])                          # read as nothing
        for name in ('Party', 'Travel', 'Buying'):
            self.assertEqual(me.ev(f"NS.state('{name}')"), 'ready', name)
        self.assertEqual(me.ev("NS.ask('Director', 'mode')"), 'Party')
        self.assertEqual(me.pyev('NS.errors') or [], [])
        me.run("getmetatable('').__index = string")

class SpotStutterTests(Base):
    """OTHER-11z (12-05, Brightwell in Elwynn with Lenna: "massively long persistent stutter in game", ~65 ms each second,
    each a spot of hers): her spot redraws his list at most every 10 s, the last one when the time is up; at once when she
    comes within the meeting yards."""

    def spot(self, x, moving=True):
        self.p.me.fire('CHAT_MSG_ADDON', 'FSQ1', 'P\t1429\t%.2f\t60.00\t%s' % (x, '1' if moving else '0'), 'PARTY',
                       'Lenna Marvel')

    def test_her_spot_while_she_moves_redraws_his_list_at_most_every_ten_seconds(self):
        me = self.p.me
        self.assertEqual(me.ev("NS.ask('Director', 'mode')"), 'Party')
        me.run("fake.units.party1.pos = {map = 1429, x = 0.10, y = 0.60}")             # far off: no meeting
        me.run("NS.__steps = 0; local pub = NS.bus.publish; NS.bus.publish = function(e, ...) "
               "if e == 'Party.steps' or e == 'Party.redraw' then NS.__steps = NS.__steps + 1 end return pub(e, ...) end")  # OTHER-11aj
        for i in range(20):
            me.run("fake.units.party1.pos = {map = 1429, x = %.3f, y = 0.60}" % (0.10 + i * 0.001))
            self.spot(10 + i * 0.1)
            me.advance(1)
            me.frame(1)
        moving = me.ev('NS.__steps')
        self.assertLessEqual(moving, 3)                                                # was 20: one a spot
        self.spot(12.1, moving=False)                                                  # she stops
        me.advance(11)
        me.frame(1)
        after = me.ev('NS.__steps')
        self.assertGreaterEqual(after, moving + 1)                                     # her last spot drawn
        self.assertLessEqual(after, moving + 2)
        self.assertEqual(me.pyev('NS.errors') or [], [])

    def test_her_coming_within_the_meeting_yards_redraws_at_once(self):
        me = self.p.me
        me.run("fake.units.party1.pos = {map = 1429, x = 0.10, y = 0.60}")
        self.spot(10)
        me.advance(1)
        me.run("NS.__steps = 0; local pub = NS.bus.publish; NS.bus.publish = function(e, ...) "
               "if e == 'Party.steps' or e == 'Party.redraw' then NS.__steps = NS.__steps + 1 end return pub(e, ...) end")  # OTHER-11aj
        here = me.pyev("NS.ask('Travel', 'here')")
        me.run("fake.units.party1.pos = {map = 1429, x = %.4f, y = %.4f}" % (here['x'] / 100, here['y'] / 100))
        self.spot(here['x'])
        me.frame(1)
        self.assertGreaterEqual(me.ev('NS.__steps'), 1)



class MyStepsStutterTests(Base):
    """OTHER-11ai (12-08, Thumpwell leading Lenna in Stonetalon, "MAJOR STutter issues man i thought we fixed these": 60-105 ms
    on every 25 yd step of his, the To do, the Companion and the HUD's marks all drawn again, as the party line's yards
    were new each step): his own steps leave the line's yards as last drawn for up to 10 s (as her spots, OTHER-11z) and
    tell no party steps changed; past that, the next step draws the new yards."""

    def party_line(self):
        return [w for w in words(self.p.me) if w.startswith('Party with')][0]

    def test_his_steps_away_from_her_draw_the_list_again_at_most_every_ten_seconds(self):
        me = self.p.me
        self.assertEqual(me.ev("NS.ask('Director', 'mode')"), 'Party')
        me.run("fake.units.party1.pos = {map = 1429, x = 0.10, y = 0.60}")
        me.fire('CHAT_MSG_ADDON', 'FSQ1', 'P	1429	10.00	60.00	0', 'PARTY', 'Lenna Marvel')
        me.advance(11)
        me.frame(2)
        line0 = self.party_line()
        self.assertIn(' yd', line0)
        me.fire('PLAYER_STARTED_MOVING')
        me.run("NS.__said = {}; local pub = NS.bus.publish; NS.bus.publish = function(e, ...) "
               "NS.__said[e] = (NS.__said[e] or 0) + 1; return pub(e, ...) end")
        for i in range(20):                                                  # ~30 yd a second, away from her
            me.run("fake.pos.x = fake.pos.x + 0.009")
            me.advance(1)
            me.frame(1)
        said = me.pyev('NS.__said') or {}
        self.assertGreaterEqual(said.get('Travel.changed', 0), 12)
        self.assertEqual(said.get('Party.steps', 0), 0)                         # was one each step
        self.assertGreaterEqual(said.get('Director.list', 0), 1)                # the new yards, within 10 s
        self.assertLessEqual(said.get('Director.list', 0), 3)                   # was 20, one each step: the yards
        self.assertNotEqual(self.party_line(), line0)
        self.assertEqual(me.pyev('NS.errors') or [], [])


class DungeonStutterTests(Base):
    """OTHER-11ac (12-05, Brightwell and Lenna in Hall of Thanes, Party mode: "its so bad right now", 145-160 ms every
    few seconds, each his To do's party rows, ~625 KB): her record copied once a word of hers, the journey's steps made
    again only when they change, a walk over the steps reading his log once, the quest data's word read once."""

    def count(self, s):
        s.run("NS.__asks = {}; if not NS.__askWrapped then NS.__askWrapped = true; local a = NS.ask; "
              "NS.ask = function(m, k, ...) local key = tostring(m) .. ':' .. tostring(k); "
              "NS.__asks[key] = (NS.__asks[key] or 0) + 1; return a(m, k, ...) end end")

    def test_her_record_is_copied_once_a_word_of_hers(self):
        me, her = self.p.me, self.p.her
        self.assertTrue(me.ev("rawequal(NS.ask('Party link', 'partner'), NS.ask('Party link', 'partner'))"))
        me.run("NS.__p1 = NS.ask('Party link', 'partner')")
        her.run('fake.me.level = 4')
        her.fire('ZONE_CHANGED_NEW_AREA')                                              # her hello
        self.p.relay()
        self.assertFalse(me.ev("rawequal(NS.__p1, NS.ask('Party link', 'partner'))"))
        self.assertEqual(me.ev("NS.ask('Party link', 'partner').level"), 4)
        self.assertEqual(me.pyev('NS.errors') or [], [])

    def test_the_journey_stands_while_its_steps_stay_the_same(self):
        me = self.p.me
        me.run("NS.__j1 = NS.ask('Party', 'journey')")
        n = me.ev('#NS.__j1.steps')
        self.assertGreater(n, 0)
        me.run("NS.bus.publish('Quests.logChanged')")                                  # a kill, the same log
        me.frame(3)
        self.assertTrue(me.ev("rawequal(NS.__j1, NS.ask('Party', 'journey'))"))
        # a new journey: made again
        me.run("local j = NS.journeys['%s']; local v = {}; for k, x in pairs(j.visits[1]) do v[k] = x end; "
               "v.steps = {j.visits[1].steps[1], j.visits[1].steps[2], j.visits[1].steps[3]}; "
               "NS.journeys['%s'] = {stamp = 12, made = 1, from = j.from, to = j.to, visits = {v}}" % (ME, ME))
        me.run("NS.bus.publish('Quests.logChanged')")
        me.frame(3)
        self.assertFalse(me.ev("rawequal(NS.__j1, NS.ask('Party', 'journey'))"))
        self.assertEqual(me.ev("NS.ask('Party', 'journey').stamp"), 12)
        self.assertLess(me.ev("#NS.ask('Party', 'journey').steps"), n + 1)
        self.assertEqual(me.pyev('NS.errors') or [], [])

    def test_a_walk_over_the_steps_reads_his_log_once(self):
        me = self.p.me
        me.run("for m in NS.each() do if m.name == 'Party' then PM = m end end; NS.__j = PM.journey()")
        self.count(me)
        me.run("NS.__next = PM.next(NS.__j, 200)")
        asks = me.pyev('NS.__asks') or {}
        self.assertGreater(me.ev('#NS.__next'), 0)
        self.assertEqual(asks.get('Quests:inLog', 0) + asks.get('Quests:done', 0), 0, asks)
        self.assertEqual(asks.get('Quests:log', 0), 1, asks)

    def test_the_quest_datas_word_on_a_held_step_is_read_once(self):
        me = self.p.me
        self.count(me)
        me.pyev("NS.ask('Quests', 'stepHold', 'pick', 4321, 197)")                    # a quest never asked of
        me.pyev("NS.ask('Quests', 'stepHold', 'pick', 4321, 197)")
        asks = me.pyev('NS.__asks') or {}
        self.assertEqual(asks.get('Quest data:gone', 0), 1, asks)


class TravelStepTests(Base):
    # 11-29: a travel leg in the leader's own journey stopped Party ("attempt to concatenate field '?'")
    me_setup = AT_MCBRIDE + '; ' + LOG_783 + '; ' + JOURNEY.replace(
        "steps = {\n    {kind = 'turn', q = 783,",
        "steps = {\n    {kind = 'travel', how = 'flight', to = 'Westfall', toMap = 1436, dest = 'Sentinel Hill, Westfall', "
        "who = 'Dungar Longdrink', npc = 352, map = 1453, x = 66.3, y = 62.1, t = 0},\n    {kind = 'turn', q = 783,", 1)

    def test_a_travel_leg_is_worded_and_party_keeps_running(self):
        self.assertEqual(self.p.me.ev("NS.state('Party')"), 'ready')
        self.assertIn('Fly to Sentinel Hill, Westfall · Dungar Longdrink', words(self.p.me))
        self.assertEqual(self.p.her.ev("NS.state('Party')"), 'ready')


JOURNEY2_FLY = JOURNEY2.replace(
    "  {map = 1429, zone = 'Elwynn Forest', steps = {",
    "  {map = 1436, zone = 'Westfall', steps = {\n"
    "    {kind = 'travel', how = 'flight', title = 'Travel to Westfall', to = 'Westfall', toMap = 1436, "
    "node = 'Stormwind, Elwynn', dest = 'Sentinel Hill, Westfall', who = 'Dungar Longdrink', npc = 352, map = 1453, "
    "x = 66.3, y = 62.1, t = 0, secs = 200},\n"
    "    {kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1436, x = 50, y = 50, ['for'] = 'both'},\n"
    "  }},\n"
    "  {map = 1429, zone = 'Elwynn Forest', steps = {", 1)


class PartyTravelTests(Base):
    """JOURNEY-13g (12-13: "when she got to ironforge there was no "fly to wetlands" ... get us in sync"): the plan's
    travel leg is told to her copy too, ahead of the step it leads to, and each copy flies it from where it stands."""
    at_dungar = 'fake.pos = {map = 1453, x = 0.663, y = 0.621}'
    me_setup = at_dungar + '; ' + LOG_783 + '; ' + JOURNEY + JOURNEY2_FLY
    her_setup = at_dungar + '; fake.completed = {783}'

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def test_her_copy_has_the_flight_too(self):
        for s in (self.p.me, self.p.her):
            steps = [r['words'] for r in rows(s) if r['key'].startswith('step')]
            self.assertTrue(steps, words(s))
            self.assertEqual(steps[0], 'Fly to Sentinel Hill, Westfall · Dungar Longdrink', steps)
            self.assertEqual(s.pyev('NS.errors') or [], [])
        self.assertEqual(self.p.her.pyev("NS.ask('Party', 'debug').journey.source"), 'link')


HEARTH2 = """
NS.journeys2 = {['%s'] = {stamp = 31, made = 1, low = '%s', high = '%s', pair = {'%s', '%s'},
  from = {level = 2, xp = 100, high = {level = 3, xp = 0}}, to = 4, visits = {
  {map = 1436, zone = 'Westfall', lvlIn = 2, lvlOut = 4, mins = 50, steps = {
    {kind = 'travel', title = 'Travel to Westfall', to = 'Westfall', toMap = 1436, map = 1429, x = 40, y = 60, t = 0, secs = 200},
    {kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, map = 1436, x = 56.6, y = 47.1, ['for'] = 'low'},
  }},
}}}
""" % (PAIR, ME, HER, ME, HER)


class PartyHearthTests(Base):
    """JOURNEY-13c, JOURNEY-35 (12-02, Darkshire, together: "my hearth is in iron forge why is it having me fly there"):
    Party's travel leg goes as Leveling's: a ready Hearthstone bound nearer makes it "Travel to <zone>"; the Journey's
    where is the zone ahead."""
    me_setup = (LOG_783 + '; ' + JOURNEY + HEARTH2
                + "; fake.bind = 'Sentinel Hill'; fake.bags[0] = {size = 16, items = {[3] = {id = 6948, count = 1}}}")
    her_setup = 'fake.completed = {783}'                                 # both in Elwynn's field, at the leg's start

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=3)
        self.settle()

    def steps(self):
        return [r for r in rows(self.p.me) if r['key'].startswith('step')]

    def bind(self):
        self.p.me.run("for m in NS.each() do if m.name == 'Travel' then m:charSaved().bind = "
                      "{name = 'Sentinel Hill', place = {map = 1436, x = 52.5, y = 53.5}} end end")
        self.p.me.fire('ZONE_CHANGED')
        self.p.me.advance(2)
        self.settle()

    def test_the_leg_stands_until_the_hearthstone_is_bound_nearer(self):
        first = self.steps()[0]
        self.assertEqual((first['words'], first['place']['map']), ('Travel to Westfall', 1429))     # the plan's own leg
        self.assertEqual(self.p.me.pyev("NS.ask('Party', 'where')")['head'], 'to Westfall · levels 2-4')
        q = self.p.me.pyev("NS.ask('Party', 'hudQuest')")                             # UI-56e: the HUD's too
        self.assertEqual((q['line1'], q['spots'][0]['map']), ('Travel to Westfall', 1429))
        self.bind()
        top = self.steps()[0]
        self.assertEqual(top['words'], 'Travel to Westfall')
        self.assertEqual(top['place']['map'], 1436)
        self.assertIn('JOURNEY-13c', top['why'])
        q = self.p.me.pyev("NS.ask('Party', 'hudQuest')")
        self.assertEqual((q['line1'], q['spots'][0]['map']), ('Travel to Westfall', 1436))

    def test_on_its_cooldown_the_leg_stands(self):
        self.p.me.run('fake.itemCooldowns[6948] = {GetTime() - 10, 3600}')
        self.bind()
        top = self.steps()[0]
        self.assertEqual((top['words'], top['place']['map']), ('Travel to Westfall', 1429))


class InterimJourneyTests(Base):
    def test_the_leaders_own_journey_leads_without_what_she_cannot_take(self):
        me = words(self.p.me)
        line = [r['words'] for r in rows(self.p.me) if r['key'] == 'line'][0]
        self.assertTrue(line.startswith('Party with Lenna Marvel (3)'), line)
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', me)
        self.assertNotIn('Turn in A Threat Within · Marshal McBride', [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')])
        self.assertIn('Turn in A Threat Within · Marshal McBride', me)          # his own hand-in, beside her
        self.assertTrue(self.p.me.ev("NS.ask('Party', 'debug').journey.interim"))
        # the chain's next step stays: Echo Ridge opens once the journey has turned in Kobold Camp Cleanup
        self.assertEqual(self.p.me.ev("NS.ask('Party', 'debug').journey.steps"), 4)

    def test_her_copy_gets_the_steps_over_the_link_and_follows_them(self):
        her = words(self.p.her)
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', her)
        self.assertEqual(self.p.her.ev("NS.ask('Party', 'debug').journey.source"), 'link')
        self.assertTrue(self.p.her.ev("NS.ask('Party', 'wantsQuest', 7)"))
        self.p.her.run('fake.offered = 7')
        self.p.her.fire('QUEST_DETAIL')
        self.assertEqual(tuple(self.p.her.pyev('fake.acts')[-1]), ('accept', 7))

    def test_only_the_leader_asks_the_app_for_the_journey_for_two(self):
        open_me = self.p.me.pyev("NS.ask('Desktop link', 'debug').open") or []
        open_her = self.p.her.pyev("NS.ask('Desktop link', 'debug').open") or []
        self.assertEqual([o for o in open_me if 'journey2' in o], [ME + '#1 journey2 tries 0'])
        self.assertEqual([o for o in open_her if 'journey2' in o], [])
        self.assertIn('Sync 1 of 2: reload so the app can plan the journey for you and Lenna (no journey for you two yet)',
                      words(self.p.me))
        self.p.me.frame(5)
        self.assertEqual(len([o for o in self.p.me.pyev("NS.ask('Desktop link', 'debug').open") if 'journey2' in o]), 1)


# UI-67b: a background objective of a quest in his log, later in the journey for two
LOG_WAY = ("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
           "{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {{text = 'Kobold Vermin slain: 3/10', "
           "type = 'monster', numRequired = 10, numFulfilled = 3, finished = false}}}}")
JOURNEY2_WAY = JOURNEY2.replace(
    "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, ['for'] = 'both'},",
    "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, ['for'] = 'both', bg = true},")


# JOURNEY-17f (12-03): Forever's Crate Return for her in the plan for two, as the app planned it on 12-03 (Marcy Baker's
# spot moved to McBride's for the test)
JOURNEY2_CRATE = JOURNEY2.replace(
    "{kind = 'turn', q = 783, title = 'A Threat Within',",
    "{kind = 'pick', q = 93862, title = 'Crate Return', who = 'Marcy Baker', npc = 256390, map = 1429, x = 48.92, y = 41.61, ['for'] = 'high'},"
    "{kind = 'turn', q = 93862, title = 'Crate Return', who = 'Marcy Baker', npc = 256390, map = 1429, x = 48.92, y = 41.61, ['for'] = 'high'},"
    "{kind = 'turn', q = 783, title = 'A Threat Within',")


# JOURNEY-19e, QUEST-22h (12-03, Duskwood): Ira's Dagger, a quest the Lost Stalker's drop starts (QUEST-36), first in the
# plan for two (its spot moved to McBride's for the test)
JOURNEY2_IRA = JOURNEY2.replace(
    "from = {level = 2, xp = 100, high = {level = 5, xp = 0}}, to = 4",
    "from = {level = 20, xp = 100, high = {level = 22, xp = 0}}, to = 22").replace(
    "{kind = 'turn', q = 783, title = 'A Threat Within',",
    "{kind = 'pick', q = 96137, title = \"Ira's Dagger\", what = \"Ira's Dagger\", startItem = 281143, mobName = 'Lost Stalker', "
    "map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},"
    "{kind = 'turn', q = 783, title = 'A Threat Within',")


# JOURNEY-34: a quest of hers he cannot take, in the plan for two ('high'): his to help with, hers to do
JOURNEY2_HIGH = JOURNEY2.replace(
    "{kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},",
    "{kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},"
    "{kind = 'turn', q = 18, title = 'Brotherhood of Thieves', who = 'Deputy Willem', npc = 823, map = 1429, x = 48.17, y = 42.94, ['for'] = 'high'},")


class PairHighTests(Base):
    me_setup = Base.me_setup + JOURNEY2_HIGH
    her_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = {{id = 18, title = 'Brotherhood of Thieves', " \
                             "level = 4, complete = true, objs = {}}}"

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def test_her_quest_is_his_to_help_with_and_hers_to_do(self):                    # JOURNEY-34 (12-02)
        # "why are you having us leave when lenna is igh enough to do these quests here, and now"
        mine = {r['words']: r for r in rows(self.p.me) if r['key'].startswith('step')}
        self.assertIn('Help Lenna: Turn in Brotherhood of Thieves · Deputy Willem', mine)
        self.assertIn("Lenna's quest: you help", mine['Help Lenna: Turn in Brotherhood of Thieves · Deputy Willem']['why'])
        hers = [r['words'] for r in rows(self.p.her) if r['key'].startswith('step')]
        self.assertIn('Turn in Brotherhood of Thieves · Deputy Willem', hers)
        # JOURNEY-34c ("its stuck on having me help lenna turn a quest in but she's already turned it in"): gone from her
        # log, the help row goes, whatever her finished list says
        self.p.her.run('fake.questLog = {}')
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        self.p.me.advance(1)
        self.settle()
        self.assertNotIn('Help Lenna: Turn in Brotherhood of Thieves · Deputy Willem',
                         [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')])
        self.p.her.run("fake.questLog = {{id = 18, title = 'Brotherhood of Thieves', level = 4, complete = true, objs = {}}}")
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        # QUEST-15e ("you have her pick them up and then immediately get the todo for her to abandom them"): kept
        self.assertTrue(self.p.her.ev("NS.ask('Party', 'wantsQuest', 18)"))
        self.assertFalse(self.p.me.ev("NS.ask('Party', 'wantsQuest', 18)"))


# JOURNEY-34d: her objective done while her quest is still open (another objective left)
JOURNEY2_HERS = JOURNEY2.replace(
    "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, ['for'] = 'both'},",
    "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, ['for'] = 'high', oi = 1},")
HER_HALF = ("fake.completed = {783}; fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, complete = false, objs = {"
            "{text = 'Kobold Vermin slain: %d/10', type = 'monster', numRequired = 10, numFulfilled = %d, finished = %s}, "
            "{text = 'Kobold Tunneler slain: 0/4', type = 'monster', numRequired = 4, numFulfilled = 0, finished = false}}}}")


class PairObjectiveTests(Base):
    me_setup = Base.me_setup + JOURNEY2_HERS
    her_setup = AT_MCBRIDE + '; ' + HER_HALF % (3, 3, 'false')

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def test_her_objective_done_ends_his_help_though_her_quest_is_open(self):         # JOURNEY-34d (12-02)
        # "i was killing these skeletal fiends for lenna and her computer never alerted me on my computer that was all done"
        # JOURNEY-34e ("we have no way of knowing how many we have killed and how many we have left"): her count
        self.assertIn('Help Lenna: Kobold Vermin 3/10 · Kobold Camp Cleanup', [r['words'] for r in rows(self.p.me)])
        help_row = 'Help Lenna: Kobold Vermin'
        self.p.her.run(HER_HALF % (10, 10, 'true'))
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        self.p.me.advance(1)
        self.settle()
        self.assertFalse([w for w in (r['words'] for r in rows(self.p.me)) if w.startswith(help_row)])

    def test_the_leading_objective_sweeps_its_spawns(self):                             # QUEST-20d (12-07)
        # "you keep telling me to go to an area where there are little to no spiders": Party's arrow was the plan's one spot
        me = self.p.me
        me.run("fake.completed = {783}; fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {"
               "{text = 'Kobold Vermin slain: 0/10', type = 'monster', numRequired = 10, numFulfilled = 0, finished = false}}}}")
        me.fire('QUEST_TURNED_IN', 783, 80, 10)
        me.fire('QUEST_LOG_UPDATE')
        self.settle()
        self.settle()
        steps = [r for r in rows(me) if r['id'].startswith('Party:step')]
        top = steps[0]
        self.assertTrue(top['words'].startswith('Help Lenna: Kobold Vermin'), [r['words'] for r in steps])
        spots = self.p.me.pyev("(function() for _, o in ipairs(NS.ask('Quest data', 'objectives', 7) or {}) do "
                               "if o.name == 'Kobold Vermin' then return o.spots end end end)()") or []
        here = {(round(s['x'], 1), round(s['y'], 1)) for s in spots if s['map'] == 1429}
        self.assertIn((round(top['place']['x'], 1), round(top['place']['y'], 1)), here)
        self.assertNotEqual((top['place']['x'], top['place']['y']), (50, 36.8))
        self.assertEqual(self.p.me.pyev('NS.errors'), [])


class PairWayTests(Base):
    me_setup = AT_MCBRIDE + '; ' + LOG_WAY + '; ' + JOURNEY + JOURNEY2_WAY
    her_setup = AT_MCBRIDE + '; fake.completed = {783}'

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def test_what_to_kill_on_the_way_is_its_own_section(self):                       # UI-67b (12-02)
        way = [r for r in rows(self.p.me) if r.get('section') == 'way']
        # UI-67c (12-05: "just put like the name of what to kill and the number of what me and lenna have killed")
        self.assertEqual([r['words'] for r in way], ['Kobold Vermin 3/10'])
        self.assertIn('Kill Kobold Vermin 3/10 · Kobold Camp Cleanup', way[0]['why'])
        self.assertTrue(way[0]['wait'])
        self.assertNotEqual(rows(self.p.me)[0].get('section'), 'way')

    def test_another_maps_background_objective_is_not_on_your_way(self):
        # UI-67e (12-07, Party in Loch Modan: "'on your way' says stuff in westfall?"): its step is on Elwynn's map
        me = self.p.me
        me.run("fake.pos = {map = 1453, x = 0.6929, y = 0.7023}")                # Stormwind City: another map
        me.fire('ZONE_CHANGED_NEW_AREA')
        self.settle()
        self.settle()
        self.assertEqual([r['words'] for r in rows(me) if r.get('section') == 'way'], [])
        me.run(AT_MCBRIDE)                                                       # back on its map: on his way again
        me.fire('ZONE_CHANGED_NEW_AREA')
        self.settle()
        self.settle()
        self.assertEqual([r['words'] for r in rows(me) if r.get('section') == 'way'], ['Kobold Vermin 3/10'])
        self.assertEqual(me.pyev('NS.errors') or [], [])


# UI-67d (12-05, the Maclures' field with Lenna: "we are picking up these flowers and need 18, it doesn't show this quest
# anywhere in our tracker?"): An Enticing Offer's Duskweed Petal step after the four shown
LOG_NEAR = ("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
            "{id = 99130, title = 'An Enticing Offer', level = 7, objs = {{type = 'item', text = 'Vial of Animal Blood: 4/6', "
            "numRequired = 6, numFulfilled = 4, finished = false}, {type = 'item', text = 'Duskweed Petal: 12/18', "
            "numRequired = 18, numFulfilled = 12, finished = false}}}}")
JOURNEY2_NEAR = JOURNEY2.replace(
    "  }},\n}}}",
    "    {kind = 'obj', q = 99130, title = 'An Enticing Offer', what = 'Duskweed Petal', okind = 'item', oi = 2, map = 1429, "
    "x = 41.6, y = 86.5, ['for'] = 'both'},\n  }},\n}}}")


class PairNearTests(Base):
    me_setup = 'fake.pos = {map = 1429, x = 0.418, y = 0.866}; ' + LOG_NEAR + '; ' + JOURNEY + JOURNEY2_NEAR
    her_setup = AT_MCBRIDE + '; fake.completed = {783}'

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=9, her_level=9)
        self.settle()

    def test_an_objective_further_on_whose_spawns_are_here_is_on_your_way(self):
        self.assertIn('Duskweed Petal', JOURNEY2_NEAR)
        way = [r for r in rows(self.p.me) if r.get('section') == 'way']
        self.assertEqual([r['words'] for r in way], ['Overgrown Duskweed 12/18'], words(self.p.me))
        self.assertIn('Loot Duskweed Petal 12/18 from Overgrown Duskweed', way[0]['why'])
        self.assertTrue(way[0]['wait'])
        me = self.p.me
        me.run(AT_MCBRIDE)                                                             # he walks off
        me.fire('PLAYER_STARTED_MOVING')
        me.advance(3)
        me.fire('PLAYER_STOPPED_MOVING')
        me.advance(3)
        me.frame(3)
        self.assertEqual([r for r in rows(me) if r.get('section') == 'way'], [])
        self.assertEqual(me.pyev('NS.errors') or [], [])


class FavorQuestTests(Base):
    """JOURNEY-17f (12-03, Lenna in Party mode: "not sure why you are having her pick up crate return? she doesn't have
    one either")."""

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=Base.me_setup + JOURNEY2_CRATE,
                      her_setup=AT_MCBRIDE + '; fake.completed = {783}', me_level=2, her_level=5)
        self.settle()

    def test_a_merchants_favor_turn_in_is_never_a_party_step(self):
        for s in (self.p.me, self.p.her):
            steps = [r['words'] for r in rows(s) if r['key'].startswith('step')]
            self.assertTrue(steps)
            self.assertFalse([w for w in steps if 'Crate Return' in w], steps)
        mine = [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')]
        self.assertEqual(mine[0], 'Turn in A Threat Within · Marshal McBride')
        hers = [r['words'] for r in rows(self.p.her) if r['key'].startswith('step')]
        self.assertEqual(hers[0], 'Help Corwin: Turn in A Threat Within · Marshal McBride')


class LootPickupTests(Base):
    """JOURNEY-19e and QUEST-22h (12-03, Duskwood: "ira's dagger person was not here but the option when i right click in
    party mode is 'not here' is gone. and when i clicked 'later' the hud is still showing loot ira's dagger")."""

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=AT_MCBRIDE + '; fake.completed = {783}; ' + JOURNEY + JOURNEY2_IRA,
                      her_setup=AT_MCBRIDE + '; fake.completed = {783}', me_level=20, her_level=22)
        self.settle()

    def steps(self, s):
        return [r['words'] for r in rows(s) if r['key'].startswith('step')]

    def test_later_moves_the_hud_with_the_to_do(self):                                # JOURNEY-19e
        me = self.p.me
        self.assertEqual(me.pyev("NS.ask('Party', 'hudQuest')")['line1'], "Loot Ira's Dagger")
        me.run("NS.bus.publish('Companion.rowMenuPick', 'Director', 'Party', 'step1', 'later')")
        me.advance(1)
        self.settle()
        lead = me.pyev("NS.ask('Director', 'leading')")
        self.assertEqual(lead['key'], 'step3')                                      # A Threat Within: both done
        self.assertEqual(me.pyev("NS.ask('Party', 'hudQuest')")['line1'], 'Pick up Kobold Camp Cleanup')
        self.assertEqual(tuple(me.pyev("NS.ask('Party', 'current')")), (7, 'pick'))

    def test_a_drop_started_pickup_has_not_here(self):                                # QUEST-22h
        me = self.p.me
        menu = me.pyev("NS.ask('Quests', 'rowMenu', {owner = 'Party', key = 'step1'})")
        self.assertEqual(menu['title'], ["Ira's Dagger", 'Lost Stalker'])
        self.assertEqual([i['words'] for i in menu['items']], ['Not here'])           # no "Here, but no such quest"
        me.run("NS.bus.publish('Companion.rowMenuPick', 'Quests', 'Party', 'step1', 'notHere')")
        me.advance(1)
        self.settle()
        self.assertTrue(me.ev("NS.ask('Quests', 'notHere', 272260)"))
        self.assertFalse([w for w in self.steps(me) if "Ira's Dagger" in w and w.startswith('Loot')], self.steps(me))
        self.assertTrue(any('Lost Stalker is left out' in c for c in me.pyev('fake.chat') or []))


# QUEST-30b (12-04, From the Ashes: "had us meet at captain stoutfist with no one having anything to turn in"): the quest
# data carries no objectives for it, so the app put its turn-in for both right after the pickup
JOURNEY2_NO_OBJS = JOURNEY2.replace(
    "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, ['for'] = 'both'},",
    "").replace(
    "{kind = 'turn', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},",
    "{kind = 'turn', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, ['for'] = 'both'},"
    "{kind = 'pick', q = 15, title = 'Investigate Echo Ridge', who = 'Deputy Willem', npc = 823, map = 1429, x = 48.17, y = 42.94, ['for'] = 'both'},")
OPEN_7 = ("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, complete = %s, objs = {"
          "{text = 'Kobold Vermin slain: %d/10', type = 'monster', numRequired = 10, numFulfilled = %d, finished = %s}}}}")


class PairUnfinishedTurnInTests(Base):
    me_setup = AT_MCBRIDE + '; fake.completed = {783}; ' + OPEN_7 % ('false', 2, 2, 'false') + '; ' + JOURNEY + JOURNEY2_NO_OBJS
    her_setup = AT_MCBRIDE + '; fake.completed = {783}; ' + OPEN_7 % ('false', 4, 4, 'false')

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def steps(self, s):
        return [r['words'] for r in rows(s) if r['key'].startswith('step')]

    def finish(self, s):
        s.run(OPEN_7 % ('true', 10, 10, 'true'))
        s.fire('QUEST_LOG_UPDATE')
        s.advance(2)
        self.settle()

    def test_a_turn_in_neither_can_make_is_passed_over_by_both(self):              # QUEST-30b (12-04)
        # QUEST-30c, 21g (12-13, From the Ashes again: "is this a drop from a mob i'm supposed to get?"): its objectives
        # lead where the plan has none, and Investigate Echo Ridge, which needs it turned in, waits (was: it led)
        for s, count in ((self.p.me, 'Kobold Vermin slain 2/10'), (self.p.her, 'Kobold Vermin slain 4/10')):
            mine = self.steps(s)
            self.assertFalse([w for w in mine if 'Turn in Kobold Camp Cleanup' in w], mine)
            self.assertFalse([w for w in mine if 'Investigate Echo Ridge' in w], mine)
            self.assertTrue(mine[0].startswith(count) and mine[0].endswith('Kobold Camp Cleanup'), mine)
            self.assertEqual(tuple(s.pyev("NS.ask('Party', 'current')")), (7, 'obj'))     # the HUD and the meeting's step
        self.finish(self.p.me)                                                     # his done, hers still open: still over
        self.p.me.advance(1)
        self.settle()
        self.assertFalse([w for w in self.steps(self.p.me) if 'Turn in Kobold Camp Cleanup' in w])
        self.finish(self.p.her)                                                    # both done: the turn-in leads
        self.p.me.advance(1)
        self.settle()
        for s in (self.p.me, self.p.her):
            self.assertEqual(self.steps(s)[0], 'Turn in Kobold Camp Cleanup · Marshal McBride')
            self.assertEqual(s.pyev('NS.errors') or [], [])


class PairJourneyTests(Base):
    me_setup = Base.me_setup + JOURNEY2
    her_setup = AT_MCBRIDE + '; fake.completed = {783}'

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def test_his_steps_are_his_and_she_helps_on_the_ones_only_he_can_take(self):
        self.assertFalse(self.p.me.ev("NS.ask('Party', 'debug').journey.interim"))
        mine = [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')]
        self.assertEqual(mine[:2], ['Turn in A Threat Within · Marshal McBride', 'Pick up Kobold Camp Cleanup · Marshal McBride'])
        hers = [r for r in rows(self.p.her) if r['key'].startswith('step')]
        self.assertEqual(hers[0]['words'], 'Help Corwin: Turn in A Threat Within · Marshal McBride')
        self.assertIn("Corwin's quest: you help", hers[0]['why'])
        self.assertEqual(hers[1]['words'], 'Pick up Kobold Camp Cleanup · Marshal McBride')
        # nothing more is asked of the app: the journey for two is here
        self.assertEqual([o for o in self.p.me.pyev("NS.ask('Desktop link', 'debug').open") or [] if 'journey2' in o], [])

    def test_a_level_inside_the_plan_asks_nothing_its_last_level_asks(self):      # JOURNEY-10d (12-02)
        # his pick for his own plan (JOURNEY-10a): "so do we really need to sync after every level then if we have the
        # whole plan?" - only when needed
        def asks():
            return [o for o in self.p.me.pyev("NS.ask('Desktop link', 'debug').open") or [] if 'journey2' in o]
        self.p.me.run('fake.me.level = 3')
        self.p.me.fire('PLAYER_LEVEL_UP', 3)
        self.p.me.advance(2)
        self.settle()
        self.assertEqual(asks(), [])                                              # inside the plan (to 4)
        self.p.me.run('fake.me.level = 4')
        self.p.me.fire('PLAYER_LEVEL_UP', 4)
        self.p.me.advance(2)
        self.settle()
        self.assertEqual(len(asks()), 1)                                          # its last level

    def test_a_new_path_for_two_is_asked_by_hand_on_the_leading_copy(self):       # JOURNEY-10d (12-02)
        self.p.me.run("NS.ask('Party', 'newPath')")
        self.p.me.frame(2)
        opened = [o for o in self.p.me.pyev("NS.ask('Desktop link', 'debug').open") or [] if 'journey2' in o]
        self.assertEqual(len(opened), 1)
        self.p.her.run("NS.ask('Party', 'newPath')")
        self.p.her.frame(2)
        self.assertEqual([o for o in self.p.her.pyev("NS.ask('Desktop link', 'debug').open") or [] if 'journey2' in o], [])
        self.assertTrue(any('Only the leading copy asks the app' in c for c in self.p.her.pyev('fake.chat') or []))

    def test_a_giver_marked_not_here_is_passed_over_and_asks_nothing(self):       # QUEST-22f (12-02)
        self.p.me.run("for m in NS.each() do if m.name == 'Quests' then m.markNotHere(197) end end")
        self.p.me.advance(1)
        self.settle()
        mine = [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')]
        self.assertFalse([w for w in mine if 'Marshal McBride' in w], mine)        # his pickup and turn-in there wait
        self.assertEqual([o for o in self.p.me.pyev("NS.ask('Desktop link', 'debug').open") or [] if 'journey2' in o], [])

    def test_a_pickup_for_both_waits_for_both_so_the_two_copies_stand_on_one_step(self):   # JOURNEY-34b (12-02)
        # "neither of our companion are n sync, she's on a completely different todo than i am"
        self.p.me.run("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
                      "{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}}")
        self.p.me.fire('QUEST_LOG_UPDATE')
        self.p.me.advance(2)
        self.settle()
        mine = [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')]
        self.assertIn('Help Lenna: Pick up Kobold Camp Cleanup · Marshal McBride', mine)    # his done, hers not yet
        hers = [r['words'] for r in rows(self.p.her) if r['key'].startswith('step')]
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', hers)
        self.p.her.run("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}}")
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        self.p.me.advance(1)
        self.settle()
        mine = [r['words'] for r in rows(self.p.me) if r['key'].startswith('step')]
        self.assertFalse([w for w in mine if 'Pick up Kobold Camp Cleanup' in w])            # both have it: done

    def test_a_party_step_row_says_its_quest_for_the_menus(self):                    # JOURNEY-15a (12-02)
        rows_ = [r for r in rows(self.p.me) if r['key'].startswith('step')]
        q = self.p.me.pyev("NS.ask('Party', 'questOf', '%s')" % rows_[0]['key'])
        self.assertEqual((q['quest'], q['kind']), (783, 'turn'))
        menu = self.p.me.pyev("NS.ask('Director', 'rowMenu', (function() for _, r in ipairs((NS.ask('Director', 'list'))) "
                              "do if r.id == 'Party:%s' then return r end end end)())" % rows_[0]['key']) or {}
        self.assertIn('Later', [i['words'] for i in menu.get('items', [])])

    def test_the_hud_follows_the_party_step(self):                                     # JOURNEY-19c (12-02)
        # "the hud is pointing completely in the opposite direction too": it showed his own leveling plan's step
        q = self.p.me.pyev("NS.ask('Party', 'hudQuest')")
        self.assertEqual(q['line1'], 'Turn in A Threat Within')
        self.assertEqual(tuple(self.p.me.pyev("NS.ask('Party', 'current')")), (783, 'turn'))

    def test_a_ready_turn_in_on_the_way_goes_before_the_step_it_fits_ahead_of(self):   # QUEST-32d (12-03)
        # "3. yes" to "show your ready turn-ins along the way, the ones near where the plan takes you two"
        me = self.p.me
        me.run("fake.pos = {map = 1429, x = 0.55, y = 0.30}")                        # out of Willem's 300 yd
        me.run("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
               "{id = 18, title = 'Brotherhood of Thieves', level = 4, complete = true, objs = {}}, "
               "{id = 36, title = 'Westfall Stew', level = 7, complete = true, objs = {}}}")
        me.fire('QUEST_LOG_UPDATE')
        me.fire('ZONE_CHANGED')
        me.advance(12)
        self.settle()
        keys = [r['key'] for r in rows(me)]
        self.assertEqual(keys[keys.index('along18') - 1:keys.index('along18') + 2], ['step2', 'along18', 'step3'])
        row = [r for r in rows(me) if r['key'] == 'along18'][0]
        self.assertEqual(row['words'], 'Turn in Brotherhood of Thieves · Deputy Willem')
        self.assertIn('QUEST-32d', row['why'])
        self.assertNotIn('along36', keys)                                              # Westfall: not on the way
        # picked, the HUD goes with it (JOURNEY-19d)
        me.run("NS.bus.publish('Companion.pick', 'Party:along18')")
        me.frame(3)
        q = me.pyev("NS.ask('Party', 'hudQuest')")
        self.assertEqual((q['line1'], q['line2'], q['q'], q['kind']), ('Turn in Brotherhood of Thieves', 'Deputy Willem', 18, 'turn'))

    def test_a_quest_not_offered_takes_its_later_steps_with_it(self):                 # QUEST-21e (12-13)
        # "i just said on the companion here, but no such quest... so that means it should automatically remove the,
        # "Turn in" for thee quest i never picked up"
        me = self.p.me
        mine = [r['words'] for r in rows(me) if r['key'].startswith('step')]
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', mine)
        me.run("for m in NS.each() do if m.name == 'Quests' then m.markNotOffered(7, 197) end end")
        me.advance(1)
        self.settle()
        mine = [r['words'] for r in rows(me) if r['key'].startswith('step')]
        self.assertFalse([w for w in mine if 'Kobold' in w], mine)                   # its pickup, work and turn-in
        self.assertIn('Turn in A Threat Within · Marshal McBride', mine)
        hers = [r['words'] for r in rows(self.p.her) if r['key'].startswith('step')]
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', hers)           # hers stand
        # a pickup that needs it first goes with it (Defeat Nek'rosh after Nek'rosh's Gambit): Investigate Echo Ridge
        d = me.pyev("NS.ask('Quest data', 'quest', 15)")
        self.assertIn(7, list(d.get('p1') or []) + list(d.get('pg') or []))
        nxt = me.pyev("(function() local P; for m in NS.each() do if m.name == 'Party' then P = m end end; "
                      "local j = {steps = {{n = 1, kind = 'pick', q = 7, npc = 197, map = 1429, x = 48.92, y = 41.61}, "
                      "{n = 2, kind = 'turn', q = 7, npc = 197, map = 1429, x = 48.92, y = 41.61}, "
                      "{n = 3, kind = 'pick', q = 15, npc = 197, map = 1429, x = 48.92, y = 41.61}, "
                      "{n = 4, kind = 'turn', q = 783, npc = 197, map = 1429, x = 48.92, y = 41.61}}}; "
                      "local out = {}; for _, s in ipairs(P.next(j, 10)) do out[#out + 1] = s.n end; return out end)()")
        self.assertEqual(list(nxt or []), [4])
        self.assertEqual(me.pyev('NS.errors'), [])

    def test_a_pickup_waits_for_the_quest_it_needs_first(self):                         # QUEST-21g (12-13)
        # "THERE was nothing heree": Old Habits' Tattered Spellbook, shown only once From the Ashes is turned in
        me = self.p.me
        d = me.pyev("NS.ask('Quest data', 'quest', 15)")
        self.assertIn(7, list(d.get('p1') or []) + list(d.get('pg') or []))           # Investigate Echo Ridge needs 7
        nxt = ("(function() local P; for m in NS.each() do if m.name == 'Party' then P = m end end; "
               "local j = {steps = {{n = 1, kind = 'pick', q = 15, npc = 197, map = 1429, x = 48.92, y = 41.61}, "
               "{n = 2, kind = 'turn', q = 783, npc = 197, map = 1429, x = 48.92, y = 41.61}}}; "
               "local out = {}; for _, s in ipairs(P.next(j, 10)) do out[#out + 1] = s.n end; return out end)()")
        self.assertEqual(list(me.pyev(nxt) or []), [2])
        me.fire('QUEST_TURNED_IN', 7, 100, 0)
        me.advance(1)
        self.assertEqual(list(me.pyev(nxt) or []), [1, 2])
        self.assertEqual(me.pyev('NS.errors'), [])

    def test_a_turn_in_waiting_on_objectives_the_plan_lacks_leads_to_them(self):        # QUEST-30c (12-13)
        # "is this a drop from a mob i'm supposed to get?": From the Ashes, its Attack Plans unknown to the quest data
        me = self.p.me
        me.run(LOG_WAY)
        me.fire('QUEST_LOG_UPDATE')
        me.advance(1)
        nxt = ("(function() local P; for m in NS.each() do if m.name == 'Party' then P = m end end; "
               "local j = {steps = {%s{n = 2, kind = 'turn', q = 7, npc = 197, map = 1429, x = 48.92, y = 41.61, "
               "title = 'Kobold Camp Cleanup'}, {n = 3, kind = 'turn', q = 783, npc = 197, map = 1429, x = 48.92, "
               "y = 41.61}}}; local out = {}; for _, s in ipairs(P.next(j, 10)) do "
               "out[#out + 1] = {n = s.n, kind = s.kind, what = s.what, map = s.map, x = s.x} end; return out end)()")
        got = me.pyev(nxt % '')
        self.assertEqual([(s['n'], s['kind']) for s in got], [(2, 'obj'), (3, 'turn')])
        self.assertEqual(got[0]['what'], 'Kobold Vermin slain')
        self.assertEqual(got[0]['map'], 1429)
        self.assertIsNotNone(got[0].get('x'))
        # the plan's own objective step leads when it has one
        got = me.pyev(nxt % "{n = 1, kind = 'obj', q = 7, what = 'Kobold Vermin', map = 1429, x = 50, y = 36.8}, ")
        self.assertEqual([(s['n'], s['kind']) for s in got], [(1, 'obj'), (3, 'turn')])
        self.assertEqual(me.pyev('NS.errors'), [])

    def test_no_turn_in_fits_beside_a_travel_step(self):                               # QUEST-32f (12-13)
        # "you had us both fly to ironforge because i think i had to turn one quest in in dun morough ... it was 180
        # experience. are you joking?": The Day After counted "about 1 min out of the way, before Travel to Wetlands" by
        # the straight line from Stormwind to the Wetlands
        me = self.p.me
        me.run("fake.pos = {map = 1429, x = 0.55, y = 0.30}")
        me.run("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
               "{id = 18, title = 'Brotherhood of Thieves', level = 4, complete = true, objs = {}}}")
        me.fire('QUEST_LOG_UPDATE')
        me.fire('ZONE_CHANGED')
        me.advance(12)
        self.settle()
        w = me.pyev("NS.ask('Leveling', 'enderPlace', 18)")
        x, y = 2 * w['x'] - 55, 2 * w['y'] - 30                    # Deputy Willem halfway from him to the next step

        def along(first):
            return me.pyev("(function() local P; for m in NS.each() do if m.name == 'Party' then P = m end end; "
                           "local j = {steps = {%s, {n = 2, kind = 'pick', q = 64, title = 'The Forgotten Heirloom', "
                           "who = 'Farmer Furlbrow', npc = 237, map = 1436, x = 59.9, y = 19.4}}}; "
                           "local out = {}; for _, a in ipairs(P.along(j)) do out[#out + 1] = a.id end; return out end)()"
                           % first) or []

        walked = ("{n = 1, kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, "
                  "map = 1429, x = %.2f, y = %.2f}" % (x, y))
        self.assertIn(18, along(walked))                                           # on foot: it fits (QUEST-32d)
        flown = ("{n = 1, kind = 'travel', how = 'flight', title = 'Travel to Westfall', to = 'Westfall', toMap = 1436, "
                 "node = 'Stormwind, Elwynn', dest = 'Sentinel Hill, Westfall', who = 'Someone', npc = 352, map = 1429, "
                 "x = %.2f, y = %.2f}" % (x, y))
        self.assertEqual(along(flown), [])                                         # a flight: no walk to fit it on
        self.assertEqual(me.pyev('NS.errors'), [])

    def test_the_way_ahead_is_walked_again_only_when_something_moved(self):            # OTHER-11aj (12-08)
        # Loch Modan with Lenna: ~65 ms every 10 s and on each log message of hers, the next 200 steps walked again
        me = self.p.me
        me.run("fake.pos = {map = 1429, x = 0.55, y = 0.30}")
        me.run("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
               "{id = 18, title = 'Brotherhood of Thieves', level = 4, complete = true, objs = {}}, "
               "{id = 36, title = 'Westfall Stew', level = 7, complete = true, objs = {}}}")
        me.fire('QUEST_LOG_UPDATE')
        me.fire('ZONE_CHANGED')
        me.advance(12)
        self.settle()
        me.run("WALKS = 0; for m in NS.each() do if m.name == 'Party' then local nx = m.next; "
               "m.next = function(j, n, all) if n == 200 then WALKS = WALKS + 1 end return nx(j, n, all) end end end")
        for _ in range(4):                                                             # her log, his steps, time
            me.run("NS.bus.publish('Party link.heard', 'L')")
            me.advance(12)
            me.frame(2)
        self.assertEqual(me.ev('WALKS'), 0)
        keys = [r['key'] for r in rows(me)]
        self.assertEqual(keys[keys.index('along18') - 1:keys.index('along18') + 2], ['step2', 'along18', 'step3'])
        me.run("fake.questLog[#fake.questLog + 1] = {id = 99, title = 'New One', level = 4, objs = {{name = 'x', done = true}}}")
        me.fire('QUEST_LOG_UPDATE')                                                    # his log moved: walked again
        me.advance(2)
        self.settle()
        self.assertGreaterEqual(me.ev('WALKS'), 1)
        me.run('WALKS = 0')
        me.advance(61)                                                                 # a minute on: once again
        me.run("NS.bus.publish('Party link.heard', 'L')")
        me.frame(2)
        self.settle()
        self.assertEqual(me.ev('WALKS'), 1)
        self.assertEqual(me.pyev('NS.errors') or [], [])

    def test_a_farm_pick_from_before_the_party_waits_for_after(self):                 # MODE-03a (12-03)
        # Lenna: "in party mode you are having her farm?": the gold spot she picked before the party (Kill Pesterhide
        # Hyena in Thousand Needles) led the party's To do and its arrow
        her = self.p.her
        her.run("for m in NS.each() do if m.name == 'Farming' then m.pickSpot({key = 'mob:4248:Thousand Needles', "
                "label = 'Kill Pesterhide Hyena in Thousand Needles', zone = 'Thousand Needles', "
                "place = {map = 1441, x = 31.7, y = 44.8}}) end end")
        self.settle()
        self.assertEqual(her.ev("NS.ask('Director', 'mode')"), 'Party')
        self.assertNotEqual((her.pyev("NS.ask('Director', 'leading')") or {}).get('id'), 'Farming:pick')
        self.assertNotIn('Farming:pick', [r['id'] for r in rows(her)])
        self.assertNotEqual(her.pyev("NS.game.armed('To do')")['id'], 'Farming:pick')
        self.assertIsNotNone(her.pyev("NS.ask('Farming', 'pick')"))                       # kept for after the party

    def test_a_help_step_is_done_when_her_partner_has_done_it(self):
        self.p.me.run('fake.questLog = {}; fake.completed = {783}')
        self.p.me.fire('QUEST_TURNED_IN', 783, 100, 0)
        self.p.me.fire('QUEST_LOG_UPDATE')
        self.p.me.advance(2)
        self.settle()
        hers = [r['words'] for r in rows(self.p.her) if r['key'].startswith('step')]
        self.assertEqual(hers[0], 'Pick up Kobold Camp Cleanup · Marshal McBride')


class PairRouteTests(Base):                                                       # JOURNEY-10e (12-11)
    # "ok but then does that mean all our journeys are old"; "yes": the plan for two made under older route rules is
    # asked again once
    me_setup = Base.me_setup + JOURNEY2.replace('from = {level = 2, xp = 100,',
                                                "from = {level = 2, xp = 100, map = 1429, zone = 'Elwynn Forest',")
    her_setup = AT_MCBRIDE + '; fake.completed = {783}'

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=self.her_setup, me_level=2, her_level=5)
        self.settle()

    def test_a_plan_for_two_made_before_the_route_fixes_is_asked_again_once(self):
        def debug():
            return self.p.me.pyev("NS.ask('Party', 'debug')") or {}

        def again():
            self.p.me.fire('QUEST_LOG_UPDATE')
            self.p.me.advance(1)
            self.settle()
        self.assertEqual(debug().get('askedWhy'), "it was made before the planner's latest route fixes")
        self.assertEqual(len([o for o in self.p.me.pyev("NS.ask('Desktop link', 'debug').open") or []
                              if 'journey2' in o]), 1)
        self.p.me.run('for _, j in pairs(NS.journeys2) do j.stamp = 22 end')   # the app's answer, still of no route
        again()
        self.assertFalse(str(debug().get('asked')).endswith('|22'))           # kept: never asked again
        self.p.me.run("for m in NS.each() do if m.name == 'Party' then m:charSaved().routeAsk = nil end end")
        again()
        self.assertTrue(str(debug().get('asked')).endswith('|22'))            # (never asked before: it would be)


class ShareTests(Base):
    me_setup = AT_MCBRIDE + "; fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}}; " \
                            "fake.completed = {783}; " + JOURNEY

    def test_a_quest_she_can_take_is_his_to_share_and_hers_to_pick_up(self):
        self.assertIn('Share Kobold Camp Cleanup with Lenna', words(self.p.me))
        self.p.me.run("NS.bus.publish('Director.pressed', 'Party', 'share7')")
        self.assertEqual(tuple(self.p.me.pyev('fake.acts')[-1]), ('share', 7))       # QUEST-13d: the game's share
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride (Corwin has it)', words(self.p.her))
        self.assertTrue(self.p.her.ev("NS.ask('Party', 'wantsQuest', 7)"))            # taken at once when shared

    def test_a_giver_out_of_town_is_no_row_of_hers(self):                          # QUEST-13w (12-02)
        # "IN THE PLAN YOU Have her hearth to iron forge and you tell me to meet her in duskwood"
        self.p.her.run('fake.pos = {map = 1431, x = 0.75, y = 0.46}')                 # she is in Darkshire
        self.p.her.fire('ZONE_CHANGED_NEW_AREA')
        self.p.her.advance(2)
        self.settle()
        self.assertFalse([w for w in words(self.p.her) if 'Corwin has it' in w])      # McBride is in Elwynn: a share
        self.assertIn('Share Kobold Camp Cleanup with Lenna', words(self.p.me))

    def test_the_games_answer_settles_the_share(self):                             # QUEST-13r (11-29)
        share = 'Share Kobold Camp Cleanup with Lenna'
        self.assertEqual(self.p.me.pyev("NS.game.armed('To do')")['id'], 'Party:share7')   # the To do's, over the Sync
        self.p.me.run("NS.bus.publish('Director.pressed', 'Party', 'share7')")
        self.p.me.frame(3)
        row = [r for r in rows(self.p.me) if r['words'] == share][0]
        self.assertIn('waiting for Lenna', row['wait'])                               # greyed in place, its answer awaited
        self.p.me.fire('CHAT_MSG_SYSTEM', 'Lenna has accepted your quest.')
        self.p.me.frame(3)
        self.assertNotIn(share, words(self.p.me))                                     # taken: gone, before her log says so

    def test_leaving_town_together_buys_only_the_fight_kit(self):                 # QUEST-13s (11-29)
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Party')
        hides = self.p.me.pyev("NS.ask('Director', 'hides')") or {}
        self.assertTrue(hides.get('Fishing'))
        self.assertFalse(hides.get('Hunter'))                                         # ammo and pet food are the kit

    def test_a_declined_share_stays_greyed_with_the_answer(self):
        share = 'Share Kobold Camp Cleanup with Lenna'
        self.p.me.run("NS.bus.publish('Director.pressed', 'Party', 'share7')")
        self.p.me.fire('CHAT_MSG_SYSTEM', 'Lenna has declined your quest.')
        self.p.me.frame(3)
        row = [r for r in rows(self.p.me) if r['words'] == share][0]
        self.assertIn('Lenna declined it', row['wait'])

    def party(self, s, code):
        return s.pyev("(function() local P; for m in NS.each() do if m.name == 'Party' then P = m end end; " + code + " end)()")

    def test_a_share_refused_for_earlier_quests_greys_and_is_not_offered_again(self):     # QUEST-13z (12-03)
        # "her todo button keeps saying a share quest because i'm not accepting it because i don't have the pre requisites"
        share = 'Share Kobold Camp Cleanup with Lenna'
        self.p.me.run("NS.bus.publish('Director.pressed', 'Party', 'share7')")
        self.p.me.fire('CHAT_MSG_SYSTEM', 'Lenna Marvel must complete all of the prerequisite quests first.')
        self.p.me.frame(3)
        row = [r for r in rows(self.p.me) if r['words'] == share][0]
        self.assertIn('needs its earlier quests first', row['wait'])                    # greyed in place, never offered again
        self.assertNotEqual(self.p.me.pyev("NS.game.armed('To do')")['id'], 'Party:share7')
        # a party later: still not offered, until she has finished another quest
        self.p.me.run("NS.bus.publish('Party link.left')")
        self.assertTrue(self.party(self.p.me, "return P.stillRefused('Lenna Marvel', 7, NS.ask('Party link', 'who').done)"))
        self.assertFalse(self.party(self.p.me, "local d = {}; for k in pairs(NS.ask('Party link', 'who').done) do d[k] = true end; "
                                               "d[999999] = true; return P.stillRefused('Lenna Marvel', 7, d)"))

    def test_a_share_her_game_refused_is_told_to_his_copy(self):                    # QUEST-13z (12-03)
        # his game said so, not hers: "Lenna Bumblewit's attempt to share quest "Search for Incendicite" failed. You must
        # complete all of the prerequisite quests first."
        share = 'Share Kobold Camp Cleanup with Lenna'
        self.p.me.run("NS.bus.publish('Director.pressed', 'Party', 'share7')")
        self.p.her.fire('CHAT_MSG_SYSTEM', 'Corwin Sparkwright\'s attempt to share quest "Kobold Camp Cleanup" failed. You must '
                        'complete all of the prerequisite quests first.')
        self.settle()
        row = [r for r in rows(self.p.me) if r['words'] == share][0]
        self.assertIn('needs its earlier quests first', row['wait'])
        self.assertFalse([w for w in words(self.p.her) if 'Kobold Camp Cleanup' in w and 'Corwin has it' in w])   # no pick-up

    def test_a_path_he_asked_for_is_the_quick_buttons_and_the_shares_keep_the_to_do(self):   # JOURNEY-19k (12-07)
        # asked "Should a new path you ask for from the Menu also put its reload on the 2nd todo?": "yes the second todo"
        # (was QUEST-13y, 12-03: the asked path's Sync took the To do over the shares)
        self.assertEqual(self.p.me.pyev("NS.game.armed('To do')")['id'], 'Party:share7')
        self.p.me.run("NS.ask('Party', 'newPath')")
        self.p.me.frame(3)
        self.assertEqual(self.p.me.pyev("NS.game.armed('Quick')")['id'], 'Desktop link:sync')
        self.assertEqual(self.p.me.pyev("NS.game.armed('To do')")['id'], 'Party:share7')     # the share keeps it
        self.assertTrue(any('press the Quick button (Sync 1 of 2)' in c for c in self.p.me.pyev('fake.chat') or []))

    def test_sharing_quest_with_her_is_no_answer(self):                              # QUEST-13z: SUCCESS is the send
        self.p.me.run("NS.bus.publish('Director.pressed', 'Party', 'share7')")
        self.p.me.fire('CHAT_MSG_SYSTEM', 'Sharing quest with Lenna Marvel...')
        self.p.me.frame(3)
        row = [r for r in rows(self.p.me) if r['words'] == 'Share Kobold Camp Cleanup with Lenna'][0]
        self.assertIn('waiting for Lenna', row['wait'])

    def test_her_pick_up_waits_while_her_log_is_full(self):                     # QUEST-15f (12-03)
        # "ok i picked it up but my quest log was full and the addon wasn't aware of it"
        pick = 'Pick up Kobold Camp Cleanup · Marshal McBride (Corwin has it)'
        self.assertIn(pick, words(self.p.her))
        self.p.her.run("fake.questLog = {{id = 33, title = 'Wolves Across the Border', level = 2, objs = {}}}; "
                       "C_QuestLog.GetMaxNumQuestsCanAccept = function() return 1 end")
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        row = [r for r in rows(self.p.her) if r['words'] == pick][0]
        self.assertIn('Your quest log is full (1/1)', row['wait'])

    def test_a_full_log_offers_the_least_paying_quest_the_plan_for_two_does_not_use(self):   # QUEST-15g (12-03)
        # his "yes" to "suggest a quest to drop when your log is full in a party? It can pick the lowest-XP quest the
        # path for you two doesn't use"
        self.p.me.run("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}, "
                      "{id = 33, title = 'Wolves Across the Border', level = 2, objs = {}}}; "
                      "C_QuestLog.GetMaxNumQuestsCanAccept = function() return 2 end")
        # no pickups of his own plan ahead (QUEST-15a's reason): only QUEST-15g's
        self.p.me.run("for m in NS.each() do if m.name == 'Quests' then m.picksAhead = function() return {} end end end")
        self.no_app_question(self.p.me)                    # JOURNEY-19i: an open Sync would lead the Quick button
        self.p.me.fire('QUEST_LOG_UPDATE')
        self.p.me.advance(3)
        self.settle()
        quick = self.p.me.pyev("NS.game.armed('Quick')")
        self.assertEqual(quick['id'], 'Quests:abandon:33')                                # a press where he stands
        need = [n['need'] for n in self.p.me.pyev('NS.needs.list()') if n['key'] == 'abandon:33'][0]
        self.assertEqual(need['words'], 'Abandon Wolves Across the Border: the plan for you and Lenna does not use it, and '
                                        'it pays the least (%d XP)' % self.p.me.ev("NS.ask('Quest data', 'quest', 33).x"))
        self.assertEqual(need['urgency'], 'now')                                          # QUEST-15c: with the log full

    def test_a_full_log_may_let_go_a_dungeon_quest_the_party_is_not_going_to(self):      # QUEST-15h (12-03)
        # "4. yes" to "Should the drop suggestion be allowed to offer dungeon quests for dungeons the plan isn't taking
        # you to?"
        me = self.p.me
        me.run("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}, "
               "{id = 387, title = 'Quell The Uprising', level = 26, objs = {}}}; "
               "C_QuestLog.GetMaxNumQuestsCanAccept = function() return 2 end")
        me.run("for m in NS.each() do if m.name == 'Quests' then m.picksAhead = function() return {} end end end")
        self.no_app_question(me)                           # JOURNEY-19i: an open Sync would lead the Quick button
        me.fire('QUEST_LOG_UPDATE')
        me.advance(3)
        me.run("for _, r in pairs(NS.ask('Pace', 'record').quests) do if r.accT then r.accT = r.accT - 7200 end end")      # QUEST-15l: held long
        me.fire('QUEST_LOG_UPDATE')
        me.advance(3)
        self.settle()
        self.assertEqual(me.pyev("NS.game.armed('Quick')")['id'], 'Quests:abandon:387')
        need = [n['need'] for n in me.pyev('NS.needs.list()') if n['key'] == 'abandon:387'][0]
        self.assertEqual(need['words'], 'Abandon Quell The Uprising: a quest for The Stockade, and the plan for you and '
                                        'Lenna is not going there; it pays the least (2650 XP)')
        # a dungeon the party goes to keeps its quests
        me.run("for m in NS.each() do if m.name == 'Quests' then m.dungeonsTaken = function() "
               "return {['The Stockade'] = true} end end end")
        me.fire('QUEST_LOG_UPDATE')
        me.advance(3)
        self.settle()
        self.assertFalse([n for n in me.pyev('NS.needs.list()') if n['key'] == 'abandon:387'])

    def test_a_quest_the_game_will_not_share_is_never_offered(self):
        self.p.me.run('fake.pushable[7] = false')
        self.p.me.run("NS.bus.publish('Quests.logChanged')")
        self.p.me.frame(3)
        self.assertNotIn('Share Kobold Camp Cleanup with Lenna', words(self.p.me))     # QUEST-13p



# JOURNEY-36a (12-03): Kobold Camp Cleanup made a profession quest (the quest data asks First Aid), as Camping 101 is
AS_PROF = "local s = NS.QuestieData.quests[7]; NS.QuestieData.quests[7] = s:sub(1, -2) .. ',sk={129,1}}'; "


class ProfessionQuestShareTests(Base):
    """JOURNEY-36a (12-03, Ironforge: "this is the 2nd time in party mode where you are telling us to pick up camping 101
    quests, that is not supposed to be in party mode")."""
    me_setup = AS_PROF + ShareTests.me_setup

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_setup=self.me_setup, her_setup=AS_PROF + Base.her_setup)
        self.settle()

    def test_a_profession_quest_is_never_shared_or_picked_up_for_the_other(self):
        self.assertTrue(self.p.me.pyev("NS.ask('Quest data', 'quest', 7).sk"))
        self.assertNotIn('Share Kobold Camp Cleanup with Lenna', words(self.p.me))
        self.assertFalse([w for w in words(self.p.her) if 'Kobold Camp Cleanup' in w and 'Corwin has it' in w], words(self.p.her))


TOWN_NEEDS = """
local _, FS = ...
local M = FS.module('Smithy', {})
FS.test = {m = M}
M:need('repair', {words = 'Repair at Bryan Cross', urgency = 'now', kit = true})
M:need('bank', {words = 'Bank the cloth', urgency = 'soon'})
"""
IN_STORMWIND = 'fake.pos = {map = 1453, x = 0.6929, y = 0.7023}'


class TownTests(Base):
    me_setup = IN_STORMWIND + '; ' + JOURNEY + JOURNEY2                  # the journey for two is here: no Sync to make
    her_setup = IN_STORMWIND + '; fake.completed = {783}'

    def setUp(self):
        super().setUp()
        self.p.me.module(TOWN_NEEDS, name='Smithy')
        for c in (self.p.me, self.p.her):                 # Vendor's own trips (supplies, repair) are not this test's
            c.run("NS.setEnabled('Vendor', false)")
        self.settle()

    def test_in_town_only_what_leaving_needs_then_the_journey_where_they_meet(self):
        me = words(self.p.me)
        self.assertIn('Repair at Bryan Cross', me)
        self.assertNotIn('Bank the cloth', me)
        # QUEST-13l: his own rows wait for later: the cloth to bank, and Travel's two town rows, his flight map never
        # read (ROUTE-16: "Open the flight map at Dungar Longdrink once") and the hearthstone at Innkeeper Allison, an
        # inn he passes near (QUEST-24, on the way); none of them is a trip of its own
        self.assertIn('Your own: 3 for later', me)
        # JOURNEY-19c (12-02: "the top todo if just for qeusting right?"): his errands are the Errands section's, as alone
        repair = [r for r in rows(self.p.me) if r['words'] == 'Repair at Bryan Cross'][0]
        self.assertEqual(repair.get('section'), 'errands')
        # JOURNEY-19j (12-07: "errrands should never hold up the main todo button for questing in any mode"): his repair
        # left, the journey leads already; QUEST-13m2 (12-13, "Meet Lenna at Dungar Longdrink": "this says nothing about
        # where to go or what to do. if anything the meeting point should be where something actually happens"): no
        # meeting in town, the journey's first step leads each one, and they meet there
        self.assertFalse([w for w in me if w.startswith('Meet ')], me)
        self.assertIn('Turn in A Threat Within · Marshal McBride', me)
        step = [r for r in rows(self.p.me) if r['words'] == 'Turn in A Threat Within · Marshal McBride'][0]
        self.assertIn('No meeting in town: you each go here, and meet Lenna at it (QUEST-13m2)', step['why'])
        self.assertEqual(self.p.me.ev("NS.ask('Party', 'phase')"), 'go')
        her_line = words(self.p.her)[0]
        self.assertIn('Corwin: 1 left (Repair at Bryan Cross)', her_line)        # QUEST-13m: the R message
        self.p.me.run("NS.test.m:drop('repair')")
        self.settle()
        hers = words(self.p.her)
        self.assertFalse([w for w in hers if w.startswith('Meet ')], hers)
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', hers)
        self.assertEqual(self.p.her.ev("NS.ask('Party', 'phase')"), 'go')
        self.assertEqual(self.p.me.pyev('NS.errors'), [])
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_with_him_out_of_town_she_goes_to_the_journey_not_the_flight_master(self):
        # QUEST-13m1 (12-07: "you are having lenna just sit at the flight path in stormwind with no destination. where do
        # we go?"): he is out questing on another map; her leaving done in Stormwind, the journey leads her, no meeting
        me, her = self.p.me, self.p.her
        me.run("NS.test.m:drop('repair')")
        me.run("fake.pos = {map = 1429, x = 0.48, y = 0.42}")                   # Elwynn Forest, out of town
        me.fire('ZONE_CHANGED_NEW_AREA')
        self.settle()
        self.settle()
        self.assertEqual(me.ev("NS.ask('Party', 'phase')"), 'out')
        hers = words(her)
        self.assertFalse([w for w in hers if w.startswith('Meet Corwin')], hers)
        self.assertEqual(hers[1], 'Pick up Kobold Camp Cleanup · Marshal McBride')       # her journey's first step
        self.assertEqual(her.ev("NS.ask('Party', 'phase')"), 'go')
        step = [r for r in rows(her) if r['words'] == 'Pick up Kobold Camp Cleanup · Marshal McBride'][0]
        self.assertIn('No meeting in town', step['why'])                                  # QUEST-13m2
        # back in town with her, not ready yet: still no meeting, her journey's first step (QUEST-13m2)
        me.run(IN_STORMWIND)
        me.fire('ZONE_CHANGED_NEW_AREA')
        me.run("NS.test.m:need('repair', {words = 'Repair at Bryan Cross', urgency = 'now', kit = true})")
        self.settle()
        self.settle()
        me.run("NS.test.m:drop('repair')")
        self.settle()
        self.settle()
        self.assertFalse([w for w in words(her) if w.startswith('Meet ')], words(her))
        self.assertIn('Pick up Kobold Camp Cleanup · Marshal McBride', words(her))
        self.assertEqual(her.pyev('NS.errors'), [])
        self.assertEqual(me.pyev('NS.errors'), [])

    def test_a_leaving_errand_stays_on_the_quick_button_and_never_holds_the_journey(self):    # JOURNEY-19g, 19h
        # 12-06: "why is buy potion not in the 2nd todo? didn't we already establish the 1st todo was ONLY for the journey
        # steps?"; 12-07: "errrands should never hold up the main todo button for questing in any mode": the To do greyed
        # "Your errands first: 3 left (the button below)" while his errands were left
        me = self.p.me
        armed = me.pyev("NS.game.armed('To do')")
        self.assertTrue(armed and armed['id'].startswith('Party:'), armed)    # the journey's step, with his repair left
        quick = me.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")
        self.assertEqual(quick['words'], 'Repair at Bryan Cross')               # the errand: the Quick button's
        self.assertIsNone(me.pyev("NS.ask('Director', 'idleWords')"))
        self.assertEqual(me.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in A Threat Within · Marshal McBride')
        me.run("NS.test.m:drop('repair')")
        self.settle()
        self.assertTrue(me.ev("NS.game.armed('To do').id:find('^Party:') ~= nil"))
        self.assertIsNone(me.pyev("NS.ask('Director', 'idleWords')"))
        self.assertEqual(me.pyev('NS.errors'), [])

    def test_a_bank_drop_off_only_when_the_bags_are_nearly_full(self):
        self.assertFalse(any(w.startswith('Bank drop-off') for w in words(self.p.me)))
        self.p.me.run("fake.bags[0] = {size = 16, items = {}}")
        for i in range(1, 13):
            self.p.me.run(f"fake.bags[0].items[{i}] = {{id = 2589, count = 1}}")
        self.p.me.fire('BAG_UPDATE_DELAYED')
        self.p.me.frame(3)
        self.settle()
        self.assertIn('Bank drop-off: 4 free bag slots · Olivia Burnside', words(self.p.me))

    def test_the_hud_points_where_the_to_do_leads(self):                               # JOURNEY-19d (12-03)
        # "its confusing because my HUD is pointing somewhere else than what my todo is telling me": the To do led a
        # town row, the HUD the path's first step (here on another map)
        self.p.me.run("NS.test.m:drop('repair')")
        self.settle()
        lead = self.p.me.pyev("NS.ask('Director', 'leading')")
        self.assertEqual(lead['words'], 'Turn in A Threat Within · Marshal McBride')          # no meeting (QUEST-13m2)
        self.assertEqual(self.p.me.pyev("NS.ask('Party', 'hudQuest')")['line1'], 'Turn in A Threat Within')
        # the bags nearly full: the bank drop-off leads, the HUD with it
        self.p.me.run("fake.bags[0] = {size = 16, items = {}}")
        for i in range(1, 13):
            self.p.me.run(f"fake.bags[0].items[{i}] = {{id = 2589, count = 1}}")
        self.p.me.fire('BAG_UPDATE_DELAYED')
        self.p.me.frame(3)
        self.settle()
        self.assertEqual(self.p.me.pyev("NS.ask('Director', 'leading')")['words'],
                         'Bank drop-off: 4 free bag slots · Olivia Burnside')
        q = self.p.me.pyev("NS.ask('Party', 'hudQuest')")
        self.assertEqual((q['line1'], q['line2'], q['kind']), ('Bank drop-off: 4 free bag slots', 'Olivia Burnside', 'bank'))
        # the bags emptied, the path leads: the HUD is the party's step again (JOURNEY-19c)
        self.p.me.run("fake.bags[0] = {size = 16, items = {}}")
        self.p.me.fire('BAG_UPDATE_DELAYED')
        self.p.me.frame(3)
        self.settle()
        self.settle()
        self.assertEqual(self.p.me.pyev("NS.ask('Party', 'hudQuest')")['line1'], 'Turn in A Threat Within')


if __name__ == '__main__':
    unittest.main()
