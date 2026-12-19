"""Step 6 (squire/spec/leveling.md): Characters, Quests, Pace, the Leveling mode following the compiled journey, and
the AFK alarm."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
MCBRIDE = "{map = 1429, x = 48.92, y = 41.61}"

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

LOG_783 = "fake.questLog = {{header = true, title = 'Elwynn Forest'}, {id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}}"
LOG_7 = ("fake.questLog = {{header = true, title = 'Elwynn Forest'}, {id = 7, title = 'Kobold Camp Cleanup', level = 2, "
         "objs = {{type = 'monster', text = 'Kobold Vermin slain: %d/10', numRequired = 10, numFulfilled = %d, finished = %s}}}}")


class Base(SquireCase):
    ui = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=self.ui)
        self.s.run('fake.me.level = 2; fake.me.xp = 100; fake.me.xpMax = 400')
        self.s.run('fake.pos = {map = 1429, x = 0.4892, y = 0.4170}')
        self.setup_more()
        self.s.login()
        self.s.advance(4)                                  # the first log read (2 s) and the finished list (3 s)
        self.s.frame(2)

    def setup_more(self):
        pass

    def log(self, code):
        self.s.run(code)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)

    def acts(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or [])]


class CharactersTests(Base):
    def test_his_facts_are_read_and_a_level_up_is_said(self):
        me = self.s.pyev("NS.ask('Characters', 'me')")
        self.assertEqual((me['level'], me['xp'], me['xpMax'], me['raceId'], me['classId'], me['side']), (2, 100, 400, 7, 8, 'A'))
        self.s.run("NS.test_up = nil; NS.bus.listen({name = 'test', state = 'ready'}, 'Characters.levelUp', function(l) NS.test_up = l end)")
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.assertEqual(self.s.ev('NS.test_up'), 3)


class QuestLogTests(Base):
    def test_the_log_is_read_with_its_objectives(self):
        self.log(LOG_7 % (3, 3, 'false'))
        e = self.s.pyev("NS.ask('Quests', 'quest', 7)")
        self.assertEqual((e['title'], e['zone']), ('Kobold Camp Cleanup', 'Elwynn Forest'))
        self.assertEqual(e['objs'][0]['name'], 'Kobold Vermin slain')
        self.assertEqual((e['objs'][0]['have'], e['objs'][0]['need']), (3, 10))
        self.assertFalse(self.s.ev("NS.ask('Quests', 'objectiveDone', 7, 'Kobold Vermin')"))
        self.log(LOG_7 % (10, 10, 'true'))
        self.assertTrue(self.s.ev("NS.ask('Quests', 'objectiveDone', 7, 'Kobold Vermin')"))

    def test_the_games_finished_word_wins(self):
        self.log(LOG_7 % (10, 10, 'false'))                   # QUEST-06h: 10/10 but the game says not finished
        self.assertFalse(self.s.ev("NS.ask('Quests', 'objectiveDone', 7, 'Kobold Vermin')"))

    def test_finished_quests_come_from_the_game_and_a_turn_in_adds(self):
        self.s.run('fake.completed = {1, 2, 783}')
        self.s.run("NS.bus.publish('Core.ready')")
        self.s.advance(4)
        self.assertTrue(self.s.ev("NS.ask('Quests', 'done', 783)"))
        self.assertEqual(self.s.ev("NS.ask('Quests', 'debug').via"), 'GetAllCompletedQuestIDs')
        self.s.fire('QUEST_TURNED_IN', 7, 300, 50)
        self.assertTrue(self.s.ev("NS.ask('Quests', 'done', 7)"))


class QuestWindowTests(Base):
    def setup_more(self):
        self.s.run(JOURNEY)
        self.s.run("fake.npc(197, 'Marshal McBride')")

    def test_a_done_quest_is_handed_in_and_only_wanted_quests_are_taken(self):
        self.log(LOG_783)
        self.s.run("fake.gossip = {active = {{questID = 783, title = 'A Threat Within', isComplete = true}}, "
                   "available = {{questID = 54, title = 'Report to Goldshire'}, {questID = 7, title = 'Kobold Camp Cleanup'}}}")
        self.s.fire('GOSSIP_SHOW')
        self.assertEqual(self.acts()[-1], ('selectActive', 783))
        self.s.run("fake.gossip.active = {}")
        self.s.fire('GOSSIP_SHOW')
        self.assertEqual(self.acts()[-1], ('selectAvailable', 7))            # the journey's; 54 is not wanted
        self.s.run('fake.offered = 7')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts()[-1], ('accept', 7))
        self.s.run('fake.offered = 54')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts()[-1], ('accept', 7))                    # 54 left alone

    def test_in_a_starting_zone_every_quest_offered_is_taken(self):                    # JOURNEY-17c (11-30)
        # "in a starting zone, i want to do ALL the quests. not just some, ALL." (and QuestieDB lacks some of them)
        self.assertFalse(self.s.ev("NS.ask('Quests', 'wanted', 54)"))
        self.s.run("NS.journeys[NS.game.me()].startMaps = {1429}; NS.journeys[NS.game.me()].stamp = 12")
        self.s.run('fake.offered = 54')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts()[-1], ('accept', 54))
        self.s.run('fake.pos = {map = 1436, x = 0.5, y = 0.5}')                          # Westfall: no starting zone
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(2)
        self.s.run('fake.acts = {}; fake.offered = 64')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])

    def test_the_next_step_of_a_chain_is_taken_within_five_minutes(self):
        self.s.run("NS.journeys = {}")
        self.s.fire('QUEST_TURNED_IN', 7, 300, 50)
        self.s.run('fake.offered = 15')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts()[-1], ('accept', 15))
        self.s.run('fake.acts = {}; fake.offered = 15')
        self.s.advance(301)
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])

    def test_never_with_shift_held_in_a_fight_or_in_gamepad_style(self):
        self.s.run('fake.offered = 7')
        for setup, undo in (('fake.shift = true', 'fake.shift = false'), ('fake.style = 1', 'fake.style = 0'),
                            ('fake.combat = true', 'fake.combat = false')):
            self.s.run(setup)
            self.s.fire('QUEST_DETAIL')
            self.s.run(undo)
        self.assertEqual(self.acts(), [])

    def test_the_reward_that_sells_for_most_without_a_gear_module(self):
        self.s.run("fake.items[101] = {'Cheap', 'l', 2, 5, 1, 'Consumable', 'Potion', 5, '', 0, 10, 0, 1}")
        self.s.run("fake.items[102] = {'Dear', 'l', 2, 5, 1, 'Consumable', 'Potion', 5, '', 0, 90, 0, 1}")
        self.s.run("fake.choices = {{link = '101'}, {link = '102'}}; fake.offered = 783")
        self.s.fire('QUEST_COMPLETE')
        self.assertEqual(self.acts()[-1], ('reward', 2))                      # no gear among them

    def chat(self):
        return self.s.pyev('fake.chat') or []

    def test_a_choice_of_gear_is_taken_by_itself(self):                               # QUEST-08d (12-04)
        # "i've been watching the loot rewards and you do pick the right choice so please make turning in quests fully
        # automatic again" (QUEST-08b had it wait for his click)
        self.s.run("fake.items[101] = {'Cheap', 'l', 2, 5, 1, 'Armor', 'Cloth', 1, 'INVTYPE_HEAD', 0, 10, 4, 1}")
        self.s.run("fake.items[102] = {'Dear', 'l', 2, 5, 1, 'Armor', 'Cloth', 1, 'INVTYPE_HEAD', 0, 90, 4, 1}")
        self.s.run("fake.choices = {{link = '101'}, {link = '102'}}; fake.offered = 783; fake.windows.quest = true")
        self.s.fire('QUEST_COMPLETE')
        self.assertEqual(self.acts()[-1], ('reward', 2))
        self.assertTrue(any('Took 102: no upgrade among them; it sells for the most' in c for c in self.chat()), self.chat())

    def test_a_choice_with_a_profession_reward_takes_his_professions_tool(self):       # QUEST-08c's pick, 08d
        self.s.run("fake.items[101] = {'Minor Healing Potion', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, 30, 0, 1}")
        self.s.run("fake.items[7005] = {'Skinning Knife', 'l', 1, 4, 1, 'Trade Goods', 'Trade Goods', 1, '', 0, 2, 7, 0}")
        self.s.run("fake.items[102] = {'Recipe: Herb Baked Egg', 'l', 1, 5, 1, 'Recipe', 'Cooking', 1, '', 0, 9, 9, 5}")
        self.s.run("fake.skillLines = {{'Skinning', 12, 75}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(1)
        self.s.run("fake.choices = {{link = '101'}, {link = '7005'}, {link = '102'}}; fake.offered = 783; fake.windows.quest = true")
        self.s.fire('QUEST_COMPLETE')
        self.assertEqual(self.acts()[-1], ('reward', 2))                      # his Skinning has no knife yet
        self.assertTrue(any('Skinning needs it' in c for c in self.chat()), self.chat())

    def test_a_profession_reward_with_none_of_his_is_taken_by_its_price(self):          # QUEST-08c's pick, 08d
        self.s.run("fake.items[101] = {'Minor Healing Potion', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, 30, 0, 1}")
        self.s.run("fake.items[2901] = {'Mining Pick', 'l', 1, 4, 1, 'Trade Goods', 'Trade Goods', 1, '', 0, 16, 7, 0}")
        self.s.run("fake.choices = {{link = '101'}, {link = '2901'}}; fake.offered = 783; fake.windows.quest = true")
        self.s.fire('QUEST_COMPLETE')
        self.assertEqual(self.acts()[-1], ('reward', 1))

    def test_a_reward_the_client_has_not_loaded_sells_for_the_item_lists_price(self):     # QUEST-08a (11-30)
        self.s.module("local _, FS = ...; FS.module('Item data', {}):answer('item', function(id) "
                      "if tonumber(id) == 101 then return {sellPrice = 10} elseif tonumber(id) == 102 then return {sellPrice = 90} end "
                      "end)")
        self.s.run("fake.items[101] = nil; fake.items[102] = nil; fake.choices = {{link = '101'}, {link = '102'}}; fake.offered = 783")
        self.s.fire('QUEST_COMPLETE')
        self.assertEqual(self.acts()[-1], ('reward', 2))

    def test_the_window_closes_when_nothing_more_is_wanted_here(self):
        self.log(LOG_783)
        self.s.run("fake.windows.gossip = true; fake.gossip = {active = {{questID = 783, title = 'A Threat Within', isComplete = true}}, available = {{questID = 54, title = 'Report to Goldshire'}}}")
        self.s.fire('GOSSIP_SHOW')
        self.s.run("fake.gossip.active = {}")
        self.s.fire('GOSSIP_SHOW')
        self.assertEqual(self.acts()[-1], ('closeGossip',))

    def test_a_stuck_conversation_is_closed(self):
        self.s.run("fake.offered = 7; fake.talking = {QuestGiver = true}")
        self.s.fire('QUEST_DETAIL')
        self.s.advance(4)
        self.assertIsNone(self.s.pyev('fake.talking.QuestGiver'))
        self.assertTrue(any('was stuck' in c for c in self.s.pyev('fake.chat')))
        talk = [e['what'] for e in self.s.pyev("NS.ask('Quests', 'talk')")]
        self.assertIn('stuck: talking with no window open', talk)

    def test_switched_off_nothing_is_taken(self):
        self.s.run("NS.setSetting('Quests', 'autoAccept', false); fake.offered = 7")
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])


class PaceTests(Base):
    def test_a_fight_records_its_kill_and_experience(self):
        self.s.run("fake.units.target = {name = 'Kobold Vermin', level = 2, hp = 50, hpMax = 50}")
        self.s.fire('PLAYER_TARGET_CHANGED')
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.advance(8)
        self.s.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Kobold Vermin dies, you gain 45 experience.')
        self.s.run('fake.me.xp = 145')
        self.s.fire('PLAYER_XP_UPDATE', 'player')
        self.s.fire('PLAYER_REGEN_ENABLED')
        f = self.s.pyev("NS.ask('Pace', 'record').fights")[-1]
        self.assertEqual((f['x'], f['k'], f['m'], f['tg'], f['lv']), (45, 1, ['Kobold Vermin:2'], 'Kobold Vermin:2', 2))
        self.assertAlmostEqual(f['d'], 8, delta=0.2)

    def test_recovery_counts_the_seconds_stood_still(self):
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.run('fake.me.hp = 40')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.advance(10)                                    # 10 s still
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(5)                                     # 5 s walking: not counted
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.advance(6)
        self.s.run('fake.me.hp = 95')
        self.s.fire('UNIT_HEALTH', 'player')
        f = self.s.pyev("NS.ask('Pace', 'record').fights")[-1]
        self.assertAlmostEqual(f['r'], 16, delta=1)

    def test_a_turn_ins_experience_is_the_quests(self):
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.s.run('fake.me.xp = 180')
        self.s.fire('PLAYER_XP_UPDATE', 'player')
        q = self.s.pyev("NS.ask('Pace', 'record').quests")
        rec = q[783] if isinstance(q, dict) else None
        self.assertEqual((rec['xp'], rec['xa'], rec['my']), (80, 80, 2))

    def test_time_away_is_not_played(self):
        self.s.advance(100)
        self.s.run('fake.me.afk = true')
        self.s.fire('PLAYER_FLAGS_CHANGED', 'player')
        self.s.advance(300)
        self.s.run('fake.me.afk = false')
        self.s.fire('PLAYER_FLAGS_CHANGED', 'player')
        self.s.advance(50)
        self.assertAlmostEqual(self.s.ev("NS.ask('Pace', 'played')"), 154, delta=3)

    def test_unit_events_are_his_and_his_pets_only(self):
        self.s.run("NS.test_n = 0; NS.bus.listen({name = 'test', state = 'ready'}, 'UNIT_HEALTH', function() NS.test_n = NS.test_n + 1 end)")
        self.s.fire('UNIT_HEALTH', 'nameplate3')
        self.s.fire('UNIT_HEALTH', 'player')
        self.s.frame()
        self.assertEqual(self.s.ev('NS.test_n'), 1)


class LevelingTests(Base):
    ui = True

    def setup_more(self):
        self.s.run(JOURNEY)
        self.s.run("function LEVSTEPS() for m in NS.each() do if m.name == 'Leveling' then return m.next(1) end end end")

    def mode(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)

    def rows(self):
        return [r['words'] for r in (self.s.pyev("(NS.ask('Director', 'list'))") or [])]

    def test_a_skill_objective_names_the_skill_waits_and_the_next_step_leads(self):   # QUEST-30a (11-30)
        # "you have to raise your skinning level to 20 before you can turn this in" (QuestieDB names the trainer)
        self.s.run("fake.skillLines = {{'Skinning', 5, 75}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)                    # Kobold Camp Cleanup's earlier quest (QUEST-28d)
        self.s.advance(2)
        self.s.run("NS.journeys[NS.game.me()] = {stamp = 13, made = 1, from = {level = 2, xp = 100}, to = 4, visits = {"
                   "{map = 1429, zone = 'Elwynn Forest', lvlIn = 2, lvlOut = 4, mins = 30, steps = {"
                   "{kind = 'obj', q = 97971, title = 'Camping 101: Skinning', what = 'Mendalass Tattermend', map = 1429, x = 40, y = 40, t = 10},"
                   "{kind = 'turn', q = 97971, title = 'Camping 101: Skinning', who = 'Mendalass Tattermend', npc = 257024, map = 1429, x = 40, y = 40, t = 20},"
                   "{kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 30}}}}}")
        self.log("fake.questLog = {{header = true, title = 'Camping'}, {id = 97971, title = 'Camping 101: Skinning', level = 6, "
                 "objs = {{type = 'object', text = 'Raise your skinning skill to 20', numRequired = 1, numFulfilled = 1, finished = false}}}}")
        self.mode()
        rows = self.s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Pick up [2] Kobold Camp Cleanup · Marshal McBride')
        skill = next(r for r in rows if r['words'].startswith('Raise Skinning'))
        self.assertEqual(skill['words'], 'Raise Skinning to 20 (now 5) · Camping 101: Skinning')
        self.assertTrue(skill.get('wait'))
        self.assertFalse(skill.get('place'))

    def test_the_quest_leads_the_to_do_and_the_errand_takes_the_small_button(self):    # JOURNEY-19 (11-30)
        # "quests are first ... its the mailbox, repair, vendors.. etc that should be where quests are now"; "put the blue
        # stuff like mail, repair, vendor, on the smaller todo button, keep the quest stuff in the main todo"
        self.mode()
        self.s.run("NS.needs.raise('Vendor', 'repair', {words = 'Repair · Tephri', urgency = 'now', "
                   "place = {map = 1429, x = 60, y = 60, name = 'Tephri', npc = 4321}})")
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [1] A Threat Within · Marshal McBride')
        quick = self.s.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")
        self.assertEqual(quick['words'], 'Repair · Tephri')
        words = [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))")]
        self.assertLess(words.index('Turn in [1] A Threat Within · Marshal McBride'), words.index('Repair · Tephri'))
        self.s.run("NS.needs.raise('Vendor', 'sell', {words = 'Sell junk: Ruined Pelt', urgency = 'now'})")   # a vendor open
        self.s.frame(3)
        quick = self.s.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")
        self.assertEqual(quick['words'], 'Sell junk: Ruined Pelt')                     # right here: the small button's
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [1] A Threat Within · Marshal McBride')

    def test_selling_junk_is_the_small_buttons_last(self):                            # JOURNEY-19o (12-13)
        # "sell junk has LAST priority over the 2nd todo button, upgraded items in your bag to equip come first, taletns
        # come first... etc."
        self.mode()
        q = "(function() local _, _, q = NS.ask('Director', 'list'); return q end)()"
        self.s.run("NS.needs.raise('Vendor', 'sell', {words = 'Sell junk: Ruined Pelt', urgency = 'now'})")   # a vendor open
        self.s.run("NS.needs.raise('Gear', 'puton', {words = 'Put on Gray Leather Boots', urgency = 'now', quick = true})")
        self.s.frame(3)
        self.assertEqual(self.s.pyev(q)['words'], 'Put on Gray Leather Boots')
        self.s.run("NS.needs.drop('Gear', 'puton')")
        self.s.run("NS.needs.raise('Training', 'talent', {words = 'Talent point free: press to open your talents', "
                   "urgency = 'now', quick = true})")
        self.s.frame(3)
        self.assertEqual(self.s.pyev(q)['words'], 'Talent point free: press to open your talents')
        self.s.run("NS.needs.drop('Training', 'talent')")
        self.s.run("NS.needs.raise('Vendor', 'repair', {words = 'Repair', urgency = 'now'})")            # the same counter
        self.s.frame(3)
        self.assertEqual(self.s.pyev(q)['words'], 'Repair')
        self.s.run("NS.needs.drop('Vendor', 'repair')")
        self.s.frame(3)
        self.assertEqual(self.s.pyev(q)['words'], 'Sell junk: Ruined Pelt')                   # nothing else: its turn

    # JOURNEY-19a (12-01: "only quests and journey get the main todo button, destroying goes to the 2nd todo")
    def quick(self):
        return self.s.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")

    def test_a_row_that_is_not_the_journeys_never_takes_the_to_do(self):
        self.mode()
        self.s.run("NS.needs.raise('Hunter', 'ammoLow', {words = 'Ammo: 1 stack left', urgency = 'now', "
                   "place = {map = 1429, x = 60, y = 60, name = 'Tephri', npc = 4321}})")
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [1] A Threat Within · Marshal McBride')
        self.assertTrue(self.s.ev("NS.game.armed('To do').id:find('^Leveling:') ~= nil"))
        self.assertEqual(self.quick()['words'], 'Ammo: 1 stack left')                  # the small button's
        row = next(r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['words'] == 'Ammo: 1 stack left')
        self.assertEqual(row.get('section'), 'errands')                                # the blue window's

    def test_a_class_quest_to_pick_up_is_the_to_dos_never_the_small_buttons(self):   # JOURNEY-19f (12-04)
        # "fix the 2nd todo should have nothing with questing, that is for the other secondary stuff, the main todo is for quests"
        self.mode()
        self.s.run("NS.needs.raise('Class kit', 'classQuest', {words = 'Pick up Beat Bartleby · Bartleby', urgency = 'now', "
                   "place = {map = 1429, x = 60, y = 60, name = 'Bartleby', npc = 6090}})")
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Class kit:classQuest')    # QUEST-29: first
        quick = self.quick()
        self.assertFalse(quick and quick['words'] == 'Pick up Beat Bartleby · Bartleby', quick)
        row = next(r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['words'] == 'Pick up Beat Bartleby · Bartleby')
        self.assertNotEqual(row.get('section'), 'errands')
        self.assertIsNone(row.get('stop'))

    def test_the_class_quest_to_pick_up_is_the_huds_and_a_click_says_where(self):    # QUEST-29e (12-04)
        # "i see the warrior class quest but i click on a row to do it and nothing happens"
        self.mode()
        self.s.run("NS.needs.raise('Class kit', 'classQuest', {words = 'Pick up Beat Bartleby · Bartleby', urgency = 'now', "
                   "place = {map = 1429, x = 90, y = 90, name = 'Bartleby', npc = 6090}})")
        self.s.frame(3)
        self.s.advance(3)                                                    # the way settles (UI-42a)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['id'], 'Class kit:classQuest')
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual(hud['line1'], 'Pick up Beat Bartleby · Bartleby')
        self.assertEqual(hud['line2'], 'Bartleby')
        self.assertEqual((hud['map'], hud['x'], hud['y']), (1429, 90, 90))
        self.s.run("NS.bus.publish('Companion.pick', 'Class kit:classQuest')")            # it leads already
        self.s.frame(2)
        said = [c for c in self.s.pyev('fake.chat') if 'Pick up Beat Bartleby' in c]
        self.assertTrue(said and 'yd off' in said[-1] and '(90, 90)' in said[-1], said)
        self.s.run("NS.bus.publish('Companion.press', 'Class kit:classQuest')")           # the picked row's press
        self.s.frame(2)
        self.assertEqual(len([c for c in self.s.pyev('fake.chat') if 'Pick up Beat Bartleby' in c]), 2)

    def test_a_picked_errand_leads_the_way_and_the_to_do_keeps_the_quest(self):
        self.mode()
        self.s.run("NS.needs.raise('Vendor', 'repair', {words = 'Repair · Tephri', urgency = 'now', "
                   "place = {map = 1429, x = 60, y = 60, name = 'Tephri', npc = 4321}})")
        self.s.frame(3)
        self.s.run("NS.bus.publish('Game.pressed', 'Vendor:repair', 'Quick')")        # the small button, away from it
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Repair · Tephri')   # the way
        top = self.s.ev("NS.game.armed('To do').id")
        self.assertTrue(top.startswith('Leveling:'))                                   # the To do: the quest
        self.assertEqual(self.quick()['words'], 'Repair · Tephri')
        self.s.run(f"NS.bus.publish('Game.pressed', '{top}', 'To do')")                 # the quest's press
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [1] A Threat Within · Marshal McBride')

    def test_his_key_does_the_quest_while_the_errand_is_away(self):
        self.s.run("fake.bindings = fake.bindings or {}; fake.bindings['CLICK ForeverSquireTodoButton:LeftButton'] = {'F'}")
        self.s.fire('UPDATE_BINDINGS')
        self.mode()
        self.s.run("NS.needs.raise('Vendor', 'repair', {words = 'Repair · Tephri', urgency = 'now', "
                   "place = {map = 1429, x = 60, y = 60, name = 'Tephri', npc = 4321}})")
        self.s.frame(3)
        self.assertEqual(self.s.ev("NS.game.armed('Key').id"), self.s.ev("NS.game.armed('To do').id"))
        self.s.run("NS.needs.raise('Vendor', 'repair', {words = 'Repair · Tephri', urgency = 'now', "
                   "place = {map = 1429, x = 48.9, y = 41.7, name = 'Tephri', npc = 4321}})")   # he stands at it
        self.s.frame(3)
        self.assertEqual(self.s.ev("NS.game.armed('Key').id"), 'Vendor:repair')       # right here: the key's first

    def test_the_list_has_a_journey_section_and_a_folded_errands_one(self):          # UI-67 (11-30 later)
        # "can we divide between yellow and blue? like they each get their own section"; folded to one line out of town
        self.mode()
        self.s.run("NS.needs.raise('Vendor', 'repair', {words = 'Repair · Tephri', urgency = 'now', "
                   "place = {map = 1429, x = 60, y = 60, name = 'Tephri', npc = 4321}})")
        self.s.frame(3)
        heads = ('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                 'if c.words and c:IsShown() then out[#out + 1] = c.words:GetText() end end return out end)()')
        rows = ('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                'if c.rowId and c:IsShown() then out[#out + 1] = c.text:GetText() end end return out end)()')
        self.assertEqual(self.s.pyev(heads), ['JOURNEY · Elwynn Forest · levels 2-4', 'Errands: Repair'])   # JOURNEY-35: where it goes
        self.assertNotIn('Repair · Tephri', self.s.pyev(rows))                        # folded: named on its head
        self.s.run('(function() for _, c in ipairs(ForeverSquireCompanionRows.children) do if c.words and '
                   "c.words:GetText() == 'Errands: Repair' then fake.click(c) end end end)()")
        self.assertEqual(self.s.pyev(heads), ['JOURNEY · Elwynn Forest · levels 2-4', 'ERRANDS · on your compass'])
        self.assertIn('Repair · Tephri', self.s.pyev(rows))                           # his click opens it

    def test_at_the_house_its_buy_is_on_one_button_only(self):                       # UI-61c (11-30 later)
        # "both don't need this on their todo": the house's buy took the To do (UI-28) and the Quick (JOURNEY-19)
        self.mode()
        self.s.fire('AUCTION_HOUSE_SHOW')
        self.assertTrue(self.s.ev("NS.ask('Auction', 'houseOpen')"))
        self.s.run("NS.needs.raise('Buying', 'boots', {words = 'Buy 1 Gray Leather Boots for 3s 15c', urgency = 'now'})")
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Buying:boots')        # the house's, UI-28
        quick = self.s.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")
        self.assertIsNone(quick)
        self.assertIsNone(self.s.pyev("NS.game.armed('Quick')"))
        self.s.run("NS.needs.raise('Bags', 'open', {words = 'Open Small Pouch', urgency = 'now', quick = true})")
        self.s.frame(3)
        quick = self.s.pyev("(function() local _, _, q = NS.ask('Director', 'list'); return q end)()")
        self.assertEqual(quick['words'], 'Open Small Pouch')                           # its own quick thing stays

    def test_a_ready_quest_the_plan_lacks_is_turned_in_where_the_game_marks_it(self):   # QUEST-32 (11-30)
        # "right next to a quest turn after you had me turn one in about 5 seconds before this and it isn't having me
        # turn in the one right next to it" (Stolen Supplies: Forever's own, not in the quest data then; 990551: one the
        # data still lacks)
        self.mode()
        self.s.run("fake.questPins = {[1429] = {{questID = 990551, x = 0.4895, y = 0.4170}}}")
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 990551, title = 'Stolen Supplies', "
                 "level = 9, complete = true, objs = {{type = 'item', text = 'Stolen Shendar Supplies: 6/6', "
                 "numRequired = 6, numFulfilled = 6, finished = true}}})")
        self.s.advance(11)
        self.s.frame(3)
        top = self.s.pyev("NS.ask('Director', 'leading')")
        self.assertEqual(top['words'], 'Turn in [9] Stolen Supplies')                     # beside him: first
        self.assertEqual((top['place']['map'], round(top['place']['x'], 2)), (1429, 48.95))
        self.s.run("fake.questPins = {[1429] = {{questID = 990551, x = 0.20, y = 0.80}}}")    # far: after the plan's
        self.s.advance(11)
        self.s.run("NS.bus.publish('Quests.logChanged')")
        self.s.frame(3)
        words = self.rows()
        self.assertEqual(self.s.pyev("(NS.ask('Director', 'list'))")[0]['words'], 'Turn in [1] A Threat Within · Marshal McBride')
        self.s.pyev("NS.ask('Director', 'leading')")
        self.s.advance(4)                                                              # UI-42: the way settles
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [1] A Threat Within · Marshal McBride')
        self.assertIn('Turn in [9] Stolen Supplies', words)

    def test_a_ready_quest_the_plan_lacks_nearer_than_its_next_step_leads(self):     # QUEST-32c (12-03)
        # "why aren't you having me turn in "Bring Back the Mug" quest before i leave the little starting area? you were
        # going to have me leave about 800 yards north when this quest turn in was close by."
        self.mode()
        self.s.run("fake.pos = {map = 1429, x = 0.30, y = 0.60}")                       # McBride ~780 yd off
        self.s.run("fake.questPins = {[1429] = {{questID = 990551, x = 0.36, y = 0.60}}}")    # ~210 yd off
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 990551, title = 'Stolen Supplies', "
                 "level = 9, complete = true, objs = {{type = 'item', text = 'Stolen Shendar Supplies: 6/6', "
                 "numRequired = 6, numFulfilled = 6, finished = true}}})")
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(11)
        self.s.frame(3)
        rows = self.s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual(rows[0]['words'], 'Turn in [9] Stolen Supplies')
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'hudQuest')")['line1'], 'Turn in [9] Stolen Supplies')
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}"), [990551, 'turn'])

    def test_leading_turn_ins_the_plan_lacks_go_nearest_first(self):                  # QUEST-32g (12-15)
        self.mode()
        self.s.run("fake.pos = {map = 1429, x = 0.30, y = 0.60}")
        self.s.run("fake.questPins = {[1429] = {{questID = 990551, x = 0.37, y = 0.60}, {questID = 990552, x = 0.32, y = 0.60}}}")
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 990551, title = 'Stolen Supplies', "
                 "level = 9, complete = true, objs = {}}); table.insert(fake.questLog, {id = 990552, title = 'Lost Mug', "
                 "level = 9, complete = true, objs = {}})")
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(11)
        self.s.frame(3)
        rows = [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))")]
        self.assertEqual(rows[:2], ['Turn in [9] Lost Mug', 'Turn in [9] Stolen Supplies'])
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}"), [990552, 'turn'])

    def test_a_turn_in_he_picked_is_the_huds_too(self):                              # UI-56g (12-10)
        # "why does companion say fly to southshore and then the flight map says redrigde?" (the To do led his pick)
        self.mode()
        self.s.run("fake.pos = {map = 1429, x = 0.488, y = 0.42}")                      # at McBride: the plan's step here
        self.s.run("fake.questPins = {[1429] = {{questID = 990551, x = 0.10, y = 0.90}}}")    # far off
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 990551, title = 'Stolen Supplies', "
                 "level = 9, complete = true, objs = {{type = 'item', text = 'Stolen Shendar Supplies: 6/6', "
                 "numRequired = 6, numFulfilled = 6, finished = true}}})")
        self.s.advance(11)
        self.s.frame(3)
        self.assertNotEqual(self.s.pyev("NS.ask('Leveling', 'hudQuest')")['line1'], 'Turn in [9] Stolen Supplies')
        self.s.run("NS.bus.publish('Companion.pick', 'Leveling:loose990551')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [9] Stolen Supplies')
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'hudQuest')")['line1'], 'Turn in [9] Stolen Supplies')
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}"), [990551, 'turn'])

    def test_too_hard_moves_the_hud_with_the_to_do(self):                              # JOURNEY-30a (12-10)
        # "i made it to be level 25 but my hud still says to go to the blackrock champions"
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)                                       # A Threat Within turned in
        self.log(LOG_7 % (1, 1, 'false'))
        self.s.advance(11)
        self.s.frame(3)

        def lead():
            r = self.s.pyev("NS.ask('Director', 'leading')")
            return r, (self.s.pyev("NS.ask('Leveling', 'questOf', '%s')" % r['key']) or {}).get('quest')
        row, q = lead()
        self.assertEqual(q, 7)                                                            # Kobold Vermin 1/10
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}")[0], 7)
        lvl = self.s.ev("(NS.ask('Characters', 'me') or {}).level") or 1
        self.s.run("for m in NS.each() do if m.name == 'Director' then m.planPick('Leveling', '%s', 'hard:%d') end end"
                   % (row['key'], lvl + 2))
        self.s.advance(3)
        self.s.frame(3)
        row2, q2 = lead()
        self.assertNotEqual(q2, 7)                                                        # the To do moved on
        # JOURNEY-30c (12-15): its next, Investigate Echo Ridge, comes only once Kobold Camp Cleanup is turned in: left
        # out with it, the plan has nothing left here, and a plan from here is asked (JOURNEY-30d)
        self.assertNotEqual(q2, 15)
        self.assertEqual(row2['id'], 'Desktop link:sync')
        self.assertIn('Kobold Camp Cleanup off as too hard', row2['words'])
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}") or [], [])     # and the HUD left it too
        rows = {r['id']: r for r in self.s.pyev("(NS.ask('Director', 'list'))")}
        self.assertIn('Too hard for now', rows['Leveling:' + row['key']]['wait'])       # greyed in place
        self.assertNotIn('Investigate Echo Ridge', ' '.join(r['words'] for r in rows.values()))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_the_next_part_of_a_carried_chain_shows_its_objective(self):             # QUEST-33a (12-02)
        # "for the legend of stalven quest line i turned in at goldshire but then it had me go upstairs for the 2nd part
        # and loot a chest. the guide was not aware of that at all" (here: Skirmish at Echo Ridge after the plan's 15)
        self.mode()
        self.s.run("fake.pos = {map = 1429, x = 0.487, y = 0.292}")                     # at the kobold laborers
        self.s.fire('ZONE_CHANGED')
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 21, title = 'Skirmish at Echo Ridge', "
                 "level = 5, objs = {{type = 'monster', text = 'Kobold Laborer slain: 2/12', numRequired = 12, "
                 "numFulfilled = 2, finished = false}}})")
        self.s.advance(11)
        self.s.frame(3)
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if 'Echo Ridge' in r['words'] and 'Laborer' in r['words']]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['words'], 'Kobold Laborer slain 2/12 · [5] Skirmish at Echo Ridge')
        self.assertEqual((rows[0]['place']['map'], rows[0]['place']['x'], rows[0]['place']['y']), (1429, 48.8, 28.7))   # QUEST-20d's spots
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], rows[0]['words'])   # beside him: first

    def test_a_ready_quest_the_plan_lacks_goes_to_the_data_s_turn_in_npc(self):       # QUEST-32b (12-02)
        # "right now i dn't have a direction or something to know where this is supposed to be turned in" (The Legend of
        # Stalvan's next part, taken at Moonbrook's footlocker: Clerk Daltry in Darkshire)
        self.mode()
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 68, title = 'The Legend of Stalvan', "
                 "level = 28, complete = true, objs = {}})")
        self.s.advance(11)
        self.s.frame(3)
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if 'Stalvan' in r['words']]
        self.assertEqual(rows[0]['words'], 'Turn in [28] The Legend of Stalvan · Clerk Daltry')
        self.assertEqual((rows[0]['place']['map'], rows[0]['place']['x'], rows[0]['place']['y']), (1431, 72.54, 46.87))

    def test_a_faire_turn_in_waits_until_its_people_are_seen(self):                   # QUEST-07o (12-10)
        # "darkmoon fair is here just not in gold shire" (Bumblewit sent south of Goldshire to Gelvas Grimegate)
        self.mode()
        self.s.run("fake.pos = {map = 1429, x = 0.415, y = 0.69}")                      # the Faire's spot by Goldshire
        self.s.fire('ZONE_CHANGED')
        self.log(LOG_7 % (0, 0, 'false') + "; table.insert(fake.questLog, {id = 7905, title = 'The Darkmoon Faire', "
                 "level = 60, complete = false, objs = {{type = 'event', text = 'Deliver the Free Ticket Voucher', "
                 "numRequired = 1, numFulfilled = 1, finished = true}}})")
        self.assertTrue(self.s.ev("NS.ask('Quest data', 'isFaire', 7905)"))           # it pays Faire reputation
        self.assertTrue(self.s.ev("NS.ask('Quest data', 'faireNpc', 14828)"))         # Gelvas Grimegate
        self.s.advance(11)
        self.s.frame(3)
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if 'Darkmoon' in r['words']]
        self.assertIn('moves between Goldshire and Mulgore', rows[0].get('wait') or '')
        self.assertNotIn('Darkmoon', (self.s.pyev("NS.ask('Director', 'leading')") or {}).get('words') or '')
        self.assertFalse(self.s.ev("NS.ask('Quest data', 'faireNpc', 14842)"))        # its barker stands in Ironforge
        # Gelvas on a nameplate: the Faire is here this hour, and the turn-in leads to him
        self.s.run("fake.units['nameplate1'] = {name = 'Gelvas Grimegate', level = 35, friend = true, "
                   "guid = 'Creature-0-1-0-1-14828-0000000001'}")
        self.s.fire('NAME_PLATE_UNIT_ADDED', 'nameplate1')
        self.s.advance(11)
        self.s.frame(3)
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if 'Darkmoon' in r['words']]
        self.assertFalse(rows[0].get('wait'))
        self.assertEqual((rows[0]['place']['map'], rows[0]['place']['x'], rows[0]['place']['y']), (1429, 41.5, 68.87))

    def test_a_quest_item_to_use_is_on_the_button_at_its_place(self):                 # QUEST-06s, 06t (11-30)
        # "if you get a quest item that can be actually used, we need to add a button with the item so i can use it"
        self.mode()
        self.s.run("fake.items[6000] = {'Kobold Torch', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 6000, count = 1}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.run("fake.pos = {map = 1429, x = 0.10, y = 0.90}")                       # far from the kobolds
        self.s.fire('ZONE_CHANGED')
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, useItem = 6000, objs = {{type = "
                 "'monster', text = 'Kobold Vermin slain: 3/10', numRequired = 10, numFulfilled = 3, finished = false}}}}")
        self.s.advance(2)
        self.s.frame(3)
        use = [n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests' and n['key'] == 'use']
        self.assertEqual(use, [])                                                      # QUEST-06t: far, not yet
        spot = self.s.pyev("NS.ask('Quest data', 'objectives', 7)")[0]['spots'][0]
        self.s.run(f"fake.pos = {{map = {spot['map']}, x = {spot['x'] / 100}, y = {spot['y'] / 100}}}")
        self.s.fire('ZONE_CHANGED')
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(3)
        use = [n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests' and n['key'] == 'use']
        self.assertTrue(use, self.s.pyev("NS.ask('Quests', 'debug')").get('use'))
        self.assertEqual((use[0]['act'], use[0]['quick'], use[0]['alert'], use[0]['item']),
                         ({'type': 'item', 'item': 'item:6000'}, True, 'quest', 6000))     # the gold quest border

    def test_a_class_quest_is_his_row_to_click_and_the_plan_goes_on(self):              # QUEST-29k (12-07), 06s
        # "from now on just work in class quests as picking them up. i'll do them on my own ... when i click on it then
        # it takes me on the journey to complete it" (was QUEST-29c, 11-30: the only quest until it is done);
        # "quest AGAIN says use an item that i received and is in my bags and you are NOT putting on my 2nd todo"
        # a class quest the quest data lacks (Taming the Beast, a Skyborne hunter's, is in it since DATA-32: taken out here)
        self.s.run('NS.QuestieData.quests[94978] = nil')
        self.mode()
        cls = self.s.ev("NS.ask('Characters', 'me').class")
        header = cls[:1] + cls[1:].lower()
        self.s.run("fake.items[7000] = {'Taming Rod', 'l', 1, 1, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 7000, count = 1}}}}; "
                   "fake.questPins = {[1429] = {{questID = 94978, x = 0.20, y = 0.80}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.log(LOG_783[:-1] + ", {header = true, title = '%s'}, {id = 94978, title = 'Taming the Beast', level = 10, "
                 "useItem = 7000, objs = {{type = 'monster', text = 'Tame a Windsong Crawler', finished = false}}}}" % header)
        self.s.advance(3)
        self.s.frame(3)
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['owner'] == 'Leveling']
        [row] = [r for r in rows if r['id'] == 'Leveling:class94978']
        self.assertEqual((row['words'], row.get('quiet')), ('Tame a Windsong Crawler · [10] Taming the Beast', True))
        self.assertGreater(len(rows), 1)                                                    # the plan goes on
        self.assertEqual((row['place']['map'], round(row['place']['x'])), (1429, 20))          # the game's marker
        self.assertNotEqual((self.s.pyev("NS.game.armed('To do')") or {}).get('id'), 'Leveling:class94978')
        self.s.run("NS.bus.publish('Companion.pick', 'Leveling:class94978')")                 # his click: it leads
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Leveling:class94978')
        use = [n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests' and n['key'] == 'use']
        self.assertTrue(use, self.s.pyev("NS.ask('Quests', 'debug')").get('use'))   # far from it: on the button still
        self.assertEqual(use[0]['act'], {'type': 'item', 'item': 'item:7000'})
        self.log(LOG_783[:-1] + ", {header = true, title = '%s'}, {id = 94978, title = 'Taming the Beast', level = 10, "
                 "complete = true, useItem = 7000, objs = {{type = 'monster', text = 'Tame a Windsong Crawler', "
                 "finished = true}}}}" % header)
        self.s.advance(3)
        self.s.frame(3)
        rows = [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Leveling:class94978']
        self.assertEqual(rows, ["Turn in [10] Taming the Beast · Quel'ana Quickgale"])   # QUEST-29d: the data's NPC
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Leveling:class94978')    # his pick holds

    def test_a_class_quests_turn_in_is_at_the_quest_datas_npc(self):                  # QUEST-29d, 06x (12-03)
        # "i ran all the way east trying to find this waypoint and it turns out its in iron forge. and the quest says where
        # its located. or maybe i can just get the quest text if that's not possible when i hover over something?"
        self.mode()
        cls = self.s.ev("NS.ask('Characters', 'me').class")
        header = cls[:1] + cls[1:].lower()
        self.s.run("fake.questPins = {[1429] = {{questID = 1679, x = 0.90, y = 0.50}}}; "        # the game's marker: off
                   "C_QuestLog.GetLogIndexForQuestID = function(id) "
                   "for i, e in ipairs(fake.questLog) do if e.id == id then return i end end end")
        self.log(LOG_783[:-1] + ", {header = true, title = '%s'}, {id = 1679, title = 'Muren Stormpike', level = 10, "
                 "complete = true, goal = 'Speak with Muren Stormpike in Ironforge.', "
                 "text = 'Go, and learn. You can find Muren at the Hall of Arms in the Military Ward of Ironforge.', "
                 "objs = {}}}" % header)
        self.s.advance(3)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Companion.pick', 'Leveling:class1679')")         # QUEST-29k: his click, it leads
        self.s.advance(3)
        self.s.frame(3)
        rows = [r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Leveling:class1679']
        self.assertEqual([r['words'] for r in rows], ['Turn in [10] Muren Stormpike'])
        p = rows[0]['place']
        self.assertEqual((p['map'], round(p['x']), round(p['y'])), (1455, 71, 90))      # the data's Muren, in Ironforge
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual((hud['kind'], hud['line1'], hud['spots'][0]['map']), ('turn', 'Turn in [10] Muren Stormpike', 1455))
        self.assertEqual(self.s.pyev("{NS.ask('Leveling', 'current')}"), [1679, 'turn'])
        tip = self.s.pyev("""(function()
            local row
            for _, r in ipairs(NS.ask('Director', 'list')) do if r.owner == 'Leveling' then row = r end end
            for m in NS.each() do if m.name == 'Companion' then local t, l = m.tipOf(row); return {t, l} end end
        end)()""")
        self.assertIn('The quest', tip[0])
        text = ' '.join(tip[1])
        self.assertIn('Speak with Muren Stormpike in Ironforge.', text)
        self.assertIn('Quest text', text)
        self.assertIn('You can find Muren at the Hall of Arms in the Military Ward of Ironforge.', text)

    def test_a_quest_an_npc_offered_is_picked_up_when_he_is_near_it_again(self):      # QUEST-34, 33 (11-30)
        # "standing right next to 2 quests why is it not having me pick them up" (Forever's own, not in the quest data)
        self.mode()
        self.s.run("fake.units.npc = {name = 'Dondallion Whisperwind', guid = 'Creature-0-1-2-3-299001-0000'}; "
                   "fake.gossip.available = {{questID = 99901, title = 'Winds of Change', questLevel = 3}, "
                   "{questID = 99902, title = 'Far Too High', questLevel = 20}}")
        self.s.run('NS.game.hud = NS.game.hud; fake.shift = true')                       # he talks for himself here
        self.s.fire('GOSSIP_SHOW')
        self.s.run('fake.shift = false; fake.units.npc = nil')
        givers = self.s.pyev("NS.ask('Quests', 'givers')")
        self.assertEqual(sorted(givers['299001']['quests']), ['99901', '99902'])
        self.s.advance(11)
        self.s.run("NS.bus.publish('Quests.logChanged')")
        self.s.frame(3)
        words = [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))")]
        self.assertEqual(words[0], 'Pick up Winds of Change · Dondallion Whisperwind')   # beside him: first
        self.assertNotIn('Pick up Far Too High · Dondallion Whisperwind', words)          # 17 over him: not yet
        self.assertTrue(self.s.ev("NS.ask('Leveling', 'wantsQuest', 99901)"))              # taken when he talks

    def test_a_skyborne_quest_another_character_was_offered_is_never_his(self):        # DATA-32 (12-14)
        # "not here, the quest is not here" (Grimsby, a gnome, sent to Highlord Bolvar for Exploring the Alliance, which
        # Bolvar offered Farstride, a Skyborne)
        self.mode()
        self.s.run("fake.units.npc = {name = 'Highlord Bolvar Fordragon', guid = 'Creature-0-1-2-3-1748-0000'}; "
                   "fake.gossip.available = {{questID = 93963, title = 'Exploring the Alliance'}, "
                   "{questID = 98021, title = 'Journey to Sentinel Hill'}, {questID = 99901, title = 'Winds of Change'}}")
        self.s.run('fake.shift = true')
        self.s.fire('GOSSIP_SHOW')
        self.s.run('fake.shift = false; fake.units.npc = nil')
        self.assertEqual(sorted(self.s.pyev("NS.ask('Quests', 'givers')")['1748']['quests']), ['93963', '98021', '99901'])
        self.s.advance(11)
        self.s.run("NS.bus.publish('Quests.logChanged')")
        self.s.frame(3)
        words = self.rows()
        self.assertIn('Pick up Winds of Change · Highlord Bolvar Fordragon', words)       # one the data lacks: as before
        self.assertFalse([w for w in words if 'Exploring the Alliance' in w or 'Journey to Sentinel Hill' in w], words)

    def test_a_finished_quests_turn_in_beside_him_comes_first(self):                 # QUEST-32a (11-30)
        # "sitting here next to 3 finished quests, literally standing next to a turn in, and the route has me walking
        # 1200 yards again"
        self.s.run("NS.journeys[NS.game.me()] = {stamp = 14, made = 1, from = {level = 2, xp = 100}, to = 4, visits = {"
                   "{map = 1429, zone = 'Elwynn Forest', lvlIn = 2, lvlOut = 4, mins = 30, steps = {"
                   "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', okind = 'monster', "
                   "map = 1429, x = 20, y = 80, t = 10},"
                   "{kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, map = 1429, "
                   "x = 48.92, y = 41.61, t = 900}}}}}")
        self.log(LOG_783[:-1] + ", {id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {{type = 'monster', "
                 "text = 'Kobold Vermin slain: 0/10', numRequired = 10, numFulfilled = 0, finished = false}}}}")
        self.mode()
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['words'], 'Turn in [1] A Threat Within · Marshal McBride')

    def test_the_hud_gets_the_one_step_he_is_on(self):                                  # FARM-49 (11-30)
        # "on my HUD the information we have for the 1 quest we are working on. i don't want to see the other ones"
        self.mode()
        q = self.s.pyev("(NS.ask('Leveling', 'hudQuest'))")
        self.assertEqual((q['kind'], q['line1'], q['line2']), ('turn', 'Turn in [1] A Threat Within', 'Marshal McBride'))
        # UI-56d (12-02: "when it says to turn in i have no indication of where that turn in is"): his NPC's place is the
        # HUD's arc
        self.assertEqual(q['spots'], [{'map': 1429, 'x': 48.92, 'y': 41.61, 'n': 1}])
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(LOG_7 % (3, 3, 'false'))
        q = self.s.pyev("(NS.ask('Leveling', 'hudQuest'))")
        self.assertEqual((q['kind'], q['line1'], q['line2']), ('obj', 'Kobold Vermin 3/10', 'Kobold Camp Cleanup'))
        self.assertTrue(q['spots'])                                                       # where they spawn
        self.assertTrue(all(p['map'] == 1429 and p.get('n') for p in q['spots']), q['spots'])

    def test_the_hud_follows_the_step_he_can_do_not_a_greyed_one(self):                 # UI-56d (12-02)
        # his screenshot: the To do led "Turn in [26] The Night Watch" while the HUD named the greyed pickup above it
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)                    # Kobold Camp Cleanup's earlier quest (QUEST-28d)
        self.s.run("NS.journeys[NS.game.me()] = {stamp = 21, made = 1, from = {level = 2, xp = 100}, to = 4, visits = {"
                   "{map = 1429, zone = 'Elwynn Forest', lvlIn = 2, lvlOut = 4, mins = 30, steps = {"
                   "{kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 10},"
                   "{kind = 'turn', q = 990001, title = 'The Night Watch', who = 'Commander Althea Ebonlocke', npc = 264, map = 1429, x = 60, y = 30, t = 20}}}}}")
        self.log("fake.questLog = {}; for i = 1, 19 do fake.questLog[i] = {id = 990100 + i, title = 'Q' .. i, level = 2, objs = {}} end; "
                 "fake.questLog[20] = {id = 990001, title = 'The Night Watch', level = 2, complete = true, objs = {}}")
        self.mode()
        nxt = self.s.pyev("(function() local o = {} for _, s in ipairs(LEVSTEPS()) do o[#o + 1] = s.kind .. (s.wait and ' wait' or '') end return o end)()")
        self.assertEqual(nxt[0], 'pick wait')                                                  # the full log greys it
        q = self.s.pyev("(NS.ask('Leveling', 'hudQuest'))")
        self.assertTrue(q['line1'].startswith('Turn in') and q['line1'].endswith('The Night Watch'), q['line1'])
        self.assertEqual(q['spots'], [{'map': 1429, 'x': 60, 'y': 30, 'n': 1}])
        self.assertEqual(self.s.ev("(NS.ask('Leveling', 'current'))"), 990001)

    def test_it_shows_the_next_steps_and_marks_them_done_from_the_game(self):
        self.mode()
        self.assertEqual(self.rows()[:3], ['Turn in [1] A Threat Within · Marshal McBride',
                                           'Pick up [2] Kobold Camp Cleanup · Marshal McBride',
                                           'Kobold Vermin · [2] Kobold Camp Cleanup'])
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(LOG_7 % (3, 3, 'false'))
        self.assertEqual(self.rows()[0], 'Kobold Vermin 3/10 · [2] Kobold Camp Cleanup')
        self.s.advance(2)                                  # UI-42d: the way stays a moment at a stop just done
        top = self.s.pyev("NS.ask('Director', 'leading')")
        self.assertEqual((top['place']['map'], top['place']['x']), (1429, 49))          # QUEST-20d's 2% spots
        self.log(LOG_7 % (10, 10, 'true'))
        self.assertEqual(self.rows()[0], 'Turn in [2] Kobold Camp Cleanup · Marshal McBride')
        self.assertIn('Elwynn Forest, step 4 of 5', self.s.pyev("(NS.ask('Director', 'list'))")[0]['why'])

    def test_it_wants_only_the_pickups_on_the_to_do(self):                            # QUEST-06t (12-01)
        # "only auto accepting the quests that are in our journey at that time. if i don't have a yellow todo, then don't
        # auto pick up quests"
        self.assertTrue(self.s.ev("NS.ask('Leveling', 'wantsQuest', 7)"))               # its pickup row is up
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 15)"))             # later in the plan: not yet
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 54)"))             # not in the plan

    def test_the_rest_of_a_stops_pickups_are_wanted_with_it(self):                    # QUEST-06t (12-01)
        self.s.run("NS.setSetting('Leveling', 'showSteps', 1)")                         # one row: the turn-in at McBride
        self.s.advance(1)
        self.assertTrue(self.s.ev("NS.ask('Leveling', 'wantsQuest', 7)"))               # the same stop's next pickup
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 15)"))             # after the stop moves on

    def test_a_lost_quest_is_crossed_off(self):
        self.mode()
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(LOG_7 % (3, 3, 'false'))
        self.s.fire('QUEST_REMOVED', 7)
        self.log("fake.questLog = {}")
        rows = self.rows()
        self.assertFalse([r for r in rows if 'Kobold Camp Cleanup' in r], rows)
        # QUEST-28d (12-09), JOURNEY-02's "the quest not offered": Investigate Echo Ridge comes only after Kobold Camp Cleanup
        self.assertNotIn('Pick up [3] Investigate Echo Ridge · Marshal McBride', rows)
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 7)"))
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 15)"))

    def test_with_no_journey_it_asks_the_app_once_and_the_sync_shows(self):
        self.s.run('NS.journeys = {}')
        self.mode()
        self.s.frame(2)
        open_ = self.s.pyev("NS.ask('Desktop link', 'debug').open")
        self.assertEqual(len(open_), 1)
        self.assertIn('journey', open_[0])
        self.assertTrue(self.rows()[0].startswith('Sync 1 of 2: reload so the app can make a new leveling path from here'))
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.assertEqual(len(self.s.pyev("NS.ask('Desktop link', 'debug').open")), 1)     # asked once

    def test_greyed_steps_are_no_steps_left_and_the_to_do_leads_with_a_new_path(self):   # JOURNEY-10b (12-02)
        # "we need warnings that the plan is running out and that we need to do a New leveling path from here on the big
        # todo button"
        self.mode()
        self.assertEqual(self.open_asks(), [])
        self.s.run("for m in NS.each() do if m.name == 'Quests' then m.markNotHere(197) end end")   # every step greyed
        self.s.frame(3)
        [ask] = self.open_asks()
        self.assertIn('journey', ask)
        # JOURNEY-19i (12-07, "why am i not getting the 2nd todo to reload for new plan?"): the Quick button leads with it
        quick = self.s.pyev("({NS.ask('Director', 'list')})[3]")
        top = quick['words']
        self.assertEqual(self.s.pyev("NS.game.armed('Quick')")['id'], 'Desktop link:sync')
        self.assertTrue(top.startswith('Sync 1 of 2: reload so the app can make a new leveling path from here'), top)
        self.assertIn('every step of the plan is done', top)
        self.assertIn('New leveling path from here: every step of the plan is done', ' '.join(self.s.pyev('fake.chat') or []))

    def test_a_plan_that_came_in_short_never_asks_again(self):                       # JOURNEY-10c (12-02)
        # "i'm stuck in a loop constantly sync 1 of 2 and 2 of 2 for a new leveling route": a plan read as short the
        # moment it came in is the app's best from here; asking again made the same plan, and asked again
        self.s.run("for m in NS.each() do if m.name == 'Quests' then m.markNotHere(197) end end")
        self.mode()
        self.s.frame(3)
        self.assertEqual(self.open_asks(), [])

    def test_our_running_out_ask_no_longer_wanted_is_taken_back(self):             # JOURNEY-10c (12-02)
        self.mode()
        self.s.run("local id = NS.link.request('journey', 'make a new leveling path from here', 'Leveling'); "
                   "for m in NS.each() do if m.name == 'Leveling' then local c = m:charSaved(); c.askedId = id; "
                   "c.askedWhy = 'the plan is running out: 3 steps left' end end")
        self.assertEqual(len(self.open_asks()), 1)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.open_asks(), [])
        self.assertFalse(any(r.startswith('Sync') for r in self.rows()))

    def test_a_level_inside_the_plan_asks_nothing_and_its_last_level_asks(self):   # JOURNEY-10a (11-30 later)
        # "so do we really need to sync after every level then if we have the whole plan?"; his pick: only when needed
        self.mode()
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(len(self.s.pyev("NS.ask('Desktop link', 'debug').open") or []), 0)   # inside the plan: no sync
        self.s.run('fake.me.level = 4')
        self.s.fire('PLAYER_LEVEL_UP', 4)
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(len(self.s.pyev("NS.ask('Desktop link', 'debug').open")), 1)          # its last level: asked


    def answer(self, rid, app, error=None):
        ans = ("{error = '%s', app = '%s'}" % (error, app)) if error else '{steps = 10}'
        self.s.run("NS.fromApp = {app = '%s', answered = {['%s'] = true}, answers = {['%s'] = %s}}; NS.link.refresh()"
                   % (app, rid, rid, ans))
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)

    def open_asks(self):
        return self.s.pyev("NS.ask('Desktop link', 'debug').open") or []

    def test_the_apps_error_is_a_row_and_the_journey_is_asked_again_when_the_app_is_new(self):   # JOURNEY-01c (11-30)
        # "there is nothing todo at level 2 in leveling mode": the app answered an error, unseen, and the ask was spent
        self.s.run('NS.journeys = {}')
        self.mode()
        self.s.frame(2)
        rid = self.s.ev("NS.ask('Leveling', 'debug').askedId")
        self.assertTrue(rid)
        self.answer(rid, '0.7.348', 'ValueError: no position for this character yet')
        self.assertEqual(self.open_asks(), [])
        self.assertEqual(self.rows()[0], 'No journey: the app could not plan it')
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.assertEqual(self.open_asks(), [])                                   # the same app: not asked again
        self.s.run("NS.fromApp.app = '0.7.349'")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.assertEqual(len(self.open_asks()), 1)                               # a new app: asked again

    def test_an_ask_from_before_the_app_said_why_is_asked_again_once_the_app_says_its_version(self):  # JOURNEY-01c
        self.s.run('NS.journeys = {}')
        self.mode()
        self.s.frame(2)
        self.s.run("local s = NS.modules and nil; for m in NS.each() do if m.name == 'Leveling' then m:charSaved().askedId = nil end end")
        self.s.run("NS.fromApp = {answered = {}, answers = {}}; for id in pairs(ForeverSquireDB.modules['Desktop link'].account.requests) do "
                   "NS.fromApp.answered[id] = true end; NS.link.refresh()")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.assertEqual(self.open_asks(), [])                                   # the app has no version yet: waits
        self.s.run("NS.fromApp.app = '0.7.348'")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.assertEqual(len(self.open_asks()), 1)


class SecondaryProfessionTests(Base):
    """QUEST-41a (12-07, Corwin Grimsby at Kharanos led to "Learn cooking from Gremlock Pilsnor": "you're still
    having me learn cooking. we already settled this, no forced professsions"): Camping 101: Cooking (Elwynn's, 96626)
    is never taken by the addon for one without Cooking, and in his log its steps go and a row offers to let it go."""
    ui = True
    COOK = ("fake.questLog = {{header = true, title = 'Elwynn Forest'}, {id = 96626, title = 'Camping 101: Cooking', "
            "level = 6, objs = {{type = 'event', text = 'Learn cooking from Tomas in Goldshire', numRequired = 1, "
            "numFulfilled = 0, finished = false}}}}")

    def setup_more(self):
        self.s.run(JOURNEY)
        self.s.run("table.insert(NS.journeys[NS.game.me()].visits[1].steps, 1, {kind = 'obj', q = 96626, "
                   "title = 'Camping 101: Cooking', what = 'Tomas', map = 1429, x = 44, y = 66, t = 10})")

    def cook(self, rank):
        self.s.run(f"fake.skillLines = {{{{'Cooking', {rank}, 75}}}}" if rank else 'fake.skillLines = {}')
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)

    def test_never_taken_as_a_chains_next_step_or_in_a_starting_zone(self):
        self.s.fire('QUEST_TURNED_IN', 95998, 300, 50)                                  # its earlier step: a chain
        self.s.run('fake.acts = {}; fake.offered = 96626')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])
        self.s.run("NS.journeys[NS.game.me()].startMaps = {1429}; NS.journeys[NS.game.me()].stamp = 12")
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])                                               # JOURNEY-17c's every quest: not it
        self.cook(1)
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts()[-1], ('accept', 96626))                            # the cook takes his
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_in_his_log_its_steps_go_and_a_row_offers_to_let_it_go(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.log(self.COOK)
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("function LEVSTEPS() for m in NS.each() do if m.name == 'Leveling' then return m.next(3) end end end")
        steps = self.s.pyev('LEVSTEPS()')
        self.assertNotIn(96626, [s.get('q') for s in steps])
        need = {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests'}
        n = need['abandon:96626']
        self.assertEqual(n['words'], 'Abandon Camping 101: Cooking: it teaches Cooking')
        self.assertTrue(n['quick'])
        self.assertIn('a profession you have not taken (QUEST-41a)', n['why'])
        self.cook(5)                                                                    # one who cooks keeps his
        self.log(self.COOK)
        self.s.advance(2)
        self.s.frame(3)
        need = {n['key'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests'}
        self.assertNotIn('abandon:96626', need)
        self.assertEqual(self.s.pyev('NS.errors'), [])



class PvpQuestTests(Base):
    """QUEST-42 (12-08, Refuge Pointe: "and no PVP quests you just had us pick a couple up"): The Battle for Arathi Basin!
    (8167) and Arathor Basic Care Package (8260) are never taken by the addon; a plan made before keeps none of their
    steps; in his log a row offers to let one go. QUEST-07e2: his standings are read for the quest checks."""
    ui = True
    BATTLE = ("fake.questLog = {{header = true, title = 'Arathi Highlands'}, {id = 8167, title = 'The Battle for Arathi Basin!', "
              "level = 35, objs = {{type = 'monster', text = 'Mine Assaulted', numRequired = 1, numFulfilled = 0, finished = false}}}}")

    def setup_more(self):
        self.s.run(JOURNEY)
        self.s.run("local st = NS.journeys[NS.game.me()].visits[1].steps; "
                   "table.insert(st, 1, {kind = 'pick', q = 8260, title = 'Arathor Basic Care Package', who = 'Samuel Hawke', "
                   "npc = 15127, map = 1429, x = 46, y = 45, t = 10}); "
                   "table.insert(st, 1, {kind = 'obj', q = 8167, title = 'The Battle for Arathi Basin!', what = 'Mine Assaulted', "
                   "map = 1429, x = 44, y = 66, t = 10})")

    def test_never_accepted_and_a_plan_made_before_keeps_none_of_its_steps(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.run('fake.acts = {}; fake.offered = 8167')
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])
        self.s.run("NS.journeys[NS.game.me()].startMaps = {1429}; NS.journeys[NS.game.me()].stamp = 12")
        self.s.fire('QUEST_DETAIL')
        self.assertEqual(self.acts(), [])                                               # JOURNEY-17c's every quest: not it
        self.s.frame(3)
        self.s.run("function LEVSTEPS() for m in NS.each() do if m.name == 'Leveling' then return m.next(3) end end end")
        qs = [s.get('q') for s in self.s.pyev('LEVSTEPS()')]
        self.assertNotIn(8167, qs)
        self.assertNotIn(8260, qs)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_in_his_log_a_row_offers_to_let_it_go(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.log(self.BATTLE)
        self.s.advance(2)
        self.s.frame(3)
        need = {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests'}
        n = need['abandon:8167']
        self.assertEqual(n['words'], 'Abandon The Battle for Arathi Basin!: a PvP quest')
        self.assertIn('(QUEST-42)', n['why'])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_his_standings_are_read_for_the_quest_checks(self):
        self.assertIsNone(self.s.ev("NS.ask('Characters', 'standing', 92)"))
        self.s.run("fake.factionsById = {[92] = {'Gelkis Clan Centaur', 5, 3200}, [93] = {'Magram Clan Centaur', 3, -100}}")
        self.s.fire('PLAYER_ENTERING_WORLD')
        self.s.advance(3)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'standing', 92)"), 5)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'standing', 93)"), 3)
        self.s.run("fake.factionsById[92][2] = 6")
        self.s.fire('UPDATE_FACTION')
        self.s.advance(6)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'standing', 92)"), 6)
        self.s.run("function WHOREP() for m in NS.each() do if m.name == 'Quests' then return m.who().rep(92) end end end")
        self.assertEqual(self.s.ev('WHOREP()'), 6)
        self.assertEqual(self.s.pyev('NS.errors'), [])


class TimedQuestTests(Base):
    """QUEST-25, 25a (12-03, Thumpwell's Scalding Mornbrew Delivery, 4 min 18 s on the game's timer while the To do led trogg
    kills: "you should be aware of timed quests and that they take a priority first")."""
    ui = True
    LOG = ("fake.questLog = {{header = true, title = 'Dun Morogh'}, {id = 3364, title = 'Scalding Mornbrew Delivery', "
           "level = 5, objs = {}%s}}")

    def setup_more(self):
        self.s.run(JOURNEY)
        self.s.run('fake.maps[1426] = {0, -7160, -3123, -3877, 1802}')

    def mode(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)

    def leveling(self):
        return [r for r in (self.s.pyev("(NS.ask('Director', 'list'))") or []) if r['owner'] == 'Leveling']

    def quests_needs(self):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Quests'}

    def timed(self, secs=258):
        self.s.run(f'fake.questTimers, fake.timerIndex = {{{secs}}}, {{2}}')
        self.log(self.LOG % '')
        self.s.advance(2)
        self.s.frame(3)

    def test_a_delivery_leads_with_its_time_left_and_takes_the_button(self):
        self.mode()
        self.s.run("NS.bus.publish('Companion.pick', 'Leveling:step1')")                 # he picked the plan's row
        self.s.frame(2)
        self.timed()
        rows = self.leveling()
        self.assertTrue(rows[0]['words'].startswith('Turn in [5] Scalding Mornbrew Delivery · Durnan Furcutter · 4:1'),
                        rows[0]['words'])
        self.assertEqual((rows[0]['place']['map'], rows[0]['place']['x']), (1426, 28.77))
        self.assertEqual(rows[0]['id'], 'Leveling:timed3364')
        self.assertTrue(rows[0].get('picked'))                                            # over the row he picked
        self.assertEqual(rows[1]['words'], 'Turn in [1] A Threat Within · Marshal McBride')  # the plan waits behind it
        self.s.advance(30)                                                                # it counts down
        self.s.frame(3)
        self.assertIn('3:', self.leveling()[0]['words'])
        # QUEST-25b (12-07: "you need to make timer quests actually stick out in a visibe way"): TIMED, orange, a pulse
        top = self.leveling()[0]
        self.assertEqual((top.get('tag'), top.get('timed'), top.get('alert')), ('TIMED', True, 'pulse'))
        self.assertEqual(top.get('tagColor'), 'ff8c1a')
        text = self.s.pyev('(function() for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                           'if c:IsShown() and c.rowId == "Leveling:timed3364" then return c.text:GetText() end end end)()')
        self.assertTrue(text and 'TIMED:' in text, text)
        self.s.advance(110)                                                               # its last 2 minutes: red
        self.s.frame(3)
        self.assertEqual(self.leveling()[0].get('tagColor'), 'ff3326')

    def test_a_failed_one_is_abandoned_taken_again_and_given_up_after_two(self):
        self.mode()
        self.timed()
        self.s.run('fake.questTimers = nil')
        self.log(self.LOG % ', failed = true')
        self.s.advance(2)
        self.s.frame(3)
        self.assertFalse(any(r['id'] == 'Leveling:timed3364' for r in self.leveling()))
        n = self.quests_needs()['abandon:3364']
        self.assertEqual((n['urgency'], n['words']),
                         ('now', 'Abandon Scalding Mornbrew Delivery: its time ran out: take it again from its giver'))
        # abandoned: taken again at Nori Pridedrift, never crossed off
        self.s.run("fake.questLog = {}")
        self.s.fire('QUEST_REMOVED', 3364)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(3)
        # QUEST-25c (12-08: "you told me to get on the deeprun tram and you told lenna to go to arathi highlands???"):
        # Nori is in Dun Morogh, far from him in Northshire: the row waits greyed at the list's end, naming where
        rows = self.leveling()
        self.assertNotEqual(rows[0]['words'], 'Take Scalding Mornbrew Delivery again · Nori Pridedrift')
        last = rows[-1]
        self.assertEqual(last['words'], 'Take Scalding Mornbrew Delivery again · Nori Pridedrift')
        self.assertIn('taken again when your way passes within 500 yd (QUEST-25c)', last.get('wait') or '')
        self.assertNotEqual(self.s.pyev("(NS.ask('Leveling', 'current'))"), 3364)        # the HUD keeps the plan's step
        # within 500 yd of Nori: it leads
        p = last['place']
        self.s.run(f"fake.pos = {{map = {p['map']}, x = {p['x'] / 100 + 0.01}, y = {p['y'] / 100}}}")
        self.s.fire('ZONE_CHANGED')
        self.s.advance(1)
        self.s.frame(3)
        rows = [r['words'] for r in self.leveling()]
        self.assertEqual(rows[0], 'Take Scalding Mornbrew Delivery again · Nori Pridedrift')
        self.assertNotIn('giveup:3364', self.quests_needs())
        # taken and failed once more: a row offers to give it up; pressed, it is never offered again
        self.timed()
        self.s.run('fake.questTimers = nil')
        self.log(self.LOG % ', failed = true')
        self.s.advance(2)
        self.s.run("fake.questLog = {}")
        self.s.fire('QUEST_REMOVED', 3364)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.quests_needs()['giveup:3364']['words'],
                         'Give up Scalding Mornbrew Delivery: its time ran out 2 times')
        self.s.run("NS.bus.publish('Director.pressed', 'Quests', 'giveup:3364')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertNotIn('giveup:3364', self.quests_needs())
        self.assertFalse(any('Mornbrew' in r['words'] for r in self.leveling()))


class StepsPassTests(Base):
    """OTHER-11k (12-01, his Duskwood ride: a 60-100 ms hitch every 25 yd, the steps worked out again for each asker as any
    event, a cast or a power tick, let the moment's answer go): one pass of the steps serves every asker until something
    that moves them is said, and the To do's three rows, the HUD's one and the quest item's one are the same pass."""
    ui = True

    def setup_more(self):
        self.s.run(JOURNEY)
        self.s.run("""
            for m in NS.each() do if m.name == 'Leveling' then LEV = m end end
            PASSES = 0
            local orig = LEV.nextNow
            LEV.nextNow = function(...) PASSES = PASSES + 1; return orig(...) end""")

    def passes(self):
        return self.s.ev('PASSES')

    def test_a_cast_or_a_power_tick_keeps_the_pass(self):
        self.log(LOG_783)
        self.s.ev("LEV.next(3)")
        n = self.passes()
        for e in ('UNIT_POWER_UPDATE', 'SPELL_UPDATE_COOLDOWN', 'UNIT_AURA', 'BAG_UPDATE_COOLDOWN'):
            self.s.run(f"NS.bus.publish('{e}', 'player')")
            self.s.ev("LEV.next(1)")
            self.s.ev("LEV.next(3)")
            self.s.frame()
        self.assertEqual(self.passes(), n)                                     # the same pass for all of them

    def walk(self, x, y):
        self.s.run(f'fake.pos = {{map = 1429, x = {x}, y = {y}}}')
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(1)
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.frame(2)

    def test_his_log_or_what_is_beside_him_work_it_out_again(self):
        self.log(LOG_783)
        self.s.ev("LEV.next(3)")
        n = self.passes()
        moved = sum(1 for e, _ in self.s.said() if e == 'Travel.changed')
        self.walk(0.5000, 0.4170)                         # OTHER-11w: ~37 yd on, the finished turn-in still beside him
        self.assertGreater(sum(1 for e, _ in self.s.said() if e == 'Travel.changed'), moved)    # a step out there
        self.s.ev("LEV.next(3)")
        self.assertEqual(self.passes(), n)
        self.walk(0.10, 0.90)                             # far from it: what is beside him moved
        self.s.ev("LEV.next(3)")
        self.assertEqual(self.passes(), n + 1)
        self.log(LOG_7 % (3, 3, 'false'))                                      # his log moved
        self.s.ev("LEV.next(3)")
        self.assertEqual(self.passes(), n + 2)
        self.s.advance(11)                                                     # and never older than L.NEXT_KEEP
        self.s.ev("LEV.next(3)")
        self.assertGreater(self.passes(), n + 2)

    def test_the_first_of_a_longer_pass_are_a_pass_of_their_own(self):
        # a full log greys the pickups (QUEST-21): greyed rows count apart from the shown ones, as a pass for n gives them
        self.log(LOG_783)
        for n in (1, 2, 3):
            self.s.run("LEV.forgetNext()")
            self.s.ev("LEV.next(3)")
            got = self.s.pyev(f"(function() local o = {{}} for _, s in ipairs(LEV.next({n})) do o[#o + 1] = s.n end return o end)()")
            want = self.s.pyev(f"(function() local o = {{}} for _, s in ipairs(LEV.nextNow({n})) do o[#o + 1] = s.n end return o end)()")
            self.assertEqual(got, want, n)
        self.s.run("fake.questLog = {}; for i = 1, 20 do fake.questLog[i] = {id = 9000 + i, title = 'Q' .. i, level = 2, objs = {}} end")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        for n in (1, 2, 3):
            self.s.run("LEV.forgetNext()")
            self.s.ev("LEV.next(3)")
            got = self.s.pyev(f"(function() local o = {{}} for _, s in ipairs(LEV.next({n})) do o[#o + 1] = tostring(s.n) .. (s.wait and 'w' or '') end return o end)()")
            want = self.s.pyev(f"(function() local o = {{}} for _, s in ipairs(LEV.nextNow({n})) do o[#o + 1] = tostring(s.n) .. (s.wait and 'w' or '') end return o end)()")
            self.assertEqual(got, want, n)


class AlarmTests(Base):
    def test_ten_sounds_in_the_last_30_seconds_and_back_stops_them(self):
        self.s.run('fake.me.afk = true')
        self.s.fire('PLAYER_FLAGS_CHANGED', 'player')
        self.s.advance(25 * 60 - 40, dt=5)
        self.assertEqual(self.s.ev('fake.sounds'), 0)
        self.s.advance(41, dt=0.5)
        self.assertEqual(self.s.ev('fake.sounds'), 10)

    def test_coming_back_stops_it(self):
        self.s.run('fake.me.afk = true')
        self.s.fire('PLAYER_FLAGS_CHANGED', 'player')
        self.s.advance(25 * 60 - 20, dt=5)
        self.s.run('fake.me.afk = false')
        self.s.fire('PLAYER_FLAGS_CHANGED', 'player')
        n = self.s.ev('fake.sounds')
        self.s.advance(40, dt=0.5)
        self.assertEqual(self.s.ev('fake.sounds'), n)


if __name__ == '__main__':
    unittest.main()
