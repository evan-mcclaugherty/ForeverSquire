"""Step 13 (squire/spec/party.md): the Party link, two copies of ForeverSquire in one party talking over the party's
addon messages (QUEST-13a, 13h, 13i, 13k, Q-OTHER-05, Q-MAP-12)."""
import unittest

from harness import NO_POTION_BUYS, SquireCase

ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
HER = 'Lenna Marvel-CAMWOW US2 Realm 3 PvE'
ME_SENDER, HER_SENDER = 'Corwin Sparkwright', 'Lenna Marvel'


def hello(key, level=22, cls='WARRIOR', race=1, class_id=1, measured=0):
    """A hello as another copy sends it (Services/PartyLink.lua PL.hello)."""
    return '\t'.join(['H', '1', cls, str(race), str(class_id), str(level), '0', '100', '1429', '40.0', '60.0', '0', '0',
                      str(measured), key, '0'])


class Pair:
    """Two copies in one party: his (Corwin Sparkwright, a gnome mage) and hers (Lenna Marvel), each on its own PC; what one
    sends the other hears, as the game's party channel carries it."""

    def __init__(self, case, plugs=(), me_setup='', her_setup='', me_level=23, her_level=20, login=True):
        self.me = case.make(plugs=list(plugs))
        self.her = case.make(plugs=list(plugs))
        self.me.run(f"fake.me.level = {me_level}; fake.pos = {{map = 1429, x = 0.40, y = 0.60}}")
        self.me.run(f"fake.joinParty('Lenna', 'Marvel', {{level = {her_level}, class = {{'Warrior', 'WARRIOR', 1}}, "
                    "race = {'Human', 'Human', 1}})")
        self.her.run(f"fake.first = 'Lenna'; fake.last = 'Marvel'; fake.me.level = {her_level}; "
                     "fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.me.race = {'Human', 'Human', 1}; "
                     "fake.pos = {map = 1429, x = 0.40, y = 0.60}")
        self.her.run(f"fake.joinParty('Corwin', 'Sparkwright', {{level = {me_level}, class = {{'Mage', 'MAGE', 8}}, "
                     "race = {'Gnome', 'Gnome', 7}})")
        if me_setup:
            self.me.run(me_setup)
        if her_setup:
            self.her.run(her_setup)
        if login:
            self.login()

    def login(self):
        for s in (self.me, self.her):
            s.login()
            s.advance(4)
        self.relay()

    def relay(self, rounds=60):
        """What each copy sent goes to the other, a little at a time, until both are quiet."""
        quiet = 0
        for _ in range(rounds):
            moved = False
            for a, b, sender in ((self.me, self.her, ME_SENDER), (self.her, self.me, HER_SENDER)):
                sent = a.pyev('fake.addonSent') or []
                a.run('fake.addonSent = {}')
                for prefix, text, channel in sent:
                    b.fire('CHAT_MSG_ADDON', prefix, text, channel, sender)
                    moved = True
            self.me.advance(0.5)
            self.her.advance(0.5)
            waiting = any(s.ev("NS.ask('Party link', 'debug').queued") for s in (self.me, self.her))
            quiet = 0 if (moved or waiting) else quiet + 1
            if quiet >= 3:
                return

    @staticmethod
    def partner(s):
        return s.pyev("NS.ask('Party link', 'partner')")

    @staticmethod
    def known(s):
        """Everything kept of the partner, her log and finished quests too."""
        return s.pyev("NS.ask('Party link', 'known')")


class LinkTests(SquireCase):
    def setUp(self):
        self.p = Pair(self, her_setup="fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}}; "
                                      "fake.completed = {783}")

    def test_the_two_copies_find_each_other_and_tell_everything(self):
        p = Pair.partner(self.p.me)
        self.assertEqual((p['name'], p['key'], p['level'], p['classId'], p['raceId']), ('Lenna Marvel', HER, 20, 1, 1))
        self.assertNotIn('done', p)                                               # the lists are in 'who' and 'known'
        self.assertEqual(Pair.known(self.p.me)['log'], {7: 'o'})
        self.assertEqual(Pair.known(self.p.me)['done'], [783])
        who = self.p.me.pyev("NS.ask('Party link', 'who')")
        self.assertEqual((who['inLog'], who['done']), ({7: True}, {783: True}))
        mine = Pair.partner(self.p.her)
        self.assertEqual((mine['name'], mine['key'], mine['level'], mine['class']), ('Corwin Sparkwright', ME, 23, 'MAGE'))
        self.assertTrue(self.p.me.ev("fake.prefixes['FSQ1']"))                             # Q-OTHER-05: at PLAYER_LOGIN

    def test_his_own_echo_is_dropped(self):
        before = self.p.me.ev("NS.ask('Party link', 'debug').heard")
        self.p.me.fire('CHAT_MSG_ADDON', 'FSQ1', hello(ME, level=1), 'PARTY', ME_SENDER + '-CAMWOW US2 Realm 3 PvE')
        self.p.me.fire('CHAT_MSG_ADDON', 'FSQ1', hello(ME, level=1), 'PARTY', 'Corwin')
        self.assertEqual(self.p.me.ev("NS.ask('Party link', 'debug').heard"), before)
        self.assertEqual(Pair.partner(self.p.me)['name'], 'Lenna Marvel')

    def test_every_message_fits_the_games_255_letters_and_long_lists_come_back_whole(self):
        ids = ', '.join(str(i) for i in range(10000, 10300))
        self.p.her.run('fake.completed = {' + ids + '}')
        self.p.her.run("NS.bus.publish('Core.ready')")                          # the finished list read again
        self.p.her.advance(4)
        self.p.relay()                                                           # the fake errors on a longer message
        self.assertEqual(len(Pair.known(self.p.me)['done']), 300)

    def test_a_message_the_game_holds_back_is_sent_again(self):
        self.p.her.run("fake.throttle = 2; fake.questLog = {{id = 15, title = 'Investigate Echo Ridge', level = 3, objs = {}}}")
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.frame(2)
        self.p.relay()
        self.assertEqual(Pair.known(self.p.me)['log'], {15: 'o'})
        self.assertEqual(self.p.her.ev("NS.ask('Party link', 'debug').held"), 2)

    def test_a_list_lost_on_the_way_is_asked_for_again(self):                     # QUEST-13t (11-29)
        self.p.her.run("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}, "
                       "{id = 15, title = 'Investigate Echo Ridge', level = 3, objs = {}}}")
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.frame(2)
        self.p.her.advance(3)
        self.p.her.run('fake.addonSent = {}')                                    # her new log lost on the way
        self.assertEqual(Pair.known(self.p.me)['log'], {7: 'o'})
        self.p.her.advance(31)
        self.p.me.advance(31)
        self.p.her.run("for m in NS.each() do if m.name == 'Party link' then m.hello(true) end end")
        self.p.relay()
        self.assertEqual(Pair.known(self.p.me)['log'], {7: 'o', 15: 'o'})

    def test_a_partner_outlasts_a_reload_but_not_a_login_alone(self):
        saved = self.p.me.logout()
        again = self.make(saved=saved)
        again.run("fake.joinParty('Lenna', 'Marvel', {level = 20})")
        again.login()
        self.assertEqual(Pair.partner(again)['name'], 'Lenna Marvel')             # Q-SV-04: kept over the reload
        alone = self.make(saved=saved)
        alone.login()                                                            # QUEST-13k: no group at login
        self.assertIsNone(alone.pyev("NS.ask('Party link', 'known')"))

    def test_leaving_the_party_forgets_her(self):
        self.p.me.run('fake.leaveParty()')
        self.p.me.fire('GROUP_ROSTER_UPDATE')
        self.assertIsNone(self.p.me.pyev("NS.ask('Party link', 'known')"))
        self.assertIn(('Party link.left', ['Lenna Marvel']), self.p.me.said())

    def test_the_party_leader_always_plans(self):                                  # QUEST-13i (12-07: "leader always plans")
        self.assertTrue(self.p.me.ev("(NS.ask('Party link', 'leads'))"))            # no leader known: the name first
        self.assertFalse(self.p.her.ev("(NS.ask('Party link', 'leads'))"))
        fights = ', '.join('{t = %d, k = 1, x = 90, lv = 20}' % (1000 + i) for i in range(40))
        self.p.her.run(f"ForeverSquireDB.modules.Pace.chars['{HER}'].fights = {{{fights}}}")
        self.p.her.advance(61)                                                   # the count is kept a minute
        self.p.her.fire('ZONE_CHANGED_NEW_AREA')                                 # his hello tells it
        self.p.relay()
        self.assertEqual(Pair.partner(self.p.me)['measured'], 40)
        self.assertTrue(self.p.me.ev("(NS.ask('Party link', 'leads'))"))            # more measured play: no matter now
        self.p.her.run('fake.me.leader = true')                                   # she leads the party: she plans
        self.assertTrue(self.p.her.ev("(NS.ask('Party link', 'leads'))"))

    def test_her_spot_is_heard_while_she_moves_and_the_games_own_wins(self):
        self.p.her.run('fake.pos = {map = 1429, x = 0.42, y = 0.61}')
        self.p.her.fire('PLAYER_STARTED_MOVING')
        self.p.her.advance(1.2)
        self.p.her.fire('PLAYER_STOPPED_MOVING')
        self.p.relay()
        place = self.p.me.pyev("(NS.ask('Party link', 'partnerAt'))")
        self.assertEqual((place['map'], round(place['x']), round(place['y'])), (1429, 42, 61))
        self.p.me.advance(30)                                                    # she stands still: her spot holds
        self.assertIsNotNone(self.p.me.pyev("(NS.ask('Party link', 'partnerAt'))"))
        self.p.me.run('fake.units.party1.pos = {map = 1429, x = 0.5, y = 0.5}')
        self.assertEqual(round(self.p.me.pyev("(NS.ask('Party link', 'partnerAt'))")['x']), 50)


class ScanToldTests(SquireCase):
    """AH-36a (12-05: "you need to send a message faster for full scanning of the auction house because i started and
    finished scanning i just haven't done the first reload yet and lenna had no idea i had already scanned")."""
    def setUp(self):
        self.p = Pair(self, me_setup=NO_POTION_BUYS, her_setup=NO_POTION_BUYS)

    def test_his_full_scan_is_told_at_once_and_hers_is_not_made(self):
        me, her = self.p.me, self.p.her
        me.run('fake.house.fill(3)')
        me.run('fake.openHouse()')
        me.advance(7)                                                               # AH-33a: after the checks' second read
        self.assertEqual(me.ev('fake.house.asked'), 1)
        self.p.relay()
        her.run('fake.openHouse()')
        her.advance(8)
        self.assertEqual(her.ev('fake.house.asked'), 0)                            # his scan runs: hers waits
        self.assertIn('Corwin', her.pyev("NS.ask('Auction', 'status')")['tip'])
        her.run('fake.closeHouse()')
        me.run('fake.house.send()')
        me.frame(3)
        self.p.relay()
        her.advance(1200, dt=1)                                                     # 20 minutes on
        her.run('fake.openHouse()')
        her.advance(8)
        self.assertEqual(her.ev('fake.house.asked'), 0)                            # his scan counts: not due for an hour
        st = her.pyev("NS.ask('Auction', 'status')")
        self.assertTrue(st['text'].startswith('Scanned 2'), st)
        self.assertIn('Corwin', st['tip'])
        for s in (me, her):
            self.assertEqual(s.pyev('NS.errors') or [], [])


class SpotStormTests(SquireCase):
    """OTHER-11z (12-05, Lenna's debug: her game says "started moving" and "stopped moving" in one frame 50 to 75 times a
    second, standing or following): her copy reads her spot at most twice a second, tells it at most once a second, and
    tells a spot where she stands once."""
    def setUp(self):
        self.p = Pair(self)

    def test_a_storm_of_moves_where_she_stands_is_told_once(self):
        her = self.p.her
        her.run("NS.__moved = 0; local pub = NS.bus.publish; NS.bus.publish = function(e, ...) "
                "if e == 'Travel.moved' then NS.__moved = NS.__moved + 1 end return pub(e, ...) end; "
                "fake.addonSent = {}")
        her.advance(2)
        for _ in range(10):                                                 # 10 s of 50 zero-length moves a second
            for _ in range(50):
                her.fire('PLAYER_STARTED_MOVING')
                her.fire('PLAYER_STOPPED_MOVING')
                her.advance(0.02)
        self.assertLessEqual(her.ev('NS.__moved'), 25)                       # was 500: one a stop
        spots = [t for _, t, _ in (her.pyev('fake.addonSent') or []) if t.startswith('P\t')]
        self.assertLessEqual(len(spots), 1)                                  # standing where it was told
        her.run('fake.pos = {map = 1429, x = 0.45, y = 0.62}')               # she walks on and stops
        her.fire('PLAYER_STARTED_MOVING')
        her.advance(1.2)
        her.fire('PLAYER_STOPPED_MOVING')
        her.advance(1.5)
        spots = [t for _, t, _ in (her.pyev('fake.addonSent') or []) if t.startswith('P\t')]
        self.assertTrue(spots and spots[-1].startswith('P\t1429\t45.00\t62.00'), spots)
        self.assertEqual(her.pyev('NS.errors') or [], [])


class RaceListTests(SquireCase):
    # QUEST-13v (12-02, Darkshire: "says to pick up Crime and Punishment lenna has it but theres nothing on her todo to
    # share it with me"): both race 95 (Skyborne). DATA-32 (12-14): that list is every Alliance race with Skyborne's bit
    # 32, theirs at once (test below); a race the list truly leaves out (30 here, ours) counts it once he finished one of it
    RACE = "{'Otherborne', 'Otherborne', 30}"

    def setUp(self):
        self.p = Pair(self, plugs=['QuestieData'], me_setup="fake.me.race = %s; fake.completed = {125}" % self.RACE,
                      her_setup="fake.me.race = %s" % self.RACE)
        for _ in range(3):
            self.p.relay()
            for s in (self.p.me, self.p.her):
                s.advance(1)
                s.frame(2)

    def test_her_copy_counts_the_lists_of_quests_he_finished_as_his(self):
        w = "NS.ask('Party link', 'who')"
        self.assertTrue(self.p.her.ev(f"{w} ~= nil and {w}.ras[4294967373] == true"))
        self.assertTrue(self.p.her.ev(f"NS.ask('Quest data', 'offeredTo', 377, {w})"))       # Crime and Punishment


class SkyborneRaceListTests(RaceListTests):
    RACE = "{'Skyborne', 'Skyborne', 95}"

    def test_her_copy_counts_the_lists_of_quests_he_finished_as_his(self):              # DATA-32 (12-14)
        w = "NS.ask('Party link', 'who')"
        self.assertTrue(self.p.her.ev(f"{w} ~= nil and {w}.ras[4294967373] == nil"))      # not needed: the list is his
        self.assertTrue(self.p.her.ev(f"NS.ask('Quest data', 'offeredTo', 377, {w})"))


class StepWordsTests(SquireCase):
    def test_hers_and_an_item_start_cross_the_link(self):                         # JOURNEY-34, QUEST-36 (12-02)
        s = self.make(plugs=['QuestieData'])
        s.login()
        item = s.ev("NS.ask and (function() for m in NS.each() do if m.name == 'Party link' then return m.stepItem("
                    "{kind = 'pick', q = 96137, map = 1431, x = 53.9, y = 61.8, what = \"Ira's Dagger\", ['for'] = 'high', "
                    "startItem = 281143, mobName = 'Lost Stalker'}) end end end)()")
        back = s.pyev("(function() for m in NS.each() do if m.name == 'Party link' then return m.parseStep('%s') end end end)()"
                      % item.replace("'", "\\'"))
        self.assertEqual((back['kind'], back['for'], back['startItem'], back['mobName'], back['what']),
                         ('pick', 'high', 281143, 'Lost Stalker', "Ira's Dagger"))


class TravelStepLinkTests(SquireCase):
    def test_a_travel_leg_crosses_the_link(self):                                  # JOURNEY-13g (12-13)
        # "when she got to ironforge there was no "fly to wetlands" ... get us in sync"
        s = self.make(plugs=['QuestieData'])
        s.login()
        item = s.ev("(function() for m in NS.each() do if m.name == 'Party link' then return m.stepItem("
                    "{kind = 'travel', how = 'flight', to = 'Wetlands', toMap = 1437, node = 'Stormwind, Elwynn', "
                    "dest = 'Menethil Harbor, Wetlands', who = 'Dungar Longdrink', npc = 352, map = 1453, x = 71.29, "
                    "y = 72.23}) end end end)()")
        self.assertNotIn(',', item)                                                # one item of the list
        back = s.pyev("(function() for m in NS.each() do if m.name == 'Party link' then return m.parseStep('%s') end end end)()"
                      % item.replace("'", "\\'"))
        self.assertEqual((back['kind'], back['how'], back['to'], back['toMap'], back['dest'], back['who'], back['node'],
                          back['npc'], back['map'], back['title']),
                         ('travel', 'flight', 'Wetlands', 1437, 'Menethil Harbor, Wetlands', 'Dungar Longdrink',
                          'Stormwind, Elwynn', 352, 1453, 'Travel to Wetlands'))


class QueueTests(SquireCase):
    # QUEST-13x (12-02, both debugs: her copy had 2716 messages waiting, her log minutes late: "when she finished
    # embalmers heart its still not updating on my screen")
    def setUp(self):
        self.p = Pair(self)

    def test_only_the_newest_of_a_kind_waits_to_go(self):
        me = self.p.me
        me.run("for m in NS.each() do if m.name == 'Party link' then NS.test_pl = m end end")
        me.run("NS.test_pl.push('L\\t1.1\\t1\\t1\\t7o')")       # goes at once
        me.run("NS.test_pl.sendList('L', '1.2', {'7o', '15o'})")
        me.run("NS.test_pl.sendList('L', '1.3', {'7c', '15o'})")
        me.run("NS.test_pl.push('P\\t1429\\t40.00\\t60.00\\t1')")
        me.run("NS.test_pl.push('P\\t1429\\t41.00\\t60.00\\t1')")
        queued = me.pyev("(function() local out = {} for _, it in ipairs(NS.test_pl.queueDebug and NS.test_pl.queueDebug() or {}) "
                         "do out[#out + 1] = it end return out end)()")
        self.assertEqual(queued, ['L\t1.3\t1\t1\t7c,15o', 'P\t1429\t41.00\t60.00\t1'])


class StrangerTests(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.run("fake.joinParty('Corwin', 'Tidwell', {level = 22})")
        self.s.run("fake.units.party2 = {name = 'Wanda', last = 'West', level = 22, player = true}")
        self.s.login()

    def test_another_character_of_the_same_first_name_is_someone_else(self):
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello('Corwin Tidwell-CAMWOW US2 Realm 3 PvE'), 'PARTY', 'Corwin Tidwell')
        self.assertEqual(Pair.partner(self.s)['name'], 'Corwin Tidwell')            # QUEST-13h: told apart in full

    def test_a_second_copy_waits_until_the_first_is_unheard_for_two_minutes(self):
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello('Corwin Tidwell-R'), 'PARTY', 'Corwin Tidwell')
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello('Wanda West-R'), 'PARTY', 'Wanda West')
        self.assertEqual(Pair.partner(self.s)['name'], 'Corwin Tidwell')            # partner mode is for two
        self.s.advance(121)
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello('Wanda West-R'), 'PARTY', 'Wanda West')
        self.assertEqual(Pair.partner(self.s)['name'], 'Wanda West')              # QUEST-13h: he switched character

    def test_messages_from_outside_the_party_channel_are_not_heard(self):
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello('Corwin Tidwell-R'), 'WHISPER', 'Corwin Tidwell')
        self.s.fire('CHAT_MSG_ADDON', 'AF2P', hello('Corwin Tidwell-R'), 'PARTY', 'Corwin Tidwell')
        self.assertIsNone(self.s.pyev("NS.ask('Party link', 'known')"))

    def test_nothing_is_left_running(self):
        self.s.fire('CHAT_MSG_ADDON', 'FSQ1', hello('Corwin Tidwell-R'), 'PARTY', 'Corwin Tidwell')
        self.s.advance(10)
        self.assertEqual(self.s.ev('fake.liveTimers()'), 0)
        self.assertEqual(self.s.pyev('NS.sched.repeaterList()') or [], [])
        self.assertEqual(self.s.pyev('NS.errors'), [])


if __name__ == '__main__':
    unittest.main()
