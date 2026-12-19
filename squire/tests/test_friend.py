"""QUEST-40 (12-04): Level a friend. "i'm going to have lenna just follow me around in party to level us both up at the
same time... so there needs to be a way to NOT be in party mode... when in a parrty so i can just follow the leveling
route by myself"; "i'm hoping i can just get the quest myself and then click the todo to share it with her and she just
accepts it"; "maybe we can make her follow me from my computer?". His pick makes him the leader on his own leveling path
and her copy the follower: his shares on his To do, her copy accepting them; "follow me" from his copy; her Following
list; its end from either copy."""
import unittest

from harness import Squire
from test_party import AT_MCBRIDE, JOURNEY, Base, mode, rows, words

KOBOLD = "fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}}; fake.completed = {783}; "


def quick(s):
    q = s.pyev("(select(3, NS.ask('Director', 'list')))")
    return q and q['words']


class FriendBase(Base):
    me_setup = AT_MCBRIDE + '; ' + KOBOLD + JOURNEY
    her_blocks = False

    def setUp(self):
        super().setUp()
        if self.her_blocks:
            self.p.her.run('fake.followNeedsClick = true')
        self.p.me.run("NS.bus.publish('Companion.friend')")          # Menu > Level a friend
        self.settle()
        self.p.relay()
        self.settle()

    def role(self, s):
        return s.pyev("NS.ask('Party', 'friend')")

    def press(self, s, key):
        s.run(f"NS.bus.publish('Director.pressed', 'Party', '{key}')")
        s.frame(3)
        self.p.relay()
        self.settle()


class LeadTests(FriendBase):
    def test_he_leads_on_his_own_path_and_her_copy_follows(self):
        self.assertEqual(self.role(self.p.me), 'lead')
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Leveling')      # his own path, not Party's
        self.assertEqual(self.role(self.p.her), 'follow')
        self.assertEqual(self.p.her.ev("NS.ask('Director', 'mode')"), 'Party')
        self.assertIn(('follow', 'party1'), [tuple(a) for a in self.p.her.pyev('fake.acts') or []])   # at once
        self.assertIn('Following Corwin Sparkwright (2)', words(self.p.her))
        self.assertIn('Level a friend: Lenna follows you', words(self.p.me))
        self.assertNotEqual(quick(self.p.me), 'Lenna: follow me')
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])

    def test_a_quest_he_holds_that_she_can_take_is_a_share_on_his_to_do(self):
        self.assertIn('Share Kobold Camp Cleanup with Lenna', words(self.p.me))
        self.assertEqual(self.p.me.pyev("NS.game.armed('To do')")['id'], 'Party:share7')
        self.press(self.p.me, 'share7')
        self.assertIn(('share', 7), [tuple(a) for a in self.p.me.pyev('fake.acts') or []])
        self.assertTrue(self.p.her.ev("NS.ask('Party', 'wantsQuest', 7)"))            # her copy accepts it

    def test_follow_lost_is_his_quick_press_to_ask_again(self):
        self.p.her.run('fake.stopFollow()')
        self.p.relay()
        self.settle()
        self.assertIn('Level a friend: Lenna is not following', ' '.join(words(self.p.me)))
        self.assertEqual(quick(self.p.me), 'Lenna: follow me')
        self.assertEqual([w for w in words(self.p.her) if w.startswith('Follow ')], ['Follow Corwin'])
        n = len(self.p.her.pyev('fake.acts') or [])
        self.press(self.p.me, 'follow')
        self.assertIn(('follow', 'party1'), [tuple(a) for a in (self.p.her.pyev('fake.acts') or [])[n:]])
        self.assertIn('Level a friend: Lenna follows you', words(self.p.me))
        self.assertNotIn('Follow Corwin', words(self.p.her))

    def test_party_picked_on_his_copy_ends_it_on_both(self):
        mode(self.p.me, 'Party')
        self.p.relay()
        self.settle()
        self.assertIsNone(self.role(self.p.me))
        self.assertIsNone(self.role(self.p.her))
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Party')
        self.assertFalse([w for w in words(self.p.me) if w.startswith('Level a friend')])

    def test_her_own_mode_picked_ends_it_on_both(self):
        mode(self.p.her, 'Leveling')
        self.p.relay()
        self.settle()
        self.assertIsNone(self.role(self.p.her))
        self.assertIsNone(self.role(self.p.me))
        self.assertNotEqual(quick(self.p.me), 'Lenna: follow me')
        self.assertEqual(self.p.me.ev("NS.ask('Director', 'mode')"), 'Leveling')          # his own path goes on

    def test_each_role_is_saved(self):
        self.assertEqual(self.p.me.pyev("NS.saved.db().modules.Party.chars[NS.game.me()].friend.role"), 'lead')
        self.assertEqual(self.p.her.pyev("NS.saved.db().modules.Party.chars[NS.game.me()].friend.role"), 'follow')


class BlockedTests(FriendBase):
    """Should Forever start following only on her own press: her To do leads with "Follow Corwin" (its /follow), and
    the game is not asked from his word again (kept for her account)."""
    her_blocks = True

    def test_her_press_follows_when_the_game_wants_it(self):
        self.assertTrue(self.p.her.pyev("NS.saved.db().modules.Party.account.followClick"))
        top = [r for r in rows(self.p.her) if not r.get('wait')][0]
        self.assertEqual(top['words'], 'Follow Corwin')
        self.assertEqual(top['act'], {'type': 'macro', 'macrotext': '/follow party1'})
        self.assertEqual(quick(self.p.me), 'Lenna: follow me')
        n = len([a for a in self.p.her.pyev('fake.acts') or [] if a[0] == 'follow'])
        self.press(self.p.me, 'follow')
        self.assertEqual(len([a for a in self.p.her.pyev('fake.acts') or [] if a[0] == 'follow']), n)   # never again
        self.assertTrue(any('press To do' in c for c in self.p.her.pyev('fake.chat') or []))
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])


PRIEST = ("fake.me.class = {'Priest', 'PRIEST', 5}; "
          "fake.book = {{'Smite', 'Rank 1', 585}, {'Lesser Heal', 'Rank 1', 2050}}")
FOE = '[@party1target,harm,nodead]'
PALADIN = ("fake.me.class = {'Paladin', 'PALADIN', 2}; "
           "fake.book = {{'Seal of Righteousness', 'Rank 1', 21084}, {'Judgement', '', 20271}, "
           "{'Holy Light', 'Rank 1', 635}, {'Holy Strike', 'Rank 1', 1311649}}")


class ButtonTests(FriendBase):
    """QUEST-40e (12-04: "create a ONE button masterpiece ok so i can just reach over to her mouse and not move it and
    click it... target wilbuts target... then the next button is just my main smite spell"): her copy's big button. A
    left click hits his target with her spell from range when he has a live foe targeted, else targets his corpse and
    follows him; a right click follows; a middle click goes through to the game's Interact with Target (QUEST-40f).
    QUEST-40h: her heals on a button of their own, left him, right her. Armed from her spell book out of a fight only."""
    her_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.cvars.autoInteract = '0'; fake.cvars.autoLootDefault = '0'; "         "fake.cvars.SoftTargetInteractRange = '10.000000'; fake.cvars.SoftTargetInteractArc = '0'; " \
        + PRIEST

    def make(self, **kw):
        kw['ui'] = True
        return Squire(**kw)

    def armed(self, name='Friend'):
        return self.p.her.pyev(f"NS.game.armed('{name}')") or {}

    def lines(self):
        return self.p.her.pyev("NS.ask('Friend button', 'lines')") or []

    def test_left_hits_his_target_else_follows_right_follows_heals_their_own(self):
        a = self.armed()
        self.assertEqual(a['macrotext'], '\n'.join(['/target ' + FOE, '/cast ' + FOE + ' Smite', '/stopmacro ' + FOE,
                                                    '/target [@party1target,dead]', '/follow party1']))
        self.assertEqual(a['macrotext2'], '/follow party1')
        self.assertIsNone(a.get('macrotext3'))
        h = self.armed('Friend heal 1')                                                   # QUEST-40u: a tile each
        self.assertEqual(h['macrotext'], '/cast [@party1,help,nodead] Lesser Heal')
        self.assertEqual(h['macrotext2'], h['macrotext'])                                 # left or right alike
        self.assertEqual(self.armed('Friend heal 2')['macrotext'], '/cast [@player] Lesser Heal')
        self.assertIsNone(self.p.her.pyev("NS.game.armed('Friend heal 3')"))
        b = "NS.game.buttons.Friend.frame"
        self.assertEqual(self.p.her.pyev(b + ":GetAttribute('macrotext2')"), a['macrotext2'])     # the right click's own
        self.assertEqual(self.p.her.pyev(b + ":GetAttribute('type')"), 'macro')                    # one type for all
        self.assertTrue(self.p.her.ev("NS.ask('Friend button', 'shown')"))
        self.assertEqual(self.lines()[0], 'Following Corwin')
        self.p.her.run("fake.units.party1target = {name = 'Kobold Vermin', level = 2}; "
                       "fake.units.party1.hp = 50; fake.units.party1.hpMax = 100")
        self.p.her.advance(0.5)
        self.assertEqual(self.lines()[0], 'Smite: Kobold Vermin')
        self.assertIn('Right: follow · Wheel: loot', self.lines()[1])
        tiles = self.p.her.pyev("NS.ask('Friend button', 'tiles')")
        self.assertEqual([t['name'] for t in tiles], ['CORWIN', 'LENNA'])
        self.assertEqual(tiles[0]['share'], 50)
        self.assertFalse(self.p.me.ev("NS.ask('Friend button', 'shown')"))                        # his copy: none
        self.assertIsNone(self.p.me.pyev("NS.game.armed('Friend')"))
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])

    def test_her_middle_click_is_the_games_interact_while_she_follows(self):
        self.assertEqual(self.p.her.pyev('fake.overrides.BUTTON3 and fake.overrides.BUTTON3.command'), 'INTERACTTARGET')
        self.assertEqual(self.p.her.pyev('NS.game.buttons.Friend.frame.passThrough'), ['MiddleButton'])
        self.assertEqual(self.p.her.pyev('fake.cvars.autoInteract'), '1')                         # click-to-move
        self.assertEqual(self.p.her.pyev('fake.cvars.autoLootDefault'), '1')
        self.assertEqual(self.p.her.pyev('fake.cvars.SoftTargetInteractRange'), '60')              # QUEST-40i
        self.assertEqual(self.p.her.pyev('fake.cvars.SoftTargetInteractArc'), '2')                 # QUEST-40k
        self.assertIsNone(self.p.me.pyev('fake.overrides.BUTTON3 and fake.overrides.BUTTON3.command'))                              # his game: as it was
        mode(self.p.her, 'Leveling')                                                             # it ends
        self.p.relay()
        self.settle()
        self.assertIsNone(self.p.her.pyev('fake.overrides.BUTTON3 and fake.overrides.BUTTON3.command'))
        self.assertEqual(self.p.her.pyev('fake.cvars.autoInteract'), '0')                         # hers put back
        self.assertEqual(self.p.her.pyev('fake.cvars.autoLootDefault'), '0')
        self.assertEqual(self.p.her.pyev('fake.cvars.SoftTargetInteractRange'), '10.000000')
        self.assertEqual(self.p.her.pyev('fake.cvars.SoftTargetInteractArc'), '0')
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_a_setting_her_game_puts_back_is_left_as_her_game_keeps_it(self):
        # QUEST-40o (12-05, her debug: the arc and the range put back by her game, and set again after every fight)
        her = self.p.her
        self.assertEqual(her.pyev('fake.cvars.SoftTargetInteractArc'), '2')
        her.run("fake.cvars.SoftTargetInteractArc = '1'; fake.cvars.SoftTargetInteractRange = '10'")     # her game
        her.run('fake.enterCombat()')
        her.frame(1)
        her.run('fake.leaveCombat()')
        her.fire('PLAYER_REGEN_ENABLED')
        her.fire('SPELLS_CHANGED')
        her.frame(3)
        self.assertEqual(her.pyev('fake.cvars.SoftTargetInteractArc'), '1')                       # not set again
        self.assertEqual(her.pyev("NS.ask('Party', 'debug').cvarsNotKept"),
                         {'SoftTargetInteractArc': '1', 'SoftTargetInteractRange': '10'})
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_presses_in_a_fight_after_one_before_it_still_cast(self):
        # Q-SEC-15d (12-04, her debug: "left click for smite works, but only works one time, follow up smites don't work")
        btn = 'ForeverSquireFriendButton'
        her = self.p.her
        her.run(f"fake.secureRuns = {{}}; fake.press('{btn}')")                 # out of a fight: the down half acts
        self.assertEqual(len(her.pyev('fake.secureRuns') or []), 1)
        self.assertIsNone(her.pyev(f"{btn}.attrs.type"))                         # the up half held it back
        her.run('fake.enterCombat()')                                           # her Smite lands: the fight begins
        self.assertEqual(her.pyev(f"{btn}.attrs.type"), 'macro')                 # given back before the lock
        her.run(f"fake.secureRuns = {{}}; fake.press('{btn}')")
        runs = her.pyev('fake.secureRuns') or []
        self.assertTrue(runs)
        self.assertIn('Smite', runs[0]['macrotext'])
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_the_window_takes_no_clicks_so_the_wheel_reaches_the_game(self):
        # 12-04 (her debug: middle clicks over the button reached nothing): only the strip on top takes the mouse
        her = self.p.her
        self.assertFalse(her.pyev('ForeverSquireFriend.mouse'))
        self.assertEqual(her.pyev("NS.game.buttons['Friend heal 1'].frame.passThrough"), ['MiddleButton'])
        her.run("fake.units.target = {name = 'Kobold Worker', dead = true}")
        her.fire('GLOBAL_MOUSE_DOWN', 'MiddleButton')
        last = her.pyev("NS.ask('Friend button', 'debug').lastLoot")
        self.assertEqual(last['target'], 'Kobold Worker (dead)')
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_a_spell_learned_in_a_fight_is_put_on_after_it(self):
        self.p.her.run('fake.enterCombat()')
        self.p.her.run("table.insert(fake.book, {'Shadow Word: Pain', 'Rank 1', 589})")
        self.p.her.fire('SPELLS_CHANGED')
        self.p.her.frame(2)
        self.assertNotIn('Shadow Word: Pain', self.armed()['macrotext'])                           # nothing in a fight
        self.p.her.run('fake.leaveCombat()')
        self.p.her.frame(2)
        self.assertIn('/castsequence ' + FOE + ' reset=target/combat Shadow Word: Pain, Smite, Smite, Smite, Smite, Smite',
                      self.armed()['macrotext'])
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_the_shield_goes_first_and_her_dot_then_her_wand(self):
        """QUEST-40m (12-05: "like we just got power word shield is that added in? left click on the healing button
        could be bubble first then next could be healing spells"): the buttons grow with her spell book. QUEST-40s (12-05:
        "the fight button isn't working. and honestly i just want her DoT and her wand on my target"): no Mind Blast."""
        her = self.p.her
        her.run("table.insert(fake.book, {'Power Word: Shield', 'Rank 1', 17}); "
                "table.insert(fake.book, {'Mind Blast', 'Rank 1', 8092}); "
                "table.insert(fake.book, {'Shadow Word: Pain', 'Rank 1', 589})")
        her.fire('SPELLS_CHANGED')
        her.frame(2)
        h = self.armed('Friend heal 1')
        # QUEST-40p (12-05: "healing isn't working after bubble corwin"): the first click shields, the next ten heal
        heals = ', '.join(['Lesser Heal'] * 10)
        self.assertEqual(h['macrotext'], '/castsequence [@party1,help,nodead] reset=15 Power Word: Shield, ' + heals)
        self.assertEqual(self.armed('Friend heal 2')['macrotext'],
                         '/castsequence [@player] reset=16 Power Word: Shield, ' + heals)   # QUEST-40u: its own reset
        a = self.armed()['macrotext'].split('\n')
        self.assertNotIn('Mind Blast', self.armed()['macrotext'])                    # QUEST-40s: never on her button
        self.assertEqual(a[1], '/castsequence ' + FOE + ' reset=target/combat Shadow Word: Pain, Smite, Smite, Smite, '
                               'Smite, Smite')                                       # no wand worn: Smite
        her.run("fake.units.party1target = {name = 'Kobold Vermin', level = 2}; "
                "fake.units.party1.hp = 50; fake.units.party1.hpMax = 100")
        her.advance(0.5)
        self.assertEqual(self.lines()[0], 'Shadow Word: Pain, Smite: Kobold Vermin')
        # QUEST-40r (12-05, the healing build): Renew once after the shield, Greater Heal ahead of Heal once known
        her.run("table.insert(fake.book, {'Renew', 'Rank 1', 139}); table.insert(fake.book, {'Heal', 'Rank 1', 2054})")
        her.fire('SPELLS_CHANGED')
        her.frame(2)
        h = self.armed('Friend heal 1')
        self.assertEqual(h['macrotext'], '/castsequence [@party1,help,nodead] reset=15 Power Word: Shield, Renew, '
                         + ', '.join(['Heal'] * 10))
        her.run("table.insert(fake.book, {'Greater Heal', 'Rank 1', 2060})")
        her.fire('SPELLS_CHANGED')
        her.frame(2)
        self.assertIn('Renew, Greater Heal, Greater Heal', self.armed('Friend heal 2')['macrotext2'])
        # QUEST-40s: a wand worn: Shadow Word: Pain once a target, then the wand (! never stops it shooting)
        her.run("table.insert(fake.book, {'Shoot', '', 5019}); table.insert(fake.book, {'Mind Flay', 'Rank 1', 15407}); "
                "fake.equip[18] = {id = 5240}")
        her.fire('SPELLS_CHANGED')
        her.fire('PLAYER_EQUIPMENT_CHANGED', 18, False)
        her.advance(1)
        self.assertEqual(self.armed()['macrotext'], '\n'.join([
            '/target ' + FOE, '/castsequence ' + FOE + ' reset=target/combat Shadow Word: Pain, null',
            '/cast ' + FOE + ' !Shoot', '/stopmacro ' + FOE, '/target [@party1target,dead]', '/follow party1']))
        self.assertEqual(self.lines()[0], 'Shadow Word: Pain, wand: Kobold Vermin')
        self.assertIn("Left: Shadow Word: Pain and wand on Corwin's target, else follow", self.lines()[1])
        her.run('fake.equip[18] = nil')                                              # the wand off: Smite again
        her.fire('PLAYER_EQUIPMENT_CHANGED', 18, True)
        her.advance(1)
        self.assertIn('Shadow Word: Pain, Smite, Smite', self.armed()['macrotext'])
        self.assertNotIn('Mind Flay', self.armed()['macrotext'])
        her.run("fake.spellNames = fake.spellNames or {}; fake.spellNames[17] = 'Power Word: Shield'")
        her.fire('UNIT_SPELLCAST_SENT', 'player', 'Corwin', 'g1', 17)               # her debug: what the game did
        her.fire('UI_ERROR_MESSAGE', 0, "You can't do that yet")
        casts = her.pyev("NS.ask('Party', 'debug').casts")
        self.assertIn('cast Power Word: Shield', casts[-2])
        self.assertIn("refused You can't do that yet", casts[-1])
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_a_tile_a_party_member_coloured_by_class(self):
        """QUEST-40u (12-05: "lets just make a grid for the party members, including lennas, colored by CLASS, with
        their NAME IN CAPS in contrast, easily readable against the class colored buttons. each button does the same
        thing.... bubble.... renew.... heal....."): a tile each, him first, her last; the shield's seconds on its tile."""
        her = self.p.her
        her.run("table.insert(fake.book, {'Power Word: Shield', 'Rank 1', 17}); "
                "table.insert(fake.book, {'Renew', 'Rank 1', 139}); "
                "fake.units.party2 = {name = 'Bob', player = true, friend = true, hp = 40, hpMax = 100, "
                "class = {'Shaman', 'SHAMAN', 7}}; fake.units.party1.class = {'Warrior', 'WARRIOR', 1}; "
                "fake.units.party1.hp = 90; fake.units.party1.hpMax = 100; fake.me.hp = 100; fake.me.hpMax = 100; "
                "fake.me.group = true")
        her.fire('GROUP_ROSTER_UPDATE')
        her.fire('SPELLS_CHANGED')
        her.frame(2)
        heals = ', '.join(['Lesser Heal'] * 10)
        for i, (unit, reset) in enumerate([('[@party1,help,nodead]', 15), ('[@party2,help,nodead]', 16),
                                           ('[@player]', 17)], start=1):
            self.assertEqual(self.armed(f'Friend heal {i}')['macrotext'],
                             f'/castsequence {unit} reset={reset} Power Word: Shield, Renew, {heals}')
        her.advance(0.5)
        tiles = her.pyev("NS.ask('Friend button', 'tiles')")
        self.assertEqual([(t['name'], t['class'], t['share'], t['dark']) for t in tiles],
                         [('CORWIN', 'WARRIOR', 90, True), ('BOB', 'SHAMAN', 40, False), ('LENNA', 'PRIEST', 100, True)])
        self.assertEqual(her.pyev("NS.game.buttons['Friend heal 2'].frame:IsShown()"), True)
        her.run("fake.spellNames = fake.spellNames or {}; fake.spellNames[17] = 'Power Word: Shield'")
        her.fire('UNIT_SPELLCAST_SENT', 'player', 'Bob', 'g7', 17)
        her.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'g7', 17)
        her.advance(0.5)
        self.assertEqual([t['note'] for t in her.pyev("NS.ask('Friend button', 'tiles')")], ['', 'SHIELD 15', ''])
        her.advance(6)
        self.assertEqual(her.pyev("NS.ask('Friend button', 'tiles')")[1]['note'], 'SHIELD 9')
        her.advance(10)
        self.assertEqual(her.pyev("NS.ask('Friend button', 'tiles')")[1]['note'], '')
        # a Weakened Soul the game shows (another priest's shield, or hers read from the game)
        her.run("C_UnitAuras = {GetAuraDataBySpellName = function(u, n) if u == 'party1' and n == 'Weakened Soul' then "
                "return {expirationTime = GetTime() + 4.2} end end}")
        her.advance(0.5)
        self.assertRegex(her.pyev("NS.ask('Friend button', 'tiles')")[0]['note'], r'^SHIELD [45]$')
        her.run('fake.units.party2 = nil')                                           # Bob leaves: his tile goes
        her.fire('GROUP_ROSTER_UPDATE')
        her.frame(2)
        self.assertIn('[@player]', self.armed('Friend heal 2')['macrotext'])
        self.assertIsNone(her.pyev("NS.game.armed('Friend heal 3')"))
        self.assertEqual(her.pyev("NS.game.buttons['Friend heal 3'].frame:IsShown()"), False)
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_its_end_takes_the_buttons_away_after_a_fight(self):
        self.p.her.run('fake.enterCombat()')
        mode(self.p.her, 'Leveling')
        self.p.relay()
        self.settle()
        self.assertTrue(self.p.her.ev("NS.ask('Friend button', 'shown')"))                         # never in a fight
        self.assertEqual(self.p.her.pyev('fake.overrides.BUTTON3.command'), 'INTERACTTARGET')
        self.p.her.run('fake.leaveCombat()')
        self.p.her.frame(2)
        self.assertFalse(self.p.her.ev("NS.ask('Friend button', 'shown')"))
        self.assertIsNone(self.p.her.pyev("NS.game.armed('Friend')"))
        self.assertIsNone(self.p.her.pyev("NS.game.armed('Friend heal 1')"))
        self.assertIsNone(self.p.her.pyev('fake.overrides.BUTTON3 and fake.overrides.BUTTON3.command'))
        self.assertEqual(self.p.her.pyev('NS.errors'), [])



CORPSE = "Creature-0-1-0-1-40-0001"


class PaladinButtonTests(FriendBase):
    """QUEST-40w (12-07: "i'm just thinking Seal of righteousness and a judgement? she has click to move on so can you
    at least get her to move to the enemy?"): a paladin's left click targets his foe, starts her attack, seals and
    judges; her wheel (the game's Interact) runs her in; Holy Light on her tiles."""
    her_setup = ButtonTests.her_setup.replace(PRIEST, PALADIN)

    def make(self, **kw):
        kw['ui'] = True
        return Squire(**kw)

    def test_seal_then_judgement_on_his_target_and_her_wheel_runs_her_in(self):
        her = self.p.her
        a = her.pyev("NS.game.armed('Friend')") or {}
        self.assertEqual(a['macrotext'], '\n'.join([
            '/target ' + FOE, '/startattack ' + FOE,
            '/castsequence ' + FOE + ' reset=target/combat Seal of Righteousness, Judgement, Holy Strike',
            '/stopmacro ' + FOE, '/target [@party1target,dead]', '/follow party1']))
        self.assertEqual(a['macrotext2'], '/follow party1')
        self.assertEqual((her.pyev("NS.game.armed('Friend heal 1')") or {}).get('macrotext'),
                         '/cast [@party1,help,nodead] Holy Light')
        self.assertEqual(her.pyev('fake.overrides.BUTTON3 and fake.overrides.BUTTON3.command'), 'INTERACTTARGET')
        self.assertEqual(her.pyev('fake.cvars.autoInteract'), '1')                                 # click-to-move
        lines = her.pyev("NS.ask('Friend button', 'lines')") or []
        self.assertIn('Wheel: loot', lines[1])
        her.run("fake.units.party1target = {name = 'Kobold Vermin', level = 2}")
        her.advance(0.5)
        lines = her.pyev("NS.ask('Friend button', 'lines')") or []
        self.assertEqual(lines[0], 'Seal of Righteousness, Judgement, Holy Strike: Kobold Vermin')
        self.assertIn("Left: seal, judge and hit Corwin's target, else follow", lines[1])
        self.assertIn('Right: follow · Wheel: run to it and hit', lines[1])
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_before_holy_strike_seal_and_judgement_and_before_judgement_the_seal_once_a_target(self):
        her = self.p.her
        her.run("fake.book = {{'Seal of Righteousness', 'Rank 1', 21084}, {'Judgement', '', 20271}}")
        her.fire('SPELLS_CHANGED')
        her.frame(2)
        self.assertIn('/castsequence ' + FOE + ' reset=target/combat Seal of Righteousness, Judgement\n',
                      (her.pyev("NS.game.armed('Friend')") or {})['macrotext'])
        her.run("fake.book = {{'Seal of Righteousness', 'Rank 1', 21084}}")
        her.fire('SPELLS_CHANGED')
        her.frame(2)
        a = her.pyev("NS.game.armed('Friend')") or {}
        self.assertIn('/castsequence ' + FOE + ' reset=target/combat Seal of Righteousness, null', a['macrotext'])
        self.assertIsNone(her.pyev("NS.game.armed('Friend heal 1')"))                           # no heal: no tiles
        self.assertEqual(her.pyev('NS.errors'), [])


class LeftLootTests(ButtonTests.__bases__[0]):
    """QUEST-40k (12-05: "basically i just want to left click after a fight is that possible to loot?"; "what if its not
    her turn to loot?"): out of a fight, the corpse the game picks in front of her holding loot for her, and her cursor
    on the big button: its left click goes through to the game's Interact. Nothing for her, his live target, a fight,
    or her cursor elsewhere: the button's own left click."""
    her_setup = ButtonTests.her_setup

    def make(self, **kw):
        kw['ui'] = True
        return Squire(**kw)

    def setUp(self):
        super().setUp()
        self.p.her.run("NS.game.buttons.Friend.frame.mouseOver = true; "
                       f"fake.units.softinteract = {{name = 'Kobold Worker', dead = true, guid = '{CORPSE}'}}; "
                       f"fake.lootFor = '{CORPSE}'; CanLootUnit = function(g) return fake.lootFor == g end")
        self.p.her.advance(0.5)

    def left(self):
        return self.p.her.pyev('fake.overrides.BUTTON1 and fake.overrides.BUTTON1.command')

    def through(self):
        return self.p.her.pyev('NS.game.buttons.Friend.frame.passThrough')

    def first(self):
        return (self.p.her.pyev("NS.ask('Friend button', 'lines')") or [None])[0]

    def test_her_left_click_loots_what_is_hers_then_follows(self):
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.assertEqual(self.through(), ['LeftButton', 'MiddleButton'])
        self.assertEqual(self.first(), 'Loot Kobold Worker')
        self.p.her.run('fake.lootFor = nil')                                                   # looted: nothing left
        self.p.her.advance(0.5)
        self.assertIsNone(self.left())
        self.assertEqual(self.through(), ['MiddleButton'])
        self.assertEqual(self.first(), 'Following Corwin')
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_not_hers_his_live_target_or_her_cursor_away_keep_the_buttons_own(self):
        self.p.her.run("fake.lootFor = 'someone else'")                                         # not her turn
        self.p.her.advance(0.5)
        self.assertIsNone(self.left())
        self.p.her.run(f"fake.lootFor = '{CORPSE}'; fake.units.party1target = {{name = 'Kobold Vermin', level = 2}}")
        self.p.her.advance(0.5)
        self.assertIsNone(self.left())                                                         # his next pull: Smite
        self.p.her.run('fake.units.party1target = nil')
        self.p.her.advance(0.5)
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.p.her.run('NS.game.buttons.Friend.frame.mouseOver = false')
        self.p.her.advance(0.5)
        self.assertIsNone(self.left())                                                         # her own clicks
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_a_fight_gives_the_left_click_back_before_the_lock(self):
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.p.her.run('fake.enterCombat()')
        self.assertIsNone(self.left())
        self.assertEqual(self.through(), ['MiddleButton'])
        self.p.her.advance(0.5)
        self.assertIsNone(self.left())                                                         # none in the fight
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_without_the_games_word_one_try_a_corpse(self):
        self.p.her.run('CanLootUnit = nil')
        self.p.her.advance(0.5)
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.p.her.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')
        self.p.her.advance(0.5)
        self.assertIsNone(self.left())                                                         # tried: follow next
        self.assertEqual(self.p.her.pyev("NS.ask('Friend button', 'debug').lastLoot.soft"), 'Kobold Worker')
        self.assertEqual(self.p.her.pyev('NS.errors'), [])

    def test_her_own_target_a_corpse_with_loot_for_her_is_looted_without_the_games_soft_pick(self):
        # QUEST-40o (12-05: "lennas loot button isn't working for mobs"; her debug: her game's soft pick set to controller
        # only and off in each fight): after a fight her target is the mob she hit
        her = self.p.her
        her.run(f"fake.units.softinteract = nil; fake.units.target = {{name = 'Kobold Miner', dead = true, guid = '{CORPSE}'}}")
        her.advance(0.5)
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.assertEqual(self.first(), 'Loot Kobold Miner')
        her.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')
        self.assertEqual(her.pyev("NS.ask('Friend button', 'debug').lastLoot.how"), 'target')
        her.run('fake.lootFor = nil')                                                          # looted
        her.advance(0.5)
        self.assertIsNone(self.left())
        self.assertEqual(self.first(), 'Following Corwin')
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_a_quest_object_the_game_picks_is_picked_up(self):
        # QUEST-40o (12-05: "can it work for quest pick up items as well?"; her right click on Mining Tools)
        her = self.p.her
        obj = 'GameObject-0-1-0-1-1234-0001'
        her.run("fake.questLog = {{id = 91732, title = 'Mining Tools', level = 6, complete = false, objs = {{type = 'item', "
                "text = 'Mining Tools: 3/4', numRequired = 4, numFulfilled = 3, finished = false}}}}; "
                "UnitIsGameObject = function(u) local x = fake.units[u]; return x ~= nil and x.object == true end; "
                f"fake.units.softinteract = {{name = 'Mining Tools', object = true, guid = '{obj}'}}")
        her.fire('QUEST_LOG_UPDATE')
        her.advance(0.5)
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.assertEqual(self.first(), 'Pick up Mining Tools')
        her.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')                                            # one try an object
        her.advance(0.5)
        self.assertIsNone(self.left())
        her.run("fake.units.softinteract = {name = 'Mailbox', object = true, guid = 'GameObject-0-1-0-1-99-0002'}")
        her.advance(0.5)
        self.assertIsNone(self.left())                                                         # no quest of hers
        her.run(f"fake.units.softinteract = {{name = 'Mining Tools', object = true, guid = '{obj}2'}}; "
                "fake.units.target = {name = 'Corwin', guid = 'Player-1'}")
        her.advance(0.5)
        self.assertIsNone(self.left())                                                         # a live target first
        seen = her.pyev("NS.ask('Friend button', 'debug').softSeen")
        self.assertTrue(any('Mining Tools (object)' in x for x in seen), seen)
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_a_game_that_refuses_the_left_binding_keeps_the_buttons_own(self):
        her = self.p.her
        her.run("NS.game.buttons.Friend.frame.mouseOver = false"); her.advance(0.5)
        her.run("fake.realOverride = SetOverrideBinding; SetOverrideBinding = function(o, p, key, c) "
                "if key ~= 'BUTTON1' then fake.realOverride(o, p, key, c) end end; "
                "NS.game.buttons.Friend.frame.mouseOver = true")
        her.advance(0.5)
        self.assertIsNone(self.left())
        self.assertEqual(self.through(), ['MiddleButton'])                                      # the wheel still loots
        self.assertEqual(self.first(), 'Following Corwin')
        self.assertEqual(her.pyev("NS.ask('Friend button', 'debug').leftLoot.refused"), '(none)')
        self.assertEqual(her.pyev('NS.errors'), [])


class SkinTests(ButtonTests.__bases__[0]):
    """QUEST-40y (12-07: "lenna has characters that skin too can we work that in"): once a corpse holds nothing more for
    her and the game's tooltip says Skinnable, a skinner's left click goes through to Interact and skins it."""
    her_setup = ButtonTests.her_setup + "; fake.skillLines = {{'Skinning', 40, 75}}"

    def make(self, **kw):
        kw['ui'] = True
        return Squire(**kw)

    def setUp(self):
        super().setUp()
        self.p.her.run("NS.game.buttons.Friend.frame.mouseOver = true; "
                       f"fake.units.softinteract = {{name = 'Kobold Worker', dead = true, guid = '{CORPSE}'}}; "
                       "fake.lootFor = nil; CanLootUnit = function(g) return fake.lootFor == g end; "
                       "fake.skinnable = true; C_TooltipInfo.GetUnit = function(u) "
                       "if u == 'softinteract' and fake.skinnable then return {lines = {{leftText = 'Kobold Worker'}, "
                       "{leftText = 'Skinnable'}}} end return {lines = {{leftText = 'Kobold Worker'}}} end")
        self.p.her.advance(0.5)

    def left(self):
        return self.p.her.pyev('fake.overrides.BUTTON1 and fake.overrides.BUTTON1.command')

    def first(self):
        return (self.p.her.pyev("NS.ask('Friend button', 'lines')") or [None])[0]

    def test_a_skinner_skins_what_is_left_then_follows(self):
        her = self.p.her
        self.assertEqual(self.left(), 'INTERACTTARGET')
        self.assertEqual(self.first(), 'Skin Kobold Worker')
        self.assertIn('Left: skin, again to follow', her.pyev("NS.ask('Friend button', 'lines')")[1])
        her.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')                                      # her click: skinning
        her.run('fake.skinnable = false')                                                # skinned
        her.advance(0.5)
        self.assertIsNone(self.left())
        her.run(f"fake.lootFor = '{CORPSE}'")                                           # loot for her comes first
        her.advance(0.5)
        self.assertEqual(self.first(), 'Loot Kobold Worker')
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_a_corpse_is_tried_three_times_then_left(self):
        her = self.p.her
        for _ in range(3):
            self.assertEqual(self.left(), 'INTERACTTARGET')
            her.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')                                  # refused: still Skinnable
            her.advance(0.5)
            self.assertIsNone(self.left())                                               # 4 seconds before again
            her.advance(4)
        self.assertIsNone(self.left())                                                   # three tries: left
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_the_games_skinnable_comes_before_a_loot_read(self):                        # QUEST-40y1 (12-07)
        # "skinning never pops up": her game's loot read may still say loot (his share on it); the game's word wins
        her = self.p.her
        her.run(f"fake.lootFor = '{CORPSE}'")
        her.advance(0.6)
        self.assertEqual(self.first(), 'Skin Kobold Worker')
        self.assertEqual(her.pyev('NS.errors'), [])

    def test_a_hidden_tooltip_reads_what_the_data_leaves_out(self):                     # QUEST-40y1 (12-07)
        her = self.p.her
        her.run("C_TooltipInfo.GetUnit = function() return nil end; "
                "local cf = CreateFrame; CreateFrame = function(kind, name, ...) local f = cf(kind, name, ...) "
                "if kind == 'GameTooltip' then "
                "f.SetOwner = function() end; f.ClearLines = function(self) self.n = 0 end; "
                "f.SetUnit = function(self, u) self.n = 2; "
                "_G[name .. 'TextLeft1'] = {GetText = function() return 'Kobold Worker' end}; "
                "_G[name .. 'TextLeft2'] = {GetText = function() return (u == 'softinteract' and fake.skinnable) "
                "and '|cffccccccSkinnable|r' or 'Level 5' end} end; "
                "f.NumLines = function(self) return self.n or 0 end end return f end")
        her.advance(0.6)
        self.assertEqual(self.first(), 'Skin Kobold Worker')
        skin = her.pyev("NS.ask('Friend button', 'debug').skin")
        self.assertEqual(skin['skill'], 40)
        self.assertIn('Skinnable · hidden tooltip', skin['seen'][-1])
        her.run('fake.skinnable = false')
        her.advance(0.6)
        self.assertIsNone(self.left())
        self.assertIn('not skinnable · data: none; hidden: Kobold Worker | Level 5',
                      her.pyev("NS.ask('Friend button', 'debug').skin")['seen'][-1])
        self.assertEqual(her.pyev('NS.errors'), [])



class NoSkinTests(SkinTests):
    """QUEST-40y: a character without Skinning never gets the skin click."""
    her_setup = ButtonTests.her_setup
    test_a_skinner_skins_what_is_left_then_follows = None
    test_a_corpse_is_tried_three_times_then_left = None
    test_the_games_skinnable_comes_before_a_loot_read = None
    test_a_hidden_tooltip_reads_what_the_data_leaves_out = None

    def test_no_skinning_no_skin(self):
        self.assertIsNone(self.left())
        self.assertNotEqual(self.first(), 'Skin Kobold Worker')
        self.assertEqual(self.p.her.pyev('NS.errors'), [])


class BuildTests(ButtonTests.__bases__[0]):
    """QUEST-40l (12-05: her copy was a build behind his while they tried his newest): the copy behind is named on his
    status line and on her button's strip; her debug says the party's loot rule."""
    her_setup = ButtonTests.her_setup

    def make(self, **kw):
        kw['ui'] = True
        return Squire(**kw)

    def hello(self, s, version):
        s.run(f"fake.meta.Version = '{version}'; for m in NS.each() do if m.name == 'Party link' then m.hello(true) end end")
        self.p.relay()
        self.settle()

    def test_the_copy_behind_is_named_on_both_sides(self):
        mine = self.p.me.pyev("NS.game.version()")
        self.hello(self.p.her, '0.7.400')
        status = [w for w in words(self.p.me) if w.startswith('Level a friend:')]
        self.assertEqual(len(status), 1)
        self.assertTrue(status[0].endswith("'s copy is 0.7.400"), status)
        self.hello(self.p.her, mine)                                                           # her app updated
        status = [w for w in words(self.p.me) if w.startswith('Level a friend:')]
        self.assertFalse(status[0].endswith('0.7.400'), status)
        self.hello(self.p.me, '9.9.9')                                                         # his newer
        self.p.her.advance(0.5)
        self.assertEqual(self.p.her.pyev("NS.ask('Friend button', 'debug').grip"), 'Corwin has 9.9.9: update the app, /reload')
        for s in (self.p.me, self.p.her):
            self.assertEqual(s.pyev('NS.errors'), [])

    def test_her_debug_says_the_loot_rule(self):
        self.p.her.run("C_PartyInfo = C_PartyInfo or {}; C_PartyInfo.GetLootMethod = function() return 1, nil end")
        self.assertEqual(self.p.her.pyev("NS.ask('Friend button', 'debug').lootRule"), {'method': '1'})

MENETHIL = 'Menethil Harbor, Wetlands'


class FlightTests(ButtonTests.__bases__[0]):
    """QUEST-40g (12-04: "yeah talking flights together would be great"): the flight he takes is told to her copy: her
    list leads with it, her big button's right click targets the flight master, and her flight map takes it."""
    her_setup = ButtonTests.her_setup

    def make(self, **kw):
        kw['ui'] = True
        return Squire(**kw)

    def test_his_flight_leads_her_list_and_her_map_takes_it(self):
        self.p.me.run(f"NS.bus.publish('Travel.flightTaken', '{MENETHIL}')")
        self.p.relay()
        self.settle()
        top = [r for r in rows(self.p.her) if not r.get('wait')][0]
        self.assertEqual(top['words'], f'Fly to {MENETHIL} · Corwin flew there')
        self.assertEqual(top.get('flyTo'), MENETHIL)                                             # it glows (ROUTE-23a)
        right = self.p.her.pyev("NS.game.armed('Friend')")['macrotext2']
        if top.get('act'):
            self.assertTrue(top['act']['macrotext'].startswith('/target '))
            self.assertEqual(right, top['act']['macrotext'])                                    # her right click too
        self.assertEqual(self.p.her.pyev("NS.ask('Friend button', 'lines')")[0], f'Fly to {MENETHIL}')
        self.p.her.run(f"fake.taxi = {{{{'Stormwind, Elwynn', 'CURRENT'}}, {{'{MENETHIL}', 'REACHABLE'}}}}; fake.openTaxi()")
        self.p.her.advance(1)
        self.assertIn(['takeTaxi', 2], self.p.her.pyev('fake.acts') or [])
        self.p.her.run(f"NS.bus.publish('Travel.flightTaken', '{MENETHIL}')")                    # she flies
        self.settle()
        self.assertNotIn(f'Fly to {MENETHIL} · Corwin flew there', words(self.p.her))
        self.assertEqual(self.p.her.pyev("NS.game.armed('Friend')")['macrotext2'], '/follow party1')
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])



VERMIN = ("{{id = 7, title = 'Kobold Camp Cleanup', level = 2, complete = %s, objs = {{type = 'monster', "
          "text = 'Kobold Vermin slain: %d/10', numRequired = 10, numFulfilled = %d, finished = %s}}}}")


class GamepadTests(FriendBase):
    """QUEST-40q (12-05: "ohhhhh she's back in gamepad mode"; in gamepad style her left click never looted)."""
    her_setup = ButtonTests.her_setup + "; fake.style = 1"

    def test_her_game_in_gamepad_mode_is_said_once_as_she_follows(self):
        her = self.p.her
        said = [c for c in her.pyev('fake.chat') or [] if 'gamepad mode' in c]
        self.assertEqual(len(said), 1, her.pyev('fake.chat'))
        her.run('fake.enterCombat()')
        her.frame(1)
        her.run('fake.leaveCombat()')
        her.fire('PLAYER_REGEN_ENABLED')
        her.frame(3)
        self.assertEqual(len([c for c in her.pyev('fake.chat') or [] if 'gamepad mode' in c]), 1)
        self.assertEqual(her.pyev('NS.errors'), [])


class HerCountTests(FriendBase):
    """QUEST-40n (12-05: "when questing with willla and we're on the same quest i also need to know how many SHE has left
    to gather/kill/whatever"): his Leveling row of a quest both have shows his count, then hers."""
    me_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = " + (VERMIN % ('false', 4, 4, 'false')) + '; ' + JOURNEY
    her_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = " + (VERMIN % ('false', 6, 6, 'false'))

    def test_his_row_shows_her_count_beside_his(self):
        me = self.p.me
        self.assertIn('Kobold Vermin 4/10 \u00b7 Lenna 6/10 \u00b7 [2] Kobold Camp Cleanup', words(me))
        # her seventh: his row follows
        self.p.her.run("fake.questLog = " + (VERMIN % ('false', 7, 7, 'false')))
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        me.advance(1)
        self.settle()
        self.assertIn('Kobold Vermin 4/10 \u00b7 Lenna 7/10 \u00b7 [2] Kobold Camp Cleanup', words(me))
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])

    def test_a_quest_she_lacks_shows_his_own(self):
        self.p.her.run("fake.questLog = {}")
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        self.p.me.advance(1)
        self.settle()
        self.assertIn('Kobold Vermin 4/10 · [2] Kobold Camp Cleanup', words(self.p.me))

    def test_on_your_way_is_the_name_and_both_counts(self):
        # UI-67c (12-05: "just put like the name of what to kill and the number of what me and lenna have killed ... so
        # like, 'Stonetusk Boar (the middle dot you put in there is great) Lenna 0/6'")
        me = self.p.me
        step = ("{kind = 'obj', okind = 'monster', q = 7, what = 'Kobold Vermin', title = 'Kobold Camp Cleanup'}")
        get = "(function() for m in NS.each() do if m.name == 'Leveling' then return m.wayWords(%s) end end end)()"
        self.assertEqual(me.pyev(get % step), 'Kobold Vermin 4/10 · Lenna 6/10')
        loot = ("{kind = 'obj', okind = 'item', q = 7, what = 'Kobold Vermin', mobName = 'Stonetusk Boar', "
                "title = 'Kobold Camp Cleanup'}")
        self.assertEqual(me.pyev(get % loot), 'Stonetusk Boar 4/10 · Lenna 6/10')       # the mob to kill


class HerShortTests(FriendBase):
    """QUEST-40j (12-04: "you are telling me to go turn in a quest but will still has 1 more red bandana to get"): his
    side finished, hers 9/10: his turn-in waits, "Help Lenna" leads his To do, and his talk to the NPC leaves it in his
    log until her count is full."""
    me_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = " + (VERMIN % ('true', 10, 10, 'true')) + '; ' + JOURNEY
    her_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = " + (VERMIN % ('false', 9, 9, 'false'))

    def gossip(self):
        self.p.me.run("fake.npc(197, 'Marshal McBride'); fake.acts = {}; "
                      "fake.gossip = {active = {{questID = 7, title = 'Kobold Camp Cleanup', isComplete = true}}, available = {}}")
        self.p.me.fire('GOSSIP_SHOW')
        self.p.me.frame(2)
        return [tuple(a) for a in self.p.me.pyev('fake.acts') or []]

    def test_his_turn_in_waits_while_she_is_short(self):
        me = self.p.me
        self.assertIn('Help Lenna: Kobold Vermin 9/10 · Kobold Camp Cleanup', words(me))
        self.assertEqual(me.pyev("NS.game.armed('To do')")['id'], 'Party:help7')                    # it leads
        self.assertEqual(me.pyev("NS.ask('Quests', 'stepHold', 'turn', 7, 197)"),
                         'Lenna still needs Kobold Vermin 9/10 (QUEST-40j)')
        self.assertNotIn(('selectActive', 7), self.gossip())                                      # left in his log
        self.assertTrue(any('Kobold Camp Cleanup stays in your log' in c for c in me.pyev('fake.chat') or []))
        # her tenth: the hold lifts on his side
        self.p.her.run("fake.questLog = " + (VERMIN % ('true', 10, 10, 'true')))
        self.p.her.fire('QUEST_LOG_UPDATE')
        self.p.her.advance(2)
        self.settle()
        me.advance(1)
        self.settle()
        self.assertFalse([w for w in words(me) if w.startswith('Help Lenna')])
        self.assertIsNone(me.pyev("NS.ask('Quests', 'stepHold', 'turn', 7, 197)"))
        self.assertIn(('selectActive', 7), self.gossip())
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])


class HerShortOutsideFriendTests(HerShortTests):
    """QUEST-40v (12-05: "party mode not working quite well, both on handful of oats, i got mine lenna hasn't yet. but
    its having me turn mine in when she's not done"; his debug: a Menu click had ended Level a friend 45 s before his
    eighth oats): the hold is the party's, Level a friend or not."""
    def setUp(self):
        super().setUp()
        self.p.me.run("NS.bus.publish('Companion.friend')")          # Menu > End Level a friend
        self.settle()
        self.p.relay()
        self.settle()
        self.assertIsNone(self.role(self.p.me))
        self.assertIsNone(self.role(self.p.her))


class HisShortOutsideFriendTests(FriendBase):
    """QUEST-40v: in a party without Level a friend each copy waits for the other: her side done, his 9/10."""
    me_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = " + (VERMIN % ('false', 9, 9, 'false')) + '; ' + JOURNEY
    her_setup = AT_MCBRIDE + "; fake.completed = {783}; fake.questLog = " + (VERMIN % ('true', 10, 10, 'true'))

    def test_her_turn_in_waits_for_him(self):
        her = self.p.her
        self.assertEqual(her.pyev("NS.ask('Quests', 'stepHold', 'turn', 7, 197)"), None)           # his follower: no
        self.p.me.run("NS.bus.publish('Companion.friend')")          # Menu > End Level a friend
        self.settle()
        self.p.relay()
        self.settle()
        her.advance(1)
        self.settle()
        self.assertEqual(her.pyev("NS.ask('Quests', 'stepHold', 'turn', 7, 197)"),
                         'Corwin still needs Kobold Vermin 9/10 (QUEST-40j)')
        for c in (self.p.me, self.p.her):
            self.assertEqual(c.pyev('NS.errors'), [])


if __name__ == '__main__':
    unittest.main()
