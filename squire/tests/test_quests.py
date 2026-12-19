"""Quests (squire/spec/leveling.md, "Quests"): the "Not here" marks every pickup honours (QUEST-22, 22a..d, QUEST-21's
"no such quest"), letting quests go and the full log (QUEST-15, 15a..d), the quest items kept, started and used (BAG-05,
BAG-06, QUEST-01, 01a, 06e), their leftovers (QUEST-16), and what the quests ask him to bring (PROF-22, QUEST-11, 11c)."""
import unittest

from harness import SquireCase
from test_leveling import JOURNEY, ME

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
OTHER = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
LOG_33 = ("{id = 33, title = 'Wolves Across the Border', level = 2, objs = {{type = 'item', text = 'Tough Wolf Meat: 0/8', "
          "numRequired = 8, numFulfilled = 0, finished = false}}}")
LOG_7E = ("{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {{type = 'monster', text = 'Kobold Vermin slain: 3/10', "
          "numRequired = 10, numFulfilled = 3, finished = false}}}")
LOG_86 = ("{id = 86, title = 'Pie for Billy', level = 6, objs = {{type = 'item', text = 'Chunk of Boar Meat: 1/4', "
          "numRequired = 4, numFulfilled = 1, finished = false}}}")
WOLF_MEAT = "fake.items[750] = {'Tough Wolf Meat', 'l', 1, 1, 0, 'Quest', 'Quest', 20, '', 0, %d, 12, 0}"
BOAR_MEAT = "fake.items[769] = {'Chunk of Boar Meat', 'l', 1, 1, 0, 'Trade Goods', 'Meat', 20, '', 0, 4, 7, 0}"
STRINGY = "fake.items[2672] = {'Stringy Wolf Meat', 'l', 1, 1, 0, 'Trade Goods', 'Meat', 20, '', 0, 2, 7, 0}"


class Base(SquireCase):
    ui = False
    level = 2
    imported = None
    plugs = PLUGS
    before_login = ''

    def setUp(self):
        self.s = self.make(plugs=self.plugs, ui=self.ui)
        if self.imported:
            self.s.module(self.imported, name='Data/Import.lua')
        self.s.run(f'fake.me.level = {self.level}; fake.me.xp = 100; fake.me.xpMax = 400')
        self.s.run('fake.pos = {map = 1429, x = 0.4892, y = 0.4170}; fake.bags = {[0] = {size = 16, items = {}}}')
        self.s.run(JOURNEY)
        self.s.run("fake.npc(197, 'Marshal McBride')")
        if self.before_login:
            self.s.run(self.before_login)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def log(self, *entries):
        self.s.run('fake.questLog = {{header = true, title = "Elwynn Forest"}, ' + ', '.join(entries) + '}')
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(1)                       # OTHER-11v: the quest rows follow a burst half a second after its last
        self.s.frame(3)

    def mode(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(3)

    def rows(self):
        return [(r['words'], r.get('wait')) for r in (self.s.pyev("(NS.ask('Director', 'list'))") or [])]

    def quest_rows(self):
        # JOURNEY-10b (12-02): with every step greyed the plan is done and the To do leads with the new path's Sync
        return [r for r in self.rows() if not r[0].startswith('Sync ')]

    def needs(self, owner='Quests'):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == owner}

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])

    def menu(self, owner, key):
        return self.s.pyev(f"NS.ask('Quests', 'rowMenu', {{owner = '{owner}', key = '{key}'}})")

    def pick(self, owner, key, choice):
        self.s.run(f"NS.bus.publish('Companion.rowMenuPick', 'Quests', '{owner}', '{key}', '{choice}')")
        self.s.frame(3)

    def press(self, key):
        self.s.run(f"NS.bus.publish('Director.pressed', 'Quests', '{key}', 'Quick')")
        self.s.frame(3)

    def acts(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or [])]

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(4)

    def errors(self):
        self.assertEqual(self.s.pyev('NS.errors'), [])


class NotHereTests(Base):
    def test_the_menu_marks_the_giver_and_every_step_there_greys_in_place(self):
        self.mode()
        m = self.menu('Leveling', 'step2')
        self.assertEqual(m['title'], ['Kobold Camp Cleanup', 'Marshal McBride'])             # QUEST-22d
        self.assertEqual([i['words'] for i in m['items']], ['Not here', 'Here, but no such quest'])
        self.pick('Leveling', 'step2', 'notHere')
        quick = self.s.pyev("({NS.ask('Director', 'list')})[3]")                          # JOURNEY-10b: a new path,
        self.assertTrue(quick['words'].startswith('Sync 1 of 2'), quick)                    # the Quick's (JOURNEY-19i)
        rows = self.quest_rows()
        self.assertEqual(rows[0], ('Turn in [1] A Threat Within · Marshal McBride',
                                   'Not here now: marked so (right-click if they come back)'))
        self.assertEqual(rows[1], ('Pick up [2] Kobold Camp Cleanup · Marshal McBride', 'Not here: marked (right-click if they come back)'))
        self.assertNotIn('Kobold Vermin · [2] Kobold Camp Cleanup', [w for w, _ in rows])        # its quest's work waits behind it
        self.assertIn('Not here: Marshal McBride is left out for an hour', self.chat())
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notHere', 197)"))
        self.assertEqual(self.menu('Leveling', 'step2')['items'][0]['words'], "They're back")
        self.pick('Leveling', 'step2', 'back')
        self.assertEqual(self.quest_rows()[1], ('Pick up [2] Kobold Camp Cleanup · Marshal McBride', None))
        self.assertIn('Marshal McBride: marked here again', self.chat())
        notes = [n['kind'] for n in self.s.pyev("NS.ask('Quests', 'notes')")]
        self.assertEqual(notes, ['notHere', 'back'])
        self.errors()

    def test_a_mark_lasts_an_hour_and_twice_in_a_week_until_its_nameplate_is_seen(self):
        # QUEST-22g (12-02, the Night Watch Guards "at random locations": "it should probably just be for like an hour")
        self.mode()
        self.pick('Leveling', 'step2', 'notHere')
        self.s.run('fake.epoch = fake.epoch + 1800')
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notHere', 197)"))                        # half an hour: still out
        self.s.run('fake.epoch = fake.epoch + 2400')
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 197)"))                       # past the hour: back
        self.pick('Leveling', 'step2', 'notHere')
        self.assertIn('until you see them again (missed twice)', self.chat())
        self.s.run('fake.epoch = fake.epoch + 3 * 86400')
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notHere', 197)"))
        self.s.run("fake.addPlate('nameplate3', 197, {name = 'Marshal McBride'})")
        self.s.frame(3)
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 197)"))
        self.assertIn('Marshal McBride is here after all', self.chat())

    def test_standing_at_the_spot_without_its_nameplate_offers_not_here(self):    # QUEST-22a, 22e (12-02)
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.s.frame(3)
        self.assertEqual(self.rows()[0][0], 'Pick up [2] Kobold Camp Cleanup · Marshal McBride')
        self.s.run("fake.addPlate('nameplate1', 6, {name = 'Kobold Vermin', hostile = true})")
        self.s.advance(5)
        self.assertNotIn('notHere', self.needs())
        self.s.advance(6)
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 197)"))                 # nothing marked on its own
        offer = self.needs()['notHere']
        self.assertEqual((offer['words'], offer['quick']), ('Not here: Marshal McBride', True))
        self.s.run("for m in NS.each() do if m.name == 'Bags' then "                  # another quick thing waits too
                   "m:need('testQuick', {words = 'Put on a test tunic', quick = true, urgency = 'now'}) end end")
        self.s.frame(3)
        self.assertEqual(self.s.ev("(function() local _, _, q = NS.ask('Director', 'list'); return q and q.words end)()"),
                         'Not here: Marshal McBride')                                    # the moment's goes first
        self.s.run("NS.bus.publish('Director.pressed', 'Quests', 'notHere')")         # his press marks it
        self.s.frame(2)
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notHere', 197)"))
        self.assertIn('Not here: Marshal McBride is left out for an hour', self.chat())
        self.assertNotIn('notHere', self.needs())
        self.s.run("fake.addPlate('nameplate2', 197, {name = 'Marshal McBride'})")
        self.s.frame(2)
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 197)"))

    def test_the_offer_goes_when_the_npc_shows(self):                              # QUEST-22e
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.s.frame(3)
        self.s.run("fake.addPlate('nameplate1', 6, {name = 'Kobold Vermin', hostile = true})")
        self.s.advance(11)
        self.assertIn('notHere', self.needs())
        self.s.run("fake.addPlate('nameplate2', 197, {name = 'Marshal McBride'})")    # killed and back
        self.s.frame(2)
        self.assertNotIn('notHere', self.needs())
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 197)"))

    def test_his_own_nameplate_in_view_is_no_absence(self):
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.s.run("fake.addPlate('nameplate1', 197, {name = 'Marshal McBride'}); fake.addPlate('nameplate2', 6, {hostile = true})")
        self.s.advance(12)
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 197)"))

    def test_no_such_quest_leaves_it_out_until_his_next_level(self):              # QUEST-22b, QUEST-21
        self.mode()
        self.pick('Leveling', 'step2', 'notOffered')
        self.assertNotIn('Pick up [2] Kobold Camp Cleanup · Marshal McBride', [w for w, _ in self.rows()])
        self.assertIn('Not offered: Kobold Camp Cleanup is left out for you until your next level', self.chat())
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.s.frame(3)
        self.assertIn('Pick up [2] Kobold Camp Cleanup · Marshal McBride', [w for w, _ in self.rows()])


class WindowOfferTests(Base):
    """QUEST-21, 21b (rebuilt 12-01: Shoni the Shilent's window offered only Underground Assault and the To do's "Pick up
    Gyrodrillmatic Excavationators" stood on; "there's NOTHING to pick up here")."""

    def setUp(self):
        super().setUp()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)                  # Kobold Camp Cleanup is offered to him now
        self.s.advance(1)

    def page(self, quest, title):
        self.s.run(f"fake.offered = {quest}; GetTitleText = function() return '{title}' end")
        self.s.fire('QUEST_DETAIL')
        self.s.frame(2)

    def test_a_page_of_another_quest_marks_the_expected_one_not_offered(self):
        self.page(33, 'Wolves Across the Border')
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notOffered', 7)"))
        self.assertIn('Marshal McBride does not offer Kobold Camp Cleanup now (offered: Wolves Across the Border)', self.chat())
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notOffered', 15)"))   # its earlier step is not done: not expected

    def test_a_list_without_it_marks_it_and_a_page_right_after_a_list_is_not_checked(self):
        self.s.run("fake.gossip = {active = {}, available = {{questID = 7, title = 'Kobold Camp Cleanup', questLevel = 2}}}")
        self.s.fire('GOSSIP_SHOW')
        self.s.frame(2)
        self.page(33, 'Wolves Across the Border')                           # picked from the list: checked there
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notOffered', 7)"))
        self.s.advance(61)
        self.s.run("fake.gossip = {active = {}, available = {{questID = 33, title = 'Wolves Across the Border', questLevel = 2}}}")
        self.s.fire('GOSSIP_SHOW')
        self.s.frame(2)
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notOffered', 7)"))

    def test_another_npcs_window_marks_nothing(self):
        self.s.run("fake.npc(196, 'Eagan Peltskinner')")
        self.page(33, 'Wolves Across the Border')
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notOffered', 7)"))

    # QUEST-21g (12-13, Nek'rosh's Gambit marked not here at Captain Stoutfist while From the Ashes, which it needs, was in
    # his log; "why is it showing up again after a new route calculation?"): a mark made while a quest it needs was not
    # done goes once that quest is turned in; one made with them done stays
    def test_a_mark_made_before_its_earlier_quest_was_done_lapses_when_it_is(self):
        mark = "for m in NS.each() do if m.name == 'Quests' then m.markNotOffered(%d, 197) end end"
        self.s.run(mark % 15)                                            # Investigate Echo Ridge: needs 7, not done
        self.s.run(mark % 7)                                             # Kobold Camp Cleanup: 783 done
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notOffered', 15)"))
        self.s.fire('QUEST_TURNED_IN', 7, 100, 0)
        self.s.advance(1)
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notOffered', 15)"))
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notOffered', 7)"))
        saved = self.s.logout()
        self.assertIn('notOfferedLapsed', saved)


class LearnTests(Base):
    # QUEST-30d (12-13: "you know all the quests, you know their pre requisites, why didn't we know this for all quests in
    # the game?"): From the Ashes' four Attack Plans, unknown to the quest data, learned from his log with the game's marker
    def test_objectives_the_quest_data_lacks_are_learned_with_the_games_marker(self):
        self.s.run("C_QuestLog.GetNextWaypoint = function(id) if id == 98221 then return 1437, 0.535, 0.546 end end")
        self.s.run("fake.questLog = {{id = 98221, title = 'From the Ashes', level = 28, objs = {"
                   "{text = 'Attack Plan: Menethil Harbor: 0/1', type = 'object', numRequired = 1, numFulfilled = 0, finished = false}, "
                   "{text = 'Attack Plan: Thelsamar: 1/1', type = 'object', numRequired = 1, numFulfilled = 1, finished = true}}}, "
                   "{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {{text = 'Kobold Vermin slain: 3/10', "
                   "type = 'monster', numRequired = 10, numFulfilled = 3, finished = false}}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        got = self.s.pyev("NS.ask('Quests', 'learned', 98221)")
        self.assertEqual((got['map'], got['x'], got['y']), (1437, 53.5, 54.6))
        self.assertEqual([(o['n'], o['k'], o['need']) for o in got['objs']],
                         [('Attack Plan: Menethil Harbor', 'object', 1), ('Attack Plan: Thelsamar', 'object', 1)])
        self.assertIsNone(self.s.pyev("NS.ask('Quests', 'learned', 7)"))           # the quest data has its objectives
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class CarriedTests(Base):
    imported = ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Quests = {"
                "notHere = {[197] = {at = 1, src = 'live', v = {at = 1, by = 'Corwin Idlewood', n = 2}}, "
                "[823] = {at = 1, src = 'live', v = {at = 1, by = 'Corwin Idlewood'}}}, "
                "notOffered = {['" + ME + "'] = {at = 1, src = 'live', v = {['15'] = {at = 1, npc = 197, lvl = 2}}}}}}}")

    def test_arthasforever2s_marks_are_read(self):
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notHere', 197)"))       # missed twice: until seen
        self.assertFalse(self.s.ev("NS.ask('Quests', 'notHere', 823)"))      # once, long ago: gone
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notOffered', 15)"))
        self.mode()
        self.assertEqual(self.quest_rows()[1][1], 'Not here: marked (right-click if they come back)')
        saved = self.s.logout()
        self.assertIn('carriedMarks', saved)


class ClassQuestTests(Base):
    level = 10

    def test_a_professions_quest_given_to_some_classes_is_not_a_class_quest(self):     # QUEST-29b (11-29)
        ids = set(self.s.pyev("NS.ask('Quest data', 'classQuests')") or [])
        self.assertTrue(ids)
        self.assertNotIn(97946, ids)            # Camping 101: Leatherworking, Lyreena Duskblade's, hunters/rogues/druids
        n = self.needs('Class kit')['classQuest']
        self.assertNotIn('Camping 101', n['words'])

    def test_a_class_quest_whose_giver_is_marked_stays_greyed(self):              # QUEST-22c, QUEST-29
        n = self.needs('Class kit')['classQuest']
        self.assertEqual(n['words'], 'Pick up Speak with Jennea · Zaldimar Wefhellt')
        self.assertNotIn('wait', n)
        self.assertEqual(self.menu('Class kit', 'classQuest')['title'], ['Speak with Jennea', 'Zaldimar Wefhellt'])
        self.pick('Class kit', 'classQuest', 'notHere')
        n = self.needs('Class kit')['classQuest']
        self.assertNotIn('Speak with Jennea', n['words'])                                  # its giver passed: the next
        for _ in range(5):                                                                 # every giver marked: greyed
            if 'wait' in n:
                break
            self.pick('Class kit', 'classQuest', 'notHere')
            n = self.needs('Class kit')['classQuest']
        self.assertEqual(n['wait'], 'Not here: marked (right-click if they come back)')
        self.assertEqual(n['words'], 'Pick up Speak with Jennea · Zaldimar Wefhellt')

    def test_class_quests_are_his_to_do_from_rows_of_their_own(self):                   # QUEST-29k (12-07)
        # "from now on just work in class quests as picking them up. i'll do them on my own. give me a special "Class
        # Quest" row that when i'm ready or want to i can finish the quest or something? or when i click on it then it
        # takes me on the journey to complete it. these class quests are getting in the way of everything."
        self.mode()
        self.no_app_question(self.s)
        self.s.advance(1)
        self.s.frame(3)

        def lead():
            return (self.s.pyev("NS.ask('Director', 'leading')") or {}).get('id')

        def armed():
            return (self.s.pyev("NS.game.armed('To do')") or {}).get('id')
        n = self.needs('Class kit')['classQuest']
        self.assertEqual((n['words'], n.get('quiet')), ('Pick up Speak with Jennea · Zaldimar Wefhellt', True))
        self.assertNotEqual(lead(), 'Class kit:classQuest')                       # far off: never the To do's by itself
        self.assertNotEqual(armed(), 'Class kit:classQuest')
        self.walk(0.4320, 0.6610)                                                 # passing its giver: picked up
        self.assertIsNone(self.needs('Class kit')['classQuest'].get('quiet'))
        self.assertEqual(lead(), 'Class kit:classQuest')
        self.walk(0.4892, 0.4170)
        self.assertTrue(self.needs('Class kit')['classQuest'].get('quiet'))
        # one in his log: a Class Quest row of its own, quiet, after the plan's steps; the next pickup is not held back
        self.s.run("fake.questLog = {{header = true, title = 'Mage'}, {id = 99001, title = 'Arcane Trial', level = 10, "
                   "objs = {{type = 'monster', text = 'Arcane Wisp slain: 0/5', numRequired = 5, numFulfilled = 0, "
                   "finished = false}}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.s.frame(3)
        rows = self.s.pyev("(NS.ask('Director', 'list'))")
        ids = [r['id'] for r in rows]
        row = rows[ids.index('Leveling:class99001')]
        self.assertEqual((row['words'], row['tag'], row.get('quiet')),
                         ('Arcane Wisp slain 0/5 · [10] Arcane Trial', 'CLASS QUEST', True))
        steps = [i for i, r in enumerate(rows) if r['owner'] == 'Leveling' and r['id'] != 'Leveling:class99001']
        self.assertTrue(steps and steps[0] < ids.index('Leveling:class99001'), ids)    # the plan goes on, first
        self.assertNotIn('wait', self.needs('Class kit')['classQuest'])
        self.assertNotIn(lead(), ('Leveling:class99001', 'Class kit:classQuest'))
        # his click: the To do takes him through it
        self.s.run("NS.bus.publish('Companion.pick', 'Leveling:class99001')")
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual((lead(), armed()), ('Leveling:class99001', 'Leveling:class99001'))
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}"), [99001, 'obj'])

    def test_a_sync_for_prices_is_the_quick_buttons(self):                               # JOURNEY-19h (12-07)
        # "why is Reload not in the 2nd todo?" (a prices question's Sync, in the journey's list)
        self.mode()
        self.no_app_question(self.s)                                    # no path asked: only the prices question
        self.s.run("NS.link.request('prices', 'load the prices of your new scan', 'Auction')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('Quick')")['id'], 'Desktop link:sync')
        self.assertNotEqual((self.s.pyev("NS.game.armed('To do')") or {}).get('id'), 'Desktop link:sync')
        row = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Desktop link:sync'][0]
        self.assertEqual(row['section'], 'errands')

    def test_the_journeys_own_path_sync_is_the_quick_buttons_greyed_then_its_reload(self):   # JOURNEY-19i (12-07)
        # "why am i not getting the 2nd todo to reload for new plan?" (the plan reached level 9, its Sync greyed)
        self.mode()
        self.no_app_question(self.s)
        self.s.run("NS.link.request('journey', 'make a new leveling path from here (the plan reached level 9)', 'Leveling')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('Quick')")['id'], 'Desktop link:sync')          # Sync 1 of 2
        self.assertNotEqual((self.s.pyev("NS.game.armed('To do')") or {}).get('id'), 'Desktop link:sync')
        # the reload: the next session, the app at work
        self.s.run("local s = NS.link:saved(); for _, r in pairs(s.requests) do r.session = s.session - 1; r.tries = 1 end; "
                   "NS.link.refresh()")
        self.s.advance(1)
        self.s.frame(3)
        quick = self.s.pyev("({NS.ask('Director', 'list')})[3]")
        self.assertEqual(quick['id'], 'Desktop link:sync')
        self.assertTrue(quick['words'].startswith('Sync 2 of 2: ready in about '), quick['words'])   # JOURNEY-19p
        self.assertIn('The app is working on it', quick['wait'])                                # greyed, on the button
        self.s.advance(60)
        self.s.run('NS.link.refresh()')
        self.s.frame(3)
        armed = self.s.pyev("NS.game.armed('Quick')")
        self.assertEqual((armed['id'], armed.get('macrotext')), ('Desktop link:sync', '/reload'))
        self.assertFalse(armed.get('keyless'))                                                 # his Quick key presses it
        self.assertNotEqual((self.s.pyev("NS.game.armed('To do')") or {}).get('id'), 'Desktop link:sync')
        # not answered after two reloads: greyed in the errands, the button left to the rest
        self.s.run("local s = NS.link:saved(); for _, r in pairs(s.requests) do r.tries = 2 end; NS.link.refresh()")
        self.s.frame(3)
        self.assertNotEqual((self.s.pyev("NS.game.armed('Quick')") or {}).get('id'), 'Desktop link:sync')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_the_sync_waits_off_the_quick_button_and_takes_it_when_ready(self):     # JOURNEY-19n (12-11)
        # reloaded at the auction house: "the 2nd todo button is completely occupied. why can't it just pop up when its
        # ready instead of forcing me to do nothing?"
        self.mode()
        self.no_app_question(self.s)
        self.s.run("NS.link.request('prices', 'price the house', 'Auction')")
        self.s.run("local s = NS.link:saved(); for _, r in pairs(s.requests) do r.session = s.session - 1; r.tries = 1 end; "
                   "NS.link.refresh()")
        self.s.run("for m in NS.each() do if m.name == 'Vendor' then "
                   "m:need('testErrand', {words = 'Sell junk here', urgency = 'now'}) end end")
        self.s.advance(1)
        self.s.frame(3)
        armed = self.s.pyev("NS.game.armed('Quick')")
        self.assertEqual(armed['id'], 'Vendor:testErrand')                                     # the button is his
        row = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Desktop link:sync'][0]
        self.assertIn('The app is working on it', row['wait'])                              # greyed in the errands
        self.assertEqual(row['section'], 'errands')
        self.s.advance(60)
        self.s.run('NS.link.refresh()')
        self.s.frame(3)
        armed = self.s.pyev("NS.game.armed('Quick')")
        self.assertEqual((armed['id'], armed.get('macrotext')), ('Desktop link:sync', '/reload'))   # ready: it pops up
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_the_waiting_sync_counts_down_on_the_quick_button_over_an_errand_away(self):     # JOURNEY-19p (12-13)
        # a new leveling path in Stormwind, "Collect your mail" on the button, the mailbox 65 yd off: "on a sync the 2nd
        # todo needs to show some kind of waiting action button for the 2nd sync"
        self.mode()
        self.no_app_question(self.s)
        self.s.run("NS.link.request('journey', 'plan your leveling path from where you stand', 'Leveling', true)")
        self.s.run("local s = NS.link:saved(); for _, r in pairs(s.requests) do r.session = s.session - 1; r.tries = 1 end; "
                   "NS.link.refresh()")
        self.s.run("for m in NS.each() do if m.name == 'Mail' then m:need('testMail', {words = 'Collect your mail', "
                   "urgency = 'now', place = {map = 1429, x = 0.5392, y = 0.4170, name = 'Mailbox'}}) end end")
        self.s.advance(1)
        self.s.frame(3)
        quick = self.s.pyev("({NS.ask('Director', 'list')})[3]")
        self.assertEqual(quick['id'], 'Desktop link:sync')                                    # the wait, on the button
        first = quick['words']
        self.assertTrue(first.startswith('Sync 2 of 2: ready in about '), first)
        self.s.advance(10)
        self.s.frame(3)
        later = self.s.pyev("({NS.ask('Director', 'list')})[3]")['words']
        self.assertNotEqual(later, first)                                                      # counted down
        self.s.advance(60)
        self.s.frame(3)
        armed = self.s.pyev("NS.game.armed('Quick')")
        self.assertEqual((armed['id'], armed.get('macrotext')), ('Desktop link:sync', '/reload'))   # ready, no press asked
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_path_he_asked_for_is_the_quick_buttons_and_his_pick_keeps_the_to_do(self):  # JOURNEY-19k (12-07)
        # "yes the second todo" (was JOURNEY-18c, 12-04: "the sync taking over the todo should have top priority so i
        # can reload")
        self.mode()
        self.s.run("NS.bus.publish('Companion.pick', 'Class kit:classQuest')")
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Class kit:classQuest')
        self.s.run("NS.ask('Leveling', 'newPath')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('Quick')")['id'], 'Desktop link:sync')
        self.assertEqual(self.s.pyev("NS.game.armed('Quick')").get('macrotext'), '/reload')
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Class kit:classQuest')

    def test_a_pick_of_one_class_quest_never_carries_over_to_the_next(self):              # UI-25d (12-04)
        self.mode()
        self.s.run("NS.bus.publish('Companion.pick', 'Class kit:classQuest')")             # his own click: it holds
        self.s.advance(3)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Needs.changed')")
        self.s.advance(1)
        self.s.frame(3)
        saved = "(function() for m in NS.each() do if m.name == 'Director' then return m:charSaved().pick end end end)()"
        self.assertEqual(self.s.pyev(saved), 'Class kit:classQuest')
        # his saved pick from Beat Bartleby's row, two class quests before: of no quest, it lets go
        self.s.run("for m in NS.each() do if m.name == 'Director' then m:charSaved().pickOf = 1639 end end")
        self.s.run("NS.bus.publish('Needs.changed')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertIsNone(self.s.pyev(saved))
        self.assertFalse(self.s.pyev("NS.ask('Director', 'leading')").get('picked'))    # no longer his pick


    # QUEST-29g (12-04): "we can skip the class quests entirely if they only offer like a green uncommon item. if its for
    # like a class ability then yes stop everything and do it right then and there. if its a rare item and its fits the
    # spec we are in then sure we should probably do it"
    def rewards(self, lua):
        self.s.run('NS.ClassRewards = {quests = {' + lua + '}}')
        self.s.run("NS.bus.publish('Quests.marks')")
        self.s.advance(1)
        self.s.frame(3)

    def shown_id(self):
        return int(self.s.pyev("NS.ask('Class kit', 'debug')")['classQuest'].split()[0])

    def test_a_class_quest_giving_only_green_pieces_is_skipped(self):
        self.mode()
        jid = self.shown_id()
        self.rewards(f"[{jid}] = {{x = 100, i = {{{{1234, 2, 'c', 'Green Staff'}}, {{1235, 2, 'c', 'Green Wand'}}}}}}")
        n = self.needs('Class kit').get('classQuest')
        self.assertTrue(n is None or 'Speak with Jennea' not in n['words'], n)
        self.assertFalse(self.s.pyev(f"NS.ask('Class kit', 'wantsQuest', {jid})"))
        self.assertIn(f'{jid} Speak with Jennea', self.s.pyev("NS.ask('Class kit', 'debug')")['skipped'])
        self.assertEqual(self.s.pyev(f"NS.ask('Class kit', 'rewardWords', {jid})"),
                         '• Gives only Green Staff (green), Green Wand (green) · 100 xp: skipped (QUEST-29g)')

    def test_a_class_quest_that_teaches_a_spell_is_labeled_and_says_so(self):
        self.mode()
        jid = self.shown_id()
        self.rewards(f"[{jid}] = {{x = 420, nx = {{77001}}}}, [77001] = {{x = 90, s = {{'Polymorph'}}, "
                     "i = {{1234, 2, 'g', 'Green Staff'}}}")                     # a green piece too: the spell counts
        n = self.needs('Class kit')['classQuest']
        self.assertEqual(n['words'], 'Pick up Speak with Jennea · Zaldimar Wefhellt')
        self.assertEqual((n['urgency'], n['tag'], n['sub']), ('now', 'CLASS QUEST', '• Its chain teaches Polymorph · 420 xp'))
        row = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Class kit:classQuest'][0]
        self.assertEqual((row['tag'], row['sub']), ('CLASS QUEST', '• Its chain teaches Polymorph · 420 xp'))

    def test_a_green_piece_on_the_way_to_a_spell_keeps_the_chain(self):
        # the druids' Curing the Sick gives a green bag; Power over Poison after it teaches Cure Poison
        self.mode()
        jid = self.shown_id()
        self.rewards(f"[{jid}] = {{x = 300, i = {{{{1234, 2, 'g', 'Green Bag'}}}}, nx = {{77001}}}}, [77001] = {{s = {{'Cure Poison'}}}}")
        n = self.needs('Class kit')['classQuest']
        self.assertEqual(n['sub'], '• Its chain teaches Cure Poison · 300 xp')

    def test_a_chain_leading_past_the_data_is_kept(self):
        self.mode()
        jid = self.shown_id()
        self.rewards(f"[{jid}] = {{x = 420, nx = {{77001}}}}")                     # 77001's page not read yet
        n = self.needs('Class kit')['classQuest']
        self.assertEqual((n['words'], n['sub']), ('Pick up Speak with Jennea · Zaldimar Wefhellt', "• Reward: not in Forever's data"))

    def test_a_rare_piece_is_done_only_when_it_fits_his_spec(self):
        self.mode()
        jid = self.shown_id()
        fits = "for m in NS.each() do if m.name == 'Class kit' then m.fits = function() return %s end end end"
        self.s.run(fits % 'true')
        self.rewards(f"[{jid}] = {{x = 100, i = {{{{5555, 3, 'g', 'Rare Wand'}}}}}}")
        self.assertEqual(self.needs('Class kit')['classQuest']['sub'], '• Gives Rare Wand (rare, fits your spec) · 100 xp')
        self.s.run(fits % 'nil')                                                             # not weighed yet: kept
        self.rewards(f"[{jid}] = {{x = 100, i = {{{{5555, 3, 'g', 'Rare Wand'}}}}}}")
        self.assertEqual(self.needs('Class kit')['classQuest']['sub'],
                         '• Gives Rare Wand (rare; checking it against your spec) · 100 xp')
        self.s.run(fits % 'false')
        self.rewards(f"[{jid}] = {{x = 100, i = {{{{5555, 3, 'g', 'Rare Wand'}}}}}}")
        n = self.needs('Class kit').get('classQuest')
        self.assertTrue(n is None or 'Speak with Jennea' not in n['words'], n)

    def test_a_spell_he_knows_already_is_no_reason_to_go(self):                          # QUEST-29h (12-07)
        # "you are having me take a f***ing 30 minute run for a class quest" (Thumpwell to Darnassus for Taunt, his already)
        self.mode()
        jid = self.shown_id()
        self.s.run("fake.book = {{'Frostbolt', '', 116}}")
        self.s.fire('SPELLS_CHANGED')
        self.s.advance(2)
        self.rewards(f"[{jid}] = {{x = 420, s = {{'Frostbolt'}}, i = {{{{1234, 2, 'c', 'Green Staff'}}}}}}")
        n = self.needs('Class kit').get('classQuest')
        self.assertTrue(n is None or 'Speak with Jennea' not in n['words'], n)
        self.assertEqual(self.s.pyev(f"NS.ask('Class kit', 'rewardWords', {jid})"),
                         '• Teaches Frostbolt, which you know; gives only Green Staff (green) · 420 xp: skipped (QUEST-29g)')

    def test_not_doing_this_class_quest_from_his_right_click(self):                       # QUEST-29j (12-07)
        # "then i want you to give me a right click option to "NOT DO THIS CLASS QUEST""
        self.mode()
        jid = self.shown_id()
        self.rewards(f"[{jid}] = {{x = 420, s = {{'Polymorph'}}, nx = {{77001}}}}, [77001] = {{x = 90}}")
        m = self.s.pyev("NS.ask('Class kit', 'rowMenu', {owner = 'Class kit', key = 'classQuest'})")
        self.assertEqual(m['title'], ['Speak with Jennea', '• Teaches Polymorph · 420 xp'])       # what it is done for
        self.assertEqual([i['words'] for i in m['items']], ['Not doing this class quest'])
        self.s.run("NS.bus.publish('Companion.rowMenuPick', 'Class kit', 'Class kit', 'classQuest', 'decline')")
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs('Class kit').get('classQuest')
        self.assertTrue(n is None or 'Speak with Jennea' not in n['words'], n)
        self.assertIn('Not doing Speak with Jennea or the 1 after it', self.chat())
        dropped = self.s.pyev("NS.ask('Director', 'planEdits')")['dropped']                # the app's plans too
        self.assertTrue(jid in dropped or str(jid) in dropped, dropped)
        self.assertEqual(self.s.pyev(f"NS.ask('Class kit', 'rewardWords', {jid})"), '• Not doing it: your choice (QUEST-29j)')

    def test_another_races_copy_of_a_class_quest_is_not_his(self):                       # QUEST-29i (12-07)
        # "i'm HUMAN. class quests that START outside of Stormwind at the priest trainers are PROBABLY NOT FOR ME"
        ask = "NS.ask('Quest data', 'otherRaceCopy', %d, %d)"
        self.assertTrue(self.s.ev(ask % (94823, 1)))      # Confounding Flash at Laurna Morninglight: the night elves'
        # 12-14: QuestieDB 1.1.14 lists every Divine Grace for humans only: that race list is believed (QUEST-29i)
        self.assertFalse(self.s.ev(ask % (94775, 1)))     # Divine Grace at Laurna Morninglight, Darnassus
        self.assertFalse(self.s.ev(ask % (94778, 1)))     # Divine Grace at High Priest Rohan, Ironforge
        self.assertTrue(self.s.ev(ask % (94775, 3)))      # a dwarf: Darnassus's copy is another race's
        self.assertFalse(self.s.ev(ask % (94777, 1)))     # Divine Grace at Nara Meideros, Stormwind: his home
        self.assertFalse(self.s.ev(ask % (94775, 4)))     # a night elf's own
        self.assertFalse(self.s.ev(ask % (1718, 1)))      # The Islander, Ironforge: one of a kind
        self.assertFalse(self.s.ev(ask % (94823, 95)))    # a race with no home here (Forever's Skyborne)

    def test_a_skipped_class_quest_in_his_log_is_no_class_quest_of_the_to_dos(self):
        self.mode()
        self.rewards("[99001] = {x = 100, i = {{1234, 2, 'c', 'Green Staff'}}}")
        self.s.run("fake.questLog = {{header = true, title = 'Mage'}, {id = 99001, title = 'Arcane Trial', level = 10, "
                   "objs = {{type = 'monster', text = 'Arcane Wisp slain: 0/5', numRequired = 5, numFulfilled = 0, "
                   "finished = false}}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.s.frame(3)
        ids = [r['id'] for r in self.s.pyev("(NS.ask('Director', 'list'))")]
        self.assertNotIn('Leveling:class99001', ids)
        self.assertNotIn('wait', self.needs('Class kit')['classQuest'])                      # QUEST-29f: nothing held back


    # ROUTE-25b (12-04, Thumpwell's Tundra MacGrann up a small passage on a mountainside): "but does that apply to the pick up
    # of quests too?": the class quest's pickup row is marked and led as the plan's steps are
    def walk(self, x, y, indoors=False):
        self.s.run(f"fake.pos = {{map = 1429, x = {x}, y = {y}}}; fake.indoors = {'true' if indoors else 'false'}")
        self.s.fire('ZONE_CHANGED_INDOORS')
        self.s.advance(2)
        self.s.frame(3)

    def class_row(self):
        return [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Class kit:classQuest'][0]

    def way_menu(self):
        m = self.s.pyev("(function() for _, r in ipairs((NS.ask('Director', 'list'))) do if r.id == 'Class kit:classQuest' "
                        "then return NS.ask('Way in', 'rowMenu', r) end end end)()") or {}
        return [i['id'] for i in m.get('items') or []]

    def test_a_class_quests_pickup_takes_a_marked_entrance_as_the_plans_steps_do(self):
        self.mode()
        self.s.run("NS.bus.publish('Companion.pick', 'Class kit:classQuest')")    # QUEST-29k: his click leads him there
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.class_row()['words'], 'Pick up Speak with Jennea · Zaldimar Wefhellt')
        self.assertEqual(self.way_menu(), ['mark'])                                    # it offers the mark
        self.walk(0.425, 0.655)                                                        # at the way in, near Zaldimar
        self.s.run("NS.bus.publish('Companion.rowMenuPick', 'Way in', 'Class kit', 'classQuest', 'mark')")
        self.s.frame(3)
        self.assertTrue(any('Entrance marked for Speak with Jennea' in c for c in self.s.pyev('fake.chat')))
        self.assertEqual(self.way_menu(), ['mark', 'remove'])
        self.walk(0.40, 0.60)                                                          # far off, outdoors
        row = self.class_row()
        self.assertEqual(row['words'], 'Entrance: Pick up Speak with Jennea · Zaldimar Wefhellt')
        self.assertEqual((row['place']['x'], row['place']['y']), (42.5, 65.5))
        self.assertEqual(row['tag'], 'CLASS QUEST')
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['id'], 'Class kit:classQuest')
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual((hud['line1'], hud['spots'][0]['x']), ('Entrance: Pick up Speak with Jennea', 42.5))
        self.walk(0.4252, 0.6551)                                                      # through it: the giver leads
        row = self.class_row()
        self.assertEqual(row['words'], 'Pick up Speak with Jennea · Zaldimar Wefhellt')
        self.assertEqual((row['place']['x'], row['place']['y']), (43.25, 66.19))


class CompanionMenuTests(Base):
    ui = True

    def test_a_right_click_opens_the_menu_and_a_choice_marks(self):
        self.mode()
        self.s.run("NS.test = {row = function(id) for _, c in ipairs(ForeverSquireCompanionRows.children) do "
                   "if c.rowId == id then return c end end end, "
                   "item = function(words) for _, c in ipairs(ForeverSquireRowMenu.children) do "
                   "if c.text and c:IsShown() and c.text:GetText() == words then return c end end end}")
        self.s.run("fake.click(NS.test.row('Leveling:step2'), 'RightButton')")
        self.assertTrue(self.s.ev('ForeverSquireRowMenu:IsShown()'))
        self.assertFalse(self.s.ev("NS.ask('Director', 'list')[2].picked == true"))       # a right-click picks nothing
        self.s.run("fake.click(NS.test.item('Not here'))")
        self.s.frame(3)
        self.assertFalse(self.s.ev('ForeverSquireRowMenu:IsShown()'))
        self.assertTrue(self.s.ev("NS.ask('Quests', 'notHere', 197)"))
        self.s.run("fake.click(NS.test.row('Leveling:step2'), 'RightButton')")
        self.assertTrue(self.s.ev("NS.test.item(\"They're back\") ~= nil"))
        self.s.run("fake.click(NS.test.row('Leveling:step2'), 'RightButton')")               # a second right-click closes it
        self.assertFalse(self.s.ev('ForeverSquireRowMenu:IsShown()'))
        self.errors()


class LetGoTests(Base):
    level = 10

    def test_a_quest_far_below_him_is_let_go_on_the_quick_button(self):           # QUEST-15, 15a, 15b
        self.log(LOG_33)
        n = self.needs()
        self.assertEqual(n['abandon:33']['words'], 'Abandon Wolves Across the Border: you are 8 levels above it')
        self.assertTrue(n['abandon:33']['quick'])
        self.assertEqual(n['abandon:33']['urgency'], 'soon')
        self.press('abandon:33')
        self.assertIn(('abandon', 33), self.acts())
        self.s.advance(1)                                                                  # OTHER-11v: the burst settles
        self.s.frame(3)
        self.assertNotIn('abandon:33', self.needs())                                       # QUEST-15d: gone from his log
        self.errors()

    def test_the_client_saying_no_opens_the_log_at_it(self):                       # QUEST-15b
        self.log(LOG_33)
        self.s.run('fake.refuseAbandon = true')
        self.press('abandon:33')
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.needs()['abandon:33']['words'], 'Abandon Wolves Across the Border in your quest log')
        self.assertIn('would not let the addon abandon', self.chat())
        self.press('abandon:33')
        self.assertEqual(self.acts()[-1], ('openLog', 2))
        self.s.run('fake.style = 1')                                                       # gamepad style: no window
        self.press('abandon:33')
        self.assertEqual(self.acts()[-1], ('openLog', 2))
        self.assertIn('in the gamepad style the addon opens no window', self.chat())

    def test_ready_to_turn_in_is_never_let_go_and_never_in_a_fight(self):
        self.log("{id = 33, title = 'Wolves Across the Border', level = 2, complete = true, objs = {}}")
        self.assertNotIn('abandon:33', self.needs())
        self.s.run('fake.combat = true')
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.log(LOG_33)
        self.assertNotIn('abandon:33', self.needs())                                       # QUEST-15d
        self.s.run('fake.combat = false')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(4)
        self.assertIn('abandon:33', self.needs())


FILLER = ', '.join("{id = %d, title = 'Filler %d', level = 3, objs = {}}" % (900000 + i, i) for i in range(19))


class FullLogTests(Base):

    def test_a_full_log_holds_the_pickups_and_lets_go_for_a_better_one(self):     # QUEST-15c, 15a
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(FILLER, LOG_33)
        rows = dict(self.rows())
        self.assertEqual(rows['Pick up [2] Kobold Camp Cleanup · Marshal McBride'], 'Your quest log is full (20/20): let one go first')
        n = self.needs()['abandon:33']
        self.assertEqual(n['words'], 'Abandon Wolves Across the Border: room in your log for Investigate Echo Ridge '
                                     '(250 XP against 170)')
        self.assertEqual(n['urgency'], 'now')
        self.assertEqual(self.s.pyev("NS.ask('Quests', 'debug')")['drops'], 1)

    def test_a_turn_in_on_the_way_gives_its_slot_back(self):                     # QUEST-15i (12-11)
        # "you having a quest i just got and picked up, relevant, in the zone i'm in and you want me to abandom it to make
        # room?": 19 of 20, Kobold Camp Cleanup picked up and turned in before Investigate Echo Ridge, never 21 at once
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(', '.join("{id = %d, title = 'Filler %d', level = 3, objs = {}}" % (900000 + i, i) for i in range(18)), LOG_33)
        self.assertEqual(self.s.pyev("NS.ask('Quests', 'debug')")['inLog'], 19)
        self.assertNotIn('abandon:33', self.needs())
        self.assertEqual(self.s.pyev("NS.ask('Quests', 'debug')")['drops'], 0)


class OutgrownTests(Base):
    level = 24

    def test_a_dungeon_quest_or_story_step_far_under_him_is_let_go(self):           # QUEST-15j (12-11)
        # "i have so many quests in my logs that are so low level and are worthless, why not get rid of those?"
        self.log("{id = 96394, title = 'The Restless Dead', level = 15, objs = {}}",
                 "{id = 92819, title = 'Destruction in Deadmines', level = 18, objs = {}}",
                 "{id = 167, title = 'Oh Brother...', level = 20, objs = {}}",
                 "{id = 274, title = 'A Dark Threat Looms', level = 18, complete = true, objs = {}}")
        self.s.run("for _, r in pairs(NS.ask('Pace', 'record').quests) do if r.accT then r.accT = r.accT - 7200 end end")      # QUEST-15l: held long, not just taken
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs()
        self.assertRegex(n['abandon:96394']['words'],
                         r'^Abandon The Restless Dead: you are 9 levels above it, a quest for (The )?Hall of Thanes$')
        self.assertEqual(n['abandon:92819']['words'],
                         'Abandon Destruction in Deadmines: you are 6 levels above it, a story step')
        self.assertNotIn('abandon:167', n)                                                 # 4 under: kept
        self.assertNotIn('abandon:274', n)                                                 # ready to turn in: kept
        # QUEST-15k: "i still have Hall of Thanes level 15 quest that you aren't having me abandon first": the lowest first
        self.assertEqual(self.s.pyev("NS.ask('Director', 'debug')")['quick'], 'Quests:abandon:96394')
        self.assertTrue(self.s.ev("NS.ask('Quests', 'lettingGo', 96394)"))
        self.assertFalse(self.s.ev("NS.ask('Quests', 'lettingGo', 167)"))
        self.errors()


class StarterTests(Base):
    level = 10
    before_login = (WOLF_MEAT % 0 + "; fake.items[1307] = {'Gold Pickup Schedule', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                    "fake.items[5000] = {'Odd Letter', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                    "fake.slotTips[5000] = {'This Item Begins a Quest'}")

    def test_an_item_that_starts_a_quest_is_kept_and_started_on_the_quick_button(self):   # BAG-06
        self.bags("[1] = {id = 1307, count = 1}")
        n = self.needs()['start']
        self.assertEqual((n['words'], n['act'], n['quick']), ('Start quest: Gold Pickup Schedule', {'type': 'item', 'item': 'item:1307'}, True))
        claim = [c for c in self.s.pyev("NS.ask('Quests', 'claims')") if c['item'] == '1307']
        self.assertEqual(sorted(claim[0]['never']), ['bank', 'destroy', 'sell'])
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['1307'], 'keep')
        self.press('start')
        self.s.run('fake.offered = 123')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts()[-1], ('accept', 123))                                 # his press: taken
        self.errors()

    def test_the_games_word_alone_makes_a_starter(self):
        self.bags("[2] = {id = 5000, count = 1}")
        self.assertEqual(self.needs()['start']['words'], 'Start quest: Odd Letter')
        self.press('start')
        self.assertNotIn('start', self.needs())                                            # tried once this session


class StarterWaitTests(Base):
    """BAG-06a (11-30: "didn't start the quest i just looted from this monster": the Ripped Missive opens only after Tears of
    the Lady, in his log)."""
    level = 12
    before_login = ("fake.me.race = {'Skyborne', 'Skyborne', 95}; fake.me.class = {'Hunter', 'HUNTER', 3}; "
                    "fake.items[265476] = {'Ripped Missive', 'l', 1, 1, 9, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                    "fake.slotTips[265476] = {'This Item Begins a Quest'}; fake.completed = {94486, 94487}")

    def test_the_start_waits_greyed_for_its_earlier_step_then_comes(self):
        self.bags("[1] = {id = 265476, count = 1}")
        n = self.needs()
        self.assertNotIn('start', n)
        self.assertEqual(n['startWait']['words'], 'Start quest: Ripped Missive')
        self.assertEqual(n['startWait']['wait'], 'After Tears of the Lady')
        self.s.run('table.insert(fake.completed, 94485)')
        self.s.fire('QUEST_TURNED_IN', 94485, 100, 10)
        self.s.advance(2)
        self.s.frame(3)
        n = self.needs()
        self.assertIn('start', n)
        self.assertNotIn('startWait', n)



class StarterRaceTests(Base):
    """JOURNEY-17d in the addon (12-01: "you didn't open this quest in my bags": the Glowing Shadowhide Pendant begins
    Theocritus' Retrieval; Farstride, Skyborne, had finished 66 quests of its race list). DATA-32 (12-14): that list is
    QuestieDB's every Alliance race with Skyborne's bit 32, so a Skyborne takes it at once; a race the list truly leaves out
    (30 here, ours) still takes it once he finished a quest of it."""
    level = 19
    before_login = ("fake.me.race = {'Otherborne', 'Otherborne', 30}; fake.me.class = {'Hunter', 'HUNTER', 3}; "
                    "fake.items[1962] = {'Glowing Shadowhide Pendant', 'l', 1, 1, 15, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                    "fake.slotTips[1962] = {'This Item Begins a Quest'}")

    def test_a_race_list_he_finished_a_quest_of_is_his(self):
        self.bags("[1] = {id = 1962, count = 1}")
        self.assertNotIn('start', self.needs())                                        # nothing of that list done yet
        self.s.run('fake.completed = {125}')                                             # The Lost Tools: the same list
        self.s.fire('QUEST_TURNED_IN', 125, 100, 10)
        self.s.advance(2)
        self.s.frame(3)
        n = self.needs()['start']
        self.assertEqual((n['words'], n['quick']), ('Start quest: Glowing Shadowhide Pendant', True))
        self.assertTrue(self.s.ev("NS.ask('Quests', 'offeredNow', 178)"))


class SkyborneStarterTests(StarterRaceTests):
    before_login = StarterRaceTests.before_login.replace("{'Otherborne', 'Otherborne', 30}", "{'Skyborne', 'Skyborne', 95}")

    def test_a_race_list_he_finished_a_quest_of_is_his(self):                         # DATA-32 (12-14)
        self.bags("[1] = {id = 1962, count = 1}")
        self.assertEqual(self.needs()['start']['words'], 'Start quest: Glowing Shadowhide Pendant')   # his list at once


class MiscStarterTests(Base):
    """BAG-06b (12-02, Ira's Dagger from the Lost Stalker: "i went and got the dagger but the todo won't pickup that it
    starts a quest in my bags", only a reload did; his bag plan meant to bank it): a Miscellaneous item that starts a
    quest is a starter the moment it is looted, and it stays in the bags."""
    level = 24
    before_login = "fake.items[281143] = {\"Ira's Dagger\", 'l', 2, 25, 0, 'Miscellaneous', 'Junk', 1, '', 0, 0, 15, 0}"

    def test_a_misc_item_that_starts_a_quest_is_started_from_the_bags_at_once_and_kept(self):
        self.bags("[1] = {id = 6948, count = 1}")                                   # what he carried before the loot
        self.s.advance(1)
        self.s.frame(3)
        self.bags("[1] = {id = 6948, count = 1}, [2] = {id = 281143, count = 1}")    # looted
        self.s.advance(1)
        self.s.frame(4)
        n = self.needs().get('start')
        self.assertIsNotNone(n)
        self.assertEqual(n['words'], "Start quest: Ira's Dagger")
        fates = {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}
        self.assertNotEqual((fates.get('281143') or {}).get('fate'), 'bank')


class TooltipStarterTests(Base):
    """BAG-06c (12-02, Grant's Shield from a Lost Knight: "its not having me start the quest from the item in my bags"):
    a shield whose tooltip says "This Item Begins a Quest", in no quest data, is a starter the moment it is looted."""
    level = 25
    before_login = ("fake.items[990777] = {\"Grant's Shield\", 'l', 2, 25, 18, 'Armor', 'Shields', 1, 'INVTYPE_SHIELD', "
                    "0, 2500, 4, 6}; fake.slotTips[990777] = {'This Item Begins a Quest'}")

    def test_a_shield_whose_tooltip_begins_a_quest_is_started_and_kept(self):
        self.bags("[1] = {id = 6948, count = 1}")
        self.s.advance(1)
        self.s.frame(3)
        self.bags("[1] = {id = 6948, count = 1}, [2] = {id = 990777, count = 1}")    # looted
        self.s.advance(1)
        self.s.frame(4)
        n = self.needs().get('start')
        self.assertIsNotNone(n)
        self.assertEqual(n['words'], "Start quest: Grant's Shield")
        fates = {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}
        self.assertNotEqual((fates.get('990777') or {}).get('fate'), 'bank')


class StarterTakenTests(Base):
    """BAG-06d (12-02: "keeps asking me to start the grant's shield quest but i already have": the shield's quest, 79362
    "Grant's Shield", in no quest data, in his log): a tooltip-only starter whose quest he has raises nothing."""
    level = 25
    before_login = ("fake.items[990777] = {\"Grant's Shield\", 'l', 2, 25, 18, 'Armor', 'Shields', 1, 'INVTYPE_SHIELD', "
                    "0, 2500, 4, 6}; fake.slotTips[990777] = {'This Item Begins a Quest'}")

    def loot(self):
        self.bags("[1] = {id = 6948, count = 1}, [2] = {id = 990777, count = 1}")
        self.s.advance(1)
        self.s.frame(4)

    def test_a_quest_of_its_name_in_the_log_is_its_quest_taken(self):
        self.loot()
        self.assertIsNotNone(self.needs().get('start'))
        self.s.run("fake.questLog = {{id = 79362, title = \"Grant's Shield\", level = 25, objs = {}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(4)
        self.assertIsNone(self.needs().get('start'))

    def test_its_name_comes_from_its_link_when_the_item_list_lacks_it(self):
        # his game: "Start quest: item 281147", the item list without Forever's shield; its link names it
        self.s.run("for m in NS.each() do if m.name == 'Item data' then local f = m.answers.name; m.answers.name = "
                   "function(id) if tonumber(id) == 990777 then return 'item 990777' end return f(id) end end end")
        self.bags("[1] = {id = 6948, count = 1}, [2] = {id = 990777, count = 1, "
                  "link = \"|cnIQ1:|Hitem:990777::::::::25:1485:::::::::|h[Grant's Shield]|h|r\"}")     # his link's shape
        self.s.advance(1)
        self.s.frame(4)
        self.assertEqual(self.needs()['start']['words'], "Start quest: Grant's Shield")
        self.s.run("fake.questLog = {{id = 79362, title = \"Grant's Shield\", level = 25, objs = {}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(4)
        self.assertIsNone(self.needs().get('start'))

    def test_the_clients_word_on_its_quest_is_taken(self):                    # Q-ITEM-17: the questID, not the name
        self.s.run("C_Container.GetContainerItemQuestInfo = function(b, slot) local e = fake.bags[b] and fake.bags[b].items[slot] "
                   "if e and e.id == 990777 then return {isQuestItem = false, questID = 79999, isActive = false} end "
                   "return {isQuestItem = false, isActive = false} end")
        self.loot()
        self.assertIsNotNone(self.needs().get('start'))
        self.s.run("fake.questLog = {{id = 79999, title = 'A Knight Remembered', level = 25, objs = {}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(4)
        self.assertIsNone(self.needs().get('start'))


class TwoTroggsTests(Base):
    """QUEST-06u (12-03, A New Threat: "this quest is done, you aren't picking up the fact that i've killed 6 of these
    guys"): Burly Rockjaw Trogg is its own objective, never Rockjaw Trogg's, whose name it holds."""

    def test_each_objective_is_its_own(self):
        self.log("{id = 170, title = 'A New Threat', level = 2, objs = {"
                 "{type = 'monster', text = '1/6 Rockjaw Trogg slain', numRequired = 6, numFulfilled = 1, finished = false}, "
                 "{type = 'monster', text = '6/6 Burly Rockjaw Trogg slain', numRequired = 6, numFulfilled = 6, finished = true}}}")
        self.assertTrue(self.s.ev("NS.ask('Quests', 'objectiveDone', 170, 'Burly Rockjaw Trogg')"))
        self.assertFalse(self.s.ev("NS.ask('Quests', 'objectiveDone', 170, 'Rockjaw Trogg')"))
        self.assertEqual(self.s.pyev("{NS.ask('Quests', 'objectiveCount', 170, 'Burly Rockjaw Trogg')}"), [6, 6])
        self.assertEqual(self.s.pyev("{NS.ask('Quests', 'objectiveCount', 170, 'Rockjaw Trogg')}"), [1, 6])
        # a name the log words otherwise still finds the one holding it
        self.assertEqual(self.s.pyev("{NS.ask('Quests', 'objectiveCount', 170, 'Burly Rockjaw Troggs')}"), [6, 6])


class GoneGiverTests(Base):
    """DATA-24 (12-02, the Duskwood Missions: "get rid of these comletely please they keep popping up"): Field Captain
    Palandar is not on Forever's map: his quests are never offered, planned or shown."""
    level = 25

    def test_the_duskwood_missions_are_gone(self):
        self.assertTrue(self.s.ev("NS.ask('Quest data', 'gone', 81746)"))
        self.assertFalse(self.s.ev("NS.ask('Quest data', 'gone', 7)"))
        ids = set(self.s.pyev("NS.ask('Quest data', 'allIds')") or [])
        self.assertNotIn(81746, ids)
        self.assertIn(7, ids)
        self.assertFalse(self.s.ev("(NS.ask('Quest data', 'offeredTo', 81746, {level = 25, raceId = 7, classId = 3}))"))
        self.assertEqual(self.s.ev("NS.ask('Quests', 'stepHold', 'pick', 81746, 221471)"), 'pass')


class FavorQuestTests(Base):
    """JOURNEY-17f (12-03, Lenna in Party mode: "not sure why you are having her pick up crate return? she doesn't have
    one either"): Forever's Crate Return takes a Notarized Shipping Container, Merchant's Favor's to turn in (CRATE-16)."""
    level = 26

    def test_crate_return_is_never_a_step(self):
        self.assertTrue(self.s.ev("NS.ask('Quest data', 'favorQuest', 93862)"))
        self.assertFalse(self.s.ev("NS.ask('Quest data', 'favorQuest', 7)"))
        self.assertEqual(self.s.ev("NS.ask('Quests', 'stepHold', 'pick', 93862, 256390)"), 'pass')
        self.assertEqual(self.s.ev("NS.ask('Quests', 'stepHold', 'turn', 93862, 256390)"), 'pass')
        # in his log it is his: its turn-in is not left out
        self.log("{id = 93862, title = 'Crate Return', level = 60, objs = {}}")
        self.assertNotEqual(self.s.ev("NS.ask('Quests', 'stepHold', 'turn', 93862, 256390)"), 'pass')

    def test_the_names_are_merchants_favors_own(self):                           # CRATE-03
        plug = self.s.pyev("(function() for m in NS.each() do if m.name == 'Quest data' then return m.FAVOR_ITEMS end end end)()")
        favor = self.s.pyev("(function() for m in NS.each() do if m.name == \"Merchant's Favor\" then return m.PATTERNS end end end)()")
        self.assertTrue(plug)
        self.assertEqual(plug, favor)


class LootGiverTests(Base):
    """QUEST-22h (12-03): a quest a mob's drop starts has that mob for its giver (Ira's Dagger, the Lost Stalker)."""
    level = 25

    def test_the_lost_stalker_is_ira_daggers_giver(self):
        lm = self.s.pyev("(function() for m in NS.each() do if m.name == 'Quests' then return m.lootMob(96137) end end end)()")
        self.assertEqual((lm['id'], lm['name']), (272260, 'Lost Stalker'))
        self.assertIsNone(self.s.pyev("(function() for m in NS.each() do if m.name == 'Quests' then return m.lootMob(7) end end end)()"))
        self.assertIsNone(self.s.ev("NS.ask('Quests', 'stepHold', 'pick', 96137)"))
        self.s.run("for m in NS.each() do if m.name == 'Quests' then m.markNotHere(272260, {quest = 96137, "
                   "title = \"Ira's Dagger\", name = 'Lost Stalker'}) end end")
        self.assertIn('Not here', self.s.ev("NS.ask('Quests', 'stepHold', 'pick', 96137)"))


class UseTests(Base):
    def test_a_quest_item_is_on_the_quick_button_at_its_place(self):             # QUEST-01, 06e, 06s, 06t (11-30)
        # "quest AGAIN says use an item that i received and is in my bags and you are NOT putting on my 2nd todo"
        self.s.run("fake.items[6000] = {'Kobold Torch', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}")
        self.bags("[1] = {id = 6000, count = 1}")
        self.s.run('fake.pos = {map = 1429, x = 0.10, y = 0.90}')                       # far from its objective
        self.s.fire('ZONE_CHANGED')
        self.log("{id = 7, title = 'Kobold Camp Cleanup', level = 2, useItem = 6000, objs = {{type = 'monster', "
                 "text = 'Kobold Vermin slain: 3/10', numRequired = 10, numFulfilled = 3, finished = false}}}")
        self.assertIn(6000, [c['item'] for c in self.s.pyev("NS.ask('Quests', 'claims')")])     # BAG-05: kept to use
        # QUEST-06t (11-30 later, "i'm not there yet, so don't put it on the 2nd todo if i'm not at the correct location")
        self.assertNotIn('use', self.needs())                                              # far: not yet
        self.assertIn('waits until you are at its place', ' '.join(self.s.pyev("NS.ask('Quests', 'debug')")['use']['why']))
        spot = self.s.pyev("NS.ask('Quest data', 'objectives', 7)")[0]['spots'][0]
        self.s.run(f"fake.pos = {{map = {spot['map']}, x = {spot['x'] / 100}, y = {spot['y'] / 100}}}")
        self.s.fire('ZONE_CHANGED')
        self.log("{id = 7, title = 'Kobold Camp Cleanup', level = 2, useItem = 6000, objs = {{type = 'monster', "
                 "text = 'Kobold Vermin slain: 3/10', numRequired = 10, numFulfilled = 3, finished = false}}}")
        n = self.needs()['use']
        self.assertEqual((n['words'], n['act'], n['quick'], n['alert'], n['quickFirst']),
                         ('Use Kobold Torch', {'type': 'item', 'item': 'item:6000'}, True, 'quest', 2))   # QUEST-06y
        self.log("{id = 7, title = 'Kobold Camp Cleanup', level = 2, useItem = 6000, complete = true, objs = {{type = "
                 "'monster', text = 'Kobold Vermin slain: 10/10', numRequired = 10, numFulfilled = 10, finished = true}}}")
        self.assertNotIn('use', self.needs())                                              # done: the button goes

    def test_a_heart_he_holds_keeps_no_stone_at_its_place(self):                  # QUEST-06t1 (12-15)
        # Grimsby at Dun Modr: "telling me to use the goaz stone on a quest that was already completed"
        self.s.run('fake.maps[1437] = {0, -4904, -4525, -2148, -390}')         # the Wetlands (Shortest Path's Zones.lua)
        self.s.run("fake.items[280394] = {'Goaz Stone', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}")
        self.bags("[1] = {id = 280394, count = 1}")
        self.s.run('fake.pos = {map = 1437, x = 0.507, y = 0.185}')                     # Modr's spot, Dun Modr
        self.s.fire('ZONE_CHANGED')

        def log(modr):
            objs = ', '.join("{type = 'item', text = '%s: %d/1', numRequired = 1, numFulfilled = %d, finished = %s}"
                             % (n, h, h, 'true' if h else 'false')
                             for n, h in (('Heart of Ados', 0), ('Heart of Modr', modr), ('Heart of Golm', 0),
                                          ('Heart of Neru', 0)))
            self.log("{id = 98310, title = 'Gleaning Our Future', level = 32, useItem = 280394, objs = {%s}}" % objs)
        log(0)
        n = self.needs()['use']
        self.assertEqual(n['words'], 'Use Goaz Stone')
        self.assertIn('Heart of Modr 0/1', n['why'])                                     # which heart, as his log counts it
        log(1)
        self.assertNotIn('use', self.needs())                                              # Modr's heart held: not here
        self.s.run('fake.pos = {map = 1437, x = 0.669, y = 0.711}')                     # Golm's spot: still wanted
        self.s.fire('ZONE_CHANGED')
        log(1)
        self.assertIn('Heart of Golm 0/1', self.needs()['use']['why'])
        # QUEST-06t2 (12-15, "still getting this stone thing on the 2nd todo"): the Wetlands skipped, the plan leaves the
        # quest out: no stone; put off as too hard, the same
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)
        self.s.run("NS.ask('Leveling', 'setSkip', 1437, 'Wetlands', true)")
        log(1)
        self.assertNotIn('use', self.needs())
        self.assertIn('QUEST-06t2', ' '.join(self.s.pyev("NS.ask('Quests', 'debug')")['use']['why']))
        self.s.run("NS.ask('Leveling', 'setSkip', 1437, 'Wetlands', false)")
        log(1)
        self.assertIn('use', self.needs())
        self.s.run("for m in NS.each() do if m.name == 'Director' then m:charSaved().tooHard = {[98310] = 30} end end; "
                   "NS.bus.publish('Director.planEdited')")
        log(1)
        self.assertNotIn('use', self.needs())
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class LeftoverTests(Base):
    level = 10
    before_login = WOLF_MEAT % 0

    def test_a_quest_item_no_quest_uses_gets_a_destroy_row(self):                 # QUEST-16
        self.bags("[3] = {id = 750, count = 3}")
        n = self.needs()['destroy']
        self.assertEqual((n['words'], n['quick']), ('Destroy Tough Wolf Meat x3', True))
        self.press('destroy')
        self.assertIn(('destroy', 750), self.acts())
        self.assertIn('Destroyed Tough Wolf Meat', self.chat())

    def test_its_quest_in_the_log_keeps_it(self):                                 # BAG-05
        self.log(LOG_33)
        self.bags("[3] = {id = 750, count = 3}")
        self.assertNotIn('destroy', self.needs())
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['750'], 'keep')

    def test_an_unknown_quest_in_the_log_keeps_every_quest_item(self):            # BAG-05a
        self.log("{id = 999999, title = 'Something New', level = 10, objs = {}}")
        self.bags("[3] = {id = 750, count = 3}")
        self.assertNotIn('destroy', self.needs())

    def test_one_a_vendor_buys_goes_to_the_vendor(self):
        self.s.run(WOLF_MEAT % 5)
        self.bags("[3] = {id = 750, count = 3}")
        self.assertNotIn('destroy', self.needs())
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['750'], 'vendor')



class CountTests(Base):                                                            # BAG-05c (12-01)
    # "you only need to keep the amount the quest is asking for" (Westfall Stew complete, 20 Murloc Eyes, 22 Okra held)
    level = 6
    before_login = BOAR_MEAT

    def fates(self):
        return {(f['bag'], f['slot']): f for f in self.s.pyev("NS.ask('Bags', 'fates')") if f['item'] == '769'}

    def test_only_the_count_the_quest_asks_for_is_kept(self):
        self.log(LOG_86)                                                            # Pie for Billy: 4 Chunk of Boar Meat
        self.bags("[1] = {id = 769, count = 3}, [2] = {id = 769, count = 2}, [3] = {id = 769, count = 5}")
        claim = [c for c in self.s.pyev("NS.ask('Quests', 'claims')") if str(c['item']) == '769'][0]
        self.assertEqual((claim['count'], claim['only']), (4, True))
        self.assertIn('asks for 4', claim['why'])
        f = self.fates()
        self.assertEqual(f[(0, 3)]['fate'], 'keep')                                 # the 5 hold the 4
        self.assertIn('holds them', f[(0, 3)]['why'])
        for slot in (1, 2):                                                         # the rest goes its way
            self.assertNotEqual(f[(0, slot)]['fate'], 'keep')
            self.assertIn('More than the quests ask for (4 kept)', f[(0, slot)]['why'])

    def test_stacks_within_the_count_are_kept(self):
        self.log(LOG_86)
        self.bags("[1] = {id = 769, count = 2}, [2] = {id = 769, count = 2}")
        self.assertEqual({f['fate'] for f in self.fates().values()}, {'keep'})

    def test_the_bank_keeps_only_what_the_bags_lack(self):
        self.log(LOG_86)
        self.s.run('fake.installBankBags(); fake.bank = {[-1] = {size = 28, items = {[1] = {id = 769, count = 10}}}}')
        self.bags("[1] = {id = 769, count = 4}")                                     # the bags hold the 4
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(2)
        self.assertTrue(self.s.pyev("NS.ask('Bags', 'bankFree')").get('-1:1'))       # judged as anything nothing keeps
        self.bags("[1] = {id = 769, count = 1}")                                     # the bags lack 3: the bank's stay
        self.assertFalse((self.s.pyev("NS.ask('Bags', 'bankFree')") or {}).get('-1:1'))

    def test_after_the_turn_in_nothing_is_kept_for_it(self):
        self.log(LOG_86)
        self.bags("[1] = {id = 769, count = 20}")
        self.assertEqual(self.fates()[(0, 1)]['fate'], 'keep')
        self.log("{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}")
        self.bags("[1] = {id = 769, count = 20}")
        self.assertNotEqual(self.fates()[(0, 1)]['fate'], 'keep')


ROUTE_33 = JOURNEY.replace('stamp = 11', 'stamp = 12').replace("{kind = 'pick', q = 15,", "{kind = 'pick', q = 33, title = 'Wolves Across the Border', who = 'Eagan Peltskinner', "
                           "npc = 196, map = 1429, x = 48.17, y = 42.94, t = 505},\n    {kind = 'pick', q = 15,")


class RouteItemTests(Base):
    level = 10
    before_login = WOLF_MEAT % 0

    def test_what_a_journey_pickup_asks_for_is_kept(self):                        # QUEST-01a
        self.s.run(ROUTE_33)
        self.bags("[3] = {id = 750, count = 3}")
        self.assertNotIn('destroy', self.needs())
        claim = [c for c in self.s.pyev("NS.ask('Quests', 'claims')") if c['item'] == 750]
        self.assertIn('QUEST-01a', claim[0]['why'])


PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
          "['769'] = {12, 10, 4800}, ['2672'] = {120, 100, 1200}}}}")
BOOK = ("ForeverSquireDB.modules.Professions.chars['" + ME + "'] = ForeverSquireDB.modules.Professions.chars['" + ME + "'] or {}; "
        "ForeverSquireDB.modules.Professions.chars['" + ME + "'].books = {Cooking = {[9999] = {item = '769', learned = true, "
        "qty = 1, name = 'Boar Chunks', reagents = {{item = '2672', count = 1}}}}}")


class BringTests(Base):
    level = 6
    plugs = PLUGS + ['PriceData']
    before_login = BOAR_MEAT + '; ' + STRINGY + '; ' + PRICES

    def stock(self):
        return [st for st in self.s.pyev("NS.ask('Quests', 'stock')") or [] if st['item'] in ('769', '2672')]

    def buys(self):
        return self.s.pyev("NS.ask('Quests', 'houseBuys')") or []

    def test_an_item_his_quest_asks_for_is_mailed_or_bought_under_its_worth(self):    # QUEST-11c, MAIL-05c
        self.bags("[1] = {id = 769, count = 1}")
        self.log(LOG_86)
        st = self.stock()
        self.assertEqual((st[0]['item'], st[0]['bags'], st[0]['get']), ('769', 4, ['bank', 'vendor', 'mail']))
        self.assertEqual(self.buys(), [])                                                 # no Make Money spot measured
        self.s.run("ForeverSquireDB.modules.Quests.chars['" + ME + "'].pantry = {items = {}, itemWorth = 50}")
        self.s.frame(2)
        b = self.buys()[0]
        self.assertEqual((b['item'], b['count'], b['maxUnit']), ('769', 3, 50))

    def test_a_quest_of_things_to_bring_may_cost_what_it_pays(self):                  # QUEST-11d, MAIL-05c
        # 12-13, Look To The Stars: "simply get a bronze tube and turn it in for 2K experience"; the tube was 6s at the
        # house against the 5s one and a half kills of his time were worth
        self.bags("[1] = {id = 769, count = 1}")
        self.log(LOG_86)
        # the gold a minute the pantry weighed with (100c); Farming's spots are never asked here (OTHER-11al, 12-13: ~470 ms
        # in his game, asked at each change of his log: a 500 ms freeze each time)
        self.s.run("ForeverSquireDB.modules.Quests.chars['" + ME + "'].pantry = {items = {}, itemWorth = 50, goldHour = 6000}")
        self.s.run("SPOTS_ASKED = 0; for m in NS.each() do if m.name == 'Farming' then m.answers.spots = function() "
                   "SPOTS_ASKED = SPOTS_ASKED + 1; return {{measured = 'session', perHour = 6000}} end end end")
        self.s.run("for m in NS.each() do if m.name == 'Pace' then m.answers.rate = function() return 3000 end end end")
        # Tidwell holds 4 for his own Pie for Billy: none of them is spare (was: counted, so nothing was bought)
        self.s.run("ForeverSquireDB.modules.Characters.chars['" + OTHER + "'] = {level = 6, bags = {[0] = {items = "
                   "{[1] = {item = '769', count = 4}}}}}; ForeverSquireDB.modules.Quests.chars['" + OTHER + "'] = "
                   "{log = {" + LOG_86.replace('1/4', '4/4') + "}}")
        self.s.frame(2)
        x = self.s.pyev("NS.ask('Quest data', 'quest', 86).x")
        paid = int(x / 3000 * 60 * 100 / 4)                       # its experience in his minutes at 100c a minute, a unit
        self.assertGreater(paid, 50)
        b = self.buys()[0]
        self.assertEqual((b['item'], b['count'], b['maxUnit']), ('769', 3, paid))
        self.assertIn('what the quest pays, QUEST-11d', b['why'])
        self.s.run("for m in NS.each() do if m.name == 'Pace' then m.answers.rate = function() return nil end end end")
        self.s.frame(2)
        self.assertEqual(self.buys()[0]['maxUnit'], 50)                               # no rate of his: QUEST-11b's
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(5)
        self.assertEqual(self.s.ev('SPOTS_ASKED'), 0)
        self.errors()

    def test_one_his_recipe_makes_is_made_or_bought_when_cheaper(self):          # PROF-22
        self.s.run(BOOK)
        self.bags("[1] = {id = 769, count = 1}")
        self.log(LOG_86)
        b = self.buys()                                                                   # parts 3 x 100 against 3 x 10
        self.assertEqual([(x['item'], x['count']) for x in b], [('769', 3)])
        self.assertIn('cheaper at the house', b[0]['why'])
        self.assertEqual(self.s.pyev("NS.ask('Quests', 'crafts')"), [])
        self.s.run("NS.PriceData.markets['" + MARKET + "']['769'] = {1200, 1000, 4800}")
        self.s.frame(2)
        c = self.s.pyev("NS.ask('Quests', 'crafts')")
        self.assertEqual((c[0]['item'], c[0]['spell'], c[0]['prof'], c[0]['count']), ('769', 9999, 'Cooking', 3))
        self.assertIn('PROF-22', c[0]['why'])
        self.assertEqual([(st['item'], st['bags']) for st in self.stock()], [('2672', 3)])
        self.assertEqual([(x['item'], x['count'], x.get('part')) for x in self.buys()], [('2672', 3, True)])
        self.errors()


class PantryTests(Base):
    before_login = BOAR_MEAT + "; fake.completed = {85}"

    def test_items_for_quests_three_levels_ahead_are_laid_up_in_the_bank(self):  # QUEST-11, 11a, 11b
        self.s.run("ForeverSquireDB.modules.Quests.chars['" + OTHER + "'] = {log = {{id = 86, title = 'Pie for Billy', "
                   "objs = {{name = 'Chunk of Boar Meat', have = 0, need = 4}}}}}")
        self.s.run("for m in NS.each() do if m.name == 'Farming' then m.answers.spots = function() "
                   "return {{measured = 'session', perHour = 6000}} end end end")
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.s.frame(20)
        p = self.s.pyev("NS.ask('Quests', 'debug')")['pantry']
        self.assertEqual((p['goldHour'], p['itemWorth']), (6000, 87))                      # 1.5 kills of 35 s at 100c a minute
        st = [x for x in self.s.pyev("NS.ask('Quests', 'stock')") if x['item'] == '769'][0]
        self.assertEqual((st['bags'], st['bank'], st['urgency']), (0, 4, 'someday'))
        self.assertIn('Pie for Billy (level 6)', st['why'])
        b = [x for x in self.s.pyev("NS.ask('Quests', 'houseBuys')") if x['item'] == '769'][0]
        self.assertEqual((b['count'], b['maxUnit'], b['urgency']), (4, 87, 'someday'))
        fates = None
        self.bags("[1] = {id = 769, count = 4}")
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['769'], 'bank')                                            # it waits in the bank
        self.assertEqual([x for x in self.s.pyev("NS.ask('Quests', 'houseBuys')") if x['item'] == '769'], [])
        self.errors()

    def test_with_no_spot_measured_nothing_is_laid_up(self):
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.frame(5)
        p = self.s.pyev("NS.ask('Quests', 'debug')")['pantry']
        self.assertEqual(p['why'], 'no Make Money spot measured yet')


if __name__ == '__main__':
    unittest.main()
