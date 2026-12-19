"""Held gear (GEAR-01..21, 28, 34; BANK-21; the gear part of MAIL-09), in the bare core: what is worn
is kept, a better held piece is put on, a piece for a later level waits in the bank, a piece not
weighed yet is kept, a spare that beats what another character wears is mailed to it. Scores are facts
(score[char|item]), as Game/Value.lua writes them on OneForAll's weights."""
import unittest

from base import CoreCase, ADDON

# Items: a few of each kind. T.item(id, name, equip, class, sub, {ilvl, req, q}).
ITEMS = """
T.item = function(id, name, equip, class, sub, o)
    o = o or {}
    T.s:set('iteminfo', tostring(id), {name = name, equip = equip, class = class, sub = sub,
        ilvl = o.ilvl or 10, req = o.req or 1, quality = o.q or 2, classes = o.classes, reqProf = o.reqProf,
        reqSkill = o.reqSkill})
end
T.item(101, 'Old Vest', 'INVTYPE_CHEST', 4, 2, {q = 1})
T.item(102, 'Good Vest', 'INVTYPE_CHEST', 4, 2, {ilvl = 15})
T.item(103, 'Cloth Robe', 'INVTYPE_ROBE', 4, 1)
T.item(105, 'Mail Hauberk', 'INVTYPE_CHEST', 4, 3, {req = 30})
T.item(107, 'Rogue Vest', 'INVTYPE_CHEST', 4, 2, {ilvl = 15, classes = {ROGUE = true}})
T.item(108, 'Knight Vest', 'INVTYPE_CHEST', 4, 2, {ilvl = 15, classes = {WARRIOR = true, PALADIN = true}})
T.item(106, 'Plain Shirt', 'INVTYPE_BODY', 4, 0)
T.item(201, 'Ring A', 'INVTYPE_FINGER', 4, 0); T.item(202, 'Ring B', 'INVTYPE_FINGER', 4, 0)
T.item(203, 'Ring C', 'INVTYPE_FINGER', 4, 0); T.item(204, 'Ring D', 'INVTYPE_FINGER', 4, 0)
T.item(301, 'Dagger', 'INVTYPE_WEAPON', 2, 15); T.item(302, 'Dirk', 'INVTYPE_WEAPON', 2, 15)
T.item(303, 'Main Sword', 'INVTYPE_WEAPONMAINHAND', 2, 7); T.item(304, 'Greatsword', 'INVTYPE_2HWEAPON', 2, 8)
T.item(305, 'Buckler', 'INVTYPE_SHIELD', 4, 6); T.item(306, 'Mace', 'INVTYPE_WEAPON', 2, 4)
T.item(307, 'Staff', 'INVTYPE_2HWEAPON', 2, 10); T.item(308, 'Orb', 'INVTYPE_HOLDABLE', 4, 0)
T.item(309, 'Sword', 'INVTYPE_WEAPON', 2, 7)
T.item(311, 'Better Staff', 'INVTYPE_2HWEAPON', 2, 10)
T.item(901, 'Old Wand', 'INVTYPE_RANGEDRIGHT', 2, 19); T.item(902, 'Fine Wand', 'INVTYPE_RANGEDRIGHT', 2, 19)
T.item(110, 'Flying Tiger Goggles', 'INVTYPE_HEAD', 4, 1, {ilvl = 25, reqProf = 'Engineering', reqSkill = 100})
T.item(401, 'Later Vest', 'INVTYPE_CHEST', 4, 2, {req = 25}); T.item(402, 'Later Jerkin', 'INVTYPE_CHEST', 4, 2, {req = 25})
T.item(501, 'Boots', 'INVTYPE_FEET', 4, 2); T.item(502, 'Old Boots', 'INVTYPE_FEET', 4, 2)
T.item(6219, 'Arclight Spanner', 'INVTYPE_WEAPONMAINHAND', 2, 14)
T.item(6256, 'Fishing Pole', 'INVTYPE_2HWEAPON', 2, 20)
"""

# A character: class, level, spec (picked here; tree: OneForAll's talent read), what it wears ({[slot] = item}),
# bags and bank ({{item, count, bound}}), and its scores on OneForAll's weights ({[item] = value or {value,
# off-hand value}}); ofa = false: OneForAll not read yet, {loaded = false}: missing.
HELPERS = """
T.wearer = function(name, class, o)
    o = o or {}
    local key = name .. '-R'
    T.s:set('identity', key, {name = name, class = class, level = o.level or 20, money = o.money or 1000, market = 'M'})
    local worn = {}
    for slot, item in pairs(o.worn or {}) do worn[slot] = {item = tostring(item)} end
    if o.worn ~= false then T.s:set('equipped', key, worn) end
    T.s:set('bags', key, T.container(o.bags))
    if o.bank then T.s:set('bank', key, T.container(o.bank)) end
    T.s:set('settings', key, {spec = o.spec, resting = o.resting})
    if o.tree then T.s:set('gearSpec', key, {tree = o.tree, name = 'tree ' .. o.tree}) end
    if o.ofa ~= false then T.s:set('gearWeights', 'account', o.ofa or {loaded = true}) end
    local tree = o.scaleTree or o.tree
    for i, e in ipairs(NS.Gear.SPECS[class] or {}) do if e[1] == o.spec and not o.scaleTree then tree = i end end
    local scale = NS.Gear.valueSig(class, o.level or 20, tree)
    for item, v in pairs(o.scores or {}) do
        local off
        if type(v) == 'table' then v, off = v[1], v[2] end
        T.s:set('score', key .. '|' .. item, {value = v, scale = scale, off = off, offScale = off and scale or nil})
    end
    if o.prof then T.s:set('proficiency', key, {weapons = o.prof}) end
    if o.skills then T.s:set('skills', key, o.skills) end
    return key
end
-- The rows the character being played sees, in a town with no known places.
T.titles = function()
    -- the town's mailbox, bank and house where he stands (CITY-17: a stop out of reach is no row)
    for _, kind in ipairs({'mailbox', 'bank', 'house'}) do
        if not T.s:get('place', kind) then T.s:set('place', kind, {{wx = 0, wy = 0}}) end
    end
    local e = NS.Errands.build(T.p, T.view, {char = T.p.char, here = {wx = 0, wy = 0},
        dist = function(a, b) if a and b and a.wx and b.wx then return 0 end end, town = 'Town'})
    local out = {}
    for _, r in ipairs(e.rows) do out[#out + 1] = r.title end
    return table.concat(out, ' | ')
end
T.whys = function(rule)
    local out = {}
    for _, w in ipairs(T.p.wants) do
        if not rule or w.rule == rule then out[#out + 1] = w.items[1] .. ': ' .. w.why end
    end
    return table.concat(out, ' | ')
end
T.reminds = function()
    local out = {}
    for _, r in ipairs(T.p.reminders) do out[#out + 1] = r.text end
    return table.concat(out, ' | ')
end
T.errors = function()
    local out = {}
    for _, e in ipairs(T.p.errors) do out[#out + 1] = e.rule .. ': ' .. e.err end
    return table.concat(out, ' | ')
end
"""


class GearCase(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua('NS.Gear.register()')
        self.run_lua(ITEMS + HELPERS)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup + f"\nT.plan('{current}')")
        self.assertEqual(self.ev('T.errors()'), '')

    def parts(self, stack):
        return self.ev(f"T.parts('{stack}')")


class WornTests(GearCase):
    def test_what_is_worn_is_kept(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, scores = {[101] = 10}})")
        self.assertEqual(self.parts('A-R|worn|0|5'), '1 keep')

    def test_a_shirt_is_kept_while_worn(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[4] = 106}})")
        self.assertEqual(self.parts('A-R|worn|0|4'), '1 keep')

    def test_the_ammo_slot_is_left_to_the_supplies(self):
        self.run_lua("T.item(2512, 'Rough Arrow', 'INVTYPE_AMMO', 6, 2)")
        self.plan("T.wearer('A', 'HUNTER', {spec = 'Survival', worn = {[0] = 2512}})")
        self.assertEqual(self.parts('A-R|worn|0|0'), '')     # the ammo slot is no holding at all (it repeats the bags' count)


class PutOnTests(GearCase):
    def test_a_better_vest_in_the_bags_gets_put_on(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10, [102] = 12}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev('T.titles()'), 'Put on Good Vest')
        self.assertEqual(self.ev("T.whys('GEAR-03')"), '102: Upgrade for your chest (+20%)')

    def test_a_piece_in_his_holding_bin_is_still_put_on(self):
        # BAG-33a (11-19, Ashgrove's Battering Hammer, bought by hand and held by the bin, never put on)
        if not self.ev("NS.Rules.byId['BAG-33'] ~= nil"):
            self.run_lua(f'assert(loadfile("{(ADDON / "Rules" / "Bag.lua").as_posix()}"))("ArthasForever2", NS)')
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10, [102] = 12}})
            T.s:set('holdBin', 'A-R', {['102'] = {at = 1, by = 'him'}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev('T.titles()'), 'Put on Good Vest')

    def test_any_gain_is_enough_for_a_piece_already_held(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10, [102] = 10.1}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')

    def test_more_armor_breaks_a_tie_of_the_spec_scores(self):
        # GEAR-03a (11-20: "why isn't our app putting these on based on armor alone?"): a level 3 caster's cloth scores 0
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 0, [102] = 0}})
            T.s:set('stats', '101', {mods = {RESISTANCE0_NAME = 2}}); T.s:set('stats', '102', {mods = {RESISTANCE0_NAME = 9}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev("T.whys('GEAR-03')"), '102: Upgrade for your chest: more armor')

    def test_less_armor_never_wins_and_armor_never_beats_a_better_score(self):
        # GEAR-03a: a tie-break only
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 0, [102] = 0}})
            T.s:set('stats', '101', {mods = {RESISTANCE0_NAME = 9}}); T.s:set('stats', '102', {mods = {RESISTANCE0_NAME = 2}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10, [102] = 9.9}})
            T.s:set('stats', '101', {mods = {RESISTANCE0_NAME = 2}}); T.s:set('stats', '102', {mods = {RESISTANCE0_NAME = 500}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_worse_vest_is_spare(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10, [102] = 8}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')
        self.assertEqual(self.ev('T.titles()'), '')

    def test_an_empty_slot_takes_anything(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', bags = {{'102', 1}}, scores = {[102] = 0.5}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev("T.whys('GEAR-03')"), '102: Fills your empty chest')

    def test_a_better_piece_in_the_bank_is_taken_out_to_put_on(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bank = {{'102', 1}}, scores = {[101] = 10, [102] = 12}})")
        self.assertEqual(self.parts('A-R|bank|0|1'), '1 keep take')

    def test_a_lower_level_piece_that_still_beats_what_is_worn_is_put_on(self):
        self.plan("T.wearer('A', 'ROGUE', {level = 40, spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10, [102] = 12}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')


class SlotTests(GearCase):
    """GEAR-15, GEAR-18: the hand it improves most, the weaker ring, as many copies as the slots."""

    def test_a_ring_replaces_the_weaker_one(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[11] = 201, [12] = 202}, bags = {{'203', 1}}, scores = {[201] = 10, [202] = 5, [203] = 8}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev("(NS.Gear.slotFor(T.view, 'A-R', '203'))"), 12)
        self.assertEqual(self.ev("T.whys('GEAR-03')"), '203: Upgrade for your weaker ring (+60%)')

    def test_the_best_two_rings_are_kept_and_the_third_is_spare(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[11] = 201, [12] = 202}, bags = {{'203', 1}, {'204', 1}}, scores = {[201] = 10, [202] = 5, [203] = 8, [204] = 9}})")
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 keep equip')
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_dual_wielders_one_hander_goes_in_the_hand_it_improves_most(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[16] = 301, [17] = 302},
            bags = {{'306', 1}}, scores = {[301] = {10, 4}, [302] = {9, 3}, [306] = {11, 6}}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev("(NS.Gear.slotFor(T.view, 'A-R', '306'))"), 17)
        self.assertEqual(self.ev("T.whys('GEAR-03')"), '306: Upgrade for your off hand (+100%)')

    def test_a_main_hand_item_only_goes_in_the_main_hand(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[16] = 301, [17] = 302},
            bags = {{'303', 1}}, scores = {[301] = {10, 4}, [302] = {9, 3}, [303] = {9, 50}}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_two_one_handers_fill_both_hands_of_a_dual_wielder(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, bags = {{'301', 1}, {'301', 1}},
            scores = {[301] = {10, 4}}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 keep equip')

    def test_a_one_hander_not_weighed_on_the_off_hand_scale_waits(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[16] = 301, [17] = 302},
            bags = {{'306', 1}}, scores = {[301] = {10, 4}, [302] = {9, 3}, [306] = 20}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')
        self.assertEqual(self.ev("T.whys('GEAR-19')"), '306: Not weighed yet: kept until it is')


class StyleTests(GearCase):
    """GEAR-08, GEAR-16: the spec's weapon style; a weapon it does not wield counts as nothing."""

    def test_a_two_hand_spec_puts_a_two_hander_over_a_one_hander_and_shield(self):
        self.plan("""T.wearer('A', 'WARRIOR', {spec = 'Arms', worn = {[16] = 306, [17] = 305},
            bags = {{'304', 1}, {'305', 1}}, scores = {[306] = 50, [305] = 40, [304] = 20}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 hold')
        self.assertEqual(self.parts('A-R|worn|0|17'), '1 keep')

    def test_without_a_spec_a_weapon_is_weighed_like_with_like(self):
        self.plan("""T.item(310, 'Long Sword', 'INVTYPE_WEAPON', 2, 7, {ilvl = 22})
            T.item(311, 'Big Axe', 'INVTYPE_2HWEAPON', 2, 1, {ilvl = 40})
            T.item(306, 'Mace', 'INVTYPE_WEAPON', 2, 4, {ilvl = 20})
            T.wearer('A', 'WARRIOR', {worn = {[16] = 306}, bags = {{'311', 1}, {'310', 1}},
                ofa = {loaded = false}})""")
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 keep equip')
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_caster_puts_a_held_orb_in_the_off_hand(self):
        self.plan("T.wearer('A', 'MAGE', {spec = 'Fire', worn = {[16] = 301}, bags = {{'308', 1}}, scores = {[301] = 10, [308] = 3}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev("(NS.Gear.slotFor(T.view, 'A-R', '308'))"), 17)

    def test_a_caster_with_a_staff_weighs_staves_only(self):
        self.plan("T.wearer('A', 'MAGE', {spec = 'Fire', worn = {[16] = 307}, bags = {{'301', 1}}, scores = {[307] = 10, [301] = 20}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_two_handed_sword_is_no_casters_staff(self):
        self.plan("T.wearer('A', 'MAGE', {spec = 'Fire', bags = {{'304', 1}}, scores = {[304] = 20}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')


class ArmorTests(GearCase):
    """GEAR-05, GEAR-06: any armor the class can wear, never cloth on a class that does not wear it."""

    def test_cloth_never_goes_on_a_non_cloth_class(self):
        self.plan("T.wearer('A', 'PALADIN', {spec = 'Holy', worn = {[5] = 101}, bags = {{'103', 1}}, scores = {[101] = 10, [103] = 30}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_paladin_wears_held_leather_that_scores_better(self):
        self.plan("T.wearer('A', 'PALADIN', {spec = 'Holy', worn = {[5] = 105}, bags = {{'102', 1}}, scores = {[105] = 10, [102] = 30}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')

    def test_a_hunter_wears_mail_from_level_40(self):
        setup = "T.wearer('A', 'HUNTER', {level = %d, spec = 'Survival', worn = {[5] = 101}, bags = {{'105', 1}}, scores = {[101] = 10, [105] = 30}})"
        self.plan(setup % 39)
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')
        self.plan(setup % 40)
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')

    def test_a_piece_for_another_class_is_never_put_on(self):
        # GEAR-05b (11-23: Ashgrove, a shaman, told to put on a "Classes: Rogue" Red Defias Mask)
        self.plan("T.wearer('A', 'PALADIN', {spec = 'Holy', worn = {[5] = 105}, bags = {{'107', 1}}, scores = {[105] = 10, [107] = 30}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')
        self.assertNotIn('Put on', self.ev('T.titles()'))

    def test_a_piece_for_several_classes_goes_on_any_of_them(self):
        # GEAR-05b: "there can be multiple classes listed"
        self.plan("T.wearer('A', 'PALADIN', {spec = 'Holy', worn = {[5] = 105}, bags = {{'108', 1}}, scores = {[105] = 10, [108] = 30}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertFalse(self.ev("NS.Gear.canWear('ROGUE', 20, T.view:get('iteminfo', '108'))"))
        self.assertFalse(self.ev("NS.Gear.ownType('PALADIN', 20, T.view:get('iteminfo', '107'))"))

    def test_a_piece_asking_a_profession_skill_waits_until_he_has_it(self):
        # GEAR-05c (11-27, Sparkwright: "i can't wear these because they require engineering 100. we can hold onto them i
        # guess until i hit that but you need to factor in profession required gear")
        self.plan("T.wearer('A', 'MAGE', {spec = 'Frost', worn = {}, bags = {{'110', 1}}, scores = {[110] = 30}, "
                  "skills = {Engineering = {rank = 80, max = 150}}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep bank')                 # kept for later, in the bank
        self.assertNotIn('Put on', self.ev('T.titles()'))
        self.assertEqual(self.ev("T.whys('BANK-21-gear')"), '110: For Engineering 100: waits in the bank')
        self.plan("T.wearer('A', 'MAGE', {spec = 'Frost', worn = {}, bags = {{'110', 1}}, scores = {[110] = 30}, "
                  "skills = {Engineering = {rank = 100, max = 150}}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')                # 100: on it goes
        info = "T.view:get('iteminfo', '110')"
        self.assertFalse(self.ev(f"NS.Gear.canWear('MAGE', 30, {info}, {{Tailoring = {{rank = 150}}}})"))   # not his
        self.assertTrue(self.ev(f"NS.Gear.canWear('MAGE', 30, {info}, {{Engineering = {{rank = 10}}}})"))
        self.assertEqual(self.ev(f"NS.Gear.skillNeed({{Engineering = {{rank = 10}}}}, {info})"), 'short')
        self.assertIsNone(self.ev(f"NS.Gear.skillNeed(nil, {info})"))                # skills not read: no guess

    def test_a_piece_for_a_profession_he_has_not_is_not_his_gear(self):
        # GEAR-05c: "on a character without that profession it is not his gear"
        self.plan("T.wearer('A', 'MAGE', {spec = 'Frost', worn = {}, bags = {{'110', 1}}, scores = {[110] = 30}, "
                  "skills = {Tailoring = {rank = 100, max = 150}}})")
        self.assertNotIn('Put on', self.ev('T.titles()'))
        self.assertEqual(self.ev("T.whys('BANK-21-gear')"), '')

    def test_a_shield_is_only_for_a_shield_class(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', bags = {{'305', 1}}, scores = {[305] = 20}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')


class LaterTests(GearCase):
    """BANK-21: gear for a later level waits in the bank; once wearable it comes out to be put on."""

    def test_gear_for_a_later_level_goes_in_the_bank_without_a_put_on(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'401', 1}}, scores = {[101] = 10, [401] = 20}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep bank')
        self.assertNotIn('Put on', self.ev('T.titles()'))
        self.assertEqual(self.ev("T.whys('BANK-21-gear')"), '401: For level 25: waits in the bank')

    def test_gear_for_a_later_level_in_the_bank_stays_there(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bank = {{'401', 1}}, scores = {[101] = 10, [401] = 20}})")
        self.assertEqual(self.parts('A-R|bank|0|1'), '1 keep')
        self.assertEqual(self.ev('T.titles()'), '')

    def test_once_wearable_it_is_taken_from_the_bank_to_put_on(self):
        self.plan("T.wearer('A', 'ROGUE', {level = 25, spec = 'Combat', worn = {[5] = 101}, bank = {{'401', 1}}, scores = {[101] = 10, [401] = 20}})")
        self.assertEqual(self.parts('A-R|bank|0|1'), '1 keep take')

    def test_only_the_best_later_copy_is_kept(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'401', 1}, {'402', 1}},
            scores = {[101] = 10, [401] = 20, [402] = 15}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep bank')
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 hold')

    def test_a_later_piece_no_better_than_what_goes_on_now_is_spare(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}, {'401', 1}},
            scores = {[101] = 10, [102] = 25, [401] = 20}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 hold')


class UnweighedTests(GearCase):
    """GEAR-19, Q-BANK-09: a piece not weighed yet is never sold on a guess."""

    def test_a_piece_not_weighed_yet_is_kept_where_it_is(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 10}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')

    def test_nothing_is_weighed_before_oneforall_is_read(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', ofa = false, worn = {[5] = 101}, bags = {{'102', 1}}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')
        self.assertEqual(self.ev('T.titles()'), '')

    def test_a_one_slot_piece_keeps_one_unweighed_copy(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}, {'102', 1}}, scores = {[101] = 10}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')
        self.assertEqual(self.parts('A-R|bags|0|2'), '1 hold')

    def test_a_worn_piece_not_weighed_holds_its_slot_back(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[102] = 12}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')

    def test_worn_gear_never_read_holds_every_slot_back(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = false, bags = {{'102', 1}}, scores = {[102] = 12}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')

    def test_an_item_not_loaded_decides_nothing(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', bags = {{'999', 1}}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_spec_changed_since_it_was_weighed_weighs_nothing(self):
        # weighed on Combat's weights, Assassination picked since
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Assassination', worn = {[5] = 101}, bags = {{'102', 1}},
            scaleTree = 2, scores = {[101] = 10, [102] = 5}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')


class WeaponSkillTests(GearCase):
    """GEAR-07: a better weapon of a kind not learned is kept, and the lesson is a reminder."""

    def test_a_better_mace_not_learned_is_kept_with_a_reminder(self):
        self.plan("""T.s:set('trainer', 1234, {name = 'Woo Ping', place = {wx = 5, wy = 5}, services = {{name = 'One-Handed Maces', cost = 1000}}})
            T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[16] = 301, [17] = 302}, bags = {{'306', 1}},
                prof = {Daggers = true, ['Dual Wield'] = true}, scores = {[301] = {10, 4}, [302] = {9, 3}, [306] = {30, 12}}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')
        self.assertEqual(self.ev('T.reminds()'), 'Learn One-Handed Maces')
        self.assertEqual(self.ev('T.p.reminders[1].place.npc'), 1234)
        self.assertNotIn('Put on', self.ev('T.titles()'))

    def test_with_no_weapon_master_read_the_guides_one_that_teaches_it(self):
        # 11-16: "send me to the weapon master location when i click the todo button, it it definietly not 'here'"
        self.plan("""
            T.s:addRef('guide.npcs', {[11865] = {'Buliwyf Stonehand', 'A', 1, 61.2, 89.5}, [11867] = {'Woo Ping', 'A', 1, 57, 57}}, 'guide')
            T.s:addRef('guide.trainers', {[11865] = {'weapon', 'One-Handed Maces', 'Two-Handed Maces'}, [11867] = {'weapon', 'Daggers'}}, 'guide')
            T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[16] = 301, [17] = 302}, bags = {{'306', 1}},
                prof = {Daggers = true, ['Dual Wield'] = true}, scores = {[301] = {10, 4}, [302] = {9, 3}, [306] = {30, 12}}})""")
        self.assertEqual(self.ev('T.reminds()'), 'Learn One-Handed Maces')
        self.assertEqual(self.ev('T.p.reminders[1].place.kind'), 'trainer')
        self.assertEqual(self.ev('#T.p.reminders[1].place.npcs'), 1)                # only the one that teaches it
        self.assertEqual(self.ev('T.p.reminders[1].place.npcs[1]'), 11865)

    def test_once_learned_it_is_put_on(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[16] = 301, [17] = 302}, bags = {{'306', 1}},
                prof = {Daggers = true, ['One-Handed Maces'] = true, ['Dual Wield'] = true}, scores = {[301] = {10, 4}, [302] = {9, 3}, [306] = {30, 12}}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev('T.reminds()'), '')


class ToolTests(GearCase):
    """GEAR-34, Q-ITEM-20: a profession tool is never gear."""

    def test_the_spanner_is_never_a_gear_upgrade(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[16] = 301}, bags = {{'6219', 1}}, scores = {[301] = 10, [6219] = 90}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_fishing_pole_in_the_hands_holds_the_weapon_without_a_put_on(self):
        self.plan("T.wearer('A', 'WARRIOR', {spec = 'Arms', worn = {[16] = 6256}, bags = {{'304', 1}}, scores = {[304] = 20}})")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep')
        self.assertEqual(self.parts('A-R|worn|0|16'), '1 keep')
        self.assertEqual(self.ev('T.titles()'), '')


class FallbackTests(GearCase):
    """GEAR-13: without OneForAll, item level, quality and the spec's weights."""

    def test_without_oneforall_gear_goes_by_item_level_and_quality(self):
        self.plan("""T.s:set('stats', '101', {}); T.s:set('stats', '102', {})
            T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}},
                ofa = {loaded = false}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev('T.reminds()'), 'OneForAll is missing')

    def test_the_specs_weights_count_without_oneforall(self):
        self.plan("""T.item(503, 'Plain Boots', 'INVTYPE_FEET', 4, 2, {ilvl = 20})
            T.item(504, 'Boots of the Monkey', 'INVTYPE_FEET', 4, 2, {ilvl = 18})
            T.s:set('stats', '503', {}); T.s:set('stats', '504', {agi = 5})
            T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[8] = 503}, bags = {{'504', 1}},
                ofa = {loaded = false}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')

    def test_a_grey_counts_ten_less(self):
        self.plan("""T.item(505, 'Worn Boots', 'INVTYPE_FEET', 4, 2, {ilvl = 25, q = 0})
            T.item(506, 'Boots', 'INVTYPE_FEET', 4, 2, {ilvl = 18, q = 1})
            T.s:set('stats', '505', {}); T.s:set('stats', '506', {})
            T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[8] = 505}, bags = {{'506', 1}},
                ofa = {loaded = false}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')


class NoticeTests(GearCase):
    """GEAR-12: "Pick your spec" while no spec is known (none picked, no talents spent); OneForAll missing."""

    def test_pick_your_spec_when_none_is_picked(self):
        self.plan("T.wearer('A', 'ROGUE', {})")
        self.assertEqual(self.ev('T.reminds()'), 'Pick your spec')
        self.assertEqual(self.ev('T.p.reminders[1].kind'), 'spec')
        self.assertEqual(self.ev('T.p.reminders[1].tier'), 'must')

    def test_oneforalls_talent_read_is_the_spec_without_a_pick(self):
        # GEAR-09a (11-18: "some how oneforall already knew my spec")
        self.plan("""T.wearer('A', 'ROGUE', {tree = 2, worn = {[5] = 101}, bags = {{'102', 1}},
            scores = {[101] = 10, [102] = 12}})""")
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.ev('T.reminds()'), '')
        self.assertEqual(self.ev("NS.Gear.wearer(T.view, 'A-R').spec"), 'Combat')

    def test_a_pick_here_wins_over_oneforalls_read(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Subtlety', tree = 2})")
        self.assertEqual(self.ev("NS.Gear.wearer(T.view, 'A-R').spec"), 'Subtlety')
        self.assertEqual(self.ev("NS.Gear.wearer(T.view, 'A-R').scale"), 'ofa:ROGUE:3:20')

    def test_no_notice_when_all_is_set(self):
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat'})")
        self.assertEqual(self.ev('T.reminds()'), '')


class MailTests(GearCase):
    """MAIL-09 (gear), GEAR-28: a spare goes to the playing character it upgrades, while it beats what
    that one wears and never when that one already holds one."""

    TWO = """T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1, %s}}, scores = {[101] = 20, [102] = 15}})
        T.wearer('B', 'DRUID', {spec = 'Balance', worn = {[5] = 101}, %s scores = {[101] = 10, [102] = 18}})"""

    def test_a_spare_that_beats_what_another_wears_is_mailed_to_it(self):
        self.plan(self.TWO % ('nil', ''))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 mail B-R')
        self.assertEqual(self.ev('T.titles()'), 'Mail B (1)')
        self.assertEqual(self.ev("T.whys('MAIL-09-gear')"), "102: Upgrade for B's chest (+80%)")
        self.plan('', current='B-R')
        self.assertEqual(self.ev('T.titles()'), 'Log into A')

    def test_never_when_the_wearer_already_holds_one(self):
        self.plan(self.TWO % ('nil', "bank = {{'102', 1}},"))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_bound_spare_is_never_mailed(self):
        self.plan(self.TWO % ('true', ''))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_nothing_is_mailed_to_a_resting_character(self):
        self.plan(self.TWO % ('nil', 'resting = true,'))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_what_the_holder_puts_on_itself_stays(self):
        self.plan(self.TWO.replace('[102] = 15', '[102] = 25') % ('nil', ''))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 keep equip')

    def test_a_piece_above_the_receivers_level_is_not_mailed(self):
        self.plan("T.item(102, 'Good Vest', 'INVTYPE_CHEST', 4, 2, {ilvl = 15, req = 10})\n"
                  + self.TWO % ('nil', 'level = 8,'))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_a_piece_not_weighed_for_the_receiver_is_not_mailed(self):
        self.plan(self.TWO.replace('[102] = 18', '') % ('nil', ''))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 hold')

    def test_the_receivers_own_upgrade_goes_on_first(self):
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}, bags = {{'102', 1}}, scores = {[101] = 20, [102] = 15}})
            T.wearer('B', 'DRUID', {spec = 'Balance', worn = {[5] = 101}, bags = {{'401', 1}}, level = 25,
                scores = {[101] = 10, [401] = 12, [102] = 18}})""", current='B-R')
        self.assertEqual(self.parts('B-R|bags|0|1'), '1 keep equip')
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 mail B-R')
        self.assertEqual(self.ev('T.titles()'), 'Put on Later Vest | Log into A')


class OrderTests(GearCase):
    def test_weapons_first_then_the_biggest_upgrade(self):
        """GEAR-17: the put-ons are wanted in that order."""
        self.plan("""T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[5] = 101, [8] = 502, [16] = 301, [17] = 302},
            bags = {{'102', 1}, {'501', 1}, {'309', 1}},
            scores = {[101] = 10, [102] = 11, [502] = 10, [501] = 15, [301] = {10, 4}, [302] = {9, 3}, [309] = {10.5, 3.1}}})""")
        self.assertEqual(self.ev("(function() local o = {} for _, w in ipairs(T.p.wants) do if w.rule == 'GEAR-03' then o[#o+1] = w.items[1] end end return table.concat(o, ' ') end)()"),
                         '309 501 102')


    def test_a_wand_before_every_other_piece_for_a_wand_class(self):
        """GEAR-17a (11-27: "wands are extremely important for classes who can equip them, this is the #1 gear priority
        for upgrades"; "First within gear only"): the wand first, ahead of a bigger staff upgrade."""
        self.plan("""T.wearer('A', 'MAGE', {spec = 'Frost', worn = {[16] = 307, [18] = 901},
            bags = {{'311', 1}, {'902', 1}, {'103', 1}},
            scores = {[307] = 10, [311] = 20, [901] = 10, [902] = 12, [103] = 30}})""")
        self.assertEqual(self.ev("(function() local o = {} for _, w in ipairs(T.p.wants) do if w.rule == 'GEAR-03' then o[#o+1] = w.items[1] end end return table.concat(o, ' ') end)()"),
                         '902 311 103')
        self.assertTrue(self.ev("NS.Gear.isWandSlot(18, 'MAGE')"))
        self.assertFalse(self.ev("NS.Gear.isWandSlot(18, 'HUNTER')"))                # a hunter's bow is no wand


class ApiTests(GearCase):
    def test_the_slot_is_checked_again_at_the_moment_of_acting(self):
        """GEAR-10: once the ring is on, it is no longer a piece to put on."""
        self.plan("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[11] = 201, [12] = 202}, bags = {{'203', 1}}, scores = {[201] = 10, [202] = 5, [203] = 8}})")
        self.assertEqual(self.ev("(NS.Gear.slotFor(T.s:view(), 'A-R', '203'))"), 12)
        self.run_lua("T.s:set('equipped', 'A-R', {[11] = {item = '201'}, [12] = {item = '203'}}); T.s:set('bags', 'A-R', T.container({{'202', 1}}))")
        self.assertIsNone(self.ev("(NS.Gear.slotFor(T.s:view(), 'A-R', '203'))"))

    def test_upgrade_for_names_who_a_piece_helps(self):
        self.plan(MailTests.TWO % ('nil', ''))
        out = self.ev("(function() local o = {} for _, u in ipairs(NS.Gear.upgradeFor(T.s:view(), '102')) do o[#o+1] = u.char .. ' ' .. tostring(u.pct) .. ' ' .. tostring(u.from) end return table.concat(o, ', ') end)()")
        self.assertEqual(out, 'B-R 80 A-R')

    def test_loot_that_beats_what_is_worn_is_an_upgrade(self):
        """BAG-19b (11-19: "quest items, gear upgrades first"): the bags-full window takes it before richer loot."""
        self.run_lua("T.wearer('A', 'ROGUE', {spec = 'Combat', worn = {[5] = 101}})")
        up = lambda item: self.ev(f"(NS.Gear.lootUpgrade(T.s:view(), 'A-R', '{item}'))")
        self.assertEqual(up(102), 'chest')                       # a better vest
        self.assertEqual(up(501), 'feet')                        # an empty slot
        self.assertIsNone(up(105))                               # level 30
        self.assertIsNone(up(103))                               # cloth on a rogue
        self.run_lua("T.s:set('equipped', 'A-R', {[5] = {item = '102'}})")
        self.assertIsNone(up(101))                               # worse than what is worn

    def test_the_same_facts_give_the_same_plan(self):
        setup = """T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, worn = {[5] = 101, [11] = 201, [12] = 202, [16] = 301},
            bags = {{'102', 1}, {'203', 1}, {'204', 1}, {'306', 1}, {'401', 1}},
            scores = {[101] = 10, [102] = 12, [201] = 3, [202] = 4, [203] = 5, [204] = 6, [301] = {10, 4}, [306] = {8, 7}, [401] = 30}})
            T.wearer('B', 'DRUID', {spec = 'Balance', worn = {[5] = 101}, scores = {[101] = 10, [102] = 18}})"""
        self.plan(setup)
        first = self.ev('NS.Planner.digest(T.p)')
        self.run_lua("T.plan('A-R')")
        self.assertEqual(self.ev('NS.Planner.digest(T.p)'), first)



# The house (GEAR-22..33): a piece the house lists is a feed row (the last scan's cheapest, still listed then)
# and one of the character's candidates, as Game/Value.lua's cheap pass writes them (gearCands).
HOUSE = """
-- pieces for level 18 (GEAR-20: one more than 5 levels under the wearer is never bought)
T.item(501, 'Boots', 'INVTYPE_FEET', 4, 2, {req = 18}); T.item(503, 'Fine Boots', 'INVTYPE_FEET', 4, 2, {req = 18})
T.item(504, 'Cheap Boots', 'INVTYPE_FEET', 4, 2, {req = 18}); T.item(505, 'Held Boots', 'INVTYPE_FEET', 4, 2, {req = 18})
T.item(601, 'Later Boots', 'INVTYPE_FEET', 4, 2, {req = 25}); T.item(102, 'Good Vest', 'INVTYPE_CHEST', 4, 2, {ilvl = 15, req = 18})
T.item(403, 'Far Vest', 'INVTYPE_CHEST', 4, 2, {req = 30}); T.item(404, 'House Vest', 'INVTYPE_CHEST', 4, 2, {req = 18})
T.item(103, 'Cloth Robe', 'INVTYPE_ROBE', 4, 1, {req = 18}); T.item(309, 'Sword', 'INVTYPE_WEAPON', 2, 7, {req = 18})
T.item(303, 'Main Sword', 'INVTYPE_WEAPONMAINHAND', 2, 7, {req = 18}); T.item(304, 'Greatsword', 'INVTYPE_2HWEAPON', 2, 8, {req = 18})
T.item(306, 'Mace', 'INVTYPE_WEAPON', 2, 4, {req = 18}); T.item(301, 'Dagger', 'INVTYPE_WEAPON', 2, 15, {req = 18})
T.feed = {}
T.s:addRef('prices', T.feed)
T.list = function(char, item, price, o)
    o = o or {}
    T.feed[tostring(item)] = {low7 = o.usual or price, last = price, qty = o.qty or 1, v = 10, at = 1000}
    local c = T.s:get('gearCands', char)
    local items = {}
    for i, k in ipairs(c and c.items or {}) do items[i] = k end
    items[#items + 1] = tostring(item)
    T.s:set('gearCands', char, {items = items})
end
T.buys = function()
    local o = {}
    for _, w in ipairs(T.p.wants) do
        if w.rule == 'GEAR-22' then
            local s = w.sources and w.sources[1]
            o[#o + 1] = w.char:match('^[^-]+') .. ' ' .. w.items[1] .. ' x' .. w.count .. ' ' .. w.tier
                .. (s and (' ' .. s.kind .. (s.guess and ' guess' or '') .. (s.waiting and ' waiting' or '')) or ' -')
        end
    end
    return table.concat(o, ' | ')
end
T.buy = function(item)
    for _, w in ipairs(T.p.wants) do if w.rule == 'GEAR-22' and w.items[1] == tostring(item) then return w end end
end
"""


class HouseCase(GearCase):
    def setUp(self):
        super().setUp()
        self.run_lua(HOUSE)

    def buys(self):
        return self.ev('T.buys()')

    def want(self, item, field):
        return self.ev(f"T.buy('{item}').{field}")

    # A rogue at level 20 in Old Boots (10 on its scale), 1g to spend: a piece may take 24s 90c, a weapon 49s 80c.
    ROGUE = "T.wearer('A', 'ROGUE', {spec = 'Combat', money = 100000, worn = {[8] = 502}, scores = {[502] = 10, %s}})"


class HouseBuyTests(HouseCase):
    """GEAR-22, GEAR-02, GEAR-33: the house's best piece for a slot is bought to wear."""

    def test_a_better_piece_at_the_house_is_bought_to_wear(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), 'A 501 x1 gear house guess')
        self.assertEqual(self.want(501, 'rowTitle'), 'Buy Boots to wear (+100%, feet)')
        self.assertIn('Gear for your level: +100% over your feet', self.want(501, 'why'))
        self.assertIn('checked at the house first', self.want(501, 'why'))
        self.assertIn('Boots', self.ev('T.titles()'))

    def test_a_wand_leads_the_gear_step(self):
        # GEAR-17a: bought first of the gear step, whatever rule wants the rest
        self.plan("""T.item(902, 'Fine Wand', 'INVTYPE_RANGEDRIGHT', 2, 19, {req = 18})
            T.item(311, 'Better Staff', 'INVTYPE_2HWEAPON', 2, 10, {req = 18})
            T.list('A-R', 902, 3000); T.list('A-R', 311, 3000)
            T.wearer('A', 'MAGE', {spec = 'Frost', money = 100000, worn = {[16] = 307, [18] = 901},
                scores = {[307] = 10, [311] = 20, [901] = 10, [902] = 13}})""")
        self.assertTrue(self.want(902, 'lead'))
        self.assertIsNone(self.want(311, 'lead'))
        first = self.ev("(function() for _, w in ipairs(T.p.wants) do if w.tier == 'gear' and w.rule == 'GEAR-22' then "
                        "return w.items[1] end end end)()")
        self.assertEqual(first, '902')

    def test_a_small_upgrade_is_not_bought(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE % '[501] = 14')            # +40%, under the 50%
        self.assertEqual(self.buys(), '')
        self.plan("T.s:set('settings', 'A-R', {spec = 'Combat', minUpgrade = 30})")    # GEAR-02: a setting
        self.assertEqual(self.buys(), 'A 501 x1 gear house guess')

    def test_an_empty_slot_takes_anything(self):
        self.plan("T.list('A-R', 501, 5000)\nT.wearer('A', 'ROGUE', {spec = 'Combat', money = 100000, scores = {[501] = 1}})")
        self.assertEqual(self.want(501, 'rowTitle'), 'Buy Boots to wear (empty feet)')

    def test_of_the_best_the_cheapest_within_five_percent(self):
        self.plan("""T.list('A-R', 501, 9000); T.list('A-R', 503, 5000); T.list('A-R', 504, 1000)
            """ + self.ROGUE % '[501] = 20, [503] = 19.5, [504] = 18')
        self.assertEqual(self.buys(), 'A 503 x1 gear house guess')

    def test_a_piece_takes_at_most_a_quarter_of_the_spare_gold_a_weapon_half(self):
        self.plan("T.item(502, 'Old Boots', 'INVTYPE_FEET', 4, 2, {req = 18}); T.list('A-R', 501, 30000)\n"
                  + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), '')
        self.plan("""T.list('A-R', 304, 30000)
            T.wearer('A', 'WARRIOR', {spec = 'Arms', money = 100000, scores = {[304] = 30}})""")
        self.assertEqual(self.buys(), 'A 304 x1 gear house guess')
        self.assertEqual(self.want(304, 'equipSlot'), 16)

    def test_an_outgrown_slot_takes_half_the_spare_gold(self):
        # GEAR-22b (11-19, "2. yes up the gold for old armor"): Old Boots at level 15 on a level-20 rogue
        self.plan("T.item(502, 'Old Boots', 'INVTYPE_FEET', 4, 2, {req = 15}); T.list('A-R', 501, 30000)\n"
                  + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), 'A 501 x1 gear house guess')                        # 30s: under 49s 80c
        self.plan("T.item(502, 'Old Boots', 'INVTYPE_FEET', 4, 2, {req = 16})")             # 4 levels under: a quarter
        self.assertEqual(self.buys(), '')
        self.plan("T.item(502, 'Old Boots', 'INVTYPE_FEET', 4, 2, {req = 15}); T.list('A-R', 501, 60000)")
        self.assertEqual(self.buys(), '')                                                  # over half: no

    def test_a_weapon_counts_from_25_percent(self):
        # GEAR-02a (11-19: "as far as weapon yes 25% is fine"): armor keeps 50%
        self.plan("""T.list('A-R', 304, 5000)
            T.wearer('A', 'WARRIOR', {spec = 'Arms', money = 100000, worn = {[16] = 306}, scores = {[306] = 20, [304] = 26}})""")
        self.assertEqual(self.buys(), 'A 304 x1 gear house guess')                        # +30%
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE % '[501] = 13')                  # boots +30%: no
        self.assertEqual(self.buys(), '')

    def test_a_weapon_over_its_share_of_the_gold_shows_held_and_is_never_paid_for(self):
        # GEAR-22a (11-19: "show it greyed with its price instead of hiding it")
        self.plan("""T.list('A-R', 304, 70000)
            T.wearer('A', 'WARRIOR', {spec = 'Arms', money = 100000, worn = {[16] = 306}, scores = {[306] = 20, [304] = 30}})""")
        self.assertEqual(self.buys(), 'A 304 x1 gear house guess waiting')
        self.assertIn('a weapon may take half your spare gold', self.want(304, 'why'))
        self.assertTrue(self.ev("T.buy('304').sources[1].hold"))
        self.assertEqual(self.ev('#T.p.gold'), 0)                                            # no gold mailed for it

    def test_never_more_than_fifteen_percent_over_the_usual_price(self):
        # AH-43: usually 10s; the cheapest listed at 12s is over the 11s 50c a need pays
        self.plan("T.list('A-R', 501, 1200, {usual = 1000})\n" + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), '')
        self.plan("T.list('A-R', 501, 1100, {usual = 1000})")
        self.assertEqual(self.want(501, 'limit'), 1150)                # the house pays no more at the press

    def test_only_its_own_armor_type(self):
        self.plan("T.list('A-R', 103, 1000)\nT.wearer('A', 'ROGUE', {spec = 'Combat', money = 100000, worn = {[5] = 101}, scores = {[101] = 10, [103] = 50}})")
        self.assertEqual(self.buys(), '')

    def test_a_weapon_of_a_kind_not_learned_is_still_bought(self):
        # GEAR-07 ("is still a pick: the weapon master's fee is saved for, and it is put on once learned"; 11-17
        # "yes to your settled 7"): once held, GEAR-07's "Learn X" row and its fee follow
        self.plan("""T.list('A-R', 306, 1000)
            T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, money = 100000, worn = {[16] = 301, [17] = 302},
                prof = {Daggers = true, ['Dual Wield'] = true}, scores = {[301] = {10, 4}, [302] = {9, 3}, [306] = {30, 12}}})""")
        self.assertEqual(self.buys(), 'A 306 x2 gear house guess')

    def test_an_off_hand_waits_for_dual_wield(self):
        # Dual Wield is a class lesson, not a weapon kind
        self.plan("""T.list('A-R', 306, 1000)
            T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, money = 100000, worn = {[16] = 301},
                prof = {Daggers = true, Swords = true}, scores = {[301] = {10, 4}, [306] = {9, 12}}})""")
        self.assertEqual(self.buys(), '')                               # nor its unlearned Maces

    def test_nothing_is_bought_before_the_spec_is_known(self):
        # no pick and no talents spent: OneForAll weighs on its leveling curve, but the weapon style is unknown
        self.plan("""T.list('A-R', 501, 5000)
            T.wearer('A', 'ROGUE', {money = 100000, worn = {[8] = 502}, scores = {[502] = 10, [501] = 20}})""")
        self.assertEqual(self.buys(), '')

    def test_oneforalls_talent_read_is_enough_to_buy(self):
        self.plan("""T.list('A-R', 501, 5000)
            T.wearer('A', 'ROGUE', {tree = 2, money = 100000, worn = {[8] = 502}, scores = {[502] = 10, [501] = 20}})""")
        self.assertEqual(self.buys(), 'A 501 x1 gear house guess')

    def test_a_resting_character_buys_nothing(self):
        self.plan("T.list('A-R', 501, 5000)\nT.wearer('A', 'ROGUE', {spec = 'Combat', resting = true, money = 100000, worn = {[8] = 502}, scores = {[502] = 10, [501] = 20}})")
        self.assertEqual(self.buys(), '')

    def test_a_piece_not_weighed_is_never_bought(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE % '[504] = 1')
        self.assertEqual(self.buys(), '')


class HouseCheckTests(HouseCase):
    """AH-29, AH-30, AH-51, AH-54, CITY-21: the house's own word decides; a guess is said to be one."""

    def test_the_house_having_none_at_its_price_gives_way_to_the_next_best(self):
        self.plan("""T.list('A-R', 501, 5000); T.list('A-R', 503, 5000)
            T.s:set('houseCheck', 'M|501', {at = 1000, levels = {}})
            """ + self.ROGUE % '[501] = 20, [503] = 16')
        self.assertEqual(self.buys(), 'A 503 x1 gear house guess')

    def test_a_price_the_house_checked_within_the_hour_is_no_guess(self):
        self.plan("""T.list('A-R', 501, 5000)
            T.s:set('houseCheck', 'M|501', {at = 1000, levels = {{price = 4000, qty = 1}}})
            """ + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), 'A 501 x1 gear house')
        self.assertEqual(self.ev("T.buy('501').sources[1].cost"), 4000)

    def test_a_guessed_buy_is_a_trip_only_near_the_house(self):
        # GEAR-32 with CITY-21's 150 yd (11-17: "yes no guessing please. and 150 sounds good")
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE % '[501] = 20')
        rows = """(function(yd)
            T.s:set('place', 'house', {{wx = yd, wy = 0}})
            local e = NS.Errands.build(T.p, T.view, {char = 'A-R', here = {wx = 0, wy = 0}, town = 'Town',
                dist = function(a, b) if a and b and a.wx and b.wx then return math.abs(a.wx - b.wx) end end})
            local o = {}
            for _, r in ipairs(e.rows) do o[#o + 1] = r.kind .. ' [' .. tostring(r.grey) .. ']' end
            return table.concat(o, ' | ')
        end)(%d)"""
        self.assertEqual(self.ev(rows % 200), "house-buy [Checked when you're next at the house]")
        self.assertEqual(self.ev(rows % 100), 'house-buy [nil]')

    def test_a_piece_passed_at_the_house_this_visit_gives_way(self):
        self.plan("""T.list('A-R', 501, 5000); T.list('A-R', 503, 5000)
            T.s:set('houseVisit', 'A-R', {passed = {['501'] = {kind = 'buy', why = 'too dear'}}})
            """ + self.ROGUE % '[501] = 20, [503] = 16')
        self.assertEqual(self.buys(), 'A 503 x1 gear house guess')


class NeverTwiceTests(HouseCase):
    """GEAR-28, GEAR-29: a held piece covers its slot, whatever its name; a slot bought for rests."""

    def test_a_held_upgrade_covers_the_slot(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE.replace('worn = {[8] = 502}', "worn = {[8] = 502}, bank = {{'505', 1}}")
                  % '[501] = 20, [505] = 12')
        self.assertEqual(self.buys(), '')

    def test_a_piece_on_its_way_covers_the_slot(self):
        # AH-48: a won auction is held at once, on its way by mail
        self.plan("""T.list('A-R', 501, 5000)
            """ + self.ROGUE % '[501] = 20, [505] = 12' + """
            T.s:set('transit', 'A-R', {{item = '505', count = 1, from = 'house', how = 'bought'}})""")
        self.assertEqual(self.buys(), '')

    def test_a_held_piece_not_weighed_covers_the_slot(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE.replace('worn = {[8] = 502}', "worn = {[8] = 502}, bags = {{'505', 1}}")
                  % '[501] = 20')
        self.assertEqual(self.buys(), '')

    def test_a_held_piece_for_a_later_level_covers_the_slot_whatever_it_weighs(self):
        # 11-15: "she already bought a different named pair of gloves for when she hits level 24"
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE.replace('worn = {[8] = 502}', "worn = {[8] = 502}, bank = {{'601', 1}}")
                  % '[501] = 20, [601] = 5')
        self.assertEqual(self.buys(), '')

    def test_a_ring_held_for_later_covers_one_ring_slot(self):
        # the other ring slot may still be bought for, once
        self.plan("""T.item(205, 'Later Ring', 'INVTYPE_FINGER', 4, 0, {req = 25}); T.item(206, 'House Ring', 'INVTYPE_FINGER', 4, 0, {req = 18})
            T.list('A-R', 206, 1000)
            T.wearer('A', 'ROGUE', {spec = 'Combat', money = 100000, worn = {[11] = 201, [12] = 202}, bank = {{'205', 1}},
                scores = {[201] = 10, [202] = 5, [205] = 3, [206] = 20}})""")
        self.assertEqual(self.buys(), 'A 206 x1 gear house guess')
        self.assertEqual(self.want(206, 'equipSlot'), 12)

    def test_a_held_item_not_loaded_buys_nothing(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE.replace('worn = {[8] = 502}', "worn = {[8] = 502}, bags = {{'999', 1}}")
                  % '[501] = 20')
        self.assertEqual(self.buys(), '')

    def test_a_slot_bought_for_rests_until_two_levels_past_the_piece(self):
        # GEAR-29 (11-15: "kept appearing on her todo after she bought 1. so now she has multiples")
        rest = "T.s:set('gearBought', 'A-R', {['601'] = {slots = {8}, req = 20, n = 1}})\n"
        self.plan("T.list('A-R', 501, 5000)\n" + rest + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), '')
        self.plan(rest + self.ROGUE.replace("spec = 'Combat',", "spec = 'Combat', level = 22,") % '[501] = 20')
        self.assertEqual(self.buys(), 'A 501 x1 gear house guess')

    def test_a_spare_another_character_mails_covers_the_slot(self):
        self.plan("T.list('B-R', 404, 1000)\n" + MailTests.TWO.replace('[102] = 18', '[102] = 18, [404] = 30') % ('nil', ''))
        self.assertEqual(self.parts('A-R|bags|0|1'), '1 mail B-R')
        self.assertEqual(self.buys(), '')

    def test_the_bought_piece_is_never_bought_again(self):
        self.plan("T.list('A-R', 501, 5000)\n" + self.ROGUE % '[501] = 20')
        self.assertEqual(self.buys(), 'A 501 x1 gear house guess')
        self.plan("T.s:set('transit', 'A-R', {{item = '501', count = 1, from = 'house', how = 'bought'}})")
        self.assertEqual(self.buys(), '')


class HandsTests(HouseCase):
    """GEAR-27, GEAR-15: a dual wielder's one-hander best for both hands is bought twice; a main-hand
    piece only for the main hand."""
    DUAL = """T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, money = 100000, worn = {[16] = 301, [17] = 302},
        scores = {[301] = {10, 4}, [302] = {9, 3}, %s}})"""

    def test_a_one_hander_best_for_both_hands_is_bought_twice(self):
        # 11-13: "does it consider i can dual wield maces as a rogue? why didn't it have me buy 2 of them?"
        self.plan("T.list('A-R', 309, 1000, {qty = 3})\n" + self.DUAL % '[309] = {30, 12}')
        self.assertEqual(self.buys(), 'A 309 x2 gear house guess')
        self.assertEqual(self.want(309, 'rowTitle'), 'Buy 2 Sword to wear (+200%, both hands)')

    def test_the_second_is_still_bought_once_the_first_is_on_its_way(self):
        self.plan("T.list('A-R', 309, 1000, {qty = 3})\n" + self.DUAL % '[309] = {30, 12}' + """
            T.s:set('transit', 'A-R', {{item = '309', count = 1, from = 'house', how = 'bought'}})""")
        self.assertEqual(self.buys(), 'A 309 x1 gear house guess')

    def test_a_unique_one_hander_is_bought_once(self):
        self.plan("T.s:set('item', '309', {unique = true})\nT.list('A-R', 309, 1000, {qty = 3})\n" + self.DUAL % '[309] = {30, 12}')
        self.assertEqual(self.buys(), 'A 309 x1 gear house guess')

    def test_a_main_hand_piece_only_goes_in_the_main_hand(self):
        self.plan("T.list('A-R', 303, 1000)\n" + self.DUAL % '[303] = {30, 12}')
        self.assertEqual(self.buys(), 'A 303 x1 gear house guess')
        self.assertEqual(self.want(303, 'equipSlot'), 16)
        self.assertEqual(self.want(303, 'rowTitle'), 'Buy Main Sword to wear (+200%, main hand)')


class AheadTests(HouseCase):
    """GEAR-23, MONEY-17: gear for a later level is getting ahead; only where nothing at this level is an
    upgrade, the nearest level the house has one for."""
    VEST = "T.wearer('A', 'ROGUE', {spec = 'Combat', money = 100000, worn = {[5] = 101}, scores = {[101] = 10, %s}})"

    def test_with_no_upgrade_now_the_nearest_later_level(self):
        self.plan("T.list('A-R', 401, 1000); T.list('A-R', 403, 1000)\n" + self.VEST % '[401] = 20, [403] = 40')
        self.assertEqual(self.buys(), 'A 401 x1 ahead house guess')
        self.assertEqual(self.want(401, 'rowTitle'), 'Buy Later Vest to wear at 25 (+100%, chest)')
        self.assertIn('Getting ahead, for level 25', self.want(401, 'why'))

    def test_an_upgrade_now_comes_first(self):
        self.plan("T.list('A-R', 401, 1000); T.list('A-R', 102, 1000)\n" + self.VEST % '[401] = 40, [102] = 16')
        self.assertEqual(self.buys(), 'A 102 x1 gear house guess')

    def test_getting_ahead_spends_only_its_own_gold(self):
        # B has 10g, A 1g: gear now counts B's spare too (it comes by mail, MONEY-13), getting ahead never
        self.plan("T.item(101, 'Old Vest', 'INVTYPE_CHEST', 4, 2, {q = 1, req = 18}); T.list('A-R', 401, 30000)\n"
                  + self.VEST % '[401] = 20' + "\nT.wearer('B', 'DRUID', {spec = 'Balance', money = 1000000})")
        self.assertEqual(self.buys(), '')
        self.plan("T.list('A-R', 102, 30000)\n" + self.VEST % '[401] = 20, [102] = 16')
        self.assertEqual(self.ev("T.buy('102').tier"), 'gear')


class GoldTests(HouseCase):
    """MONEY-13, MONEY-26: gold is mailed for gear it cannot afford, on the house's own price, never on a guess."""
    POOR = """T.list('A-R', 501, 5000)
        T.wearer('A', 'ROGUE', {spec = 'Combat', money = 2000, worn = {[8] = 502}, scores = {[502] = 10, [501] = 20}})
        T.wearer('B', 'DRUID', {spec = 'Balance', money = 100000})"""

    def gold(self):
        return self.ev("(function() local o = {} for _, g in ipairs(T.p.gold) do o[#o + 1] = g.from .. '>' .. g.to .. ' ' .. g.amount end return table.concat(o, '; ') end)()")

    def test_a_guessed_price_it_cannot_pay_moves_no_gold(self):
        self.plan(self.POOR)
        self.assertEqual(self.buys(), 'A 501 x1 gear -')               # the house checks it on the visit
        self.assertEqual(self.gold(), '')

    def test_the_houses_own_price_brings_the_gold_by_mail(self):
        self.plan(self.POOR + "\nT.s:set('houseCheck', 'M|501', {at = 1000, levels = {{price = 5000, qty = 1}}})")
        self.assertEqual(self.buys(), 'A 501 x1 gear house')
        self.assertEqual(self.gold(), 'B-R>A-R 3400')                  # 50s less its 16s above the floor


class GoldOrderTests(HouseCase):
    """The gold goes to the lowest level first, then weapons, then empty slots, then the most gained a gold."""

    def test_the_lowest_level_first_then_weapons(self):
        self.plan("""T.list('A-R', 501, 5000); T.list('A-R', 301, 5000); T.list('B-R', 501, 5000)
            T.wearer('A', 'ROGUE', {spec = 'Combat', off = true, money = 100000, worn = {[8] = 502, [16] = 302, [17] = 302},
                scores = {[502] = 10, [501] = 20, [302] = {10, 9}, [301] = {30, 5}}})
            T.wearer('B', 'ROGUE', {spec = 'Combat', level = 18, money = 100000, worn = {[8] = 502},
                scores = {[502] = 10, [501] = 20}})""")
        self.assertEqual(self.buys(), 'B 501 x1 gear house guess | A 301 x1 gear house guess | A 501 x1 gear house guess')


class CraftOrBuyTests(HouseCase):
    """GEAR-25, GEAR-26: a crafter of ours against the house, slot by slot (Prof's gear plan)."""
    # B, a warrior, wears nothing on the waist; A, a blacksmith, makes the Copper Chain Belt (30 on B's scale).
    SETUP = """
        assert(loadfile(T.addon .. '/Rules/Prof.lua'))('ArthasForever2', NS)
        assert(loadfile(T.addon .. '/Rules/Recipes.lua'))('ArthasForever2', NS)
        T.s:set('iteminfo', '2840', {name = 'Copper Bar', quality = 1, class = 7, sub = 7, stack = 20, sell = 10})
        T.s:set('iteminfo', '2851', {name = 'Copper Chain Belt', quality = 1, class = 4, sub = 3, stack = 1, sell = 50, equip = 'INVTYPE_WAIST', req = 18})
        T.s:set('iteminfo', '2852', {name = 'Iron Belt', quality = 2, class = 4, sub = 3, stack = 1, sell = 50, equip = 'INVTYPE_WAIST', req = 18})
        T.s:set('settings', 'account', {levelers = {Blacksmithing = 'A-R'}})
        T.wearer('A', 'WARRIOR', {spec = 'Arms', money = 100000, bags = {{'2840', 20}}})
        T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true})   -- PROF-01a: a city
        T.s:set('skills', 'A-R', {Blacksmithing = {rank = 60, max = 75}})
        T.s:set('recipes', 'A-R', {Blacksmithing = {_at = 1, _skill = 60, _max = 75,
            [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'grey', learned = true, qty = 1,
                reagents = {{item = '2840', count = 2}}}}})
        T.wearer('B', 'WARRIOR', {spec = 'Arms', money = 100000, scores = {[2851] = 30, [2852] = %s}})
        T.list('B-R', 2852, %d)
    """

    def setUp(self):
        super().setUp()
        self.run_lua(f"T.addon = '{ADDON.as_posix()}'")

    def crafts(self):
        return self.ev("(function() local o = {} for _, r in ipairs(T.p.reminders) do if r.kind == 'craft' then o[#o + 1] = r.text end end return table.concat(o, ' | ') end)()")

    def test_a_crafted_piece_about_as_good_and_no_dearer_wins(self):
        self.plan(self.SETUP % (31, 5000), current='A-R')
        self.assertEqual(self.crafts(), 'Make 1 Copper Chain Belt')
        self.assertEqual(self.buys(), '')

    def test_a_better_house_piece_wins_and_the_craft_leaves_the_plan(self):
        self.plan(self.SETUP % (40, 5000), current='A-R')
        self.assertEqual(self.crafts(), '')
        self.assertEqual(self.buys(), 'B 2852 x1 gear house guess')

    def test_about_as_good_and_cheaper_at_the_house_wins(self):
        # the bars are bought (5s each): the belt costs 10s to make, the Iron Belt 3s at the house
        self.plan(self.SETUP % (31, 300) + """
            T.s:set('bags', 'A-R', T.container({}))
            T.feed['2840'] = {low7 = 500, v = 1000}""", current='A-R')
        self.assertEqual(self.crafts(), '')
        self.assertEqual(self.buys(), 'B 2852 x1 gear house guess')

    def test_the_house_fills_the_slots_no_crafter_covers(self):
        self.plan(self.SETUP % (31, 5000) + """
            T.list('B-R', 501, 1000)
            T.s:set('iteminfo', '501', {name = 'Boots', quality = 2, class = 4, sub = 3, equip = 'INVTYPE_FEET', ilvl = 10, req = 18})
            T.s:set('score', 'B-R|501', {value = 5, scale = NS.Gear.valueSig('WARRIOR', 20, 1)})""", current='A-R')
        self.assertEqual(self.crafts(), 'Make 1 Copper Chain Belt')
        self.assertEqual(self.buys(), 'B 501 x1 gear house guess')


if __name__ == '__main__':
    unittest.main()
