"""Getting ready for a dungeon (RULES.md DUNGEON-01..05; 11-21: "can we add a 'going to dungeon' type button that puts
everything or as much as it can in our bank ... except for fighting so we can go to a dungeon with as much bag space as
possible?"; "1. keep gathering tools. 2. bank them all, ask which dungeon. 3. leave the rest. 4. build")."""
import unittest

from base import CoreCase

# Stand-ins under the real rules' ids: Rules/Dungeon.lua tells the fight kit from the rest by the rule that keeps it.
RULES = """
local function keeper(id, list)
    NS.Rules.add{id = id, title = id, wants = function(ctx)
        if ctx.char ~= 'A-R' then return end
        for _, k in ipairs(list) do ctx:keep{item = k[1], count = k[2] or 1, where = k[3] or 'bags', tier = k[4] or 'fight'} end
    end}
end
keeper('FIGHT-07', {{'4542', 20}})                                   -- food: the fight kit
keeper('CAMP-04', {{'20001', 5}})                                    -- campfire kits: not for a dungeon
keeper('BANK-04', {{'6948'}, {'211527'}})                            -- Hearthstone stays, the sleeping bag goes
keeper('BANK-05', {{'2901'}, {'6256'}})                              -- the Mining Pick stays, the Fishing Pole goes
keeper('BAG-05', {{'3000', 3, 'bags', 'must'}, {'3001', 2, 'bags', 'must'}})   -- quest items
keeper('FIGHT-43', {{'6530', 20, 'bags', 'prof'}})                    -- fishing lures: a consumable, not for a dungeon
NS.Rules.add{id = 'T-FATES', title = 'fates', fate = function(ctx, st)
    if st.item == '90201' then ctx:offer{fate = 'vendor', value = 5 * st.count} end
    if st.item == '4000' then ctx:offer{fate = 'sell', value = 500} end
end}
for id, n in pairs({['4542'] = 'Moist Cornbread', ['20001'] = 'Basic Campfire Kit', ['6948'] = 'Hearthstone',
        ['211527'] = 'Cozy Sleeping Bag', ['2901'] = 'Mining Pick', ['6256'] = 'Fishing Pole', ['3000'] = 'Red Silk Bandana',
        ['3001'] = 'Gnoll Paw', ['90201'] = 'Broken Fang', ['4000'] = 'Silk Cloth', ['4001'] = 'Odd Pebble'}) do
    T.s:set('iteminfo', id, {name = n, stack = 20, sell = 1})
end
-- the game's consumables (class 0): an elixir he holds that nothing keeps, and a sharpening stone ("other")
T.s:set('iteminfo', '3390', {name = 'Elixir of Lesser Agility', stack = 5, sell = 1, class = 0, sub = 2})
T.s:set('iteminfo', '2863', {name = 'Coarse Sharpening Stone', stack = 20, sell = 1, class = 0, sub = 8})
T.s:set('iteminfo', '6530', {name = 'Nightcrawlers', stack = 20, sell = 1, class = 0, sub = 8})
T.s:set('quests', 'A-R', {itemsKnown = true, quests = {
    {id = 214, title = 'Red Silk Bandanas', items = {{name = 'Red Silk Bandana', have = 3, need = 10}}, itemIds = {[3000] = true}},
    {id = 100, title = 'Gnoll Paws', items = {{name = 'Gnoll Paw', have = 2, need = 8}}, itemIds = {[3001] = true}}}})
T.char('A', 5000, {{'4542', 20}, {'20001', 5}, {'6948', 1}, {'211527', 1}, {'2901', 1}, {'6256', 1}, {'3000', 3},
    {'3001', 2}, {'90201', 4}, {'4000', 7}, {'4001', 1}, {'3390', 2}, {'2863', 5}, {'6530', 20}})
T.char('B', 0, {})
T.slot = {food = 1, camp = 2, hearth = 3, sleep = 4, pick = 5, pole = 6, bandana = 7, paw = 8, junk = 9, silk = 10, pebble = 11,
    elixir = 12, stone = 13, lures = 14}
T.fate = function(name) return T.parts('A-R|bags|0|' .. T.slot[name]) end
"""
PREP = "T.s:set('dungeonPrep', 'A-R', {name = 'The Deadmines', quests = {[214] = true}, at = T.now})"


class DungeonPrepTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(RULES)

    def test_without_it_nothing_changes(self):
        self.run_lua("T.plan('A-R')")
        self.assertEqual(self.ev("T.fate('camp')"), '5 keep')
        self.assertEqual(self.ev("T.fate('elixir')"), '2 hold')
        self.assertEqual(self.ev("T.fate('pole')"), '1 keep')
        self.assertEqual(self.ev("T.fate('paw')"), '2 keep')
        self.assertEqual(self.ev("T.fate('silk')"), '7 sell')
        self.assertEqual(self.ev("T.fate('pebble')"), '1 hold')

    def test_everything_but_the_fight_kit_goes_in_the_bank(self):
        # DUNGEON-01, DUNGEON-02 ("keep gathering tools"), DUNGEON-03 ("bank them all, ask which dungeon"), DUNGEON-04
        self.run_lua(PREP + "; T.plan('A-R')")
        self.assertEqual(self.ev('#T.p.errors'), 0)
        # DUNGEON-06 (11-21: "i do need my sleeping bag and camp gear ... and anything for fight ready like my weapon
        # stones/buffs"): the camp kits, the sleeping bag and every consumable stay
        stays = {'food': '20 keep', 'hearth': '1 keep', 'pick': '1 keep', 'bandana': '3 keep', 'camp': '5 keep',
                 'sleep': '1 keep', 'elixir': '2 hold', 'stone': '5 hold'}
        banked = {'pole': '1 keep bank', 'paw': '2 keep bank', 'silk': '7 bank', 'pebble': '1 bank', 'lures': '20 keep bank'}
        for name, want in {**stays, **banked}.items():
            self.assertEqual(self.ev(f"T.fate('{name}')"), want, name)
        self.assertEqual(self.ev("T.fate('junk')"), '4 vendor')                   # junk is still sold, nothing destroyed
        self.assertEqual(self.ev('T.p.dungeon'), 'The Deadmines')
        self.assertIn('In the bank for The Deadmines', self.ev("NS.Why.stack(T.p, 'A-R|bags|0|6')"))

    def test_only_the_playing_characters_bags(self):
        self.run_lua(PREP + "; T.plan('B-R')")                                     # B plays: A's prep waits
        self.assertEqual(self.ev("T.fate('pole')"), '1 keep')
        self.assertEqual(self.ev("T.fate('silk')"), '7 sell')

    def test_an_old_prep_is_forgotten(self):
        self.run_lua(PREP + "; T.now = T.now + 5 * 3600; T.plan('A-R')")
        self.assertEqual(self.ev("T.fate('pole')"), '1 keep')

    def test_a_quest_items_name_counts_when_its_id_is_not_known(self):
        # DUNGEON-03: without Questie's item ids, the quest's objective names say it
        self.run_lua("local q = NS.U.copy(T.s:get('quests', 'A-R')); q.quests[1].itemIds = nil; T.s:set('quests', 'A-R', q); "
                     + PREP + "; T.plan('A-R')")
        self.assertEqual(self.ev("T.fate('bandana')"), '3 keep')
        self.assertEqual(self.ev("T.fate('paw')"), '2 keep bank')

    def test_the_holding_bin_stays_put(self):
        # BAG-33: his bin claims first and stays where it is
        self.run_lua("NS.Rules.add{id = 'BAG-33', title = 'bin', wants = function(ctx) if ctx.char == 'A-R' then "
                     "ctx:keep{item = '4001', count = 1, where = 'any', tier = 'must', first = true} end end}; "
                     + PREP + "; T.plan('A-R')")
        self.assertEqual(self.ev("T.fate('pebble')"), '1 keep')


if __name__ == '__main__':
    unittest.main()
