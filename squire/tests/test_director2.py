"""The Director around its list (squire/spec/director.md, 11-29): his pick sticks while its work stands (ROUTE-04a), his
own pin leads (UI-25, 25b, 25c), the way never flicks between stops (UI-42a, b, d, e), the pick and Stop's hold outlast a
reload (UI-47), only the house's rows at the house (UI-28), a click on the picked row does it (UI-07), next and previous
(UI-18), the plan's row menu (JOURNEY-15), the buff buttons (UI-43) and the alerts (FIGHT-18a, FIELD-05); and Errands
holding its order on a flight (UI-45, CITY-08a)."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {pressed = {}, town = false}
local L = FS.module('Questing', {mode = {}})                               -- a mode that shows everything
FS.test.steps = {}
L:answer('steps', function() return FS.test.steps end)
L:answer('questOf', function(key) return FS.test.quests and FS.test.quests[key] end)
L:answer('journey', function() return {stamp = FS.test.stamp or 1} end)
local B = FS.module('Satchel', {})
FS.test.bags = B
B:listen('Director.pressed', function(owner, key) table.insert(FS.test.pressed, owner .. ':' .. key) end)
FS.test.ui = FS.module('Companion', {})
-- what a test decides of the world: in a town or not, at the house or not, on a flight or not
function FS.test.stub(name, ask, fn) for m in FS.each() do if m.name == name then m.answers[ask] = fn end end end
FS.test.stub('Travel', 'inTown', function() return FS.test.town end)
'''

ELWYNN = 1429


def spot(x, y, name='Spot', npc=None):
    return f"{{map = {ELWYNN}, x = {x}, y = {y}, name = '{name}'" + (f", npc = {npc}" if npc else '') + '}'


class Case(SquireCase):
    def setUp(self, saved=None):
        self.s = self.make(saved=saved)
        self.s.module(WORLD)
        self.s.login()
        self.stand(0.40, 0.60)
        if saved is None:
            self.mode()                                                      # No Mode is quiet: only his own lead
            self.no_app_question(self.s)                                     # MODE-01: Leveling's journey question

    def stand(self, x, y):
        self.s.run(f'fake.pos = {{map = {ELWYNN}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)

    def need(self, key, urgency='now', place=None, **extra):
        more = ''.join(f", {k} = {v}" for k, v in extra.items())
        p = f', place = {place}' if place else ''
        self.s.run(f"NS.test.bags:need('{key}', {{words = '{key}', urgency = '{urgency}'{p}{more}}})")
        self.s.frame(2)

    def ui(self, event, *args):
        a = ', '.join(repr(x) if isinstance(x, str) else str(x).lower() for x in args)
        self.s.run(f"NS.test.ui:announce('{event}'{', ' + a if a else ''})")
        self.s.frame(2)

    def words(self):
        return [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") or []]

    def armed(self):
        a = self.s.pyev("NS.game.armed('To do')")
        return a and a['id']

    def leading(self):
        r = self.s.pyev("NS.ask('Director', 'leading')")
        return r and r['id']

    def mode(self):
        self.ui('mode', 'Questing')


class PickTests(Case):
    def test_a_pick_sticks_out_of_town_while_its_need_stands(self):        # ROUTE-04a
        self.mode()
        self.s.run('NS.test.town = true')
        self.need('train', 'soon', spot(42, 60, 'Trainer'))
        self.need('room', 'now')
        self.ui('pick', 'Satchel:train')
        self.assertEqual(self.armed(), 'Satchel:train')
        self.s.run('NS.test.town = false')                                  # he walks out of town
        self.s.run("NS.bus.publish('Travel.changed', false)")
        self.s.frame(2)
        self.assertIn('train', self.words())                                # still listed, out of town
        self.assertEqual(self.armed(), 'Satchel:train')
        self.assertEqual(self.leading(), 'Satchel:train')
        self.s.run("NS.test.bags:drop('train')")                           # done
        self.s.frame(2)
        self.assertEqual(self.armed(), 'Satchel:room')
        self.s.advance(2)
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'debug')").get('pick'))

    def test_a_row_raised_anew_keeps_the_pick(self):                        # ROUTE-22: a list made anew never ends it
        self.need('a', 'now')
        self.need('b', 'now')
        self.ui('pick', 'Satchel:b')
        self.s.run("NS.test.bags:drop('b')")
        self.s.frame(2)
        self.need('b', 'now')
        self.assertEqual(self.armed(), 'Satchel:b')

    def test_a_click_on_the_picked_row_does_it(self):                        # UI-07
        self.need('sell', 'now')
        self.need('other', 'now', minutes=-1)
        self.ui('pick', 'Satchel:sell')
        self.ui('press', 'Satchel:sell')
        self.assertEqual(self.s.pyev('NS.test.pressed'), ['Satchel:sell'])
        self.need('use', 'now', minutes=-2, act="{type = 'item', item = '0 1'}")
        self.ui('pick', 'Satchel:use')
        self.ui('press', 'Satchel:use')                                     # a bag item needs the secure press (UI-09)
        self.assertEqual(self.s.pyev('NS.test.pressed'), ['Satchel:sell'])
        self.assertTrue(any('Press the To do' in c for c in self.s.pyev('fake.chat')))

    def test_next_and_previous_pick_the_rows_that_can_be_done(self):         # UI-18
        self.need('a', 'now', minutes=1)
        self.need('b', 'now', minutes=2, wait="'later'")
        self.need('c', 'now', minutes=3)
        self.assertEqual(self.armed(), 'Satchel:a')
        self.s.run('ForeverSquireStep(1)')                                  # the key binding
        self.s.frame(2)
        self.assertEqual(self.armed(), 'Satchel:c')                         # the greyed one passed over
        self.ui('step', -1)
        self.assertEqual(self.armed(), 'Satchel:a')
        self.ui('step', -1)
        self.assertEqual(self.armed(), 'Satchel:c')                         # round to the last

    def test_the_stop_hold_and_the_pick_are_kept_over_a_reload(self):        # UI-47, ROUTE-21
        self.need('a', 'now', spot(45, 60))
        self.ui('stop')
        self.assertIsNone(self.leading())
        saved = self.s.logout()
        self.setUp(saved=saved)
        self.need('a', 'now', spot(45, 60))
        self.assertIsNone(self.leading())                                    # still held
        self.ui('pick', 'Satchel:a')
        self.assertEqual(self.leading(), 'Satchel:a')
        saved = self.s.logout()
        self.setUp(saved=saved)
        self.need('a', 'now', spot(45, 60))
        self.need('z', 'now', minutes=-1)
        self.assertEqual(self.armed(), 'Satchel:a')                          # the pick came back
        saved = self.s.logout()
        self.s = self.make(saved=saved)
        self.s.run('fake.epoch = fake.epoch + 3600')                         # an hour later: forgotten
        self.s.module(WORLD)
        self.s.login()
        self.need('a', 'now', spot(45, 60))
        self.need('z', 'now', minutes=-1)
        self.assertEqual(self.armed(), 'Satchel:z')


class PinTests(Case):
    def put_pin(self, x, y):
        self.s.run(f'fake.pin = {{map = {ELWYNN}, x = {x}, y = {y}}}')
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.s.frame(3)

    def test_his_own_map_pin_leads_until_he_is_there(self):                  # UI-25
        self.need('a', 'now', spot(45, 60))
        self.put_pin(0.50, 0.50)
        self.assertEqual(self.leading(), 'Director:pin')
        self.assertEqual(self.armed(), 'Satchel:a')                          # the To do is unchanged
        self.stand(0.5002, 0.5002)                                           # within 25 yd
        self.assertEqual(self.leading(), 'Satchel:a')

    def test_his_pin_ends_with_a_pick_stop_or_half_an_hour(self):            # UI-25
        self.need('a', 'now', spot(45, 60))
        self.put_pin(0.50, 0.50)
        self.ui('pick', 'Satchel:a')
        self.assertEqual(self.leading(), 'Satchel:a')
        self.put_pin(0.55, 0.50)
        self.assertEqual(self.leading(), 'Director:pin')
        self.s.run('fake.epoch = fake.epoch + 1801')
        self.assertEqual(self.leading(), 'Satchel:a')
        self.put_pin(0.56, 0.50)
        self.ui('stop')
        self.assertIsNone(self.leading())

    def test_a_pin_given_back_keeps_its_own_time_and_never_leads_again_once_done(self):   # UI-25, ROUTE-03a
        self.need('a', 'now', spot(45, 60))
        self.put_pin(0.50, 0.50)
        self.ui('pick', 'Satchel:a')                                         # done with it
        self.put_pin(0.50, 0.50)                                             # the same pin back in the game
        self.assertEqual(self.leading(), 'Satchel:a')
        self.put_pin(0.60, 0.40)
        self.assertEqual(self.leading(), 'Director:pin')
        self.s.run('fake.epoch = fake.epoch + 1000')
        self.s.run('fake.pin = nil')
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.s.frame(3)
        self.s.run('fake.epoch = fake.epoch + 1000')                         # 2000 s after it was made
        self.put_pin(0.60, 0.40)
        self.assertEqual(self.leading(), 'Satchel:a')

    def test_our_own_pin_is_not_his(self):
        self.need('a', 'now', spot(45, 60))
        self.s.frame(3)                                                      # Trips pins the row's spot by itself
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.s.frame(3)
        self.assertEqual(self.leading(), 'Satchel:a')

    def test_an_old_pin_of_ours_back_in_the_game_is_not_his(self):                 # ROUTE-03c (11-30)
        # Lenna led toward Stranglethorn by "Your map pin": an old plan's travel leg pin, back in the game later
        self.need('a', 'now', spot(45, 60))
        self.s.frame(3)                                                      # Trips pins a's spot
        self.s.run("NS.needs.drop('Satchel', 'a')")
        self.need('b', 'now', spot(55, 40))
        self.s.frame(3)                                                      # ours moves on to b
        self.put_pin(0.45, 0.60)                                             # a's old pin comes back (given back, SPF)
        self.assertNotEqual(self.leading(), 'Director:pin')
        self.assertEqual(self.leading(), 'Satchel:b')

    def test_our_pin_moved_from_a_continents_spot_onto_its_zone_is_ours(self):    # ROUTE-03e (12-03)
        # "confused, what am i doing here hud and waypoint are 2 different things?": the Deeprun Tram leg's pin
        self.s.run("fake.mapInfo = fake.mapInfo or {}; fake.mapInfo[1415] = {mapType = 2}; "
                   "C_Map.GetMapInfoAtPosition = function(map, x, y) if map == 1415 then return {mapID = %d} end end; "
                   "local w = C_Map.GetWorldPosFromMapPos; "
                   "C_Map.GetWorldPosFromMapPos = function(map, v) if map == 1415 then return 0, CreateVector2D(-8700, 600) end "
                   "return w(map, v) end; "
                   "local g = C_Map.GetMapPosFromWorldPos; "
                   "C_Map.GetMapPosFromWorldPos = function(cont, v, map) if v.x == -8700 then return cont, CreateVector2D(0.45, 0.62) end "
                   "return g(cont, v, map) end" % ELWYNN)
        self.need('tram', 'now', "{map = 1415, x = 49.23, y = 52.44, name = 'Deeprun Tram'}")
        self.s.frame(3)                                                      # Trips pins it, on Elwynn's map
        pin = self.s.pyev('fake.pin')
        self.assertEqual((pin['map'], round(pin['x'], 2)), (ELWYNN, 0.45))
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.s.frame(3)
        self.assertEqual(self.leading(), 'Satchel:tram')                     # never "Your map pin"
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'pin')"))
        self.s.run("NS.needs.drop('Satchel', 'tram')")
        self.s.frame(3)
        self.s.run('fake.epoch = fake.epoch + 20')                           # past the settling after a reload
        self.s.frame(3)
        self.assertIsNone(self.s.pyev('fake.pin'))                           # ours comes off with its trip
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.s.frame(3)
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'pin')"))

    def test_a_dungeon_picked_from_the_companion_leads_to_its_entrance(self):  # UI-55b
        self.need('a', 'now', spot(45, 60))
        self.s.run("NS.test.ui:announce('dungeon', {name = 'The Deadmines', place = " + spot(42, 70, 'The Deadmines entrance') + "})")
        self.s.frame(2)
        self.assertEqual(self.leading(), 'Director:pin')
        self.assertEqual(self.s.pyev("NS.ask('Director', 'pin')")['kind'], 'dungeon')
        self.s.run("NS.test.ui:announce('dungeon', false)")                 # Stop going to X
        self.s.frame(2)
        self.assertEqual(self.leading(), 'Satchel:a')

    def test_a_greyed_pick_ends_on_arriving(self):                           # UI-25b
        self.need('a', 'now', spot(45, 60))
        self.need('far', 'now', spot(50, 50, 'Far'), wait="'A long trip'")
        self.ui('pick', 'Satchel:far')
        self.assertEqual(self.leading(), 'Satchel:far')
        self.assertEqual(self.armed(), 'Satchel:a')                          # never the button's (UI-08)
        self.stand(0.5002, 0.5002)
        self.assertEqual(self.leading(), 'Satchel:a')

    def test_a_greyed_pick_with_no_place_takes_no_aim(self):                 # UI-25c
        self.need('a', 'now', spot(45, 60))
        self.need('nowhere', 'now', wait="'where: unknown'")
        self.ui('pick', 'Satchel:nowhere')
        self.assertEqual(self.leading(), 'Satchel:a')
        self.assertTrue(any('where: unknown' in c for c in self.s.pyev('fake.chat')))


class SteadyTests(Case):
    def test_a_new_place_leads_only_after_a_second(self):                    # UI-42a
        self.need('a', 'now', spot(45, 60), minutes=2)
        self.assertEqual(self.leading(), 'Satchel:a')
        self.need('b', 'now', spot(41, 60), minutes=1)                       # far nearer, so UI-42b lets it lead
        self.assertEqual(self.armed(), 'Satchel:b')                          # the button at once
        self.assertEqual(self.leading(), 'Satchel:a')                        # the way a second later
        self.s.advance(1.2)
        self.assertEqual(self.leading(), 'Satchel:b')

    def test_his_pick_moves_the_way_at_once(self):                           # UI-42a
        self.need('a', 'now', spot(45, 60), minutes=1)
        self.need('b', 'now', spot(48, 60), minutes=2)
        self.ui('pick', 'Satchel:b')
        self.assertEqual(self.leading(), 'Satchel:b')

    def test_the_way_stays_at_a_stop_just_done_while_the_needs_catch_up(self):   # UI-42d
        self.need('a', 'now', spot(40, 60), minutes=1)
        self.need('b', 'now', spot(48, 60), minutes=2)
        self.assertEqual(self.leading(), 'Satchel:a')
        self.s.run("NS.test.bags:drop('a')")                                 # done where he stands
        self.s.frame(2)
        self.assertEqual(self.leading(), 'Satchel:a')
        self.s.advance(1.3)                                                  # nothing new: caught up
        self.assertEqual(self.leading(), 'Satchel:b')

    def test_a_craft_holds_the_way_at_its_station(self):                     # UI-42e
        self.s.run('NS.test.town = true')                                    # in a town (out of it UI-42b holds it)
        self.s.run("NS.needs.raise('Professions', 'make', {words = 'Make 5 Linen Bandage', urgency = 'now', minutes = 2, "
                   f"place = {spot(40, 60, 'Station')}}})")
        self.s.frame(2)
        self.assertEqual(self.leading(), 'Professions:make')
        self.need('bank', 'now', spot(48, 60), minutes=1)
        self.s.advance(2)
        self.assertEqual(self.leading(), 'Professions:make')
        self.s.advance(7)
        self.assertEqual(self.leading(), 'Satchel:bank')

    def test_out_of_town_a_stop_only_a_little_nearer_never_takes_over(self):  # UI-42b
        self.need('a', 'now', spot(44, 60), minutes=1)
        self.need('b', 'now', spot(44.5, 60), minutes=2)
        self.assertEqual(self.leading(), 'Satchel:a')
        self.need('a', 'now', spot(44, 60), minutes=3)                       # b is first now, a yard or two nearer
        self.s.advance(1.5)
        self.assertEqual(self.leading(), 'Satchel:a')
        self.need('c', 'now', spot(40.5, 60), minutes=1)                     # far nearer: it takes over
        self.s.advance(1.5)
        self.assertEqual(self.leading(), 'Satchel:c')


class HouseTests(Case):
    def test_at_the_house_only_the_houses_rows_take_the_to_do(self):        # UI-28
        self.need('repair', 'now', minutes=-1)
        self.assertEqual(self.armed(), 'Satchel:repair')
        self.s.run("NS.test.stub('Auction', 'houseOpen', function() return true end)")
        self.s.fire('AUCTION_HOUSE_SHOW')
        self.s.frame(2)
        self.s.run("NS.needs.raise('Selling', 'post', {words = 'Post 6 Linen Cloth', urgency = 'now', minutes = 1})")
        self.s.frame(2)
        self.assertEqual(self.armed(), 'Selling:post')                       # the cheaper repair waits
        self.s.run("NS.needs.drop('Selling', 'post')")
        self.s.frame(2)
        self.assertIsNone(self.armed())                                      # the rest waits for the house to close
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'houseBusy')"))   # nothing more at the house
        # UI-28b (12-06, "Buy Gooey Spider Cake: too dear, next visit" greyed on the To do): a row waiting for the next
        # visit is no work of the house's
        self.s.run("NS.needs.raise('House checks', 'gooey', {words = 'Buy Gooey Spider Cake: too dear, next visit', "
                   "urgency = 'now', wait = 'too dear: next visit', minutes = 1})")
        self.s.frame(2)
        self.assertIsNone(self.armed())
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'houseBusy')"))
        # UI-28a, 28b: the house busy, nothing to press: the To do names what it does, working, and arms nothing
        self.s.run("NS.needs.raise('Selling', 'post', {words = 'Waiting for the house: Linen Cloth (2 s)', urgency = 'now', "
                   "wait = 'the house is answering the post', minutes = 1, "
                   "working = {words = 'Waiting for the house: Linen Cloth (2 s)'}})")
        self.s.frame(2)
        self.assertIsNone(self.armed())
        busy = self.s.pyev("NS.ask('Director', 'houseBusy')")
        self.assertEqual((busy['words'], busy['working']), ('Waiting for the house: Linen Cloth (2 s)', True))
        self.s.run("NS.needs.drop('Selling', 'post'); NS.needs.drop('House checks', 'gooey')")
        self.s.frame(2)
        self.s.run("NS.test.stub('Auction', 'houseOpen', function() return false end)")
        self.s.fire('AUCTION_HOUSE_CLOSED')
        self.s.frame(2)
        self.assertEqual(self.armed(), 'Satchel:repair')


class PlanMenuTests(Case):
    STEPS = '''NS.test.steps = {{key = 'step1', words = 'Pick up Kobold Camp Cleanup'},
        {key = 'step2', words = 'Kill Kobold Vermin 0/8 · Kobold Camp Cleanup'},
        {key = 'step3', words = 'Kill Defias 0/6 · The Fargodeep Mine'},
        {key = 'step4', words = 'Turn in Kobold Camp Cleanup'}}
    NS.test.quests = {step1 = {quest = 7, kind = 'pick', npc = 197, title = 'Kobold Camp Cleanup', who = 'Marshal McBride'},
        step2 = {quest = 7, kind = 'obj', title = 'Kobold Camp Cleanup'}, step3 = {quest = 62, kind = 'obj', title = 'The Fargodeep Mine'},
        step4 = {quest = 7, kind = 'turn', npc = 197, title = 'Kobold Camp Cleanup'}}'''

    def setUp(self, saved=None):
        super().setUp(saved)
        self.s.run(self.STEPS)
        self.mode()
        self.s.run("NS.bus.publish('Questing.steps')")
        self.s.frame(2)

    def menu(self, key):
        row = next(r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Questing:' + key)
        self.s.run(f"NS.test.row = (function() for _, r in ipairs((NS.ask('Director', 'list'))) do if r.id == 'Questing:{key}' then return r end end end)()")
        got = self.s.pyev("NS.ask('Director', 'rowMenu', NS.test.row)") or {}
        return row, [i['words'] for i in got.get('items', [])]

    def pick(self, key, choice):
        self.ui('rowMenuPick', 'Director', 'Questing', key, choice)

    def test_each_step_kind_has_its_choices(self):
        self.assertEqual(self.menu('step1')[1], ['Later', 'Too hard for now...', 'Drop'])       # JOURNEY-30
        self.assertEqual(self.menu('step2')[1], ['In the background', 'Later', 'Too hard for now...', 'Drop'])
        self.assertEqual(self.menu('step4')[1], ['Later'])

    def test_a_giver_of_many_quests_drops_them_all_at_once(self):                     # JOURNEY-15a (12-02)
        # "they are never there and i keep dropping them but they keep coming back" (Field Captain Palandar's eighteen)
        self.s.run("local qd = NS.moduleNamed and NS.moduleNamed('Quest data') or nil; "
                   "if not qd then for m in NS.each() do if m.name == 'Quest data' then qd = m end end end; "
                   "if not qd then qd = NS.module('Quest data', {job = 'test'}) end; "
                   "qd:answer('npc', function(id) if id == 197 then return {name = 'Marshal McBride', starts = {7, 15, 33}} end end)")
        self.assertIn('Drop all 3 quests of Marshal McBride', self.menu('step1')[1])
        self.pick('step1', 'dropGiver')
        dropped = (self.s.pyev("NS.ask('Director', 'planEdits')")['dropped'] or {}).keys()
        self.assertTrue({7, 15, 33} <= set(dropped))
        self.assertEqual(self.words(), ['Kill Defias 0/6 · The Fargodeep Mine'])

    def test_in_the_background_greys_it_and_the_plan_moves_on(self):
        self.ui('pick', 'Questing:step2')
        self.pick('step2', 'bg')
        row = self.menu('step2')[0]
        self.assertIn('In the background', row['wait'])
        self.assertEqual(self.menu('step2')[1][0], 'Back in the plan')
        self.pick('step2', 'fore')
        self.assertNotIn('wait', self.menu('step2')[0])

    def test_later_moves_the_step_and_its_quests_next_steps_to_the_end(self):
        self.pick('step1', 'later')
        self.assertEqual(self.words(), ['Kill Defias 0/6 · The Fargodeep Mine', 'Pick up Kobold Camp Cleanup',
                                        'Kill Kobold Vermin 0/8 · Kobold Camp Cleanup', 'Turn in Kobold Camp Cleanup'])

    def test_later_takes_the_chains_next_quest_with_it(self):                  # JOURNEY-15b (12-16)
        # Brightwell in Darkshire: Later on Look to the Stars' Bronze Tube, and the To do led "Pick up [25] Look to the
        # Stars", the chain's next part, given only once the first is turned in
        self.s.run('''NS.test.steps = {{key = 'c1', words = 'Kill Kobold Vermin 0/8 · Kobold Camp Cleanup'},
            {key = 'c2', words = 'Turn in Kobold Camp Cleanup'}, {key = 'c3', words = 'Pick up Report to Goldshire'},
            {key = 'c4', words = 'Turn in Report to Goldshire'}, {key = 'c5', words = 'Kill Defias 0/6 · The Fargodeep Mine'}}
        NS.test.quests = {c1 = {quest = 7, kind = 'obj', title = 'Kobold Camp Cleanup'},
            c2 = {quest = 7, kind = 'turn', npc = 197, title = 'Kobold Camp Cleanup'},
            c3 = {quest = 54, kind = 'pick', npc = 197, title = 'Report to Goldshire'},
            c4 = {quest = 54, kind = 'turn', npc = 240, title = 'Report to Goldshire'},
            c5 = {quest = 62, kind = 'obj', title = 'The Fargodeep Mine'}}
        local qd; for m in NS.each() do if m.name == 'Quest data' then qd = m end end
        if not qd then qd = NS.module('Quest data', {job = 'test'}) end
        local old = qd.answers.quest
        qd.answers.quest = function(id, ...)
            if id == 54 then return {n = 'Report to Goldshire', p1 = {7}} end
            if old then return old(id, ...) end
        end
        NS.test.doneQ = {}
        for m in NS.each() do if m.name == 'Quests' then
            local was = m.answers.done
            m.answers.done = function(id, ...) if NS.test.doneQ[id] then return true end if was then return was(id, ...) end return false end
        end end''')
        self.s.run("NS.bus.publish('Questing.steps')")
        self.s.frame(2)
        self.pick('c1', 'later')
        self.assertEqual(self.words(), ['Kill Defias 0/6 · The Fargodeep Mine', 'Kill Kobold Vermin 0/8 · Kobold Camp Cleanup',
                                        'Turn in Kobold Camp Cleanup', 'Pick up Report to Goldshire',
                                        'Turn in Report to Goldshire'])
        self.s.run("NS.test.doneQ[7] = true; NS.bus.publish('Questing.steps')")        # turned in: its next is open
        self.s.frame(2)
        self.assertEqual(self.words()[:2], ['Pick up Report to Goldshire', 'Turn in Report to Goldshire'])

    def test_drop_crosses_the_quest_off_and_is_kept_for_the_next_plans(self):
        self.pick('step1', 'drop')
        self.assertEqual(self.words(), ['Kill Defias 0/6 · The Fargodeep Mine'])
        self.assertIn(7, (self.s.pyev("NS.ask('Director', 'planEdits')")['dropped'] or {}).keys())
        self.s.run('NS.test.stamp = 2')                                      # a new journey: the drop stays
        self.s.run("NS.bus.publish('Questing.steps')")
        self.s.frame(2)
        self.assertEqual(self.words(), ['Kill Defias 0/6 · The Fargodeep Mine'])


    def test_too_hard_comes_back_at_its_level_and_asks_a_new_plan(self):        # JOURNEY-30 (11-30 later)
        lvl = self.s.ev("(NS.ask('Characters', 'me') or {}).level") or 1
        self.pick('step1', 'hard:%d' % (lvl + 1))
        rows = {r['id']: r for r in self.s.pyev("(NS.ask('Director', 'list'))")}
        for k in ('step1', 'step2', 'step4'):                                  # every step of the quest, in place
            self.assertEqual(rows['Questing:' + k]['wait'], 'Too hard for now: back in your plan at level %d' % (lvl + 1))
        self.assertNotIn('wait', rows['Questing:step3'])
        self.s.run("NS.test.stub('Characters', 'me', function() return {level = %d} end)" % (lvl + 1))
        self.s.run("NS.bus.publish('Questing.steps')")
        self.s.frame(2)
        rows = {r['id']: r for r in self.s.pyev("(NS.ask('Director', 'list'))")}
        self.assertNotIn('wait', rows['Questing:step1'])                       # its level came: back in the plan
        self.assertEqual(list((self.s.pyev("NS.ask('Director', 'hardBack')") or {}).values()), [lvl + 1])   # a new plan asked
        self.assertTrue(any('back in your plan' in c for c in self.s.pyev('fake.chat')))


class BuffAndAlertTests(Case):
    def test_a_missing_buff_is_a_button_of_its_own(self):                     # UI-43
        self.s.run("NS.needs.raise('Experience food', 'eat', {words = 'Eat Smoked Bear Meat', quick = true, urgency = 'now', "
                   "act = {type = 'item', item = '0 4'}, why = 'Well Fed has worn off'})")
        self.s.frame(2)
        self.assertNotIn('Eat Smoked Bear Meat', self.words())
        self.assertNotEqual((self.s.pyev("NS.game.armed('Quick')") or {}).get('id'), 'Experience food:eat')
        self.assertEqual(self.s.pyev("NS.game.armed('Buff 1')")['item'], '0 4')
        self.assertEqual(self.s.pyev("NS.ask('Director', 'buffs')")[0]['buff'], 'Well Fed')
        before = len(self.s.pyev('fake.secureRuns') or [])
        self.s.run("fake.press('ForeverSquireBuff1Button')")
        self.assertEqual(len(self.s.pyev('fake.secureRuns') or []), before + 1)     # his click uses the item

    def test_the_ammo_row_and_the_poison_row_carry_their_alerts(self):       # FIGHT-18a, FIELD-05
        self.s.run("NS.needs.raise('Hunter', 'ammoLow', {words = 'Ammo: 1 stack left', urgency = 'now'})")
        self.s.run("NS.needs.raise('Rogue', 'poison', {words = 'Poison your main hand', urgency = 'now', quick = true})")
        self.s.frame(2)
        rows = self.s.pyev("(NS.ask('Director', 'list'))")
        quick = self.s.pyev("(select(3, NS.ask('Director', 'list')))")
        self.assertEqual(next(r for r in rows if r['id'] == 'Hunter:ammoLow')['alert'], 'red')
        self.assertEqual(quick['alert'], 'pulse')


class FlightTests(Case):
    def test_on_a_flight_the_stops_keep_their_order(self):                    # UI-45, CITY-08a
        self.need('a', 'now', minutes=1)
        self.need('b', 'now', minutes=2)
        self.assertEqual(self.words(), ['a', 'b'])
        self.s.run("NS.test.stub('Travel', 'flying', function() return true end)")
        self.need('a', 'now', minutes=3)
        self.assertEqual(self.words(), ['a', 'b'])
        self.s.run("NS.test.stub('Travel', 'flying', function() return false end)")
        self.need('a', 'now', minutes=4)
        self.assertEqual(self.words(), ['b', 'a'])


if __name__ == '__main__':
    unittest.main()
