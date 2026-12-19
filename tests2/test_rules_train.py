"""Training rules (RULES.md TRAIN-01..13; MONEY-19..21 for the gold it waits on): class spells due on
time, a greyed save row when short, the class record kept apart from weapon masters and pet trainers,
a hunter's pet skills and riding at 40 and 60."""
import unittest

from base import CoreCase, ADDON

MINE = ('Rules/Mail.lua', 'Rules/Train.lua', 'Rules/Crate.lua')
LOAD = '\n'.join('assert(loadfile("%s"))("ArthasForever2", NS)' % (ADDON / f).as_posix() for f in MINE)

HELP = """
T.dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
T.rows = function(extra)
    local o = {here = {wx = 0, wy = 0, map = 1429, zone = 'Elwynn Forest'}, dist = T.dist, town = 'Goldshire'}
    for k, v in pairs(extra or {}) do o[k] = v end
    T.e = NS.Errands.build(T.p, T.view, o)
    local out = {}
    for _, r in ipairs(T.e.rows) do
        out[#out + 1] = (r.n and (r.n .. '. ') or '') .. r.title .. (r.grey and (' [' .. r.grey .. ']') or '')
    end
    return table.concat(out, ' | ')
end
T.rem = function(rule) for _, r in ipairs(T.p.reminders) do if r.rule == rule then return r end end end
T.rems = function()
    local o = {}
    for _, r in ipairs(T.p.reminders) do o[#o + 1] = r.rule .. ': ' .. r.text end
    return table.concat(o, ' | ')
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, ' | ')
end
-- A character of a class, level and purse (Alliance, human).
T.who = function(class, level, money, extra)
    T.char('A', money)
    local id = {name = 'A', class = class, level = level, money = money, faction = 'Alliance', race = 'Human'}
    for k, v in pairs(extra or {}) do id[k] = v end
    T.s:set('identity', 'A-R', id)
end
T.s:addRef('guide.zones', {[1] = {'Elwynn Forest', 1429}, [4] = {'Duskwood', 1431}, [22] = {'Darkshore', 1439}})
T.s:addRef('guide.npcs', {[198] = {'Khelden Bremen', 'A', 1, 49.7, 39.4}, [328] = {'Zaldimar Wefhellt', 'A', 4, 26.5, 44.4},
    [9001] = {'Goldshire Mage', 'A', 1, 42.0, 66.0}, [9002] = {'Horde Mage', 'H', 1, 42.0, 65.0},
    [543] = {'Nalesette Wildbringer', 'A', 22, 62.2, 24.4}})
T.s:addRef('guide.trainers', {[198] = {'class:MAGE'}, [328] = {'class:MAGE'}, [9001] = {'class:MAGE'},
    [9002] = {'class:MAGE'}, [543] = {'pet', 3}, [3352] = {'class:HUNTER'}})
T.s:addRef('guide.lessons', {[3] = {{'Great Stamina', 10, 0, 10, 0}, {'Natural Armor', 10, 0, 10, 0},
    {'Great Stamina', 120, 0, 12, 0}, {'Great Stamina', 400, 0, 18, 0}}})
-- The mage trainer's list, read at level 10: the next levels' spells.
T.read10 = {npc = 198, name = 'Khelden Bremen', level = 10, services = {
    {name = 'Fireball', category = 'unavailable', cost = 600, level = 12},
    {name = 'Frost Armor', category = 'unavailable', cost = 900, level = 14}}}
"""


class Case(CoreCase):
    # The training rules' own tests leave out the savings held 2 levels ahead (MONEY-09): SavingsTests has them.
    savings = False

    def setUp(self):
        super().setUp()
        self.run_lua(LOAD + HELP)
        if not self.savings:
            self.run_lua("NS.Rules.byId['MONEY-09'].wants = nil")

    def plan(self, setup, current='A-R'):
        self.run_lua(setup + f"\nT.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


class ClassTrainingTests(Case):
    def test_a_trainer_never_read_owes_nothing(self):
        self.plan("T.who('MAGE', 12, 5000)")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_spells_reached_since_the_visit(self):
        self.plan("T.who('MAGE', 12, 5000); T.s:set('training', 'A-R', T.read10)")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')
        r = "T.rem('TRAIN-01')"
        self.assertEqual(self.ev(r + '.kind'), 'train')
        self.assertEqual(self.ev(r + '.tier'), 'training')
        self.assertEqual(self.ev(r + '.cost'), 600)
        self.assertIsNone(self.ev(r + '.waiting'))
        self.assertIn('Fireball', self.ev(r + '.why'))

    def test_short_of_gold_a_greyed_save_row(self):
        self.plan("""T.who('MAGE', 12, 500); T.s:set('training', 'A-R', T.read10)
            T.s:set('trainer', 198, {name = 'Khelden Bremen', place = {wx = 80, wy = 0, map = 1429}})""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Save for your level 12 spells')
        self.assertTrue(self.ev("T.rem('TRAIN-01').waiting"))
        self.assertIn('6s', self.ev("T.rem('TRAIN-01').why"))
        # TRAIN-02, TRAIN-03 (11-26): no row: the companion's spell book says what is missing (UI-60)
        self.assertEqual(self.ev('T.rows()'), '')

    def test_the_floor_of_twenty_copper_a_level_is_kept(self):
        self.plan("T.who('MAGE', 12, 800); T.s:set('training', 'A-R', T.read10)")      # 800 - 240 < 600
        self.assertTrue(self.ev("T.rem('TRAIN-01').waiting"))
        self.run_lua("T.who('MAGE', 12, 840); T.plan('A-R')")                         # 840 - 240 = 600
        self.assertIsNone(self.ev("T.rem('TRAIN-01').waiting"))

    def test_gold_in_the_mailbox_counts(self):
        self.plan("""T.who('MAGE', 12, 100); T.s:set('training', 'A-R', T.read10)
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', money = 1000, cod = 0, items = {}}}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true})""")
        self.assertEqual(self.ev('T.rems()'), 'MONEY-21: Collect your mail | TRAIN-01: Train level 12 spells')
        # MAIL-23a: out of a city the gold still counts for the spells, only the mailbox is no stop
        self.plan("""T.who('MAGE', 12, 100); T.s:set('training', 'A-R', T.read10)
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', money = 1000, cod = 0, items = {}}}})
            T.s:set('where', 'A-R', {zone = 'Redridge Mountains', town = 'Lakeshire'})""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')

    def test_a_visit_clears_its_level_a_quest_spell_left_is_its_choice(self):
        self.plan("""NS.Train.watch(T.s); T.who('PALADIN', 12, 5000)
            T.s:set('training', 'A-R', {npc = 928, name = 'Lord Grayson', level = 12, services = {
                {name = 'Redemption', category = 'available', cost = 300, level = 12}}})""")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_what_the_visit_could_not_pay_for_stays_owed(self):
        self.plan("""NS.Train.watch(T.s); T.who('PALADIN', 12, 100)
            T.s:set('training', 'A-R', {npc = 928, name = 'Lord Grayson', level = 12, services = {
                {name = 'Blessing of Might', category = 'available', cost = 600, level = 12}}})
            T.who('PALADIN', 12, 5000)""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')

    def test_a_weapon_master_read_after_leaves_the_class_record_alone(self):
        self.plan("""NS.Train.watch(T.s); T.who('MAGE', 12, 5000)
            T.s:set('training', 'A-R', T.read10)
            T.s:set('training', 'A-R', {npc = 11867, name = 'Woo Ping', level = 12, services = {
                {name = 'Staves', category = 'available', cost = 1000, level = 0}}})""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')
        self.assertEqual(self.ev("T.s:get('trainRecord', 'A-R').class.npc"), 198)

    def test_a_weapon_masters_list_at_level_20_is_never_the_class_record(self):
        # TRAIN-06a (11-24: "I'm level 22 and nothing to train, it says train level 20 spells?" - Polearms at Woo Ping)
        self.plan("""NS.QuestieData = {npcs = {[11867] = {'Woo Ping', 'Weapon Master', 'A', 1453, 57.2, 57.5, 2},
                [5505] = {'Theridran', 'Druid Trainer', 'A', 1453, 21.6, 51.4, 2}}}
            NS.Train.watch(T.s); T.who('DRUID', 22, 50000)
            T.s:set('training', 'A-R', {npc = 5505, name = 'Theridran', level = 22, services = {
                {name = 'Rejuvenation', category = 'unavailable', cost = 2000, level = 24}}})
            T.s:set('training', 'A-R', {npc = 11867, name = 'Woo Ping', level = 22, services = {
                {name = 'Polearms', category = 'available', cost = 10000, level = 20}}})""")
        self.assertEqual(self.ev("T.s:get('trainRecord', 'A-R').class.npc"), 5505)       # Theridran's stays
        self.assertNotIn('Train level 20 spells', self.ev('T.rems()'))

    def test_a_class_record_taken_from_a_weapon_master_is_dropped(self):
        self.plan("""NS.QuestieData = {npcs = {[11867] = {'Woo Ping', 'Weapon Master', 'A', 1453, 57.2, 57.5, 2}}}
            T.who('DRUID', 22, 50000)
            T.s:set('trainRecord', 'A-R', {class = {npc = 11867, name = 'Woo Ping', level = 22, services = {
                {name = 'Polearms', category = 'available', cost = 10000, level = 20}}}})
            T.s:set('training', 'A-R', {npc = 11867, name = 'Woo Ping', level = 22, services = {
                {name = 'Polearms', category = 'available', cost = 10000, level = 20}}})
            NS.Train.watch(T.s)""")
        self.assertIsNone(self.ev("T.s:get('trainRecord', 'A-R').class"))
        self.assertNotIn('Train level 20 spells', self.ev('T.rems()'))

    def test_a_pet_trainer_is_never_a_mages_class_trainer(self):
        self.plan("""NS.Train.watch(T.s); T.who('MAGE', 12, 5000)
            T.s:set('training', 'A-R', {npc = 543, name = 'Nalesette Wildbringer', level = 12, services = {
                {name = 'Great Stamina', category = 'available', cost = 120, level = 12}}})""")
        self.assertEqual(self.ev('T.rems()'), '')
        self.assertIsNone(self.ev("T.s:get('trainRecord', 'A-R')"))

    def test_past_the_record_two_levels_are_guessed(self):
        self.plan("""T.who('MAGE', 16, 50000)
            T.s:set('training', 'A-R', {npc = 198, level = 10, services = {
                {name = 'Fireball', category = 'unavailable', cost = 600, level = 12}}})""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 14 spells')
        self.assertEqual(self.ev("T.rem('TRAIN-01').cost"), 600 + 700)                  # TRAIN-10a: never 13
        self.assertIn('guessed', self.ev("T.rem('TRAIN-01').why"))

    def test_past_the_record_forevers_data_not_a_guess(self):
        # TRAIN-10, TRAIN-17 (11-27: "5. yes"): his class's lessons past the record from the data, by spell id
        data = ("""NS.TrainingData = {MAGE = {[100] = {14, 900}, [101] = {16, 1000, false, {100}}, [102] = {16, 1200},
                [103] = {16, 5000, false, false, 999}, [104] = {16, 700, false, {555}}, [105] = {18, 3000},
                [106] = {16, 2000, 'A'}}}""")
        lessons = "{[100] = 'Frost Armor', [101] = 'Frostbolt', [102] = 'Blink', [103] = 'Ice Barrier', [104] = 'Odd', [105] = 'Later'}"
        self.plan(data + f"""; T.who('MAGE', 16, 50000); T.s:set('training', 'A-R', T.read10)
            T.s:set('spells', 'A-R', {{known = {{}}, lessons = {lessons}}})""")
        r = "T.rem('TRAIN-01')"
        self.assertEqual(self.ev(r + '.text'), 'Train level 16 spells')
        # the record's Fireball (12) and Frost Armor (14); past it Frostbolt (its rank before learned with it) and Blink;
        # never a talent's own (Ice Barrier), one needing a spell he lacks (Odd), a later level's or a portal trainer's
        self.assertEqual(self.ev(r + '.cost'), 600 + 900 + 1000 + 1200)
        why = self.ev(r + '.why')
        self.assertIn('Blink', why)
        self.assertIn('Frostbolt', why)
        self.assertNotIn('guessed', why)
        # Blink already in his spell book (left out of what the read found missing)
        self.plan("""T.s:set('spells', 'A-R', {known = {}, lessons = {[100] = 'Frost Armor', [101] = 'Frostbolt'}})""")
        self.assertEqual(self.ev(r + '.cost'), 600 + 900 + 1000)
        # a need he knows lets its lesson through
        self.plan("""T.s:set('spells', 'A-R', {known = {}, lessons = {[104] = 'Odd'}, lessonsHave = {[555] = true}})""")
        self.assertEqual(self.ev(r + '.cost'), 600 + 900 + 700)

    def test_no_level_the_trainer_never_teaches_at_is_guessed(self):
        # TRAIN-10a (11-19: "um? there is no training at 19?"): read at 18, every spell at an even level
        read18 = ("T.s:set('training', 'A-R', {npc = 198, name = 'Khelden Bremen', level = 18, services = {"
                  "{name = 'Flame Shock', category = 'available', cost = 1200, level = 18}, "
                  "{name = 'Earth Shock', category = 'available', cost = 900, level = 14}}})")
        self.plan("NS.Train.watch(T.s); T.who('MAGE', 18, 50000); " + read18 + "; T.who('MAGE', 19, 50000)")
        self.assertEqual(self.ev('T.rems()'), '')
        self.plan("T.who('MAGE', 20, 50000)")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 20 spells')
        self.assertEqual(self.ev("T.rem('TRAIN-01').cost"), 1333)

    def test_a_guessed_level_costs_all_the_spells_of_the_last_level(self):
        # TRAIN-10b (11-19: level 20 guessed at one spell's 13s 33c while level 18 had four at 12s)
        self.plan("""NS.Train.watch(T.s); T.who('MAGE', 18, 50000)
            T.s:set('training', 'A-R', {npc = 198, name = 'Khelden Bremen', level = 18, services = {
                {name = 'Flame Shock', category = 'available', cost = 1200, level = 18},
                {name = 'Tremor Totem', category = 'available', cost = 1200, level = 18},
                {name = 'Earth Shock', category = 'available', cost = 900, level = 14}}})
            T.who('MAGE', 20, 50000)""")
        self.assertEqual(self.ev("T.rem('TRAIN-01').cost"), int(2400 * 20 / 18 + 0.5))

    def test_an_empty_list_at_his_class_trainer_says_nothing_is_left(self):
        # TRAIN-10a: Eldrun Stormbreaker's window at 19 showed nothing; the guide does not know the trainer
        self.plan("NS.Train.watch(T.s); T.who('MAGE', 18, 50000); "
                  "T.s:set('training', 'A-R', {npc = 258098, name = 'Eldrun Stormbreaker', level = 18, services = {"
                  "{name = 'Flame Shock', category = 'available', cost = 1200, level = 17}}}); "
                  "T.who('MAGE', 19, 50000)")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 19 spells')         # odd levels: guessed
        self.plan("T.s:set('training', 'A-R', {npc = 258098, name = 'Eldrun Stormbreaker', level = 19, services = {}})")
        self.assertEqual(self.ev("T.s:get('trainRecord', 'A-R').class.level"), 19)
        self.assertEqual(self.ev('T.rems()'), '')
        self.plan("T.who('MAGE', 20, 50000)")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 20 spells')       # priced from the list before
        self.assertEqual(self.ev("T.rem('TRAIN-01').cost"), int(1200 * 20 / 17 + 0.5))

    def test_an_empty_read_keeps_the_list_befores_later_spells(self):
        # TRAIN-10c (11-20, Sparkwright: his mage trainer read empty at 11; level 12 was guessed from level 60's spells)
        self.plan("NS.Train.watch(T.s); T.who('MAGE', 10, 50000); "
                  "T.s:set('training', 'A-R', {npc = 328, name = 'Zaldimar Wefhellt', level = 10, services = {"
                  "{name = 'Frostbolt', category = 'unavailable', cost = 900, level = 12}, "
                  "{name = 'Arcane Explosion', category = 'unavailable', cost = 360000, level = 60}}}); "
                  "T.who('MAGE', 11, 50000); "
                  "T.s:set('training', 'A-R', {npc = 328, name = 'Zaldimar Wefhellt', level = 11, services = {}}); "
                  "T.who('MAGE', 12, 50000)")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')
        self.assertEqual(self.ev("T.rem('TRAIN-01').cost"), 900)                     # the real price, never 7g 20s
        self.assertIn('Frostbolt', self.ev("T.rem('TRAIN-01').why"))

    def test_a_guess_is_never_scaled_down_from_a_higher_level(self):
        # TRAIN-10c: his saved record kept only the list before's level 60 price: a visit, its cost not known
        self.plan("""T.who('MAGE', 12, 9425)
            T.s:set('trainRecord', 'A-R', {class = {npc = 328, name = 'Zaldimar Wefhellt', level = 11, services = {},
                base = {level = 60, cost = 360000, even = true}}})""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')
        r = "T.rem('TRAIN-01')"
        self.assertEqual(self.ev(r + '.cost'), 0)
        self.assertIsNone(self.ev(r + '.waiting'))
        self.assertIn('not known', self.ev(r + '.why'))
        self.assertEqual(self.ev("T.p.reserved['A-R'] or 0"), 0)                     # no gold held for it
        self.plan("T.who('MAGE', 13, 9425)")                                          # odd levels: never
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')
        self.plan("""T.s:set('trainRecord', 'A-R', {class = {npc = 328, name = 'Zaldimar Wefhellt', level = 12, services = {},
                base = {level = 60, cost = 360000, even = true}}})""")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_the_trainer_is_the_nearest_of_its_class_to_the_town(self):
        self.plan("""T.who('MAGE', 12, 5000); T.s:set('training', 'A-R', T.read10)
            T.s:set('where', 'A-R', {zone = 'Elwynn Forest', sub = 'Goldshire', map = 1429, town = 'Goldshire'})
            T.s:set('place', 'mailbox', {{map = 1429, x = 0.42, y = 0.65, zone = 'Elwynn Forest', sub = 'Goldshire'}})""")
        self.assertEqual(self.ev("T.rem('TRAIN-01').place.npcs[1]"), 9001)              # the pick first (QUEST-19)
        self.assertEqual(self.ev("T.rem('TRAIN-01').place.kind"), 'trainer')

    def test_in_town_the_class_trainer_is_a_numbered_stop(self):
        self.plan("""T.who('MAGE', 12, 5000); T.s:set('training', 'A-R', T.read10)
            T.s:set('trainer', 198, {name = 'Khelden Bremen', place = {wx = 80, wy = 0, map = 1429, zone = 'Elwynn Forest'}})""")
        self.assertEqual(self.ev('T.rows()'), '1. Train level 12 spells')
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Khelden Bremen')

    def test_a_snapshot_of_the_plan_replays_the_same(self):
        """The trainer pick reads the guide's whole trainer table: the snapshot must keep it."""
        self.plan("""NS.Train.watch(T.s); T.who('HUNTER', 12, 5000)
            T.s:set('training', 'A-R', {npc = 3352, name = 'Ormak Grimshot', level = 10, services = {
                {name = 'Serpent Sting', category = 'unavailable', cost = 400, level = 12}}})""")
        self.run_lua("""T.snap = NS.Snapshot.capture(T.view, T.p, 't', 'x')
            T.plan2, T.same = NS.Snapshot.replay(NS.U.copy(T.snap))""")
        self.assertTrue(self.ev('T.same'))
        self.assertIsNotNone(self.ev("T.snap.refs['guide.trainers'].data[543]"))
        self.assertEqual(self.ev('#T.plan2.reminders'), 2)

    def test_a_trainer_he_met_who_teaches_his_spells_is_his_class_trainer(self):
        # TRAIN-04a (11-19, Ashgrove, a dwarf shaman: "when i put in find class trainer it didn't know where to find one")
        self.plan("""T.who('SHAMAN', 18, 50000)
            T.s:set('trainRecord', 'A-R', {class = {level = 10, money = 0, services = {
                {name = 'Earth Shock', category = 'unavailable', cost = 700, level = 12},
                {name = 'Flame Shock', category = 'unavailable', cost = 700, level = 12},
                {name = 'Fire Nova', category = 'unavailable', cost = 700, level = 12},
                {name = 'Ghost Wolf', category = 'unavailable', cost = 900, level = 20}}}})
            T.s:set('trainer', 258113, {name = 'Ingrid Dunwald', place = {wx = 400, wy = 0, map = 1426, zone = 'Dun Morogh'},
                services = {{name = 'Earth Shock'}, {name = 'Flame Shock'}, {name = 'Fire Nova'}}})
            T.s:set('trainer', 5000, {name = 'Weapon Master', place = {wx = 10, wy = 0, map = 1455, zone = 'Ironforge'},
                services = {{name = 'Axes'}, {name = 'Maces'}}})
            T.s:set('where', 'A-R', {zone = 'Ironforge', map = 1455, town = 'Ironforge'})""")
        self.assertEqual(self.ev("T.rem('TRAIN-01').place.npc"), 258113)
        self.assertIsNone(self.ev("T.rem('TRAIN-01').anywhere"))             # TRAIN-03 (11-26): no trip from afar
        rows = self.ev("T.rows({here = {wx = 0, wy = 0, map = 1455, zone = 'Ironforge'}, town = 'Ironforge'})")
        self.assertNotIn('Train level', rows)                                 # Ironforge has none of his
        rows = self.ev("T.rows({here = {wx = 390, wy = 0, map = 1426, zone = 'Dun Morogh'}, town = 'Kharanos'})")
        self.assertIn('1. Train level 12 spells', rows)                       # Kharanos has Ingrid Dunwald

    def test_every_trainer_of_his_class_the_quest_data_knows_and_the_nearest_is_the_stop(self):
        # QUEST-19a, QUEST-19 (11-24: a druid at 22 in Stormwind sent to Darnassus, only Mathrengyl Bearwalker ever read,
        # three druid trainers in Stormwind)
        self.plan("""NS.QuestieData = {flags = {TRAINER = 2}, npcs = {
                [4217] = {'Mathrengyl Bearwalker', 'Druid Trainer', 'A', 1457, 35.4, 8.2, 2},
                [5505] = {'Theridran', 'Druid Trainer', 'A', 1453, 21.6, 51.4, 2},
                [5504] = {'Sheldras Moontree', 'Druid Trainer', 'A', 1453, 20.8, 49.7, 2},
                [3033] = {'Turak Runetotem', 'Druid Trainer', 'H', 1456, 76.5, 27.3, 2},
                [9999] = {'Not One', 'Druid Trainer', 'A', 1453, 60.0, 60.0, 0}}}
            T.who('DRUID', 22, 50000)
            T.s:set('trainRecord', 'A-R', {class = {npc = 4217, name = 'Mathrengyl Bearwalker', level = 20, money = 0,
                services = {{name = 'Rejuvenation', category = 'unavailable', cost = 1000, level = 22}}}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City', map = 1453, town = 'Stormwind City'})""")
        ids = self.ev("(function() local o = {} for _, n in ipairs(T.rem('TRAIN-01').place.npcs) do o[#o + 1] = n end "
                      "table.sort(o) return table.concat(o, ',') end)()")
        self.assertEqual(ids, '4217,5504,5505')                        # his side's, with the trainer service
        self.assertNotIn('Mathrengyl', self.ev("T.rem('TRAIN-01').why"))  # the row names the one the trip picks
        self.ev("T.rows({here = {wx = 600, wy = 500, map = 1453, zone = 'Stormwind City'}, town = 'Stormwind City', "
                "capitalMap = 1453, locate = function(p) if p.map == 1453 then return {wx = p.x * 1000, wy = p.y * 1000, "
                "map = 1453, x = p.x, y = p.y} end return p end})")
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.e.rows) do if r.kind == 'train' then return r.placeName end end end)()"),
                         'Theridran')                                   # the nearest; Darnassus has no walk from here

    def test_in_a_town_with_his_trainer_that_one_is_the_stop(self):
        # QUEST-19b, TRAIN-03 (11-26: "2. anywhere with a class trainer"): a trainer in his town beats a quicker trip away
        self.plan("""NS.QuestieData = {flags = {TRAINER = 2}, npcs = {
                [4217] = {'Mathrengyl Bearwalker', 'Druid Trainer', 'A', 1457, 35.4, 8.2, 2},
                [5505] = {'Theridran', 'Druid Trainer', 'A', 1453, 21.6, 51.4, 2}}}
            T.who('DRUID', 22, 50000)
            T.s:set('trainRecord', 'A-R', {class = {npc = 4217, name = 'Mathrengyl Bearwalker', level = 20, money = 0,
                services = {{name = 'Rejuvenation', category = 'unavailable', cost = 1000, level = 22}}}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City', map = 1453, town = 'Stormwind City'})""")
        locate = ("locate = function(p) if p.map == 1453 then return {wx = p.x * 1000, wy = p.y * 1000, map = 1453, "
                  "x = p.x, y = p.y} end return p end")
        train = "(function() for _, r in ipairs(T.e.rows) do if r.kind == 'train' then return r.placeName end end end)()"
        self.ev("T.rows({here = {wx = 600, wy = 500, map = 1453, zone = 'Stormwind City'}, town = 'Stormwind City', "
                "capitalMap = 1453, " + locate + ", trip = function(p) if p.map == 1457 then return 120 end return 600 end})")
        self.assertEqual(self.ev(train), 'Theridran')                         # in Stormwind: Stormwind's
        self.ev("T.rows({here = {wx = 600, wy = 500, map = 1453, zone = 'Stormwind City'}, town = 'Stormwind City', "
                "capitalMap = 1453, " + locate + ", trip = function(p) return nil end})")
        self.assertEqual(self.ev(train), 'Theridran')

    def idlewood(self, ranks):
        # 11-25: his record from Denatharion at 24 kept Remove Curse and Revive "available" (34s 70c then); Kal's full
        # list teaches Revive at 12, 24, 36
        self.plan("""NS.QuestieData = {npcs = {[3602] = {'Kal', 'Druid Trainer', 'A', 1438, 56.2, 61.6, 2}}}
            T.who('DRUID', 24, 50000)
            T.s:set('trainRecord', 'A-R', {class = {npc = 4218, name = 'Denatharion', level = 24, money = 3470,
                services = {{name = 'Remove Curse', category = 'available', cost = 3870, level = 24},
                            {name = 'Revive', category = 'available', cost = 3870, level = 24}}}})
            T.s:set('trainer', 3602, {name = 'Kal', services = {
                {name = 'Revive', category = 'unavailable', cost = 300, level = 12},
                {name = 'Revive', category = 'unavailable', cost = 3870, level = 24},
                {name = 'Revive', category = 'unavailable', cost = 9000, level = 36}}})
            T.s:set('spells', 'A-R', {known = {['Remove Curse'] = true, Revive = true}, ranks = {Revive = %d}})""" % ranks)

    def test_spells_his_book_knows_are_learned_however_he_learned_them(self):
        # TRAIN-07a (11-25: "you missed when i learned those last two spells")
        self.idlewood(2)
        self.assertIsNone(self.ev("T.rem('TRAIN-01')"))

    def test_a_ranked_spell_counts_only_at_the_lessons_rank(self):
        # TRAIN-07a: Revive at 24 is rank 2 (12, 24, 36); the book at rank 1 still owes it
        self.idlewood(1)
        self.assertIn('(Revive)', self.ev("T.rem('TRAIN-01').why"))

    def test_out_in_the_world_nothing_at_all(self):
        # TRAIN-03 (11-26: "if i'm out questing i don't wanna see something go train for spells")
        self.plan("T.who('MAGE', 12, 5000); T.s:set('training', 'A-R', T.read10)")
        self.assertEqual(self.ev('T.rows({town = false})'), '')


PORTALS = """NS.QuestieData = {flags = {TRAINER = 2}, npcs = {
        [2485] = {'Larimaine Purdue', 'Portal Trainer', 'A', 1453, 50.39, 85.99, 2},
        [2489] = {'Milstaff Stormeye', 'Portal Trainer', 'A', 1455, 25.5, 7.07, 258},
        [4165] = {'Elissa Dumas', 'Portal Trainer', 'A', 1457, 40.6, 82.13, 258},
        [2492] = {'Lexington Mortaim', 'Portal Trainer', 'H', 1458, 84.19, 15.58, 258},
        [5498] = {'Elsharin', 'Mage Trainer', 'A', 1453, 48.3, 87.2, 2}}}
    T.s:addRef('guide.trainers', {[2485] = {'class:MAGE'}, [2489] = {'class:MAGE'}, [4165] = {'class:MAGE'}})
    T.s:addRef('guide.npcs', {[2485] = {'Larimaine Purdue', 'A', 1, 50.4, 86}})
    T.s:set('trainer', 2485, {name = 'Larimaine Purdue', services = {}, place = {wx = 900, wy = 0, map = 1453}})
    T.s:set('trainer', 2489, {name = 'Milstaff Stormeye', services = {}, place = {wx = 5000, wy = 0, map = 1455,
        zone = 'Ironforge'}})
    T.milstaff = {npc = 2489, name = 'Milstaff Stormeye', level = 20, services = {
        {name = 'Teleport: Ironforge', category = 'available', cost = 1800, level = 20}}}
    T.s:addRef('guide.zones', {[1] = {'Elwynn Forest', 1429}, [2] = {'Stormwind City', 1453}, [3] = {'Ironforge', 1455},
        [4] = {'Duskwood', 1431}, [5] = {'Darnassus', 1457}, [22] = {'Darkshore', 1439}})
    -- TRAIN-17: Forever's trainer data (WhatsTraining's): the teleports and portals, by spell id
    NS.TrainingData = {MAGE = {[3561] = {20, 2000, 'A'}, [3562] = {20, 2000, 'A'}, [3565] = {30, 8000, 'A'},
        [3567] = {20, 2000, 'H'}, [10059] = {40, 15000, 'A'}, [133] = {1, 10}}}
    T.lessons = function(known)
        local l = {[3561] = {name = 'Teleport: Stormwind'}, [3562] = {name = 'Teleport: Ironforge'},
            [3565] = {name = 'Teleport: Darnassus'}, [3567] = {name = 'Teleport: Orgrimmar'},
            [10059] = {name = 'Portal: Stormwind'}}
        for _, id in ipairs(known or {}) do l[id].known = true end
        return l
    end
"""


class PortalTrainerTests(Case):
    """TRAIN-06b, TRAIN-16 (11-27: "he had to go to ironforge to get the ironforge teleport. so are we aware when mages
    learn these abilities and where and how to get them?"; "2. trip of its own")."""

    def test_a_portal_trainers_list_is_never_the_class_record(self):
        self.plan(PORTALS + """NS.Train.watch(T.s); T.who('MAGE', 20, 50000)
            T.s:set('training', 'A-R', T.read10)
            T.s:set('training', 'A-R', T.milstaff)""")
        self.assertEqual(self.ev("T.s:get('trainRecord', 'A-R').class.npc"), 198)        # Khelden Bremen's stays

    def test_a_class_record_taken_from_a_portal_trainer_is_rebuilt_from_his_class_trainers_read(self):
        # Sparkwright's saved data: his class record was Milstaff Stormeye's, read empty after he learned the teleport
        self.plan(PORTALS + """T.who('MAGE', 22, 50000)
            T.s:set('trainer', 5498, {name = 'Elsharin', services = {
                {name = 'Fire Ward', category = 'available', cost = 2100, level = 20},
                {name = 'Frostbolt', category = 'unavailable', cost = 2400, level = 22}}})
            T.s:set('trainerReads', 'A-R', {{npc = 5498, name = 'Elsharin', level = 20, at = 100},
                {npc = 2489, name = 'Milstaff Stormeye', level = 20, at = 200}})
            T.s:set('trainRecord', 'A-R', {class = {npc = 2489, name = 'Milstaff Stormeye', level = 20, services = {}}})
            T.s:set('training', 'A-R', {npc = 2489, name = 'Milstaff Stormeye', level = 20, services = {}})
            NS.Train.watch(T.s)""")
        self.assertEqual(self.ev("T.s:get('trainRecord', 'A-R').class.npc"), 5498)
        self.assertEqual(self.ev("T.s:get('trainRecord', 'A-R').class.level"), 20)
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 22 spells')          # Frostbolt

    def test_none_read_at_his_class_trainer_the_record_is_dropped(self):
        self.plan(PORTALS + """T.who('MAGE', 20, 50000)
            T.s:set('trainRecord', 'A-R', {class = {npc = 2489, name = 'Milstaff Stormeye', level = 20, services = {}}})
            T.s:set('training', 'A-R', {npc = 2489, name = 'Milstaff Stormeye', level = 20, services = {}})
            NS.Train.watch(T.s)""")
        self.assertIsNone(self.ev("T.s:get('trainRecord', 'A-R').class"))

    def test_the_class_trip_never_goes_to_a_portal_trainer(self):
        self.plan(PORTALS + "T.who('MAGE', 12, 5000); T.s:set('training', 'A-R', T.read10)")
        ids = self.ev("(function() local o = {} for _, n in ipairs(T.rem('TRAIN-01').place.npcs or "
                      "{T.rem('TRAIN-01').place.npc}) do o[#o + 1] = n end table.sort(o) return table.concat(o, ',') end)()")
        for npc in ('2485', '2489', '4165'):
            self.assertNotIn(npc, ids.split(','))

    def test_a_teleport_at_its_level_is_a_trip_of_its_own(self):
        self.plan(PORTALS + """T.who('MAGE', 20, 50000)
            T.s:set('spells', 'A-R', {known = {Fireball = true}, sideLessons = T.lessons({3561})})""")
        rems = self.ev('T.rems()')
        self.assertIn('TRAIN-16: Learn Teleport: Ironforge · Milstaff Stormeye', rems)
        self.assertNotIn('Teleport: Stormwind', rems)                     # known
        self.assertNotIn('Darnassus', rems)                              # level 30 (11-27)
        self.assertNotIn('Orgrimmar', rems)                              # the Horde's
        self.assertNotIn('Portal', rems)                                 # level 40
        r = "(function() for _, x in ipairs(T.p.reminders) do if x.text == 'Learn Teleport: Ironforge · Milstaff Stormeye' " \
            "then return x end end end)()"
        self.assertEqual(self.ev(r + '.cost'), 2000)                     # the data's, before the discount
        self.assertIsNone(self.ev(r + '.book'))                         # never the spell book's (TRAIN-03)
        self.assertIn('level 20', self.ev(r + '.why'))
        self.assertIn('Ironforge', self.ev(r + '.why'))
        # out in Elwynn and in a town far from Ironforge: still a stop (a trip of its own)
        self.assertIn('Learn Teleport: Ironforge', self.ev("T.rows({town = false})"))
        self.assertIn('Learn Teleport: Ironforge', self.ev("T.rows()"))

    def test_darnassus_at_thirty(self):
        # 11-27: "teleport: darnassus is available at level 30"
        self.plan(PORTALS + """T.who('MAGE', 29, 50000)
            T.s:set('spells', 'A-R', {known = {}, sideLessons = T.lessons({3561, 3562})})""")
        self.assertNotIn('TRAIN-16', self.ev('T.rems()'))
        self.plan(PORTALS + """T.who('MAGE', 30, 50000)
            T.s:set('spells', 'A-R', {known = {}, sideLessons = T.lessons({3561, 3562})})""")
        self.assertEqual(self.ev("T.rem('TRAIN-16').text"), 'Learn Teleport: Darnassus · Elissa Dumas')
        self.assertIn('Darnassus', self.ev("T.rem('TRAIN-16').why"))

    def test_the_trainers_read_wins_and_is_remembered_after_it_is_learned(self):
        self.plan(PORTALS + """NS.Train.watch(T.s); T.who('MAGE', 20, 50000)
            T.s:set('spells', 'A-R', {known = {}, sideLessons = T.lessons({3561})})
            T.s:set('training', 'A-R', T.milstaff)""")
        self.assertEqual(self.ev("T.rem('TRAIN-16').cost"), 1800)          # what his window said
        self.run_lua("""T.s:set('training', 'A-R', {npc = 2489, name = 'Milstaff Stormeye', level = 20, services = {}})
            T.s:set('spells', 'A-R', {known = {}, sideLessons = T.lessons({3561, 3562})}); T.plan('A-R')""")
        self.assertEqual(self.ev("T.s:get('portalLessons', 2489).lessons['Teleport: Ironforge'].cost"), 1800)
        self.assertIsNone(self.ev("T.rem('TRAIN-16')"))

    def test_known_by_name_in_the_spell_book_too(self):
        self.plan(PORTALS + """T.who('MAGE', 20, 50000)
            T.s:set('spells', 'A-R', {known = {['Teleport: Ironforge'] = true}, sideLessons = T.lessons({3561})})""")
        self.assertIsNone(self.ev("T.rem('TRAIN-16')"))

    def test_short_of_gold_a_greyed_save_row(self):
        self.plan(PORTALS + """T.who('MAGE', 20, 1000)
            T.s:set('spells', 'A-R', {known = {}, sideLessons = T.lessons({3561})})""")
        self.assertEqual(self.ev("T.rem('TRAIN-16').text"), 'Save for Teleport: Ironforge')
        self.assertTrue(self.ev("T.rem('TRAIN-16').waiting"))

    def test_no_names_read_or_no_data_nothing(self):
        self.plan(PORTALS + "T.who('MAGE', 30, 50000); T.s:set('spells', 'A-R', {known = {}})")
        self.assertNotIn('TRAIN-16', self.ev('T.rems()'))
        self.plan(PORTALS + """NS.TrainingData = nil; T.who('MAGE', 30, 50000)
            T.s:set('spells', 'A-R', {known = {}, sideLessons = T.lessons()})""")
        self.assertNotIn('TRAIN-16', self.ev('T.rems()'))

    def test_another_class_has_none(self):
        self.plan(PORTALS + "T.who('PRIEST', 30, 50000); T.s:set('spells', 'A-R', {known = {}})")
        self.assertNotIn('TRAIN-16', self.ev('T.rems()'))


class PetTrainingTests(Case):
    def test_a_hunters_pet_skills_from_the_pet_trainer(self):
        self.plan("""NS.Train.watch(T.s); T.who('HUNTER', 12, 5000)
            T.s:set('training', 'A-R', {npc = 543, name = 'Nalesette Wildbringer', level = 10, services = {
                {name = 'Great Stamina', category = 'unavailable', cost = 120, level = 12}}})""")
        self.assertEqual(self.ev('T.rems()'), "TRAIN-12: Train your pet's skills")
        self.assertEqual(self.ev("T.rem('TRAIN-12').cost"), 120)
        self.assertEqual(self.ev("T.rem('TRAIN-12').place.npc"), 543)

    def test_a_pet_trainer_never_read_asks_from_the_guides_list(self):
        self.plan("T.who('HUNTER', 12, 5000)")
        self.assertEqual(self.ev('T.rems()'), "TRAIN-12: Train your pet's skills")
        self.assertEqual(self.ev("T.rem('TRAIN-12').cost"), 140)

    def test_short_of_gold_save_for_the_pets_skills(self):
        self.plan("T.who('HUNTER', 12, 300)")
        self.assertEqual(self.ev('T.rems()'), "TRAIN-12: Save for your pet's skills")

    def test_no_pet_training_before_ten_or_for_other_classes(self):
        self.plan("T.who('HUNTER', 9, 5000)")
        self.assertEqual(self.ev('T.rems()'), '')
        self.run_lua("T.who('MAGE', 12, 5000); T.plan('A-R')")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_the_hunters_class_trainer_and_pet_trainer_keep_their_own_records(self):
        self.plan("""NS.Train.watch(T.s); T.who('HUNTER', 12, 5000)
            T.s:set('training', 'A-R', {npc = 3352, name = 'Ormak Grimshot', level = 10, services = {
                {name = 'Serpent Sting', category = 'unavailable', cost = 400, level = 12}}})
            T.s:set('training', 'A-R', {npc = 543, name = 'Nalesette Wildbringer', level = 12, services = {}})""")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-01: Train level 12 spells')


class RidingTests(Case):
    def test_riding_at_forty(self):
        self.plan("T.who('MAGE', 40, 1500000); T.s:set('skills', 'A-R', {})")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-13: Train riding')
        self.assertEqual(self.ev("T.rem('TRAIN-13').cost"), 1000000)
        self.assertEqual(self.ev("T.rem('TRAIN-13').place.npc"), 4732)
        self.assertIn('Randal Hunter', self.ev("T.rem('TRAIN-13').why"))

    def test_save_for_riding_without_the_gold(self):
        self.plan("T.who('MAGE', 41, 500000); T.s:set('skills', 'A-R', {})")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-13: Save for riding')

    def test_apprentice_known_nothing_until_sixty_then_journeyman(self):
        self.plan("T.who('MAGE', 50, 1500000); T.s:set('skills', 'A-R', {Riding = {rank = 75, max = 75}})")
        self.assertEqual(self.ev('T.rems()'), '')
        self.run_lua("T.who('MAGE', 60, 1500000); T.plan('A-R')")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-13: Save for riding')
        self.assertEqual(self.ev("T.rem('TRAIN-13').cost"), 10000000)

    def test_skills_never_read_say_nothing(self):
        self.plan("T.who('MAGE', 45, 1500000)")
        self.assertEqual(self.ev('T.rems()'), '')


class SavingsTests(Case):
    """MONEY-09 with UI-12's "save gold": what comes within 2 levels is a greyed save row, its gold held."""
    savings = True
    KHELDEN = "T.s:set('trainer', 198, {name = 'Khelden Bremen', place = {wx = 80, wy = 0, map = 1429, zone = 'Elwynn Forest'}})"

    def test_spells_due_within_two_levels_are_a_greyed_save_row_and_held_as_gold(self):
        self.plan("T.who('MAGE', 12, 5000); T.s:set('training', 'A-R', T.read10)\n" + self.KHELDEN)
        self.assertEqual(self.ev('T.rems()'), 'MONEY-09: Save for your level 14 spells | TRAIN-01: Train level 12 spells')
        r = "T.rem('MONEY-09')"
        self.assertEqual(self.ev(r + '.kind'), 'save')
        self.assertEqual(self.ev(r + '.tier'), 'training')
        self.assertEqual(self.ev(r + '.cost'), 900)
        self.assertIsNone(self.ev(r + '.place'))                     # no trip: nothing to learn yet
        why = self.ev(r + '.why')
        self.assertIn('Frost Armor', why)
        self.assertIn('9s', why)
        self.assertIn('held as gold', why)
        self.assertEqual(self.ev("T.p.reserved['A-R']"), 600 + 900)    # the hold, ahead of flips and gear (MONEY-02)
        self.assertEqual(self.ev('T.rows()'), '1. Train level 12 spells | Save for your level 14 spells [Held for level 14]')

    def test_a_hunters_pet_skills_are_held_with_her_training(self):
        # TRAIN-12a (11-26: "4. add them to the training costs"): due now and within 2 levels, as her spells are
        self.plan("""NS.Train.watch(T.s); T.who('HUNTER', 12, 5000)
            T.s:set('training', 'A-R', {npc = 543, name = 'Nalesette Wildbringer', level = 10, services = {
                {name = 'Great Stamina', category = 'unavailable', cost = 120, level = 12},
                {name = 'Natural Armor', category = 'unavailable', cost = 300, level = 14}}})""")
        self.assertEqual(self.ev("T.p.reserved['A-R']"), 120 + 300)               # ahead of flips, gear and crafts
        self.assertEqual(self.ev("T.rem('MONEY-09').id"), 'save-pet')

    # MONEY-09a (11-18, asked: "Yes, from later levels"): a big gear upgrade may use the savings for spells 2+ levels
    # away; the next level's always stay saved
    GEAR = r"""
    NS.Rules.add{id = 'T-GEAR', title = 'for the test',
        wants = function(ctx) ctx:want{item = '9999', count = 1, tier = 'gear', lend = T.lend, why = 'Upgrade for your feet (+70%)'} end,
        source = function(ctx, w)
            if w.rule == 'T-GEAR' then ctx:offer{kind = 'house', item = '9999', count = 1, cost = T.cost, why = 'the house'} end
        end}
    T.free = 5000 - NS.Money.floor(12) - 600 - 900          -- after Fireball (due) and Frost Armor (saved) are held
    """

    def gear(self, lend, over, level=12):
        self.run_lua(self.GEAR + f"T.lend = {'true' if lend else 'nil'}; T.cost = T.free + {over}")
        self.plan(f"T.who('MAGE', {level}, 5000); T.s:set('training', 'A-R', T.read10)\n" + self.KHELDEN)
        for w in self.ev('T.p.wants').values():
            if w['rule'] == 'T-GEAR':
                return w
        return None

    def test_a_big_upgrade_may_use_the_savings_for_spells_two_levels_away(self):
        w = self.gear(lend=True, over=500)                       # 5s more than the free gold, of Frost Armor's 9s
        self.assertEqual(w['sources'][1]['kind'], 'house')
        self.assertIsNone(w['sources'][1]['waiting'])
        self.assertEqual(w['sources'][1]['lent'], 500)
        why = self.ev("T.rem('MONEY-09').why")
        self.assertIn('5s of it goes to gear first', why)
        self.assertIn('the level 14 spells wait for it to come back', why)

    def test_never_more_than_the_later_levels_savings(self):
        w = self.gear(lend=True, over=1000)                      # 10s more: Frost Armor's 9s is not enough
        self.assertTrue(w['sources'][1]['waiting'])

    def test_a_small_upgrade_never_borrows(self):
        w = self.gear(lend=False, over=500)
        self.assertTrue(w['sources'][1]['waiting'])

    def test_the_next_levels_spells_always_stay_saved(self):
        # at 13 Frost Armor (14) is the next level's: nothing is lent
        self.run_lua(self.GEAR + "T.lend = true; T.cost = 5000 - NS.Money.floor(13) - 900 + 100")
        self.plan("T.who('MAGE', 13, 5000); T.s:set('training', 'A-R', T.read10)\n" + self.KHELDEN)
        w = [x for x in self.ev('T.p.wants').values() if x['rule'] == 'T-GEAR'][0]
        self.assertTrue(w['sources'][1]['waiting'])

    def test_nothing_further_than_two_levels(self):
        self.plan("""T.who('MAGE', 10, 5000)
            T.s:set('training', 'A-R', {npc = 198, level = 10, services = {
                {name = 'Frost Armor', category = 'unavailable', cost = 900, level = 14}}})""")
        self.assertEqual(self.ev('T.rems()'), '')
        self.run_lua("T.who('MAGE', 12, 5000); T.plan('A-R')")
        self.assertEqual(self.ev('T.rems()'), 'MONEY-09: Save for your level 14 spells')

    def test_a_trainer_never_read_saves_nothing(self):
        self.plan("T.who('MAGE', 12, 5000)")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_riding_is_saved_for_from_two_levels_before(self):
        self.plan("T.who('MAGE', 37, 5000); T.s:set('skills', 'A-R', {})")
        self.assertEqual(self.ev('T.rems()'), '')
        self.run_lua("T.who('MAGE', 38, 5000); T.plan('A-R')")
        self.assertEqual(self.ev('T.rems()'), 'MONEY-09: Save for riding')
        self.assertEqual(self.ev("T.rem('MONEY-09').cost"), 1000000)
        self.assertEqual(self.ev("T.rem('MONEY-09').grey"), 'Held for level 40')
        self.run_lua("T.who('MAGE', 40, 5000); T.plan('A-R')")
        self.assertEqual(self.ev('T.rems()'), 'TRAIN-13: Save for riding')             # due now: TRAIN-13's
        self.run_lua("T.who('MAGE', 58, 5000); T.s:set('skills', 'A-R', {Riding = {rank = 75, max = 75}}); T.plan('A-R')")
        self.assertEqual(self.ev('T.rems()'), 'MONEY-09: Save for riding')
        self.assertEqual(self.ev("T.rem('MONEY-09').cost"), 10000000)

    def test_a_hunters_pet_skills_are_saved_for_the_same_way(self):
        self.plan("""NS.Train.watch(T.s); T.who('HUNTER', 16, 5000)
            T.s:set('training', 'A-R', {npc = 543, name = 'Nalesette Wildbringer', level = 16, services = {
                {name = 'Great Stamina', category = 'unavailable', cost = 400, level = 18}}})""")
        self.assertEqual(self.ev('T.rems()'), "MONEY-09: Save for your pet's skills")
        self.assertEqual(self.ev("T.rem('MONEY-09').cost"), 400)


# UI-12: equip, buy for later and save gold, each a row of a few words, with the gear rules loaded.
class RemindersTests(Case):
    savings = True

    def test_equip_buy_for_later_and_save_gold_each_show(self):
        from test_rules_gear import ITEMS, HELPERS as GEAR, HOUSE
        self.run_lua('NS.Gear.register()')
        self.run_lua(ITEMS + GEAR + HOUSE)
        self.plan("""
            T.list('A-R', 601, 1000)
            T.wearer('A', 'ROGUE', {spec = 'Combat', money = 100000, worn = {[5] = 101, [8] = 502}, bags = {{'102', 1}},
                scores = {[101] = 10, [102] = 16, [502] = 10, [601] = 20}})
            T.s:addRef('guide.trainers', {[3327] = {'class:ROGUE'}})
            T.s:set('training', 'A-R', {npc = 3327, name = 'Gawain Tarren', level = 20, services = {
                {name = 'Sinister Strike', category = 'unavailable', cost = 2000, level = 22}}})""")
        titles = self.ev('T.titles()').split(' | ')
        self.assertIn('Put on Good Vest', titles)                                   # equip (GEAR-03)
        self.assertIn('Buy Later Boots to wear at 25 (+100%, feet)', titles)        # buy for later (GEAR-23)
        self.assertIn('Save for your level 22 spells', titles)                      # save gold (MONEY-09)


class FlightTests(Case):
    """OTHER-08: "Learn the flight path here" in a town whose flight master's path this character lacks."""
    LAKESHIRE = """T.who('PALADIN', 23, 5000)
        T.s:set('where', 'A-R', {zone = 'Redridge Mountains', sub = 'Lakeshire', map = 1433, town = 'Lakeshire'})
        T.s:set('place', 'flight', {{npc = 931, name = 'Ariena Stormfeather', map = 1433, x = 0.256, y = 0.595,
            wx = 120, wy = 0, continent = 0, zone = 'Redridge Mountains', node = 'Lakeshire, Redridge'}})
        T.s:set('flights', 'A-R', {known = {['Stormwind, Elwynn'] = true}, v = 2})"""

    def test_a_flight_path_not_learned_is_a_numbered_stop_in_town(self):
        self.plan(self.LAKESHIRE)
        r = "T.rem('OTHER-08-flight')"
        self.assertEqual(self.ev(r + '.text'), 'Learn the flight path here')
        self.assertEqual(self.ev(r + '.kind'), 'flight')
        self.assertIn('Lakeshire, Redridge', self.ev(r + '.why'))
        self.assertIn('Talk to Ariena Stormfeather', self.ev(r + '.why'))
        self.assertEqual(self.ev('T.rows()'), '1. Learn the flight path here')
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Ariena Stormfeather')
        self.assertEqual(self.ev('T.e.rows[1].dist'), 120)

    def test_learned_says_nothing_and_never_read_asks_for_the_map_once(self):
        self.plan(self.LAKESHIRE + "\nT.s:set('flights', 'A-R', {known = {['Lakeshire, Redridge'] = true}, v = 2})")
        self.assertIsNone(self.ev("T.rem('OTHER-08-flight')"))
        # ROUTE-16 (was: never read said nothing): in a town, its flight map opened once tells his paths
        self.plan(self.LAKESHIRE + "\nT.s:forget('flights', 'A-R')")
        self.assertEqual(self.ev("T.rem('OTHER-08-flight').text"), 'Open the flight map at Ariena Stormfeather once')

    def test_a_flight_master_no_read_named_takes_classics_name(self):
        self.plan(self.LAKESHIRE + """
            local p = T.s:get('place', 'flight')[1]; p = NS.U.copy(p); p.node = nil; T.s:set('place', 'flight', {p})""")
        self.assertIn('Lakeshire, Redridge', self.ev("T.rem('OTHER-08-flight').why"))
        # one neither named nor known: nothing (never a guess)
        self.plan("""local p = NS.U.copy(T.s:get('place', 'flight')[1]); p.npc = 99999; T.s:set('place', 'flight', {p})""")
        self.assertIsNone(self.ev("T.rem('OTHER-08-flight')"))

    def test_the_guides_flight_master_of_his_side_never_the_others(self):
        self.plan("""T.who('PALADIN', 23, 5000)
            T.s:set('where', 'A-R', {zone = 'Redridge Mountains', sub = 'Lakeshire', map = 1433, town = 'Lakeshire'})
            T.s:set('flights', 'A-R', {known = {}, v = 2})
            T.s:addRef('guide.zones', {[1] = {'Elwynn Forest', 1429}, [44] = {'Redridge Mountains', 1433}})
            T.s:addRef('guide.npcs', {[931] = {'Ariena Stormfeather', 'A', 44, 30.6, 59.4},
                [2861] = {'Gorrik', 'H', 44, 50, 50}})
            T.s:addRef('guide.places', {flight = {931, 2861}})""")
        self.assertEqual(self.ev("T.rem('OTHER-08-flight').place.npc"), 931)
        self.assertEqual(self.ev("#(function() local o = {} for _, r in ipairs(T.p.reminders) do "
                                 "if r.rule == 'OTHER-08-flight' then o[#o + 1] = r end end return o end)()"), 1)

    def test_out_of_town_a_short_trip_within_500_yd(self):
        # ROUTE-16 (11-24: "why not just go get whatever flight path its talking about?"; was: only beside it, never a trip)
        westfall = """T.who('PALADIN', 23, 5000)
            T.s:set('where', 'A-R', {zone = 'Westfall', sub = '%s', map = 1436})
            T.s:set('place', 'flight', {{npc = 523, name = 'Thor', map = 1436, x = 0.56, y = 0.52, wx = %d, wy = 0,
                continent = 0, zone = 'Westfall', sub = 'Sentinel Hill'}})
            T.s:set('flights', 'A-R', {known = {['Stormwind, Elwynn'] = true}, v = 2})"""
        self.plan(westfall % ('The Molsen Farm', 300))
        self.assertEqual(self.ev("T.rem('OTHER-08-flight').near"), 500)
        self.assertEqual(self.ev('T.rows({town = false})'), '1. Learn the flight path · Thor')
        self.plan(westfall % ('The Molsen Farm', 600))
        self.assertEqual(self.ev('T.rows({town = false})'), 'Next city: 1 things waiting [Done in the next town]')


if __name__ == '__main__':
    unittest.main()
