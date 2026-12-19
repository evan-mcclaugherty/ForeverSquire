"""Step 13 (squire/spec/party.md): Dungeons, on the real journal and QuestieDB data: where each quest of a dungeon stands
(QUEST-10b), the ready notice (QUEST-09a, and the party right for it), inside the dungeon in the order it is walked
(QUEST-10e, 10f), and a dungeon waiting for both leading the party (JOURNEY-08)."""
import unittest

from harness import SquireCase
from test_party import JOURNEY2
from test_party_link import Pair

PLUGS = ['QuestieData', 'GuideData', 'DungeonData']
HUMAN_26 = ("fake.me.level = 26; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
            "fake.pos = {map = 1436, x = 0.30, y = 0.40}")
# The Stockade's quests a level-26 human can carry now, The Dark Iron War (303, before The Fury Runs Deep) done.
STOCKADE = (386, 377, 387, 388, 378)


def log_of(ids, objs=''):
    return 'fake.questLog = {' + ', '.join(
        "{id = %d, title = 'q%d', level = 26, objs = {%s}}" % (i, i, objs if i == 386 else '') for i in ids) + '}'


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(HUMAN_26)
        self.setup_more()
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def setup_more(self):
        pass

    def state(self, qid):
        return self.s.pyev(f"NS.ask('Dungeons', 'state', 'The Stockade', {qid})")


class BoardTests(Base):
    def test_each_quest_of_a_dungeon_and_where_it_stands(self):
        self.assertEqual(self.state(386)['kind'], 'pick')
        self.assertEqual(self.state(386)['giver']['name'], 'Guard Berton')
        st = self.state(378)
        self.assertEqual((st['kind'], st['step']['id'], st['step']['kind']), ('step', 303, 'pick'))   # QUEST-10b: a step first
        self.assertEqual(self.state(391)['kind'], 'step')
        board = {d['name']: d for d in self.s.pyev("NS.ask('Dungeons', 'board')")}
        self.assertIn('The Stockade', board)
        self.assertNotIn('Ragefire Chasm', board)                  # QUEST-10b: the other side's
        ent = self.s.pyev("NS.ask('Dungeons', 'entrance', 'Stockade')")
        self.assertEqual((ent['map'], ent['name']), (1453, 'The Stockade'))

    def test_what_go_would_gather_now(self):
        g = self.s.pyev("NS.ask('Dungeons', 'gather', 'The Stockade')")
        picks = {p['id']: p for p in g['picks']}
        self.assertTrue({386, 377, 387, 388, 303} <= set(picks))
        self.assertEqual(picks[303]['forId'], 378)                 # the earlier step, for The Fury Runs Deep


class ReadyTests(Base):
    def setup_more(self):
        self.s.run('fake.completed = {303}; ' + log_of(STOCKADE))

    def test_a_dungeon_ready_is_said_once_and_noted_without_taking_the_button(self):
        ready = [d['name'] for d in self.s.pyev("NS.ask('Dungeons', 'ready')") or []]
        self.assertIn('The Stockade', ready)
        said = [c for c in self.s.pyev('fake.chat') or [] if 'The Stockade is ready' in c]
        self.assertEqual(len(said), 1)
        self.assertIn('The Stockade is ready: 5 quests in your log, best at 27', said[0])
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertEqual(len([c for c in self.s.pyev('fake.chat') if 'The Stockade is ready' in c]), 1)   # once
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(3)
        rows = self.s.pyev("(NS.ask('Director', 'list'))") or []
        note = [r for r in rows if r['words'].startswith('The Stockade is ready')]
        self.assertEqual(len(note), 1)
        self.assertTrue(note[0]['wait'])                           # a note: never the button's

    def test_in_a_party_the_party_is_right_for_it_only_when_it_is_ready_for_her_too(self):
        self.s.run("fake.joinParty('Lenna', 'Marvel', {level = 26})")
        hello = '\t'.join(['H', '1', 'WARRIOR', '1', '1', '26', '0', '100', '1436', '50.0', '50.0', '0', '0', '0',
                           'Lenna Marvel-R', '0'])
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello, 'PARTY', 'Lenna Marvel')
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', 'L\t1\t1\t1\t', 'PARTY', 'Lenna Marvel')
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', 'D\t1\t1\t1\t303', 'PARTY', 'Lenna Marvel')
        self.s.frame(3)
        self.assertFalse(any('ready' in r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") or []
                             if r['owner'] == 'Dungeons'))
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', 'L\t2\t1\t1\t386o,377o,387o,388o,378o', 'PARTY', 'Lenna Marvel')
        self.s.frame(3)
        said = [c for c in self.s.pyev('fake.chat') if 'is ready for you and Lenna' in c]
        self.assertEqual(len(said), 1)


class InsideTests(Base):
    def setup_more(self):
        self.s.run('fake.completed = {303}')
        item = "(NS.ask('Quest data', 'item', NS.ask('Quest data', 'quest', 386).i[1]).n)"
        self.item = None
        self.s.run(log_of(STOCKADE, objs="{type = 'item', text = 'HEAD: 0/1', numRequired = 1, numFulfilled = 0, finished = false}"))
        self.item_expr = item

    def test_inside_the_next_objective_in_the_order_the_dungeon_is_walked(self):
        name = self.s.ev(self.item_expr)
        self.s.run("fake.questLog[1].objs[1].text = '%s: 0/1'" % name.replace("'", "\\'"))
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.s.run("fake.instance = 'party'; fake.instanceInfo = {name = 'The Stockade', id = 34}")
        self.s.fire('PLAYER_ENTERING_WORLD', False, False)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Dungeons', 'here')"), ['The Stockade'])
        self.assertEqual(self.s.pyev("NS.ask('Dungeons', 'runs')")['The Stockade']['n'], 1)      # QUEST-10f
        row = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['owner'] == 'Dungeons' and r['key'] == 'run'][0]
        self.assertEqual(row['words'], 'Kill Targorr the Dread · boss 1 of 6 · q386')
        self.assertIsNone(row.get('place'))                         # Q-MAP-01: no arrow inside
        # his kills there set the order of his next run there
        self.s.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Kam Deepfury dies, you gain 300 experience.')
        self.s.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Targorr the Dread dies, you gain 300 experience.')
        order = [b['name'] for b in self.s.pyev("NS.ask('Dungeons', 'runOrder', 'The Stockade')")]
        self.assertEqual(order[:3], ['Kam Deepfury', 'Targorr the Dread', 'Hamhock'])


EXPLOSIVES = ("{id = 92753, title = 'Destruction in Deadmines', level = 18, useItem = 254553, objs = {{type = 'monster', "
              "text = 'Explosives placed: 0/1', numRequired = 1, numFulfilled = 0, finished = false}}}")
ASSAULT = ("{id = 2040, title = 'Underground Assault', level = 20, objs = {{type = 'item', "
           "text = 'Gnoam Sprecklesprocket: %d/1', numRequired = 1, numFulfilled = %d, finished = %s}}}")
BROTHER = ("{id = 167, title = 'Oh Brother. . .', level = 20, objs = {{type = 'item', "
           "text = \"Thistlenettle's Badge: 0/1\", numRequired = 1, numFulfilled = 0, finished = false}}}")


class InsideDeadminesTests(Base):
    """QUEST-10i, 10j (12-06, just inside The Deadmines: "i'm in a dungeon why is this 2nd todo happening and
    todo????????": the To do "On the way: Explosives placed 0/1", the Quick button "Use Extra-Destructive Explosives")."""
    def setup_more(self):
        self.s.run("fake.me.level = 20; fake.completed = {2041}")
        self.s.run("fake.items[254553] = {'Extra-Destructive Explosives', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}")
        self.s.run("fake.bags[0] = {size = 16, items = {[1] = {id = 254553, count = 1}}}")
        self.s.run('fake.questLog = {' + EXPLOSIVES + ', ' + ASSAULT % (0, 0, 'false') + ', ' + BROTHER + '}')

    def quick(self):
        return self.s.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")

    def run_row(self):
        return [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['owner'] == 'Dungeons' and r['key'] == 'run'][0]

    def test_the_run_leads_its_bosses_and_the_item_waits_for_its_own_step(self):
        self.s.run("fake.instance = 'party'; fake.instanceInfo = {name = 'The Deadmines', id = 36}")
        self.s.fire('PLAYER_ENTERING_WORLD', False, False)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Dungeons', 'here')"), ['The Deadmines'])
        row = self.run_row()
        self.assertEqual(row['words'], "Kill Sneed's Shredder · boss 3 of 9 · Underground Assault")
        self.assertIn('Inside: Explosives placed 0/1 · Destruction in Deadmines', row['why'])   # a counter, no mob
        self.assertNotIn('On the way: Explosives', row['why'])
        self.assertNotIn('Badge', row['why'])                                  # the journal: done outside the instance
        q = self.quick()
        self.assertFalse(q and q.get('item') == 254553, q)
        self.assertIn('waits until the run reaches it', ' '.join(self.s.pyev("NS.ask('Quests', 'debug')")['use']['why']))
        # Sneed's Shredder done: the explosives lead the run, and their item is the Quick button's
        self.s.run('fake.questLog = {' + EXPLOSIVES + ', ' + ASSAULT % (1, 1, 'true') + ', ' + BROTHER + '}')
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.run_row()['words'], 'Inside: Explosives placed 0/1 · Destruction in Deadmines')
        self.assertEqual(self.quick().get('item'), 254553)                         # its item, now its step
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class WaitingForBothTests(SquireCase):
    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_level=26, her_level=26,
                      me_setup=HUMAN_26 + '; fake.completed = {303}; ' + log_of((386,)),
                      her_setup="fake.pos = {map = 1436, x = 0.30, y = 0.40}; fake.completed = {303}")
        for s in (self.p.me, self.p.her):
            s.frame(3)
        self.p.relay()
        for s in (self.p.me, self.p.her):
            s.frame(3)

    def test_the_dungeon_waiting_for_both_leads_its_shares_and_what_he_lacks_first(self):
        me = self.p.me
        self.assertEqual(me.ev("NS.ask('Director', 'mode')"), 'Party')
        words = [r['words'] for r in me.pyev("(NS.ask('Director', 'list'))") if r['owner'] == 'Party']
        self.assertIn('Share q386 with Lenna (The Stockade)', words)
        self.assertNotIn('Share q386 with Lenna', words)                          # not twice
        # JOURNEY-01f (12-02): only its rows on the map he stands on: Millstipe is in Darkshire, they are in Westfall
        self.assertFalse([w for w in words if 'Councilman Millstipe' in w])
        self.assertTrue(me.ev("NS.ask('Party', 'wantsQuest', 377)"))
        self.assertTrue(any('The Stockade waits for you both' in c for c in me.pyev('fake.chat')))
        # her copy: what he carries waits for his share, never a walk to its giver out of town (QUEST-13w, 12-02)
        her = [r['words'] for r in self.p.her.pyev("(NS.ask('Director', 'list'))") if r['owner'] == 'Party']
        self.assertFalse([w for w in her if w.startswith('Pick up What Comes Around')], her)


# JOURNEY-01g, 08e (12-04, Menethil Harbor: "its having us go to the excavation site when we still have the dungeon quest
# chain Horrors in the Highland to turn in. the 3rd part which is Blisters on the Land"): both carry Lost in the Thicket
# Things and a finished Blisters on The Land (step 3 of 3 for Horrors in the Highland); he carries a Stockade quest too
HUMAN_30_MENETHIL = ("fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
                     "fake.pos = {map = 1437, x = 0.10, y = 0.57}; fake.completed = {463, 276, 277, 303}")
BLISTERS = ("{id = 275, title = 'Blisters on The Land', level = 26, complete = true, objs = {}}, "
            "{id = 95647, title = 'Lost in the Thicket Things', level = 31, objs = {}}")


class WaitingHereTests(SquireCase):
    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_level=30, her_level=32,
                      me_setup=HUMAN_30_MENETHIL + "; fake.questLog = {" + BLISTERS
                               + ", {id = 386, title = 'What Comes Around...', level = 25, objs = {}}}",
                      her_setup=HUMAN_30_MENETHIL + "; fake.questLog = {" + BLISTERS + "}")
        self.settle()

    def settle(self):
        for _ in range(2):
            for s in (self.p.me, self.p.her):
                s.frame(3)
            self.p.relay()

    def words(self, s):
        return [r['words'] for r in party_rows(s)]

    def test_the_dungeon_here_leads_and_its_ready_earlier_step_is_turned_in_first(self):
        me = self.p.me
        self.assertEqual(me.ev("NS.ask('Director', 'mode')"), 'Party')
        turn = 'Turn in Blisters on the Land · Rethiel the Greenwarden (step 3 of 3 for Horrors in the Highland)'
        for s in (me, self.p.her):
            w = self.words(s)
            self.assertIn(turn, w)                                                 # JOURNEY-08e
            self.assertEqual(len([x for x in w if x.startswith('Turn in Blisters on the Land')]), 1, w)   # never twice
        self.assertTrue(any('Excavation Site: Wetlands waits for you both' in c for c in me.pyev('fake.chat')))   # 01g
        self.assertFalse(any('The Stockade waits for you both' in c for c in me.pyev('fake.chat')))
        # turned in by both: the dungeon's quest is the next stop at the same NPC
        for s in (me, self.p.her):
            s.run("fake.completed = {463, 276, 277, 303, 275}; "
                  "local l = {}; for _, e in ipairs(fake.questLog) do if e.id ~= 275 then l[#l + 1] = e end end; fake.questLog = l")
            s.fire('QUEST_LOG_UPDATE')
            s.fire('QUEST_TURNED_IN', 275, 0, 0)
            s.advance(2)
        self.settle()
        w = self.words(me)
        self.assertFalse([x for x in w if x.startswith('Turn in Blisters')], w)
        self.assertIn('Pick up Horrors in the Highland · Rethiel the Greenwarden (Excavation Site: Wetlands)', w)
        self.assertEqual(me.pyev('NS.errors') or [], [])


class GoTurnInTests(SquireCase):
    """JOURNEY-08e with the dungeon picked (JOURNEY-08a): the ready earlier step is the trip's stop before its entrance."""
    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_level=30, her_level=32,
                      me_setup=HUMAN_30_MENETHIL + "; fake.questLog = {" + BLISTERS + "}",
                      her_setup=HUMAN_30_MENETHIL + "; fake.questLog = {" + BLISTERS + "}")
        WaitingHereTests.settle(self)
        self.p.me.run("NS.bus.publish('Companion.dungeon', {name = 'Excavation Site: Wetlands'})")
        WaitingHereTests.settle(self)

    def test_the_trip_turns_it_in_before_going_in(self):
        w = [r['words'] for r in party_rows(self.p.me)]
        self.assertTrue([x for x in w if x.startswith('Turn in Blisters on the Land · Rethiel the Greenwarden')], w)
        self.assertFalse([x for x in w if x.startswith('Go to Excavation Site')], w)
        self.assertEqual(self.p.me.pyev('NS.errors') or [], [])


def party_rows(s):
    return [r for r in s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Party']


def go_order(s):
    return [int(r['key'][5:]) for r in party_rows(s) if r['key'][:5] in ('dpick', 'dhelp')]


class GoBase(SquireCase):
    """JOURNEY-08a (12-03: "what do i click on that starts us off on the path to get all the dungeon quests for a specific
    dungeon, then takes us to the dungeon? and our companion ui's would sync together?")."""
    me_more = ''
    her_log = ''

    def setUp(self):
        self.p = Pair(self, plugs=PLUGS, me_level=26, her_level=26,
                      me_setup=HUMAN_26 + '; fake.completed = {303}; ' + log_of((386,)) + self.me_more,
                      her_setup="fake.pos = {map = 1436, x = 0.30, y = 0.40}; fake.completed = {303}" + self.her_log)
        self.settle()

    def settle(self):
        for _ in range(2):
            for s in (self.p.me, self.p.her):
                s.frame(3)
            self.p.relay()
        for s in (self.p.me, self.p.her):
            s.frame(3)

    def pick(self, who, value="{name = 'The Stockade'}"):
        who.run(f"NS.bus.publish('Companion.dungeon', {value})")
        self.settle()


class GoTogetherTests(GoBase):
    def test_his_pick_is_both_copies_way_its_quests_first_in_one_order(self):
        me, her = self.p.me, self.p.her
        self.pick(me)
        self.assertEqual(me.pyev("NS.ask('Party', 'go')")['name'], 'The Stockade')
        self.assertEqual(her.pyev("NS.ask('Party', 'go')")['name'], 'The Stockade')       # told over the party link
        self.assertIsNone(me.pyev("NS.ask('Director', 'pin')"))                          # no pin of his own
        self.assertTrue(any('Going to The Stockade with Lenna' in c for c in me.pyev('fake.chat')))
        self.assertTrue(any('Corwin Sparkwright picked The Stockade for you both' in c for c in her.pyev('fake.chat')))
        mine = party_rows(me)
        self.assertEqual([r for r in mine if r['key'][:1] == 'd'][0]['words'], 'Share q386 with Lenna (The Stockade)')
        hers = party_rows(her)
        take = [r for r in hers if r['key'] == 'dtake386']
        self.assertEqual(len(take), 1, [r['words'] for r in hers])
        self.assertTrue(take[0]['wait'])                                                  # waits for his share
        self.assertTrue(her.ev("NS.ask('Party', 'wantsQuest', 386)"))                     # taken at once
        self.assertFalse([r for r in hers if r['key'] == 'dpick386'])                     # never a walk to Berton
        order = go_order(me)
        self.assertTrue({387, 388} <= set(order), order)
        # JOURNEY-08o (12-17, "i'm on a BOAT to dalaran and the quests start in stormwind!?"): Councilman Millstipe in
        # Darkshire, far off the way from Westfall to its entrance in Stormwind, is on the trip all the same
        self.assertIn(377, order)
        self.assertFalse([r for r in mine if 'Left out' in (r.get('why') or '')])
        self.assertEqual(order, go_order(her))                                            # one order for both
        self.assertTrue(all(r.get('place') for r in mine if r['key'][:5] == 'dpick'))      # wherever each giver is

    def test_either_one_stops_it_for_both(self):
        self.pick(self.p.me)
        self.pick(self.p.her, 'false')
        self.assertIsNone(self.p.me.pyev("NS.ask('Party', 'go')"))
        self.assertIsNone(self.p.her.pyev("NS.ask('Party', 'go')"))
        self.assertTrue(any('stopped the trip to The Stockade' in c for c in self.p.me.pyev('fake.chat')))
        self.assertFalse([r for r in party_rows(self.p.me) if r['key'][:5] in ('dpick', 'dhelp', 'dtake', 'dgo')])

    def test_inside_it_waits_for_the_run_then_its_turn_ins_lead(self):                   # JOURNEY-08n (12-16)
        me = self.p.me
        self.pick(me)
        me.run("fake.instance = 'party'; fake.instanceInfo = {name = 'The Stockade', id = 34}")
        me.fire('PLAYER_ENTERING_WORLD', False, False)
        me.frame(3)
        self.assertTrue(me.pyev("NS.ask('Party', 'go')")['ran'])                         # kept (was: it ended)
        self.assertFalse([r for r in party_rows(me) if r['key'][:1] == 'd'])               # inside: the run's rows
        me.run("fake.questLog[1].complete = true")
        me.fire('QUEST_LOG_UPDATE')
        ent = me.pyev("NS.ask('Dungeons', 'entrance', 'The Stockade')")
        me.run("fake.instance = nil; fake.instanceInfo = nil; fake.pos = {map = %d, x = %s, y = %s}"
               % (ent['map'], ent['x'] / 100, ent['y'] / 100))
        me.fire('PLAYER_ENTERING_WORLD', False, False)
        self.settle()
        rows = [r for r in party_rows(me) if r['key'][:1] == 'd']
        self.assertEqual([r['key'] for r in rows], ['dturn386'], [r['words'] for r in rows])
        self.assertEqual(rows[0]['words'], 'Turn in What Comes Around... · Guard Berton, Redridge Mountains (The Stockade)')
        self.assertIn('After the run of The Stockade (JOURNEY-08n)', rows[0]['why'])
        me.run("table.remove(fake.questLog, 1); table.insert(fake.completed, 386)")
        me.fire('QUEST_TURNED_IN', 386, 300, 50)
        me.fire('QUEST_LOG_UPDATE')
        self.settle()
        self.assertIsNone(me.pyev("NS.ask('Party', 'go')"))
        said = [c.split('|r ', 1)[-1] for c in me.pyev('fake.chat') if 'Going to The Stockade together done' in c]
        self.assertEqual(said, ['Going to The Stockade together done: every quest of it is turned in (JOURNEY-08n).'])
        self.assertEqual(me.pyev('NS.errors') or [], [])


class GoTogetherNoShareTests(GoBase):
    # the game will not share Quell the Uprising (Warden Thelwater, outside The Stockade: on the way)
    me_more = '; ' + log_of((386, 387)) + '; fake.pushable = {[387] = false}'

    def test_a_quest_the_game_will_not_share_is_picked_up_at_its_giver(self):
        self.pick(self.p.me)
        self.assertFalse([r for r in party_rows(self.p.me) if r['key'] == 'dshare387'])
        helps = [r for r in party_rows(self.p.me) if r['key'] == 'dhelp387']
        self.assertTrue(helps and helps[0]['words'].startswith('Lenna picks up Quell the Uprising'), helps)   # JOURNEY-08b
        self.assertTrue(helps[0]['wait'])
        self.assertIsNone(helps[0].get('place'))                                         # never a walk of his
        self.assertTrue([r for r in party_rows(self.p.her) if r['key'] == 'dpick387'])   # she picks it up there
        self.assertEqual(go_order(self.p.me), go_order(self.p.her))


class GoOutOfTheWayTests(GoBase):
    # the game will not share What Comes Around: its giver, Guard Berton in Lakeshire, is far off the way
    me_more = '; fake.pushable = {[386] = false}'

    def test_a_pickup_far_off_the_way_is_on_the_trip_too(self):                            # JOURNEY-08o (12-17)
        self.pick(self.p.me)
        berton = [r for r in party_rows(self.p.her) if r['key'] == 'dpick386']
        self.assertTrue(berton and 'Guard Berton, Redridge Mountains' in berton[0]['words'], berton)
        self.assertTrue([r for r in party_rows(self.p.me) if r['key'] == 'dhelp386'])
        self.assertEqual(go_order(self.p.me), go_order(self.p.her))


# JOURNEY-08f (12-06, The Deadmines picked in Stormwind: "why aren't we doing the defias brotherhood quests for deadmines
# when i have chosen deadmines as the dungeon"): its step 1, talk to Wiley in Lakeshire, done in his log
HUMAN_18_ELWYNN = ("fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
                   "fake.pos = {map = 1429, x = 0.30, y = 0.70}")                     # out of a town
DEFIAS_1 = "{id = 65, title = 'The Defias Brotherhood', level = 18, complete = true, objs = {}}"
DEFIAS_5 = ("{id = 142, title = 'The Defias Brotherhood', level = 18, objs = {{type = 'item', "
            "text = 'A Mysterious Message: 0/1', numRequired = 1, numFulfilled = 0, finished = false}}}")


class GoChainTests(SquireCase):
    log = DEFIAS_1
    done = ''

    def setUp(self):
        setup = HUMAN_18_ELWYNN + '; fake.questLog = {' + self.log + '}' + self.done
        self.p = Pair(self, plugs=PLUGS, me_level=18, her_level=18, me_setup=setup, her_setup=setup)
        for c in (self.p.me, self.p.her):                 # Vendor's own trips (supplies, repair) are not this test's
            c.run("NS.setEnabled('Vendor', false)")
        GoBase.settle(self)
        self.p.me.run("NS.bus.publish('Companion.dungeon', {name = 'The Deadmines'})")
        GoBase.settle(self)

    def test_a_started_chains_step_off_the_way_is_on_the_trip(self):
        rows = party_rows(self.p.me)
        turn = [r for r in rows if r['key'] == 'dturn65']
        self.assertEqual(len(turn), 1, [r['words'] for r in rows])
        self.assertTrue(turn[0]['words'].startswith('Turn in The Defias Brotherhood · Wiley the Black, Redridge Mountains'
                                                     ' (step 1 of 6 for The Defias Brotherhood)'), turn[0]['words'])
        self.assertEqual(turn[0]['place']['map'], 1433)                                    # Lakeshire
        self.assertNotIn('The Defias Brotherhood (Wiley the Black', ' '.join(r.get('why') or '' for r in rows))
        self.assertFalse([r for r in rows if r['key'] == 'dgo'])
        self.assertEqual(self.p.me.pyev('NS.errors') or [], [])


class GoChainDoingTests(GoChainTests):
    log = DEFIAS_5
    done = '; fake.completed = {65, 132, 135, 141}'

    def test_a_started_chains_step_off_the_way_is_on_the_trip(self):
        rows = party_rows(self.p.me)
        do = [r for r in rows if r['key'] == 'ddo142']
        self.assertEqual(len(do), 1, [r['words'] for r in rows])
        self.assertEqual(do[0]['words'], 'A Mysterious Message · The Defias Brotherhood (step 5 of 6 for The Defias Brotherhood)')
        self.assertEqual(do[0]['place']['map'], 1436)                                      # Westfall
        self.assertFalse([r for r in rows if r['key'] == 'dgo'])                           # never in before it
        self.assertEqual(self.p.me.pyev('NS.errors') or [], [])


class GoEndsInsideTests(GoBase):
    def test_her_copy_telling_the_same_pick_again_never_starts_it_inside(self):          # JOURNEY-08g (12-06)
        me, her = self.p.me, self.p.her
        self.pick(me)
        me.run("fake.instance = 'party'; fake.instanceInfo = {name = 'The Stockade', id = 34}")
        me.fire('PLAYER_ENTERING_WORLD', False, False)
        me.frame(3)
        ran = me.pyev("NS.ask('Party', 'go')")['ran']                                    # JOURNEY-08n: in its run
        self.assertTrue(ran)
        her.run("NS.ask('Party link', 'sendGo', NS.ask('Party', 'go'))")                   # her copy tells it again
        self.settle()
        self.assertEqual(me.pyev("NS.ask('Party', 'go')")['ran'], ran)                   # the same run, never restarted
        self.assertFalse([r for r in party_rows(me) if r['key'][:5] in ('dpick', 'dhelp', 'dtake')])
        # out again, the same pick told again: still ended; a new pick of hers starts a new trip
        me.run("fake.instance = nil; fake.instanceInfo = nil")
        me.fire('PLAYER_ENTERING_WORLD', False, False)
        her.run("NS.ask('Party link', 'sendGo', NS.ask('Party', 'go'))")
        self.settle()
        self.assertIsNone(me.pyev("NS.ask('Party', 'go')"))
        me.advance(30)
        self.pick(her)
        self.assertEqual(me.pyev("NS.ask('Party', 'go')")['name'], 'The Stockade')
        self.assertEqual(me.pyev('NS.errors') or [], [])


class GoMeetTests(GoBase):
    """JOURNEY-08b (12-03: "you need to give lenna instructions on where to go")."""
    # she has every quest of it, and the game will not let her share them: his pickups are his own
    her_log = '; ' + log_of(STOCKADE) + '; fake.pushable = {[377] = false, [378] = false, [387] = false, [388] = false}'

    def test_with_nothing_of_her_own_left_she_meets_him_at_the_entrance(self):
        self.pick(self.p.me)
        hers = [r for r in party_rows(self.p.her) if r['key'][:1] == 'd']
        notes = [r for r in hers if r['key'][:5] == 'dhelp']
        self.assertTrue(notes and all(r['words'].startswith('Corwin picks up ') and r['wait'] for r in notes), hers)
        meet = [r for r in hers if r['key'] == 'dgo']
        self.assertEqual(meet[0]['words'], 'Meet Corwin at The Stockade entrance, Stormwind City', hers)
        self.assertEqual(meet[0]['place']['map'], 1453)
        self.assertIn('Corwin still picks up', meet[0]['why'])
        mine = [r for r in party_rows(self.p.me) if r['key'][:1] == 'd']
        self.assertFalse([r for r in mine if r['key'] == 'dgo'])                         # his own pickups first
        self.assertTrue([r for r in mine if r['key'][:5] == 'dpick' and r.get('place')])


class BreadcrumbTests(Base):
    def test_a_breadcrumb_is_no_quest_of_its_dungeon(self):                       # JOURNEY-08c (12-03)
        # "dungeon journal shows this as a breadcrumb quest completely OPTIONAL. can we NOT do the OPTIONAL QUESTS"
        self.assertTrue(self.s.pyev("(function() for _, q in ipairs(NS.DungeonData.dungeons['Excavation Site: Wetlands'].quests) "
                                    "do if q.id == 95737 then return q.crumb end end end)()"))
        ids = self.s.pyev("NS.ask('Dungeons', 'questIds', 'Excavation Site: Wetlands')")
        self.assertNotIn(95737, ids)                                   # Seeking Caitlin
        self.assertTrue(len(ids) >= 5, ids)
        self.assertNotIn(2041, self.s.pyev("NS.ask('Dungeons', 'questIds', 'The Deadmines')"))     # Speak with Shoni


class GoInTownTests(GoBase):
    """JOURNEY-08c (12-03, Astranaar: "i got all the way the f*** out to astranar and when i landed, i got this! NOTHING!")."""
    # in Stormwind, she in Westfall; their journey for two is here (no Sync to make, test_party's TownTests)
    me_more = "; fake.questLog = {}; fake.pos = {map = 1453, x = 0.60, y = 0.70}; " + JOURNEY2

    def test_in_a_town_his_own_pickups_lead_never_a_meeting_she_cannot_come_to(self):
        self.pick(self.p.me)
        rows = party_rows(self.p.me)
        self.assertFalse([r for r in rows if r['key'] == 'meet'], [r['words'] for r in rows])
        picks = [r for r in rows if r['key'][:5] == 'dpick']
        self.assertTrue(picks and picks[0]['place']['map'] == 1453, [r['words'] for r in rows])   # Stormwind's first


class GoInTownErrandsTests(GoBase):
    me_more = GoInTownTests.me_more.replace(JOURNEY2, '')          # the Sync row: a town stop of another's first

    def test_its_pickups_in_this_town_are_town_stops_beside_the_errands(self):
        self.pick(self.p.me)
        rows = party_rows(self.p.me)
        self.assertFalse([r for r in rows if r['key'] == 'meet'])
        picks = [r for r in rows if r['key'][:5] == 'dpick']
        self.assertTrue(picks, [r['words'] for r in rows])
        maps = [r['place']['map'] for r in picks]                    # JOURNEY-08o: this town's first, the far ones after
        self.assertEqual(maps, sorted(maps, key=lambda m: m != 1453), [r['words'] for r in picks])
        self.assertEqual(maps[0], 1453, [r['words'] for r in picks])


class GoTogetherAllInLogTests(GoBase):
    me_more = '; ' + log_of(STOCKADE)
    her_log = '; ' + log_of(STOCKADE)

    def test_all_in_both_logs_the_way_is_its_entrance(self):
        self.pick(self.p.me)
        for s in (self.p.me, self.p.her):
            rows = [r for r in party_rows(s) if r['key'][:1] == 'd']
            self.assertEqual(rows[0]['key'], 'dgo', [r['words'] for r in rows])
            self.assertTrue(rows[0]['words'].startswith('Go to The Stockade together with'))
            self.assertEqual(rows[0]['place']['map'], 1453)                          # its entrance, in Stormwind



class DungeonWayInTests(GoTogetherAllInLogTests):
    """ROUTE-25c (12-04, Excavation Site: Wetlands: "i need to be able to mark entrance for dungeons too because the
    waypoint you sent me was the entrance, but the entrance is far from where you get into the dungeon area")."""
    def dgo(self):
        return {r['key']: r for r in party_rows(self.p.me)}['dgo']

    def walk(self, m, x, y):
        self.p.me.run(f"fake.pos = {{map = {m}, x = {x}, y = {y}}}")
        self.p.me.fire('ZONE_CHANGED_NEW_AREA')
        self.p.me.advance(2)
        self.settle()

    def test_the_way_in_to_a_dungeon_is_marked_on_its_row_and_leads_while_outside(self):
        me = self.p.me
        self.pick(me)
        row = self.dgo()
        self.assertEqual(row['place']['map'], 1453)
        me.run("NS.__row = (function() for _, r in ipairs((NS.ask('Director', 'list'))) do "
               "if r.owner == 'Party' and r.key == 'dgo' then return r end end end)()")
        menu = me.pyev("NS.ask('Way in', 'rowMenu', NS.__row)") or {}
        self.assertEqual([i['id'] for i in menu.get('items') or []], ['mark'])
        self.walk(1453, 0.50, 0.66)                                    # where the way in starts, ~120 yd off its door
        me.run("NS.bus.publish('Companion.rowMenuPick', 'Way in', 'Party', 'dgo', 'mark')")
        me.frame(3)
        self.assertTrue(any('Entrance marked for The Stockade' in c and 'on to the dungeon' in c for c in me.pyev('fake.chat')))
        self.walk(1436, 0.30, 0.40)                                    # back out in Westfall: the way in leads
        row = self.dgo()
        self.assertTrue(row['words'].startswith('Entrance: Go to The Stockade together with'), row['words'])
        self.assertEqual((row['place']['map'], row['place']['x'], row['place']['y']), (1453, 50.0, 66.0))
        self.assertIn('ROUTE-25c', row['why'])
        self.walk(1453, 0.5002, 0.6601)                                # through it: the dungeon's own door leads
        ent = me.pyev("NS.ask('Way in', 'entrance', {dungeon = 'The Stockade'}, {map = 1453, x = 52.4, y = 70})")
        self.assertIsNone(ent)
        self.assertEqual(me.pyev('NS.errors') or [], [])



class SoloTripTests(SquireCase):
    """JOURNEY-08h (12-11, Brightwell in Stormwind beside Wilder Thistlenettle: "put it in dungeon mode for deadmines and
    its just doing nothing. i'm standing next to the quest giver that gives 2 deadmines quests")."""
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(HUMAN_18_ELWYNN + "; fake.me.level = 22; fake.pos = {map = 1453, x = 0.703, y = 0.408}; "
                   "fake.questLog = {" + DEFIAS_5 + "}; fake.completed = {65, 132, 135, 141}")
        self.s.login()
        self.s.advance(4)
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)
        ent = self.s.pyev("NS.ask('Dungeons', 'entrance', 'The Deadmines')")
        self.s.run("NS.bus.publish('Companion.dungeon', {name = 'The Deadmines', place = {map = %d, x = %s, y = %s}})"
                   % (ent['map'], ent['x'], ent['y']))
        self.s.advance(2)
        self.s.frame(3)

    def rows(self):
        return [r for r in self.s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Leveling']

    def test_its_quests_here_first_then_the_chains_step_then_the_entrance(self):
        keys = [r['key'] for r in self.rows()]
        self.assertEqual(keys[:2], ['dpick167', 'dpick168'], keys)                        # Wilder's two, here
        self.assertIn('dpick2040', keys)                                                # Underground Assault, Stormwind
        self.assertGreater(keys.index('ddo142'), keys.index('dpick2040'))               # Westfall after the town
        self.assertNotIn('dgo', keys)                                                   # never in before them
        lead = self.s.pyev("NS.ask('Director', 'leading')")
        self.assertEqual(lead['key'], 'dpick167')
        self.assertTrue(lead['words'].startswith('Pick up [20] Oh Brother... · Wilder Thistlenettle'), lead['words'])
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'hudQuest')")['line1'], 'Pick up [20] Oh Brother...')
        self.assertTrue(self.s.ev("NS.ask('Quests', 'wanted', 167)") or self.s.ev("NS.ask('Leveling', 'wantsQuest', 167)"))
        # both taken at Wilder: the trip moves on
        self.s.run("table.insert(fake.questLog, {id = 167, title = 'Oh Brother. . .', level = 20, objs = {}}); "
                   "table.insert(fake.questLog, {id = 168, title = 'Collecting Memories', level = 18, objs = {}})")
        self.s.fire('QUEST_ACCEPTED', 167)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['key'], 'dpick2040')   # the next stop
        keys = [r['key'] for r in self.rows()]
        self.assertFalse({'dpick167', 'dpick168'} & set(keys), keys)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class SoloInsideStepTests(SquireCase):
    """JOURNEY-08l (12-16, Brightwell in Menethil Harbor beside Caitlin Grassman, Excavation Site: Wetlands picked: "what
    is happening here these quests don't make any sense"): the To do led "Learn what happened to Ardin Grassman · Lost in
    the Thicket Things (step ? of ? for Heartwoven)" at Caitlin, 0 yd away; Ardin is inside the dungeon."""
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run("fake.me.level = 31; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Priest', 'PRIEST', 5}; "
                   "fake.pos = {map = 1437, x = 0.1188, y = 0.5882}; fake.completed = {}; "
                   "fake.questLog = {{id = 95647, title = 'Lost in the Thicket Things', level = 31, "
                   "objs = {{type = 'event', text = 'Learn what happened to Ardin Grassman', numRequired = 1, numFulfilled = 0, "
                   "finished = false}}}}")
        self.s.login()
        self.s.advance(4)
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)
        ent = self.s.pyev("NS.ask('Dungeons', 'entrance', 'Excavation Site: Wetlands')")
        self.s.run("NS.bus.publish('Companion.dungeon', {name = 'Excavation Site: Wetlands', place = {map = %d, x = %s, y = %s}})"
                   % (ent['map'], ent['x'], ent['y']))
        self.s.advance(2)
        self.s.frame(3)

    def rows(self):
        return [r for r in self.s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Leveling']

    def test_a_step_done_inside_waits_for_the_run_and_each_step_says_where_it_stands(self):
        rows = self.rows()
        by = {r['key']: r for r in rows}
        self.assertIn('ddo95647', by, [r['words'] for r in rows])
        do = by['ddo95647']
        self.assertEqual(do['words'], 'Learn what happened to Ardin Grassman · Lost in the Thicket Things (first, for Heartwoven)')
        self.assertEqual(do.get('wait'), 'In Excavation Site: Wetlands: on the run')
        self.assertFalse(do.get('place'), do)
        lead = self.s.pyev("NS.ask('Director', 'leading')")
        self.assertNotEqual(lead['key'], 'ddo95647', lead)
        words = [r['words'] for r in rows]
        self.assertFalse([w for w in words if 'step ?' in w or 'step 1 of 1 ' in w], words)
        self.assertTrue([w for w in words if w.startswith('Pick up') and 'Tramping Paws' in w
                         and w.endswith('(step 1 of 3 for Horrors in the Highland)')], words)
        self.assertTrue([w for w in words if 'Young Crocolisk Skins' in w and w.endswith('(first, for Highland Hides)')], words)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class SoloTripKeptWhileWorkedTests(SoloInsideStepTests):
    """JOURNEY-08m (12-16, Brightwell: "in between resets i think go to a dungeon dropped and i was doing regular quests
    thinking they were dungeon quests": the trip ended by itself 3 hours after the pick, Rethiel's chain half done)."""
    def test_its_hours_count_from_the_last_quest_worked_and_its_end_is_said(self):
        s = self.s
        self.assertTrue(s.pyev("NS.ask('Director', 'pin')"))
        s.advance(9000, dt=300)                                                          # 2.5 hours on
        s.run("table.insert(fake.questLog, {id = 276, title = 'Tramping Paws', level = 21, objs = {{type = 'monster', "
              "text = 'Mottled Raptor slain: 0/10', numRequired = 10, numFulfilled = 0, finished = false}}})")
        s.fire('QUEST_ACCEPTED', 276)
        s.fire('QUEST_LOG_UPDATE')
        s.advance(2)
        s.frame(2)
        s.advance(3600, dt=300)                                                          # 3.5 hours after the pick
        s.frame(2)
        self.assertTrue(s.pyev("NS.ask('Director', 'pin')"))                              # worked 1 hour ago: kept
        s.run("fake.questLog[#fake.questLog].objs[1].numFulfilled = 4; "
              "fake.questLog[#fake.questLog].objs[1].text = 'Mottled Raptor slain: 4/10'")
        s.fire('QUEST_LOG_UPDATE')
        s.advance(2)
        s.advance(9000, dt=300)                                                          # 2.5 hours after a kill
        s.frame(2)
        self.assertTrue(s.pyev("NS.ask('Director', 'pin')"))
        s.advance(3600, dt=300)                                                          # 3.5 hours idle: ended
        s.frame(2)
        self.assertFalse(s.pyev("NS.ask('Director', 'pin')"))
        said = [c for c in s.pyev('fake.chat') if 'Going to Excavation Site: Wetlands ended' in c]
        self.assertEqual(len(said), 1, said)
        self.assertEqual(s.pyev('NS.errors') or [], [])


class SoloAfterRunTests(SoloInsideStepTests):
    """JOURNEY-08n (12-16, Brightwell, Excavation Site: Wetlands: "what we need to do for "go to dungeon" is then after the
    dungeon turn in all the quests"; and "go to a dungeon dropped": a row clicked, or a pin of his on the map, ended the
    trip unsaid, the two sharing one place)."""
    def test_a_click_or_his_map_pin_never_ends_the_trip(self):
        s = self.s
        s.run("NS.bus.publish('Companion.pick', 'Leveling:dpick484')")
        s.frame(2)
        self.assertEqual(s.pyev("NS.ask('Director', 'pin')")['kind'], 'dungeon')       # kept (was: ended unsaid)
        self.assertEqual(s.pyev("NS.ask('Director', 'leading')")['id'], 'Leveling:dpick484')   # his click leads
        s.run('fake.pin = {map = 1437, x = 0.30, y = 0.30}')
        s.fire('USER_WAYPOINT_UPDATED')
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'leading')")['words'], 'Your map pin')       # UI-25: his pin first
        self.assertEqual(s.pyev("NS.ask('Director', 'pin')")['kind'], 'dungeon')
        s.run('fake.pin = nil')
        s.fire('USER_WAYPOINT_UPDATED')
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'pin')")['kind'], 'dungeon')
        self.assertEqual(s.pyev('NS.errors') or [], [])

    def test_after_the_run_its_turn_ins_lead_then_it_ends_and_says_so(self):
        s = self.s
        s.run('fake.maps[1437] = {0, -4904, -4525, -2148, -390}')                      # Wetlands (Shortest Path's Zones)
        ent = s.pyev("NS.ask('Dungeons', 'entrance', 'Excavation Site: Wetlands')")
        s.run("fake.pos = {map = %d, x = %s, y = %s}" % (ent['map'], ent['x'] / 100, ent['y'] / 100))
        s.fire('ZONE_CHANGED')
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'pin')")['kind'], 'dungeon')       # at its entrance: kept
        self.assertIn('At Excavation Site: Wetlands. After the run, its turn-ins lead (JOURNEY-08n).',
                      [c.split('|r ', 1)[-1] for c in s.pyev('fake.chat')])
        s.run("fake.instance = 'party'; fake.instanceInfo = {name = 'Excavation Site: Wetlands', id = 2998}")
        s.fire('PLAYER_ENTERING_WORLD', False, False)
        s.frame(3)
        self.assertTrue(s.pyev("NS.ask('Director', 'pin')")['ran'])
        self.assertFalse([r for r in self.rows() if r['key'][:1] == 'd'], [r['words'] for r in self.rows()])
        lead = s.pyev("NS.ask('Director', 'leading')")
        self.assertNotEqual((lead or {}).get('id'), 'Director:pin')                     # never the entrance, inside
        # the run: Ardin found, Heartwoven taken from him; Highland Hides 2 of 4
        s.run("fake.questLog[1].complete = true; fake.questLog[1].objs[1].finished = true; "
              "fake.questLog[1].objs[1].numFulfilled = 1; "
              "table.insert(fake.questLog, {id = 95809, title = 'Heartwoven', level = 31, complete = true, objs = {}}); "
              "table.insert(fake.questLog, {id = 98815, title = 'Highland Hides', level = 28, objs = {{type = 'item', "
              "text = 'Thicket Raptor Hide: 2/4', numRequired = 4, numFulfilled = 2, finished = false}}})")
        s.fire('QUEST_LOG_UPDATE')
        s.frame(2)
        s.run("fake.instance = nil; fake.instanceInfo = nil")
        s.fire('PLAYER_ENTERING_WORLD', False, False)
        s.advance(1)
        s.frame(3)
        rows = [r for r in self.rows() if r['key'][:1] == 'd']
        by = {r['key']: r for r in rows}
        self.assertEqual([r['key'] for r in rows], ['dturn95809', 'dleft98815', 'dleft95647'], [r['words'] for r in rows])
        self.assertEqual(by['dturn95809']['words'], 'Turn in [31] Heartwoven · Caitlin Grassman (Excavation Site: Wetlands)')
        self.assertFalse(by['dturn95809'].get('wait'))
        self.assertEqual(by['dleft98815']['words'], 'Thicket Raptor Hide 2/4 · Highland Hides · not finished in the run')
        self.assertEqual(by['dleft95647']['words'], 'Turn in [31] Lost in the Thicket Things · inside Excavation Site: Wetlands')
        self.assertTrue(by['dleft98815']['wait'] and by['dleft95647']['wait'])
        self.assertEqual(s.pyev("NS.ask('Director', 'leading')")['id'], 'Leveling:dturn95809')
        # dead after the run: quiet, back to his body first
        s.run('fake.me.dead = true')
        s.fire('PLAYER_DEAD')
        s.advance(3)
        s.frame(3)
        self.assertFalse([r for r in self.rows() if r['key'][:1] == 'd'])
        self.assertTrue(s.pyev("NS.ask('Director', 'pin')"))
        s.run('fake.me.dead = false')
        s.fire('PLAYER_ALIVE')
        s.advance(3)
        s.frame(3)
        self.assertEqual([r['key'] for r in self.rows() if r['key'][:1] == 'd'], ['dturn95809', 'dleft98815', 'dleft95647'])
        # Heartwoven turned in: nothing left to turn in; by the entrance it stays (back in, maybe), away it ends
        s.run("for i, e in ipairs(fake.questLog) do if e.id == 95809 then table.remove(fake.questLog, i) break end end; "
              "table.insert(fake.completed, 95809)")
        s.fire('QUEST_TURNED_IN', 95809, 300, 50)
        s.fire('QUEST_LOG_UPDATE')
        s.advance(3)
        s.frame(3)
        self.assertTrue(s.pyev("NS.ask('Director', 'pin')"))
        s.run("fake.pos = {map = 1437, x = 0.1188, y = 0.5882}")                      # back in Menethil
        s.fire('ZONE_CHANGED')
        s.advance(3)
        s.frame(3)
        self.assertFalse(s.pyev("NS.ask('Director', 'pin')"))
        said = [c.split('|r ', 1)[-1] for c in s.pyev('fake.chat') if 'Going to Excavation Site: Wetlands done' in c]
        self.assertEqual(said, ['Going to Excavation Site: Wetlands done: what was ready is turned in. Not finished in '
                                'the run, kept in your log for another run: Highland Hides, Lost in the Thicket Things '
                                '(JOURNEY-08n).'])
        self.assertEqual(s.pyev('NS.errors') or [], [])


class DalaranFromMenethilTests(SquireCase):
    """JOURNEY-08o (12-17, Brightwell at 28 on the boat from Menethil to Southshore, City of Dalaran picked: "wait a i minute
    i'm on a BOAT to dalaran and the quests start in stormwind!?"): A Green Sample (Shylamiir) and Power Overwhelming (High
    Sorcerer Andromath), both in Stormwind, were left out as off the way (JOURNEY-08d)."""
    def test_every_quest_of_it_wherever_its_giver_is(self):
        s = self.make(plugs=PLUGS + ['TaxiData'])
        s.run("fake.me.level = 28; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Priest', 'PRIEST', 5}; "
              "fake.maps[1416] = {0, -367, -2017, 1500, 783}; fake.maps[1424] = {0, -1733, -2133, 400, 1067}; "
              "fake.maps[1437] = {0, -4904, -4525, -2148, -390}; fake.pos = {map = 1437, x = 0.06, y = 0.58}")
        s.login()
        s.advance(4)
        s.run("for m in NS.each() do if m.name == 'Travel' then local t = m:charSaved(); "
              "t.known = {['Stormwind, Elwynn'] = true, ['Ironforge, Dun Morogh'] = true, "
              "['Menethil Harbor, Wetlands'] = true}; t.mapRead = true end end")
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.frame(2)
        ent = s.pyev("NS.ask('Dungeons', 'entrance', 'City of Dalaran')")
        s.run("NS.bus.publish('Companion.dungeon', {name = 'City of Dalaran', place = {map = %d, x = %s, y = %s}})"
              % (ent['map'], ent['x'], ent['y']))
        s.advance(2)
        s.frame(3)
        rows = [r for r in s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Leveling']
        words = [r['words'] for r in rows]
        self.assertEqual(sorted(r['key'] for r in rows if r['key'][:5] == 'dpick'), ['dpick92456', 'dpick92489'], words)
        self.assertTrue([w for w in words if w.startswith('Pick up [33] A Green Sample · Shylamiir, Stormwind City')], words)
        self.assertFalse([r for r in rows if 'Left out' in (r.get('why') or '')])
        self.assertEqual(s.pyev('NS.errors') or [], [])


class JournalOnlyNpcTests(SquireCase):
    """QUEST-10k (12-17, every dungeon checked after "what can i expect from ALL THE OTHER DUNGEONS?"): Forever's own NPCs
    QuestieDB has no record of (Archmage Lan'dalock by the Violet Hold in Dalaran, the Ursolan bears in Azshara) were "?"
    as givers and their turn-ins "inside" after the run; and a dungeon's other maps (Blackrock Depths Shadowforge City)
    counted as outside it."""
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.login()

    def after(self, name, ids):
        who = ("{level = 60, side = 'A', raceId = 1, classId = 5, class = 'PRIEST', done = {}, inLog = {%s}, log = {%s}}"
               % (', '.join('[%d] = true' % i for i in ids), ', '.join('[%d] = {complete = true}' % i for i in ids)))
        return self.s.pyev("NS.ask('Dungeons', 'afterRun', %r, %s)" % (name, who))

    def test_the_journal_names_the_giver_and_places_the_turn_in(self):
        st = self.s.pyev("NS.ask('Dungeons', 'state', 'Razorfen Downs', 96773, {level = 41, side = 'A', raceId = 1, "
                         "classId = 5, class = 'PRIEST', done = {}, inLog = {}, log = {}})")
        self.assertEqual(st['giver']['name'], "Archmage Lan'dalock")
        out = self.after('Razorfen Downs', [96773, 3525])
        turns = {t['id']: t for t in out.get('turns') or []}
        self.assertEqual(turns[96773]['giver'], "Archmage Lan'dalock")
        self.assertEqual((turns[96773]['place']['map'], turns[96773]['place']['x']), (1416, 15.4))
        self.assertEqual([l['id'] for l in out.get('left') or []], [3525])                 # Belnistrasz's brazier: inside
        bm = {t['id']: t for t in self.after('Blackmaw Hold', [92070, 92066]).get('turns') or []}
        self.assertEqual((bm[92070]['giver'], bm[92070]['place']['map']), ('Unele', 1447))  # "(43.4, 17.4)" in Azshara
        self.assertEqual(bm[92066]['giver'], 'Lorekeeper Nok')
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_turn_in_on_another_map_of_the_dungeon_is_inside_it(self):
        out = self.after('Blackrock Depths', [4201, 3802])
        self.assertEqual([l['id'] for l in out.get('left') or []], [4201])               # Mistress Nagmara, Shadowforge City
        turns = {t['id']: t for t in out.get('turns') or []}
        self.assertEqual(turns[3802]['giver'], 'Franclorn Forgewright')                   # by Blackrock Mountain's statue


class TownOnTheWayTests(SquireCase):
    """JOURNEY-08i (12-14, Idlewood picking Gnomeregan in Stormwind: "dungeon journal says there are NINE quests ... is it
    going to have me pick up all the quests?"): the trip left Ironforge's three givers out as off the straight way from
    Stormwind, though the way there flies through Ironforge."""
    def setUp(self):
        self.s = self.make(plugs=PLUGS + ['TaxiData'])
        self.s.run("fake.me.level = 30; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
                   "fake.maps[1426] = {0, -7160, -3123, -3877, 1802}; fake.maps[1455] = {0, -5096, -1294, -4570, -580}; "
                   "fake.pos = {map = 1453, x = 0.611, y = 0.712}")                # Stormwind's Dwarven District
        self.s.login()
        self.s.advance(4)
        self.s.run("for m in NS.each() do if m.name == 'Travel' then local s = m:charSaved(); "
                   "s.known = {['Stormwind, Elwynn'] = true, ['Ironforge, Dun Morogh'] = true}; s.mapRead = true end end")
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)
        ent = self.s.pyev("NS.ask('Dungeons', 'entrance', 'Gnomeregan')")
        self.s.run("NS.bus.publish('Companion.dungeon', {name = 'Gnomeregan', place = {map = %d, x = %s, y = %s}})"
                   % (ent['map'], ent['x'], ent['y']))
        self.s.advance(2)
        self.s.frame(3)

    def test_the_towns_a_flight_passes_are_on_the_way(self):
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Leveling']
        keys = [r['key'] for r in rows if r['key'].startswith('dpick')]
        ironforge = {'dpick2922', 'dpick2924', 'dpick2930'}                 # Tinkmaster, Klockmort, Castpipe
        self.assertTrue(ironforge <= set(keys), keys)
        self.assertEqual(keys[0], 'dpick2928', keys)                        # Shoni, here in Stormwind, first
        self.assertEqual(keys[-1], 'dpick2926', keys)                       # Ozzie in Kharanos after Ironforge
        self.assertFalse([r for r in rows if 'Left out' in (r.get('why') or '')], [r.get('why') for r in rows])
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


# JOURNEY-08j, 08k, QUEST-15l (12-14, Idlewood and Lenna in Kharanos, Gnomeregan picked for both: "IF WE ARE going to a
# dungeon then get rid of the JOURNEY to Stranglethorn stuff ... and i had to click manually on the Pick up Gnogaine",
# "its having us pick up a quest we just picked up, Gnogaine", "its having me abandon dungeon quests i just picked up")
def _q(i, t, lvl, objs=''):
    return "{id = %d, title = %r, level = %d, objs = {%s}}" % (i, t, lvl, objs)


GNOME_LOG = [_q(2922, "Save Techbot's Brain!", 26), _q(2930, 'Data Rescue', 30), _q(2924, 'Essential Artificials', 30),
             _q(2928, 'Gyrodrillmatic Excavationators', 30), _q(2929, 'The Grand Betrayal', 35)]
GNOGAINE = _q(2926, 'Gnogaine', 27, "{type = 'item', text = 'Full Leaden Collection Phial: 0/1', numRequired = 1, "
                                    "numFulfilled = 0, finished = false}")
AT_KHARANOS = ("fake.me.race = {'Dwarf', 'Dwarf', 3}; fake.me.class = {'Hunter', 'HUNTER', 3}; "
               "fake.maps[1426] = {0, -7160, -3123, -3877, 1802}; fake.pos = {map = 1426, x = 0.462, y = 0.474}")
Q_DROPS = "(function() local Q for m in NS.each() do if m.name == 'Quests' then Q = m end end return Q.drops() end)()"


def gnome_log(*more):
    return 'fake.questLog = {' + ', '.join(GNOME_LOG + list(more)) + '}'


class GoDungeonOnlyTests(SquireCase):
    def setUp(self):
        setup = AT_KHARANOS + '; ' + gnome_log()
        self.p = Pair(self, plugs=PLUGS, me_level=34, her_level=36, me_setup=setup + '; ' + JOURNEY2, her_setup=setup)
        GoBase.settle(self)
        me = self.p.me
        self.journey_before = [r['key'] for r in party_rows(me) if r['key'].startswith('step')]
        ent = me.pyev("NS.ask('Dungeons', 'entrance', 'Gnomeregan')")
        me.run("NS.bus.publish('Companion.dungeon', {name = 'Gnomeregan', place = {map = %d, x = %s, y = %s}})"
               % (ent['map'], ent['x'], ent['y']))
        GoBase.settle(self)

    def take_gnogaine(self):
        for s in (self.p.me, self.p.her):
            s.run(gnome_log(GNOGAINE))
            s.fire('QUEST_ACCEPTED', 2926)
            s.fire('QUEST_LOG_UPDATE')
        for _ in range(2):
            self.p.me.advance(2)
            GoBase.settle(self)

    def test_only_the_dungeons_rows_and_the_to_do_is_its(self):
        me = self.p.me
        self.assertTrue(self.journey_before)                          # the journey together was listed before the pick
        keys = [r['key'] for r in party_rows(me)]
        self.assertEqual(keys, ['line', 'dpick2926'], keys)            # JOURNEY-08j: no journey, no Sync, nothing later
        self.assertEqual((me.pyev("NS.ask('Director', 'leading')") or {}).get('key'), 'dpick2926')
        where = me.pyev("NS.ask('Party', 'where')")
        self.assertEqual((where['label'], where['head']), ('DUNGEON', 'Gnomeregan'))
        self.assertEqual(me.pyev("NS.ask('Party', 'hudQuest')")['q'], 2926)
        self.assertEqual(me.pyev('NS.errors') or [], [])

    def test_a_pickup_made_is_never_asked_again(self):
        self.take_gnogaine()
        me = self.p.me
        keys = [r['key'] for r in party_rows(me)]
        self.assertNotIn('dpick2926', keys)                            # JOURNEY-08k: the order kept was of the pickup
        self.assertIn('ddo2926', keys)
        self.assertEqual((me.pyev("NS.ask('Director', 'leading')") or {}).get('key'), 'ddo2926')
        self.assertEqual(me.pyev("{NS.ask('Party', 'current')}"), [2926, 'obj'])
        self.assertEqual(me.pyev('NS.errors') or [], [])

    def test_stopped_the_journey_comes_back(self):
        self.p.me.run("NS.bus.publish('Companion.dungeon', false)")
        GoBase.settle(self)
        keys = [r['key'] for r in party_rows(self.p.me)]
        self.assertTrue([k for k in keys if k.startswith('step')], keys)
        self.assertIsNone((self.p.me.pyev("NS.ask('Party', 'where')") or {}).get('label'))


class DungeonQuestsKeptTests(SquireCase):
    """QUEST-15l: alone, Save Techbot's Brain! (26) at 34 is let go (QUEST-15j) unless Gnomeregan is his trip or he took
    it in the last hour."""
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run("fake.me.level = 34; " + AT_KHARANOS + '; ' + gnome_log())
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)

    def drops(self):
        return [d['id'] for d in self.s.pyev(Q_DROPS) or []]

    def test_his_trips_dungeon_keeps_its_quests(self):
        self.assertIn(2922, self.drops())                              # QUEST-15j stands with no trip
        ent = self.s.pyev("NS.ask('Dungeons', 'entrance', 'Gnomeregan')")
        self.s.run("NS.bus.publish('Companion.dungeon', {name = 'Gnomeregan', place = {map = %d, x = %s, y = %s}})"
                   % (ent['map'], ent['x'], ent['y']))
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn(2922, self.drops())
        self.assertNotIn(2926, self.drops())
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Leveling']
        self.assertTrue(rows and all(r['key'][:1] == 'd' for r in rows), [r['key'] for r in rows])   # JOURNEY-08j
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'where')")['label'], 'DUNGEON')
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_one_just_taken_is_kept_for_an_hour(self):
        self.s.run(gnome_log(GNOGAINE))
        self.s.fire('QUEST_ACCEPTED', 2926)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn(2926, self.drops())                           # Gnogaine (27): taken just now
        self.s.run("NS.ask('Pace', 'record').quests[2926].accT = NS.game.time() - 2 * 3600")
        self.assertIn(2926, self.drops())
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


if __name__ == '__main__':
    unittest.main()


WETLANDS_STEP = ("{kind = 'obj', q = 288, title = 'The Third Fleet', what = 'Stuff', okind = 'item', map = 1437, x = 30, "
                 "y = 30, t = 100, lvl = 31}")


class DungeonModeTests(SquireCase):
    """DUNGEON-08 (12-17: "we almost just need a Dungeon mode button on the companion like the farming/free play. because
    it needs to just STAY in dungeon mode when i'm IN the dungeon and not show my other quests from leveling"): inside the
    dungeon, and dead after its run, the trip gave the list back to the journey (JOURNEY-08n's quiet run)."""
    def setUp(self):
        s = self.s = self.make(plugs=PLUGS)
        s.run("fake.me.level = 31; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Priest', 'PRIEST', 5}; "
              "fake.pos = {map = 1437, x = 0.1188, y = 0.5882}; fake.completed = {}; "
              "fake.questLog = {{id = 288, title = 'The Third Fleet', level = 31, objs = {{type = 'item', "
              "text = 'Stuff: 0/1', numRequired = 1, numFulfilled = 0, finished = false}}}}")
        s.run("NS.journeys = {['Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'] = {stamp = 31, made = 100, from = {level = 31, "
              "xp = 100}, to = 32, visits = {{map = 1437, zone = 'Wetlands', lvlIn = 31, lvlOut = 32, mins = 30, "
              "steps = {%s}}}}}" % WETLANDS_STEP)
        s.login()
        s.advance(4)
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.frame(3)

    def rows(self):
        return self.s.pyev("(NS.ask('Director', 'list'))") or []

    def owners(self):
        return {(r['owner'], r['key']) for r in self.rows()}

    def go_in(self):
        self.s.run("fake.instance = 'party'; fake.instanceInfo = {name = 'Excavation Site: Wetlands', id = 2998}")
        self.s.fire('PLAYER_ENTERING_WORLD', False, False)
        self.s.advance(1)
        self.s.frame(3)

    def come_out(self):
        self.s.run("fake.instance = nil; fake.instanceInfo = nil")
        self.s.fire('PLAYER_ENTERING_WORLD', False, False)
        self.s.advance(3)
        self.s.frame(3)

    def said(self, words):
        return [c.split('|r ', 1)[-1] for c in self.s.pyev('fake.chat') if words in c]

    def test_going_in_with_none_picked_holds_the_list_then_ends_out_again(self):     # DUNGEON-08b
        before = self.owners()
        self.assertIn(('Leveling', 'step1'), before)                                    # the journey's step
        self.assertIn(('Class kit', 'classQuest'), before)                              # a class quest to pick up
        self.go_in()
        self.assertEqual(self.owners(), {('Leveling', 'inDungeon')}, [r['words'] for r in self.rows()])
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'where')")['label'], 'DUNGEON')
        pick = self.s.pyev("NS.ask('Director', 'dungeon')")
        self.assertEqual((pick['name'], pick['auto']), ('Excavation Site: Wetlands', True))
        self.assertEqual(self.said('Dungeon mode on'), ['In Excavation Site: Wetlands: Dungeon mode on. Its run leads; '
                                                        'out again, its turn-ins. The Dungeon button stops it.'])
        self.come_out()
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'dungeon')"))                 # nothing of it to turn in
        self.assertEqual(self.said('Out of Excavation Site'), ['Out of Excavation Site: Wetlands: none of its quests '
                                                               'to turn in. Dungeon mode off (DUNGEON-08b).'])
        self.assertTrue({('Leveling', 'step1'), ('Class kit', 'classQuest')} <= self.owners())   # the journey back
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_picked_dungeon_holds_the_list_inside_and_dead_after_its_run(self):     # DUNGEON-08a
        s = self.s
        ent = s.pyev("NS.ask('Dungeons', 'entrance', 'Excavation Site: Wetlands')")
        s.run("NS.bus.publish('Companion.dungeon', {name = 'Excavation Site: Wetlands', place = {map = %d, x = %s, y = %s}})"
              % (ent['map'], ent['x'], ent['y']))
        s.advance(2)
        s.frame(3)
        self.assertFalse({('Leveling', 'step1'), ('Class kit', 'classQuest')} & self.owners())   # JOURNEY-08j, held too
        self.go_in()
        self.assertEqual(self.owners(), {('Leveling', 'inDungeon')}, [r['words'] for r in self.rows()])
        self.assertFalse(s.pyev("NS.ask('Director', 'dungeon')").get('auto'))           # his own pick, kept
        self.assertIsNone(s.pyev("NS.ask('Leveling', 'hudQuest')"))                     # never the journey's step
        s.run("table.insert(fake.questLog, {id = 95809, title = 'Heartwoven', level = 31, complete = true, objs = {}})")
        s.fire('QUEST_LOG_UPDATE')
        s.frame(2)
        self.come_out()
        self.assertEqual([r['key'] for r in self.rows() if r['owner'] == 'Leveling'], ['dturn95809'])
        s.run('fake.me.dead = true')
        s.fire('PLAYER_DEAD')
        s.advance(3)
        s.frame(3)
        self.assertEqual(self.owners(), {('Leveling', 'bodyFirst')}, [r['words'] for r in self.rows()])
        self.assertEqual(s.pyev("NS.ask('Leveling', 'where')")['lines'],
                         ['Now: Excavation Site: Wetlands · back to your body, then its turn-ins'])
        s.run('fake.me.dead = false')
        s.fire('PLAYER_ALIVE')
        s.advance(3)
        s.frame(3)
        self.assertEqual([r['key'] for r in self.rows() if r['owner'] == 'Leveling'], ['dturn95809'])
        self.assertEqual(s.pyev('NS.errors') or [], [])

    def test_dungeon_farming_and_free_play_are_one_at_a_time(self):                 # DUNGEON-08c
        s = self.s
        ent = s.pyev("NS.ask('Dungeons', 'entrance', 'Excavation Site: Wetlands')")
        pick = ("NS.bus.publish('Companion.dungeon', {name = 'Excavation Site: Wetlands', place = {map = %d, x = %s, y = %s}})"
                % (ent['map'], ent['x'], ent['y']))
        s.run(pick)
        s.frame(3)
        s.run("NS.bus.publish('Companion.mode', 'Farming', true)")
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'activity')"), 'Farming')
        self.assertIsNone(s.pyev("NS.ask('Director', 'dungeon')"))
        self.assertEqual(self.said('No more trip'), ['No more trip to Excavation Site: Wetlands: Farming is on.'])
        s.run(pick)
        s.frame(3)
        self.assertIsNone(s.pyev("NS.ask('Director', 'activity')"))
        self.assertEqual(s.pyev("NS.ask('Director', 'mode')"), 'Leveling')
        self.assertEqual(self.said('Farming off'), ['Farming off: Excavation Site: Wetlands leads.'])
        self.assertEqual(s.pyev('NS.errors') or [], [])

    def test_on_the_crafting_side_a_picked_dungeon_leads_this_character(self):      # DUNGEON-08c
        s = self.s
        s.run("for m in NS.each() do if m.name == 'Crafting' then m.answers.on = function() return true end end end")
        s.run("NS.bus.publish('Crafting.changed')")
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'mode')"), 'Crafting')
        ent = s.pyev("NS.ask('Dungeons', 'entrance', 'Excavation Site: Wetlands')")
        s.run("NS.bus.publish('Companion.dungeon', {name = 'Excavation Site: Wetlands', place = {map = %d, x = %s, y = %s}})"
              % (ent['map'], ent['x'], ent['y']))
        s.advance(2)
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'mode')"), 'Leveling')
        self.assertTrue([r for r in self.rows() if r['owner'] == 'Leveling' and r['key'][:1] == 'd'])
        s.run("NS.bus.publish('Companion.dungeon', false)")
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'mode')"), 'Crafting')               # the push again
        self.assertEqual(s.pyev('NS.errors') or [], [])


class GoInsideUnpickedTests(GoBase):
    def test_going_in_together_with_none_picked_holds_his_list_his_copy_only(self):   # DUNGEON-08b
        me, her = self.p.me, self.p.her
        me.run("fake.instance = 'party'; fake.instanceInfo = {name = 'The Stockade', id = 34}")
        me.fire('PLAYER_ENTERING_WORLD', False, False)
        self.settle()
        g = me.pyev("NS.ask('Party', 'go')")
        self.assertEqual((g['name'], g['auto']), ('The Stockade', True))
        self.assertTrue(g['ran'])
        self.assertIsNone(her.pyev("NS.ask('Party', 'go')"))                            # never told: hers picks it going in
        self.assertFalse([r for r in party_rows(me) if r['key'][:4] == 'step'], [r['words'] for r in party_rows(me)])
        self.assertEqual(me.pyev("NS.ask('Party', 'where')")['label'], 'DUNGEON')
        me.run("fake.questLog[1].complete = true")
        me.fire('QUEST_LOG_UPDATE')
        ent = me.pyev("NS.ask('Dungeons', 'entrance', 'The Stockade')")
        me.run("fake.instance = nil; fake.instanceInfo = nil; fake.pos = {map = %d, x = %s, y = %s}"
               % (ent['map'], ent['x'] / 100, ent['y'] / 100))
        me.fire('PLAYER_ENTERING_WORLD', False, False)
        self.settle()
        self.assertEqual([r['key'] for r in party_rows(me) if r['key'][:1] == 'd'], ['dturn386'])
        self.assertEqual(me.pyev('NS.errors') or [], [])
