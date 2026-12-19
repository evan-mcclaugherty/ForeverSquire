"""Gold (squire/spec/gold.md): the reserve is next level's training and the dearest recent repair; gold an hour is his
own measured income; the plan pays first what saves the most minutes per copper, never past the reserve."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'TrainingData']
ASKER = '''
local _, FS = ...
FS.test = {asks = {}}
FS.module('Wants gold', {}):answer('spend', function() return FS.test.asks end)
'''


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.module(ASKER)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}; fake.me.level = 22; fake.me.money = 100000')
        self.s.run('NS.fieldRest = function() return false end')   # OTHER-11e: town planning, not where
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def lessons(self, upto):
        return self.s.pyev(f"NS.ask('Trainer data', 'upTo', 'MAGE', {upto}, 'A')")


class ReserveTests(Base):
    def test_the_reserve_is_next_levels_training_and_the_dearest_recent_repair(self):
        self.s.run('fake.me.level = 23')
        self.s.fire('PLAYER_XP_UPDATE')
        known = [l['spell'] for l in self.lessons(23)]
        self.s.run('fake.known = {' + ', '.join(f'[{k}] = true' for k in known) + '}')
        expect = sum(l['cost'] for l in self.lessons(24) if l['spell'] not in known and not l.get('talent'))
        self.assertGreater(expect, 0)
        self.assertEqual(self.s.ev("(NS.ask('Gold', 'reserve'))"), expect)
        self.s.run("NS.bus.publish('Vendor.repairCost', 700); NS.bus.publish('Vendor.repairCost', 300)")
        self.assertEqual(self.s.ev("(NS.ask('Gold', 'reserve'))"), expect + 700)
        self.assertEqual(self.s.ev("NS.ask('Gold', 'spendable')"), 100000 - expect - 700)


class WhatsTrainingTests(Base):
    """11-29: WhatsTraining's own view is the training kept: at the trainer he picked there (Ashgrove's level 26 spells:
    2g 15s listed, 1g 93s 50c at Ironforge), what it lists available, missing a rank, or coming one level on."""
    def test_its_prices_and_statuses_are_the_reserve(self):
        self.s.run("WT_API = {IsReady = function() return true end, RegisterCallback = function() end, "
                   "GetSpells = function() return {"
                   "{id = 1, level = 22, cost = 1500, status = 'available'}, "
                   "{id = 2, level = 22, cost = 900, status = 'missingReqs'}, "
                   "{id = 3, level = 23, cost = 3870, status = 'nextLevel'}, "
                   "{id = 4, level = 24, cost = 5000, status = 'nextLevel'}, "         # two levels on: later
                   "{id = 5, level = 20, cost = 700, status = 'known'}, "
                   "{id = 6, level = 22, cost = 800, status = 'ignored'}} end}")
        self.s.run("NS.bus.publish('Game.wtChanged')")
        self.assertEqual(self.s.ev("(NS.ask('Gold', 'reserve'))"), 1500 + 900 + 3870)
        self.assertEqual(self.s.pyev("NS.ask('Gold', 'debug')")['trainingFrom'], 'WhatsTraining')
        self.assertEqual(self.s.ev("NS.ask('Gold', 'spendable')"), 100000 - 6270)

    def test_not_ready_is_the_trainer_data(self):
        self.s.run("WT_API = {IsReady = function() return false end, RegisterCallback = function() end, "
                   "GetSpells = function() return {{id = 1, level = 22, cost = 99999, status = 'available'}} end}")
        self.s.run("NS.bus.publish('Game.wtChanged')")
        self.assertEqual(self.s.pyev("NS.ask('Gold', 'debug')")['trainingFrom'], 'trainer data')
        self.assertNotEqual(self.s.ev("(NS.ask('Gold', 'reserve'))"), 99999)


class RateTests(Base):
    def test_his_income_an_hour_and_mail_between_his_characters_does_not_count(self):
        self.assertIsNone(self.s.ev("NS.ask('Gold', 'rate')"))
        self.s.run('fake.earn(5000)')                                   # loot, say
        self.s.run("NS.bus.publish('MAIL_SHOW')")
        self.s.run('fake.earn(90000)')                                  # his own gold from another character
        self.s.run("NS.bus.publish('MAIL_CLOSED')")
        self.s.advance(2 * 3600, dt=60)
        self.s.run('fake.earn(15000)')
        self.assertAlmostEqual(self.s.ev("NS.ask('Gold', 'rate')"), 10000, delta=100)


class PlanTests(Base):
    def test_most_minutes_a_copper_first_never_past_the_reserve(self):
        self.s.run('fake.known = {}')
        reserve = self.s.ev("(NS.ask('Gold', 'reserve'))")
        self.s.run(f'fake.me.money = {reserve + 6000}')
        self.s.run('fake.earn(0)')
        self.s.run("NS.test.asks = {{id = 'boots', cost = 4000, minutes = 20}, {id = 'spell', cost = 1000, minutes = 30}, "
                   "{id = 'ring', cost = 3000, minutes = 25}}")
        self.s.run("NS.bus.publish('PLAYER_MONEY')")
        self.s.run("NS.bus.publish('Travel.town', true)")   # 11-29: the plan is made in towns (and at a vendor), a frame on
        self.s.frame(2)
        plan = {a['id']: a for a in self.s.pyev("NS.ask('Gold', 'plan')")}
        self.assertTrue(plan['spell']['paid'])                          # 30 min a gold piece: first
        self.assertTrue(plan['ring']['paid'])                           # next, 4000 left
        self.assertFalse(plan['boots']['paid'])                         # 1000 left: it waits
        self.assertIn('waits for gold', plan['boots']['waits'])


if __name__ == '__main__':
    unittest.main()
