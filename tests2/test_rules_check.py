"""The rule checker (OTHER-14): every rule in the book is built or listed for later; every rule in the
code is one of his; the never-lists hold on every test character; and the disagreements between rules
are the known ones, each with its reason."""
import re
import unittest
from pathlib import Path

from base import CoreCase, ROOT, ADDON
from replay import toc_files

RULE_ID = re.compile(r'(?<![A-Za-z-])([A-Z]{2,8}-\d{2}[a-z]?)(?![0-9])')


def book_ids():
    body = (ROOT / 'RULES.md').read_text(encoding='utf-8').split('\n## Retired')[0]
    return re.findall(r'^- \*\*([A-Z]+-\d+[a-z]?)\*\*', body, re.M)


def cited_ids():
    out = set()
    for f in ADDON.rglob('*.lua'):
        if f.name != 'GuideData.lua':
            out.update(RULE_ID.findall(f.read_text(encoding='utf-8', errors='replace')))
    return out


def later_ids():
    out = {}
    for line in (ROOT / 'tests2' / 'rules_later.txt').read_text(encoding='utf-8').splitlines():
        if line.strip() and not line.startswith('#'):
            rid, step, reason = line.split(None, 2)
            out[rid] = (step, reason)
    return out


class CoverageTests(unittest.TestCase):
    def test_every_rule_is_built_or_listed_for_later(self):
        cited, later = cited_ids(), later_ids()
        missing = [r for r in book_ids() if r not in cited and r not in later]
        self.assertEqual(missing, [], 'rules neither built nor listed in tests2/rules_later.txt')

    def test_the_later_list_is_honest(self):
        cited, book = cited_ids(), set(book_ids())
        built = [r for r in later_ids() if r in cited]
        self.assertEqual(built, [], 'built now: take these off tests2/rules_later.txt')
        unknown = [r for r in later_ids() if r not in book]
        self.assertEqual(unknown, [], 'listed for later but not in RULES.md')


SCENARIOS = r"""
local function item(id, t) T.s:set('iteminfo', id, t) end
item('6948', {name = 'Hearthstone', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('4471', {name = 'Flint and Tinder', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('279981', {name = 'Basic Campfire', quality = 1, class = 15, sub = 0, sell = 0, stack = 20})
item('90201', {name = 'Broken Fang', quality = 0, class = 15, sub = 0, sell = 5, stack = 20})
item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20})
item('2770', {name = 'Copper Ore', quality = 1, class = 7, sub = 7, sell = 5, stack = 20})
item('6947', {name = 'Instant Poison', quality = 1, class = 0, sub = 0, sell = 5, stack = 20, req = 20})
item('5140', {name = 'Flash Powder', quality = 1, class = 0, sub = 0, sell = 6, stack = 20})
item('5060', {name = "Thieves' Tools", quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('2901', {name = 'Mining Pick', quality = 1, class = 2, sub = 14, sell = 4, stack = 1})
item('5175', {name = 'Earth Totem', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('248684', {name = 'Waylaid Crate: Apprentice Textiles', quality = 2, class = 15, sub = 0, sell = 0, stack = 1})
item('723', {name = 'Goretusk Liver', quality = 1, class = 12, sub = 0, sell = 0, stack = 20})
item('4540', {name = 'Tough Hunk of Bread', quality = 1, class = 0, sub = 5, sell = 1, stack = 20, req = 5, use = true})
item('159', {name = 'Refreshing Spring Water', quality = 1, class = 0, sub = 5, sell = 1, stack = 20, req = 1, use = true})
item('118', {name = 'Minor Healing Potion', quality = 1, class = 0, sub = 1, sell = 2, stack = 5, req = 1, use = true})
item('2512', {name = 'Rough Arrow', quality = 1, class = 6, sub = 2, sell = 0, stack = 200, req = 1})
item('7000', {name = 'Embossed Leather Gloves', quality = 2, class = 4, sub = 2, sell = 90, stack = 1, req = 15, equip = 'INVTYPE_HAND'})
item('7001', {name = 'Blue Ring', quality = 3, class = 4, sub = 0, sell = 500, stack = 1, req = 20, equip = 'INVTYPE_FINGER'})
T.s:set('item', '279981', {tooltip = true, camp = true})
T.s:set('item', '248684', {tooltip = true})

local function who(name, class, level, money, bags, bank)
    T.char(name, money, bags, bank)
    T.s:set('identity', name .. '-R', {name = name, money = money, level = level, class = class})
    T.s:set('quests', name .. '-R', {quests = {{title = 'Stew', items = {{name = 'Goretusk Liver', have = 3, need = 8}}}}})
end
-- Every kind of thing his characters carry, across several classes.
who('Rogue', 'ROGUE', 24, 20000, {{'6948', 1}, {'6947', 20}, {'5140', 10}, {'5060', 1}, {'90201', 4}, {'723', 9}, {'2901', 1}, {'2901', 1}},
    {{'6947', 20}, {'248684', 2}, {'4471', 1}})
who('Shaman', 'SHAMAN', 22, 5000, {{'6948', 1}, {'5175', 1}, {'279981', 6}, {'7000', 1, true}, {'7001', 1, true}, {'2589', 20}},
    {{'2770', 20}, {'118', 10}})
who('Hunter', 'HUNTER', 18, 800, {{'6948', 1}, {'2512', 200}, {'4540', 20}, {'159', 20}, {'2589', 7}}, {{'4540', 20}})
"""

# Disagreements between rules that are by design, with the reason. Anything else fails the test and
# comes to the player as a question.
KNOWN_CONTESTS = {
}


class NeverListTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SCENARIOS)

    def plan_each(self):
        out = {}
        for char in ('Rogue-R', 'Shaman-R', 'Hunter-R'):
            self.run_lua(f"T.plan('{char}')")
            out[char] = self.ev("""(function()
                local o = {}
                for _, v in ipairs(T.p.violations) do o[#o + 1] = v.guard .. ' ' .. v.stack .. ' ' .. v.fate .. ' by ' .. tostring(v.rule) end
                local c = {}
                for _, x in ipairs(T.p.contests) do c[#c + 1] = x.took.rule .. ' over ' .. x.short.rule end
                local e = {}
                for _, x in ipairs(T.p.errors) do e[#e + 1] = x.rule .. ': ' .. x.err end
                return table.concat(o, '; '), table.concat(c, '; '), table.concat(e, '; ')
            end)()""")
        return out

    def test_no_rule_errors_and_no_broken_guarantees(self):
        for char, (violations, _, errors) in self.plan_each().items():
            self.assertEqual(errors, '', char)
            self.assertEqual(violations, '', char)

    def test_disagreements_are_the_known_ones(self):
        for char, (_, contests, _) in self.plan_each().items():
            unknown = [c for c in contests.split('; ') if c and c not in KNOWN_CONTESTS]
            self.assertEqual(unknown, [], char + ': a disagreement between rules nobody has explained')



class GuardTests(CoreCase):
    """The guard alone (no other rules, so nothing keeps the stacks): a made-up bad rule tries to
    vendor a poison and destroy a blue; both are held, said, and reported."""
    def test_the_guard_holds_what_a_rule_wrongly_offers(self):
        self.run_lua(SCENARIOS + """
            NS.Rules.add{id = 'T-BAD', title = 'bad', fate = function(ctx, st)
                if st.item == '6947' then ctx:offer{fate = 'vendor', value = 1e12} end
                if st.item == '7001' then ctx:offer{fate = 'destroy', value = 1e12} end
                if st.item == '7000' then ctx:offer{fate = 'mail', to = 'Rogue-R', value = 1e12} end end}
            T.char('X', 0, {{'6947', 20}, {'7001', 1}, {'7000', 1, true}})
            T.s:set('identity', 'X-R', {name = 'X', level = 10, class = 'WARRIOR'})
            T.plan('X-R')
        """)
        guards = self.ev("(function() local o = {} for _, v in ipairs(T.p.violations) do if v.char == 'X-R' then o[#o+1] = v.guard end end table.sort(o) return table.concat(o, ' ') end)()")
        self.assertEqual(guards, 'BAG-24 FIGHT-26 MAIL-08')
        self.assertEqual(self.ev("T.parts('X-R|bags|0|1')"), '20 hold')
        self.assertIn('never vendored (FIGHT-26)', self.ev("NS.Why.stack(T.p, 'X-R|bags|0|1')"))
        self.assertIn('never destroyed (BAG-24)', self.ev("NS.Why.stack(T.p, 'X-R|bags|0|2')"))


if __name__ == '__main__':
    unittest.main()
