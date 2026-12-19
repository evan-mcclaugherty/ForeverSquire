-- ForeverSquire service: Training (squire/spec/gear.md, "Training"; ArthasForever2's Rules/Train.lua and
-- Game/ExecTrainer.lua: TRAIN-01..17, SKILL-03, GEAR-07a, Q-SPELL-01..06, 12, 15, 16).
-- What each character has to learn: his class's lessons from Forever's trainer data (the Trainer data plug, TRAIN-17),
-- known by asking the game for each spell (IsPlayerSpell, TRAIN-07a); a hunter's pet skills from level 10 (TRAIN-12); a
-- mage's teleports and portals at the portal trainers (TRAIN-16); a weapon skill a held weapon waits for (GEAR-07); riding
-- (TRAIN-13). A row only in a town that has the trainer, with the gold (TRAIN-02, 03); a mage's teleport is a trip of its
-- own. At the trainer's window one press learns what the purse covers (TRAIN-05). A Resting character trains nothing
-- (OTHER-09).
local _, FS = ...
local T = FS.module('Training', {
    job = "Class, pet and portal training: what is due, a row in a town with your trainer, the lessons bought on your press.",
    saved = {version = 1, limit = 150000},
    settings = {
        -- TRAIN-05a (12-01): the game keeps buying a lesson to itself on Forever; this tries its own Train button
        {key = 'trainButton', default = false, words = "At a trainer, the To do presses the trainer's Train button for you (one lesson a press; a test)"},
        -- TRAIN-19c (12-05: "will the companion ask me aoe or single target or something at level 30 which way i want to go?")
        {key = 'talentBuild', default = 0, min = 0, max = 3, step = 1, scope = 'character',
         words = 'Talent build where your class has two or more: 0 asks where they part, 1 the first (mage: single target; priest: Shadow; warlock: Affliction), 2 the second (mage: AoE; priest: healing; warlock: dungeon AoE, from 40), 3 the third (priest: Discipline) (TRAIN-19c, TRAIN-19g, TRAIN-19k6, TRAIN-19q)'},
    },
})
T.FLOOR = 20                  -- MONEY-19: copper a level that always stays in the purse (ours)
T.PET_FROM = 10               -- TRAIN-12, Q-SPELL-12: a hunter has a pet from level 10
T.READ_DELAY = 0.5            -- Q-SPELL-04, Q-SPELL-06: the trainer is read about 0.5 s after it shows or changes
T.RECENT = 60                 -- Q-SPELL-04: a lesson just bought beats a trainer list that lags, for 60 s
T.WEAPON_FEE = 1000           -- GEAR-07: a weapon master's fee until one is read (10s, the old addon's number)
T.READS_KEEP = 40
T.PORTAL_TITLE = 'Portal Trainer'
-- TRAIN-13, Q-SPELL-15: apprentice at 40 for 100g, journeyman at 60 for 1000g (the trainer's price when read; the mount
-- comes with it).
T.RIDING = {{level = 40, rank = 75, cost = 100 * 10000, name = 'Apprentice Riding'},
            {level = 60, rank = 150, cost = 1000 * 10000, name = 'Journeyman Riding'}}
T.RIDING_TRAINERS = {Human = 4732, Dwarf = 4772, Gnome = 7954, NightElf = 4753, Orc = 4752, Troll = 7953, Tauren = 3690,
                     Scourge = 4773}
-- Q-SPELL-05: a hunter's pet skills, bought at a pet trainer.
T.PET_SKILLS = {Growl = true, ['Great Stamina'] = true, ['Natural Armor'] = true, ['Arcane Resistance'] = true,
                ['Fire Resistance'] = true, ['Frost Resistance'] = true, ['Nature Resistance'] = true, ['Shadow Resistance'] = true}
local CLASSES = {Warrior = true, Paladin = true, Hunter = true, Rogue = true, Priest = true, Shaman = true, Mage = true,
                 Warlock = true, Druid = true}
-- TRAIN-19 (12-05: "yes, we can both follow this build ... the todo could do our talent points as well? or can you
-- highlight what we should learn next"): each class's leveling build, in the order the points go: {talent, the rank it
-- reaches, its tree, its row}. The priest's: Shadow 31 to Shadowform, then Discipline 20 (given 12-05 from
-- Forever's own talent text, OTHER-21; every row and prerequisite met in this order, OneForAll's layout).
-- TRAIN-19a (12-05: "do the same talent analysis for my ret paladin, MAXIMUM DAMAGE" ... "lets seal the deael on the
-- pally and incorporate it into the addon"): the paladin's, from Tidwell' own 18 points on: Retribution to Vengeance, then
-- Holy's Divine Strength and Improved Seals, Protection's Precision (behind Divine Intellect), then Retribution on to
-- Unsealed Wrath (32 in all), Holy Conduit last. His legacy perk Talented gives the points from level 5 (still 51): the
-- game's own count of free points carries it.
-- TRAIN-19b (12-05: "what is the max aoe damage and max single target damage? can we get 2 imports for each? ... how
-- would you do it as a mage based on the talents?"): the mage's single-target Frost build, from Sparkwright' own 16 points:
-- Shatter, Fingers of Frost, Improved Cone of Cold and Cold Snap (the AoE build takes these too, so either stays open to
-- level 30), then Winter's Chill (five Frostbolts make the next Cone of Cold hit double), Ice Barrier, Frost Channeling,
-- then Arcane's Missile Barrage and Arcane Concentration. The AoE build is his OneForAll preset only.
-- TRAIN-19e (12-05: "now do shaman"): the shaman's Enhancement build for damage, from Ashgrove's own 16 points: Flurry,
-- Stormstrike, Mental Quickness, Maelstrom Weapon, Rage of the Farseer, Improved Stormstrike (Enhancement 34), then
-- Elemental's Concussion, Elemental Devastation (spell crits raise melee crits), Reverberation, Elemental Focus, Call of Flame.
-- TRAIN-19d (12-05: "rogue is next, maximum damage."): the rogue's Combat build, from Bumblewit' own 17 points: Aggression,
-- Dual Wield Specialization, Blade Flurry, Hack and Slash (a bonus for every weapon kind), Flawless Execution, Flash of
-- Steel, Adrenaline Rush (35 in Combat), then Assassination's Malice, Improved Slice and Dice, Ruthlessness, Lethality.
-- TRAIN-19h (12-05 late, "ok, since she's going pure healing, did we do a pure damage spec for the other one or a hybrid? if so can we do a MAX damage spec for priest?"): the priest's Shadow build is for damage
-- only, from Forever's own talent text (was a hybrid: Silence, Silent Resolve 3, Improved Power Word: Shield 3, Soul
-- Warding, Meditation 3). Shadow 34: the same first 18 points (Brightwell's 9 fit), then Devouring Contagion 2 (Devouring
-- Plague at half the mana, spreading to 2 more when its target dies), Shadow Focus 5, Darkness 4, Shadowform at the 31st
-- point as before, Darkness 5, Early Demise 2 (Shadow Word: Death +30% crit at or under 20% health); Spirit Tap stays as
-- row 1-5's filler (rows 5 and 6 need 20 and 25 points above, the damage talents there are 21). Then Discipline 17:
-- Twin Disciplines 5 (+5% instants: Shadow Word: Pain, Devouring Plague, Shadow Word: Death), Wand Specialization 2,
-- Mental Strength 5 (+10% Intellect), Inner Focus (a free spell, +25% crit), Mental Agility 3, Meditation 1. Penance and
-- Power Infusion (rows 5 and 7) are out of reach beside Shadowform. OneForAll: OFA1:PRIEST:17/0/34:02500503101--50552001201302251
-- TRAIN-19i (12-06, "i need your best prot warrior AOE tank spec for dungeons and leveling."): the warrior's Protection AoE tank build, from Forever's own talent text
-- (OTHER-21, read on Thumpwell) and Thumpwell's own 11 points (Shield Specialization 5, Improved Revenge 3, Improved Thunder Clap
-- 2, Anticipation 1): Improved Thunder Clap 3, Defiance 3 (+20% threat in Defensive Stance with a shield), Master of
-- Defense 2 (5 Rage on every dodge or parry), Vanguard (Charge in Defensive Stance), Improved Bloodrage 2, Focused Rage 3
-- (-3 Rage on every attack), Concussion Blow, Last Stand, Bastion 5 (+10% all damage with a shield), Shield Slam (Protection
-- 35 with Anticipation 5 last); then Fury's Cruelty 5, Unbridled Wrath 5 (Rage on melee hits), Enrage 5 (+10% Physical
-- damage after being hit, nearly always up while tanking a pack), Piercing Howl (dazes every enemy within 10 yd: runners);
-- Anticipation 2-5 last. OneForAll: OFA1:WARRIOR:0/16/35:-05050105-250533120301001351
-- TRAIN-19j (12-07, "what'd i'd really like is to mimic the mages aoe pulls while out in the world leveling and in 5 man
-- dungeons max AOE"; his word on Forever: Shadow Bolt, Rain of Fire and Hellfire are Destruction spells, their ticks can
-- crit, Hellfire burns him too, Shadowburn 15 s and Conflagrate 10 s, two builds kept from level 40): the warlock's two
-- AoE builds, from Forever's own talent text (OTHER-21, read on Corwin Grimsby). The world one (the first): the
-- Voidwalker holds the pack (Suffering) while he burns it, as the mage's Frost Nova does: Demonic Embrace 5, Improved
-- Voidwalker 3 (from the Voidwalker at 10), Fel Vitality 3, Demonic Energies 2 (the pet healed for 15% of all his spell
-- damage), Demonic Aegis 2, Demonic Sacrifice, Master Summoner 2 and Fel Domination (a quick Voidwalker again), Decimation,
-- Soul Link (30% of his damage taken goes to the pet), Demonic Knowledge 3, Master Demonologist 5 (Voidwalker: -10%
-- physical taken), Demonic Pact at the 31st point (level 35: the Succubus sacrificed for +15% Fire, the Voidwalker kept);
-- then Destruction 20: Bane 5, Cataclysm 3, Molten Skin 2, Ruin 5, Agonizing Flames 3, Intensity 2.
-- OneForAll: OFA1:WARLOCK:0/31/20:-0050233201221001351-0052305023 (the first build until 12-14: TRAIN-19k6)
-- The dungeon one (T.TALENT_SECOND, the second set of talents from 40; the tank holds the pack): Destruction 33 to Shadow
-- and Flame (Shadowburn: +20% Fire for 20 s), Bane 5, Destructive Reach 2 (Rain of Fire from further back), Cataclysm 3,
-- Ruin 5, Agonizing Flames 3, Intensity 3, Pyroclasm 2, Bane of Havoc, Molten Skin 2, Incinerate; Suppression 5 early
-- (-20% threat, +5% hit); Demonology 11 to Demonic Sacrifice (the Succubus: +15% Fire); Improved Life Tap 2.
-- OneForAll: OFA1:WARLOCK:7/11/33:25-0050203001-2052305133021051
-- Was (12-07 earlier, "maximum damage single target and aoe"): single target OFA1:WARLOCK:10/11/30:055-0050203001-055020513310005, AoE
-- OFA1:WARLOCK:6/11/34:15-0050203001-0055305133021051.
-- TRAIN-19n (12-11, Lenna's hunter at 34, Beast Mastery picked: "can you make a beast mastery max dps for lenna", from
-- Forever's own hunter text, /fs talents hunter): Beast Mastery 31 to Bestial Wrath, every pick for her and the pet's
-- damage (Deadly Aspects' Hawk proc, Focused Fire, Unleashed Fury, Ferocity, Frenzy, Bestial Discipline's focus,
-- Summon Hawk), Endurance Training 3 the filler row 7 needs (the pet holds the mobs); then Marksmanship 20 to Mortal
-- Shots: Lethal Attacks, Careful Aim, Improved Stings, Rapid Killing. OneForAll:
-- OFA1:HUNTER:31/20/0:5320001505101251-00530520005-
-- TRAIN-19o (12-12, Idlewood at 32: "it doesn't know what talents for feral druid (cat) form talents to take. i did an /fs
-- talents druid"): the druid's Feral cat damage build, from Forever's own druid text (OTHER-21, /fs talents druid on
-- Idlewood). Forever's druid talents are one grid, Balance, Feral and Restoration side by side, each seven rows. His 27
-- points stand as he spent them (Ferocity 5, Furor 5, Thick Hide 3, Brutal Impact 2, Savage Fury 2, Sharpened Claws 2,
-- Predatory Strikes 3, Blood Frenzy 2, Predatory Discipline, Natural Instinct 2); then Leader of the Pack (+3% crit to
-- him and the party), Rend and Tear 5 (+15% melee damage on a bleeding target: Rake, Rip; 12-12 he asked for it first,
-- then: "you were right about leader of the pack i misread it, that should come first"), Shifting Power (40 Energy for
-- mana, row 7), Restoration's Heart of the Wild 5 (+10% Strength in Cat Form) and Naturalist 5 (+10% all damage),
-- Shredding Attacks 3 (Shred 18 Energy cheaper: the pet or a party member holds the mob), Balance's Genesis 5 (+10%
-- periodic damage of his abilities: the bleeds) and Nature's Majesty 2 (+4% melee crit), Feral Swiftness 2 last (Cat Form
-- +30% speed): 54 listed, but Talented gives 51 at 60, only earlier (12-18), so Genesis 5/5 and Feral Swiftness never
-- come. Left out: the bear's Feral Charge, Lacerate, Natural Reaction and Primal Bite, and Feral
-- Instinct (Swipe: Forever's text does not say Cat Form has it).
-- TRAIN-19k6 (12-14, "yes build a full affliction warlock spec and give me the oneforall import string", to staying
-- Affliction past 30 with the AoE build as his second set of talents at 40): the warlock's first build is Affliction to
-- 60, from Forever's own talent text (OTHER-21), no reset at 30 (TRAIN-19k's leveling build is this build's first 25
-- points, unchanged). Levels 5-29 as TRAIN-19k5; then Shadow Mastery 5 at 30-34 (row 6: +10% to every Shadow spell
-- he casts), Wrack at 35 (row 7: a 6-second channel that ticks his Corruption, Bane of Agony and Siphon Life twice as
-- fast), Suppression 4-5 at 36-37 (+5% hit, -20% threat for the Voidwalker to hold against), Malevolence 5 at 38-42
-- (+5% Shadow crit: his crits at 200% with Pandemic), Nightfall 2 at 43-44 (an instant Shadow Bolt now and then off
-- Corruption and Drain Life), Improved Life Tap 2 at 45-46: Affliction 42. Then Demonology 14 for the Voidwalker:
-- Demonic Embrace 5 (+15% Stamina), Improved Voidwalker 3 (Torment, Suffering and Sacrifice +30%), Fel Vitality 3 (the
-- pet's health and his mana +15%), Demonic Energies 2 (the pet healed for 15% of his spell damage), Demonic Aegis 1:
-- 56 listed, but Talented gives 51 at 60, only earlier (12-18): Fel Vitality 2-3, Demonic Energies and Demonic Aegis
-- never come. Left out: Soul Harvest (Drain Soul kills), Amplify Curse and Curse of Exhaustion.
-- OneForAll: OFA1:WARLOCK:42/14/0:25520323035201351-00501332-
T.TALENT_BUILDS = {
    HUNTER = {
        {'Deadly Aspects', 5, 'Beast Mastery', 1}, {'Focused Fire', 2, 'Beast Mastery', 2},
        {'Endurance Training', 3, 'Beast Mastery', 1}, {'Unleashed Fury', 5, 'Beast Mastery', 3},
        {'Bestial Swiftness', 1, 'Beast Mastery', 3}, {'Ferocity', 5, 'Beast Mastery', 4},
        {'Summon Hawk', 1, 'Beast Mastery', 4}, {'Intimidation', 1, 'Beast Mastery', 5},
        {'Bestial Discipline', 2, 'Beast Mastery', 5}, {'Frenzy', 5, 'Beast Mastery', 6},
        {'Bestial Wrath', 1, 'Beast Mastery', 7},
        {'Lethal Attacks', 5, 'Marksmanship', 1}, {'Careful Aim', 5, 'Marksmanship', 2},
        {'Improved Stings', 3, 'Marksmanship', 2}, {'Rapid Killing', 2, 'Marksmanship', 3},
        {'Mortal Shots', 5, 'Marksmanship', 4},
    },
    WARLOCK = {                                                                       -- TRAIN-19k6
        {'Improved Corruption', 5, 'Affliction', 1}, {'Suppression', 2, 'Affliction', 1},
        {'Improved Drains', 3, 'Affliction', 2}, {'Improved Bane of Agony', 2, 'Affliction', 3},          -- TRAIN-19k1
        {'Fel Concentration', 3, 'Affliction', 3}, {'Suppression', 3, 'Affliction', 1},                   -- TRAIN-19k2
        {'Pandemic', 2, 'Affliction', 3},                                                                  -- TRAIN-19k4
        {'Grim Reach', 2, 'Affliction', 2},                                                                -- TRAIN-19k3
        {'Soul Siphon', 2, 'Affliction', 5}, {'Siphon Life', 1, 'Affliction', 5},                         -- TRAIN-19k5
        {'Soul Siphon', 3, 'Affliction', 5}, {'Pandemic', 3, 'Affliction', 3},
        {'Shadow Mastery', 5, 'Affliction', 6}, {'Wrack', 1, 'Affliction', 7},
        {'Suppression', 5, 'Affliction', 1}, {'Malevolence', 5, 'Affliction', 4},
        {'Nightfall', 2, 'Affliction', 4}, {'Improved Life Tap', 2, 'Affliction', 1},
        {'Demonic Embrace', 5, 'Demonology', 1}, {'Improved Voidwalker', 3, 'Demonology', 2},
        {'Fel Vitality', 3, 'Demonology', 2}, {'Demonic Energies', 2, 'Demonology', 2},
        {'Demonic Aegis', 1, 'Demonology', 2},
    },
    WARRIOR = {
        {'Shield Specialization', 5, 'Protection', 1}, {'Improved Revenge', 3, 'Protection', 2},
        {'Improved Thunder Clap', 2, 'Protection', 2}, {'Anticipation', 1, 'Protection', 2},
        {'Improved Thunder Clap', 3, 'Protection', 2}, {'Defiance', 3, 'Protection', 3},
        {'Master of Defense', 2, 'Protection', 3}, {'Vanguard', 1, 'Protection', 4},
        {'Improved Bloodrage', 2, 'Protection', 1}, {'Focused Rage', 3, 'Protection', 5},
        {'Concussion Blow', 1, 'Protection', 5}, {'Last Stand', 1, 'Protection', 3}, {'Bastion', 5, 'Protection', 6},
        {'Shield Slam', 1, 'Protection', 7}, {'Cruelty', 5, 'Fury', 1}, {'Unbridled Wrath', 5, 'Fury', 2},
        {'Enrage', 5, 'Fury', 3}, {'Piercing Howl', 1, 'Fury', 3}, {'Anticipation', 5, 'Protection', 2},
    },
    PRIEST = {
        {'Spirit Tap', 5, 'Shadow', 1}, {'Improved Shadow Word: Pain', 2, 'Shadow', 2},
        {'Improved Mind Blast', 3, 'Shadow', 2}, {'Mind Flay', 1, 'Shadow', 3}, {'Improved Mind Flay', 2, 'Shadow', 3},
        {'Improved Mind Blast', 5, 'Shadow', 2}, {'Vampiric Embrace', 1, 'Shadow', 4}, {'Shadow Weaving', 3, 'Shadow', 4},
        {'Shadow Focus', 1, 'Shadow', 1}, {'Devouring Contagion', 2, 'Shadow', 5}, {'Shadow Focus', 5, 'Shadow', 1},
        {'Darkness', 4, 'Shadow', 6}, {'Shadowform', 1, 'Shadow', 7}, {'Darkness', 5, 'Shadow', 6},
        {'Early Demise', 2, 'Shadow', 6},
        {'Twin Disciplines', 5, 'Discipline', 1}, {'Wand Specialization', 2, 'Discipline', 1},
        {'Mental Strength', 5, 'Discipline', 2}, {'Inner Focus', 1, 'Discipline', 3},
        {'Mental Agility', 3, 'Discipline', 3}, {'Meditation', 1, 'Discipline', 3},
    },
    PALADIN = {
        {'Benediction', 5, 'Retribution', 1}, {'Improved Judgement', 2, 'Retribution', 2},
        {'Conviction', 3, 'Retribution', 2}, {'Seal of Command', 1, 'Retribution', 3},
        {'Pursuit of Justice', 2, 'Retribution', 3}, {'Vindication', 2, 'Retribution', 3},
        {'Two-Handed Weapon Specialization', 3, 'Retribution', 4}, {'Sacred Arbiter', 1, 'Retribution', 4},
        {'Sanctified Judgement', 1, 'Retribution', 2}, {'Vengeance', 3, 'Retribution', 5},
        {'Divine Strength', 5, 'Holy', 1}, {'Improved Seals', 5, 'Holy', 2},
        {'Divine Intellect', 5, 'Protection', 1}, {'Precision', 3, 'Protection', 2},
        {'Repentance', 1, 'Retribution', 5}, {'Sanctified Judgement', 3, 'Retribution', 2},
        {'Champion of the Light', 5, 'Retribution', 6}, {'Unsealed Wrath', 1, 'Retribution', 7},
        {'Holy Conduit', 1, 'Holy', 3},
    },
    MAGE = {
        {'Improved Frostbolt', 5, 'Frost', 1}, {'Ice Shards', 5, 'Frost', 2}, {'Frostbite', 3, 'Frost', 2},
        {'Ice Lance', 1, 'Frost', 3}, {'Precision', 1, 'Frost', 1}, {'Shatter', 1, 'Frost', 4},
        {'Precision', 3, 'Frost', 1}, {'Shatter', 3, 'Frost', 4}, {'Fingers of Frost', 2, 'Frost', 5},
        {'Improved Cone of Cold', 3, 'Frost', 5}, {'Cold Snap', 1, 'Frost', 5},
        {"Winter's Chill", 5, 'Frost', 6}, {'Ice Barrier', 1, 'Frost', 7}, {'Frost Channeling', 3, 'Frost', 3},
        {'Wand Specialization', 2, 'Arcane', 1}, {'Improved Channeling', 3, 'Arcane', 1},
        {'Missile Barrage', 2, 'Arcane', 2}, {'Arcane Concentration', 5, 'Arcane', 2},
        {'Improved Channeling', 5, 'Arcane', 1}, {'Arctic Reach', 2, 'Frost', 4},
    },
    ROGUE = {
        {'Coup de Grace', 3, 'Combat', 1}, {'Efficient Strikes', 2, 'Combat', 1}, {'Precision', 3, 'Combat', 2},
        {'Lightning Reflexes', 3, 'Combat', 1}, {'Deflection', 3, 'Combat', 2}, {'Riposte', 1, 'Combat', 3},
        {'Weapon Expertise', 2, 'Combat', 4}, {'Aggression', 3, 'Combat', 4},
        {'Dual Wield Specialization', 2, 'Combat', 5}, {'Blade Flurry', 1, 'Combat', 5},
        {'Hack and Slash', 5, 'Combat', 5}, {'Flawless Execution', 1, 'Combat', 4}, {'Flash of Steel', 5, 'Combat', 6},
        {'Adrenaline Rush', 1, 'Combat', 7}, {'Malice', 5, 'Assassination', 1},
        {'Improved Slice and Dice', 3, 'Assassination', 2}, {'Ruthlessness', 3, 'Assassination', 2},
        {'Lethality', 2, 'Assassination', 3}, {'Remorseless Attacks', 2, 'Assassination', 1},
        {'Vigor', 1, 'Assassination', 3},
    },
    SHAMAN = {
        {'Thundering Strikes', 5, 'Enhancement', 1}, {'Ancestral Knowledge', 3, 'Enhancement', 1},
        {'Mental Dexterity', 3, 'Enhancement', 2}, {'Elemental Weapons', 3, 'Enhancement', 3},
        {'Shamanistic Focus', 1, 'Enhancement', 3}, {'Improved Ghost Wolf', 1, 'Enhancement', 4},
        {'Flurry', 5, 'Enhancement', 4}, {'Stormstrike', 1, 'Enhancement', 4}, {'Mental Quickness', 2, 'Enhancement', 5},
        {'Ancestral Knowledge', 4, 'Enhancement', 1}, {'Maelstrom Weapon', 5, 'Enhancement', 6},
        {'Rage of the Farseer', 1, 'Enhancement', 7}, {'Ancestral Knowledge', 5, 'Enhancement', 1},
        {'Improved Stormstrike', 2, 'Enhancement', 5}, {'Concussion', 5, 'Elemental', 1},
        {'Elemental Devastation', 3, 'Elemental', 2}, {'Reverberation', 5, 'Elemental', 2},
        {'Elemental Focus', 1, 'Elemental', 3}, {'Call of Flame', 3, 'Elemental', 2},
    },
    DRUID = {                                                                                        -- TRAIN-19o
        {'Ferocity', 5, 'Feral', 1}, {'Furor', 5, 'Feral', 1}, {'Thick Hide', 3, 'Feral', 2},
        {'Brutal Impact', 2, 'Feral', 2}, {'Savage Fury', 2, 'Feral', 3}, {'Sharpened Claws', 2, 'Feral', 3},
        {'Predatory Strikes', 3, 'Feral', 4}, {'Blood Frenzy', 2, 'Feral', 4}, {'Predatory Discipline', 1, 'Feral', 4},
        {'Natural Instinct', 2, 'Feral', 5}, {'Leader of the Pack', 1, 'Feral', 5}, {'Rend and Tear', 5, 'Feral', 6},
        {'Shifting Power', 1, 'Feral', 7}, {'Heart of the Wild', 5, 'Restoration', 1},
        {'Naturalist', 5, 'Restoration', 2}, {'Shredding Attacks', 3, 'Feral', 3}, {'Genesis', 5, 'Balance', 1},
        {"Nature's Majesty", 2, 'Balance', 2}, {'Feral Swiftness', 2, 'Feral', 2},
    },
}
-- TRAIN-19c (12-05: "will the companion ask me aoe or single target or something at level 30 which way i want to go?"):
-- a class with a second build; where the two part (the mage's at the 27th point: Winter's Chill or Improved Blizzard) the
-- talent row asks which, his pick kept for the character (Settings: Training's "Talent build" changes it).
-- TRAIN-19g (12-05, "will has decided to go PURELY power healing at any level, any reason, questing, dungeoning, anything. We need to best possible priest healer talent build you can come up with"): the priest's second build, pure healing, from Forever's own talent text: Holy 31
-- to Prayer of Mending, then Discipline 20 to Soul Warding and Mental Agility. Holy first: Improved Renew (+15%), Divine
-- Fury (Heal and Greater Heal 0.5 s faster, from Heal at 16), Holy Specialization (+5% crit on Holy spells), Twilight
-- Focus (70% no pushback when hit), Improved Healing (-15% mana), Inspiration 1, Spiritual Guidance (+25% of Spirit as
-- healing), Spiritual Healing (+10% healing), Spirit of Redemption, Litany of Light 1, Prayer of Mending at 40; then
-- Twin Disciplines (+5% Renew and other instants), Mental Strength (+10% Intellect), Meditation (50% regen while casting),
-- Improved Power Word: Shield (+20%), Soul Warding, Mental Agility. OneForAll: OFA1:PRIEST:20/31/0:00500503033001-33505001030011531-
-- (`say`: the two builds' names inside a sentence; `from`: a second build for his second set of talents, never asked
-- about before that level, TRAIN-19k6)
T.TALENT_SECOND = {
    WARLOCK = {first = 'Affliction', second = 'Dungeon AoE', say = {'Affliction', 'dungeon AoE'}, from = 40,   -- TRAIN-19j, 19k6
               why = 'the dungeon AoE build: Rain of Fire behind the tank, Shadowburn for +20% Fire, Suppression for '
                   .. 'threat, Pyroclasm, the Succubus sacrificed',
               build = {
        {'Bane', 5, 'Destruction', 1}, {'Destructive Reach', 2, 'Destruction', 1}, {'Cataclysm', 3, 'Destruction', 2},
        {'Ruin', 5, 'Destruction', 3}, {'Shadowburn', 1, 'Destruction', 3}, {'Agonizing Flames', 3, 'Destruction', 4},
        {'Intensity', 3, 'Destruction', 4}, {'Pyroclasm', 2, 'Destruction', 5}, {'Bane of Havoc', 1, 'Destruction', 5},
        {'Molten Skin', 2, 'Destruction', 2}, {'Shadow and Flame', 5, 'Destruction', 6},
        {'Suppression', 5, 'Affliction', 1}, {'Demonic Embrace', 5, 'Demonology', 1}, {'Fel Vitality', 3, 'Demonology', 2},
        {'Demonic Aegis', 2, 'Demonology', 2}, {'Demonic Sacrifice', 1, 'Demonology', 3},
        {'Incinerate', 1, 'Destruction', 7}, {'Improved Life Tap', 2, 'Affliction', 1},
    }},
    PRIEST = {first = 'Shadow', second = 'Healing', say = {'shadow', 'healing'},
              why = 'the healing build: Renew, Divine Fury, Spiritual Guidance and Healing, Prayer of Mending, then Meditation and the shield',
              build = {
        {'Improved Renew', 3, 'Holy', 1}, {'Holy Specialization', 2, 'Holy', 1}, {'Divine Fury', 5, 'Holy', 2},
        {'Holy Specialization', 5, 'Holy', 1}, {'Twilight Focus', 2, 'Holy', 1}, {'Improved Healing', 3, 'Holy', 4},
        {'Inspiration', 1, 'Holy', 3}, {'Twilight Focus', 3, 'Holy', 1}, {'Spiritual Guidance', 5, 'Holy', 5},
        {'Spiritual Healing', 3, 'Holy', 6}, {'Spirit of Redemption', 1, 'Holy', 5}, {'Litany of Light', 1, 'Holy', 5},
        {'Prayer of Mending', 1, 'Holy', 7},
        {'Twin Disciplines', 5, 'Discipline', 1}, {'Mental Strength', 5, 'Discipline', 2}, {'Meditation', 3, 'Discipline', 3},
        {'Improved Power Word: Shield', 3, 'Discipline', 3}, {'Soul Warding', 1, 'Discipline', 4},
        {'Mental Agility', 3, 'Discipline', 3},
    }},
    MAGE = {first = 'Single target', second = 'AoE',
            why = 'the Frost AoE build: Improved Blizzard and Permafrost slow the pull, Ice Barrier, Arcane Concentration off Blizzard',
            build = {
        {'Improved Frostbolt', 5, 'Frost', 1}, {'Ice Shards', 5, 'Frost', 2}, {'Frostbite', 3, 'Frost', 2},
        {'Ice Lance', 1, 'Frost', 3}, {'Precision', 1, 'Frost', 1}, {'Shatter', 1, 'Frost', 4},
        {'Precision', 3, 'Frost', 1}, {'Shatter', 3, 'Frost', 4}, {'Fingers of Frost', 2, 'Frost', 5},
        {'Improved Cone of Cold', 3, 'Frost', 5}, {'Cold Snap', 1, 'Frost', 5},
        {'Improved Blizzard', 3, 'Frost', 3}, {'Permafrost', 3, 'Frost', 2}, {'Ice Barrier', 1, 'Frost', 7},
        {'Arctic Reach', 2, 'Frost', 4}, {'Improved Frost Nova', 2, 'Frost', 2}, {'Frost Channeling', 3, 'Frost', 3},
        {'Frost Warding', 2, 'Frost', 1}, {'Arcane Resilience', 3, 'Arcane', 1}, {'Wand Specialization', 2, 'Arcane', 1},
        {'Arcane Concentration', 4, 'Arcane', 2},
    }},
}
-- TRAIN-19q (12-16, Brightwell at 27 with Shadow points: "people are telling me to level up as disc with wands", "people
-- are saying you can heal as well in dungeons as disc too", then "yeah going to switch to discipline to level and heal
-- dungeons while leveling."): the priest's third build, Discipline 33 then Holy 18, from Forever's own talent text
-- (OTHER-21, read 12-05). Wand leveling: Wand Specialization 2 (+25% wand damage), Twin Disciplines 5 (+5% instants),
-- Mental Agility 3 (instants 10% cheaper), Improved Power Word: Shield 3, Soul Warding (the shield 4 s sooner, 15%
-- cheaper) and Renewed Hope 5 (Weakened Soul 5 s shorter, +10% heal crit on a shielded target): shield, then wand while
-- it soaks. Dungeon healing: Penance at 25, Meditation 3, Improved Renew 3 (TRAIN-19q2), Divine Aegis 3, Power
-- Infusion at 39, Inner Focus; then Holy's Twilight Focus 3, Holy Specialization 5, Divine Fury 5, Improved Healing 2.
-- TRAIN-19q2 (12-18, "yeah renew is a big deal healing"): Improved Renew (+15% to every Renew tick) right after
-- Meditation 3, ahead of Divine Aegis (a shield on crits only, never off Renew); Power Infusion 36 -> 39.
-- TRAIN-19q1 (12-18, Brightwell at 33, Meditation 3/3, asked Silent Resolve: "Divine aegis though is a great healing
-- helper and i have never pulled threat in dungeons before, like at all."): Divine Aegis 3 where Silent Resolve 3 was;
-- Silent Resolve is `kept`: a point the build asked before 12-18 never asks a reset.
-- Left out: Power in Light (Smite and Penance damage only), Silent Resolve (threat he never pulls).
-- Picked, never followed on a guess: Settings' "Talent build" 3, or the Menu's "Talent build"; points spent outside
-- it ask a reset at his class trainer first (TRAIN-19l's errand). OneForAll: OFA1:PRIEST:33/18/0:025005031330011531-3350500002-
T.TALENT_THIRD = {
    PRIEST = {name = 'Discipline', say = 'discipline',
              why = 'the Discipline build: wand behind the shield (Wand Specialization, Soul Warding, Renewed Hope), '
                  .. 'Penance, Improved Renew, Divine Aegis and Power Infusion for dungeon heals, then Holy\'s Divine Fury',
              kept = {{'Silent Resolve', 3}},                       -- TRAIN-19q1: the build's before 12-18
              build = {
        {'Wand Specialization', 2, 'Discipline', 1}, {'Twin Disciplines', 3, 'Discipline', 1},
        {'Mental Strength', 5, 'Discipline', 2}, {'Improved Power Word: Shield', 3, 'Discipline', 3},
        {'Mental Agility', 3, 'Discipline', 3}, {'Soul Warding', 1, 'Discipline', 4},
        {'Twin Disciplines', 5, 'Discipline', 1}, {'Meditation', 1, 'Discipline', 3}, {'Penance', 1, 'Discipline', 5},
        {'Renewed Hope', 5, 'Discipline', 5}, {'Meditation', 3, 'Discipline', 3}, {'Improved Renew', 3, 'Holy', 1},
        {'Divine Aegis', 3, 'Discipline', 6},
        {'Power Infusion', 1, 'Discipline', 7}, {'Inner Focus', 1, 'Discipline', 3},
        {'Twilight Focus', 3, 'Holy', 1}, {'Holy Specialization', 5, 'Holy', 1}, {'Divine Fury', 5, 'Holy', 2},
        {'Improved Healing', 2, 'Holy', 4},
    }},
}
-- TRAIN-19q: his class's builds, in their pick order: {n, name, say, build, why}
function T.buildsOf(class)
    local second, third = T.TALENT_SECOND[class or ''], T.TALENT_THIRD[class or '']
    if not (second and T.TALENT_BUILDS[class or '']) then return {} end
    local one, two = T.buildWords(second)
    local out = {{n = 1, name = second.first, say = one, build = T.TALENT_BUILDS[class], why = T.TALENT_WHY[class]},
                 {n = 2, name = second.second, say = two, build = second.build, why = second.why}}
    if third then out[3] = {n = 3, name = third.name, say = third.say or third.name:lower(), build = third.build, why = third.why,
                                kept = third.kept} end
    return out
end
-- TRAIN-19k (12-07, his "1affliction to 29. 2. first one is 1g then it goes up continually from there every reset"): a
-- class's leveling build ahead of its two (T.TALENT_LEVELING): followed from the first point while every point he has spent
-- is in it, below `untilLevel`; from that level, with its points still spent, the talent row asks for a reset (his word
-- on Forever: 1g the first, more each one after), and with the points back the row follows build `after` unpicked. The
-- warlock levels 5 to 29 in Affliction: instant Corruption, Bane of Agony and Siphon Life on each mob while the Voidwalker
-- holds them, Drain Life to stay up (Improved Corruption 5, Suppression 3, Improved Drains 3, Improved Bane of Agony 2,
-- Fel Concentration 3, Grim Reach 2, Nightfall 2, Malevolence 1, Siphon Life, Soul Siphon 3). At 30, when Hellfire is
-- trained, the reset gives every point back at once, so world AoE's Demonic Pact still comes at 35.
-- OneForAll: OFA1:WARLOCK:25/0/0:035203230012013-- (was Pandemic 3 in place of Fel Concentration, TRAIN-19k2; Malevolence
-- 3 in place of Grim Reach, TRAIN-19k3)
-- TRAIN-19k1 (12-07, "are you sure fel concentration for warlock is a good choice? won't i be using my voidwalker to
-- tank?"): no Fel Concentration (its 70% against lost cast time when hit while draining; the Voidwalker takes the
-- hits); its 3 points: Improved Bane of Agony 2 (the Agony on every mob) and a third Suppression (hit, less threat
-- for the Voidwalker to hold against)
-- TRAIN-19k2 (12-12, "i'm finding my pet can't hold aggro a lot, and i get hit channeling a lot of things that reduces the cast to nothing. when you get hit channeling a spell it reduces the time left in the channel. What do you think about Fel Concentration in light of this?"): Fel
-- Concentration 3 after all, right after Improved Bane of Agony (Forever's text: Drain Life, Drain Mana, Drain Soul and
-- Wrack a 70% chance not to lose casting time when he is hit), in place of Pandemic 3 (crit damage of his DoTs and
-- drains, worth little at a leveling crit chance); the third Suppression stays, next (4% less threat for the
-- Voidwalker to hold against). Same 25 points, row 4 still at 15 in the tree.
-- TRAIN-19k3 (12-13, "i'm starting to think the talents for extra reach are i mportant because drain life always breaks when i fear them and they run, its  a short leash"): Grim Reach 2 after Fel Concentration and the third
-- Suppression (Forever's text: the range of his Affliction spells 20% more; Drain Life and Fear reach 20 yards in his
-- game, so 24), in place of 2 of Malevolence's 3 (1% crit a point, crits at 150% with Pandemic gone). Same 25 points:
-- row 4 at 18 in the tree, row 5 (Siphon Life) at 21.
-- TRAIN-19k4 (12-14, "with rallying cry of the dragon slayer i'm crit hitting non stop, we have to go pandemic, i already
-- p out 1 point in it"): Pandemic 3 back, right after the third Suppression (Forever's text: the crit damage bonus of
-- Corruption, Bane of Agony, Bane of Doom, Drain Soul, Drain Life, Siphon Life and Wrack 33/67/100% more: their crits at
-- 200% in place of 150%); Grim Reach, Nightfall, Malevolence 1 and Siphon Life after it fill the 25 points to 29, and
-- Soul Siphon, the last, is past 29 (the reset at 30 comes first). His point in it keeps the build his: Pandemic is next.
-- OneForAll: OFA1:WARLOCK:25/0/0:03520323031201--
-- TRAIN-19k5 (12-14, at 25 with 20 points spent, Pandemic 2: "i'm wondering if 2/3 pandemic is good enough for right
-- now? siphon life or Soul Siphon? i use drain life ALL the time", then "yes" to Soul Siphon 3, Siphon Life, Pandemic
-- 3/3 last): Soul Siphon 3 (Forever's text: Drain Life, Drain Soul and Wrack 4% more damage and health drained a rank
-- for each of his Corruption, Siphon Life and Bane of Agony on the mob, up to 36% at 3/3 with all three) as soon as row 5
-- opens (20 in the tree), Siphon Life between its second and third rank (the third effect), Pandemic's third point last
-- (a crit's 183% to 200%); Nightfall and Malevolence leave the build. The same 25 points to 29.
-- OneForAll: OFA1:WARLOCK:25/0/0:035203230300013--
-- TRAIN-19k6 (12-14): the warlock's leveling build is the first 25 points of his first build, Affliction to 60 (no
-- reset at 30); the table stays for a class that levels in a build of its own.
T.TALENT_LEVELING = {}
T.RESET_FIRST = 10000                     -- TRAIN-19k: his word, a first talent reset on Forever costs 1g (more each after)
T.TALENT_WHY = {WARLOCK = 'the Affliction build: instant Corruption, Bane of Agony and Siphon Life on each mob while the '
                    .. 'Voidwalker holds them, Drain Life to stay up (Fel Concentration: hits seldom cut it short; '
                    .. 'Pandemic: their crits at 200%; Grim Reach: a feared mob stays in reach longer; Soul Siphon: '
                    .. 'Drain Life up to 36% more with all three on the mob); Shadow Mastery at 30, Wrack at 35, '
                    .. 'Malevolence and Nightfall, then Demonology for the Voidwalker',                      -- TRAIN-19k6
                PRIEST = 'the Shadow damage build: Shadowform, Darkness, Early Demise, then Discipline\'s Twin Disciplines and Inner Focus',
                WARRIOR = 'the Protection AoE tank build: Defiance, Master of Defense, Focused Rage, Bastion, Shield Slam, then Fury\'s Cruelty, Unbridled Wrath and Enrage',      -- TRAIN-19i
                PALADIN = 'the Retribution damage build, Vengeance, then Holy\'s Strength and Seals and Protection\'s hit',
                SHAMAN = 'the Enhancement damage build: Flurry, Stormstrike, Maelstrom Weapon, Rage of the Farseer, then Elemental Devastation',
                ROGUE = 'the Combat damage build: Aggression, off-hand damage, Hack and Slash, Adrenaline Rush, then Malice',
                MAGE = "the Frost single-target build: Shatter, Fingers of Frost, Winter's Chill for Cone of Cold, Ice Barrier, then Arcane's Missile Barrage",
                HUNTER = 'the Beast Mastery damage build: Deadly Aspects with Aspect of the Hawk, Unleashed Fury, Ferocity, '
                    .. 'Frenzy, Bestial Wrath, then Marksmanship\'s Lethal Attacks, Careful Aim and Mortal Shots',   -- TRAIN-19n
                DRUID = 'the Feral cat damage build: Leader of the Pack, Rend and Tear, Shifting Power, then Restoration\'s '
                    .. 'Heart of the Wild and Naturalist (+10% all damage), Shredding Attacks, Balance\'s Genesis for the bleeds'}   -- TRAIN-19o
T.TALENT_CHECK = 0.3          -- TRAIN-19: seconds after the point is applied before the talents are read again (ours;
                              -- TRAIN-19t: the game's adapter says when, a second after each commit)

local open = nil              -- the trainer window: {npc, name, kind, at}
local resetHere = false       -- TRAIN-19l: the talk window open shows the trainer's "unlearn my talents"
local function me() return FS.ask('Characters', 'me') or {} end
local function money(c) return math.max(0, FS.game.money() - T.FLOOR * ((c or me()).level or 1)) end
local function gold(c)
    c = tonumber(c) or 0
    local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. 'g' end
    if s > 0 then out[#out + 1] = s .. 's' end
    if k > 0 or #out == 0 then out[#out + 1] = k .. 'c' end
    return table.concat(out, ' ')
end
local function isPet(s) return T.PET_SKILLS[tostring(s.name or '')] == true end
local function isRiding(s) return tostring(s.name or ''):find('Riding', 1, true) ~= nil end
local function className(class) return class and (class:sub(1, 1) .. class:sub(2):lower()) or nil end
local function names(list)
    local seen, out = {}, {}
    for _, n in ipairs(list) do if not seen[n] then seen[n] = true; out[#out + 1] = n end end
    table.sort(out)
    if #out > 6 then out = {out[1], out[2], out[3], out[4], out[5], out[6], 'more'} end
    return table.concat(out, ', ')
end
local function recent()
    local s = T:charSaved()
    s.recent = s.recent or {}
    return s.recent
end
local function learnedNow(name)
    local t = recent()[name]
    return t ~= nil and FS.game.time() - t < T.RECENT
end

----------------------------------------------------------------------------------------------------- trainers
-- TRAIN-06, 06a, 06b, Q-SPELL-05: what an NPC trains, by QuestieDB's title first ("Weapon Master", "Portal Trainer" and
-- another class's trainer are never his class trainer); else by its list: only pet skills is a pet trainer, riding a
-- riding trainer, lessons of level 2 or more sharing 3 of his class's spells his class trainer (TRAIN-04a).
local classNames = {}
local function lessonNames(class)
    if classNames[class] then return classNames[class] end
    local out = {}
    for _, l in ipairs(FS.ask('Trainer data', 'upTo', class, 60) or {}) do
        local n = FS.game.spellName(l.spell)
        if n then out[n] = true end
    end
    classNames[class] = out
    return out
end
function T.titleOf(npc) local n = FS.ask('Quest data', 'npc', npc); return n and n.title or nil end
function T.titleKind(title, class)
    title = tostring(title or '')
    if title == 'Weapon Master' then return 'weapon' end
    if title == T.PORTAL_TITLE then return 'portal' end
    if title == 'Pet Trainer' then return 'pet' end
    if title:find('Riding', 1, true) then return 'riding' end
    if class and title == className(class) .. ' Trainer' then return 'class' end
    local any = title:match('^(%a+) Trainer$')
    if any and CLASSES[any] then return 'other' end
    return nil
end
function T.kindOf(npc, services, class)
    local byTitle = T.titleKind(T.titleOf(npc), class)
    if byTitle then return byTitle end
    local pet, riding, n = false, false, 0
    local mine = class and lessonNames(class) or {}
    for _, s in ipairs(services or {}) do
        if isRiding(s) then riding = true
        elseif isPet(s) then pet = true
        elseif (tonumber(s.level) or 0) >= 2 and mine[s.name] then n = n + 1 end
    end
    if n >= 3 then return 'class' end
    if pet then return 'pet' end
    if riding then return 'riding' end
    return 'other'
end

-- The trainers of a kind on his side: QuestieDB's NPCs titled for it ("Mage Trainer", "Pet Trainer", "Portal Trainer",
-- "Weapon Master"), and those he met whose window read as that kind. {{npc, name, map, x, y}}.
local byTitle = {}
function T.trainers(kind, class, side)
    local title = ({class = class and (className(class) .. ' Trainer'), pet = 'Pet Trainer', portal = T.PORTAL_TITLE,
                    weapon = 'Weapon Master'})[kind]
    local k = tostring(title) .. '|' .. tostring(side)
    local list = byTitle[k]
    if not list then
        list = {}
        for _, n in ipairs(title and FS.ask('Quest data', 'serving', 'TRAINER', side) or {}) do
            if n.title == title and n.map then list[#list + 1] = {npc = n.id, name = n.name, map = n.map, x = n.x, y = n.y} end
        end
        byTitle[k] = list
    end
    local out, seen = {}, {}
    for _, t in ipairs(list) do out[#out + 1] = t; seen[t.npc] = true end
    for npc, r in pairs(T:charSaved().reads or {}) do
        npc = tonumber(npc)
        if npc and not seen[npc] and r.kind == kind and r.map then
            out[#out + 1] = {npc = npc, name = r.name, map = r.map, x = r.x, y = r.y}
        end
    end
    return out
end

-- TRAIN-03 (11-26: "if i'm out questing i don't wanna see something go train for spells"; "anywhere with a class
-- trainer"): a trainer counts only in a town he is in: within reach (Travel's near) or on the capital's map he stands on.
local function inTown()
    local t = FS.ask('Travel', 'inTown')
    if t == nil then t = FS.game.resting() end
    return t == true
end
local function reachable(t)
    if not (t and t.map) then return false end
    if FS.ask('Travel', 'near', t) then return true end
    local here = FS.ask('Travel', 'here')
    return here ~= nil and here.map == t.map and FS.game.CAPITALS ~= nil and FS.game.CAPITALS[t.map] ~= nil
end
-- The nearest trainer of a list in the town he is in, else nothing.
-- TRAIN-03b (12-03, Thumpwell in Coldridge Valley: "you haven't had me train yet as a warrior even though i've been right
-- near the warrior trainer with spells to learn"; "i mean, putting it in an errand"): out of a town too, a trainer within
-- reach (Travel's near) is one: a starting hub with no mailbox (Anvilmar's Thran Khorman) is never a town. His class
-- trainer and a hunter's pet trainer only (`nearOk`); a profession's stays a town's (PROF rank rows).
function T.inTown(list, nearOk)
    local town = inTown()
    if not town and not nearOk then return nil end
    local best, bestD
    for _, t in ipairs(list or {}) do
        if (town and reachable(t)) or (not town and t and t.map and FS.ask('Travel', 'near', t)) then
            local d = FS.ask('Travel', 'yards', t) or 1e9
            if not bestD or d < bestD then best, bestD = t, d end
        end
    end
    return best
end
local function placeOf(t) return {map = t.map, x = t.x, y = t.y, name = t.name, npc = t.npc} end

--------------------------------------------------------------------------------------------------- what is due
-- TRAIN-10, TRAIN-17 (11-27: "5. yes"): his class's lessons up to his level that the game says he lacks, and can take:
-- each one's earlier rank or the spell it needs known or taken with it; a talent's own lesson never, a later rank of one
-- only once the earlier is known. The mage's teleports and portals are the portal trainers' (TRAIN-06b, 16), never here.
local function portalLesson(l, name)
    return l.side ~= nil and type(name) == 'string' and (name:find('^Teleport: ') ~= nil or name:find('^Portal: ') ~= nil)
end
-- 11-29 (Tidwell, all his spells learned, told "Train level 16 spells" for Devotion Aura and Retribution Aura): with
-- WhatsTraining loaded its own view of each lesson decides (TRAIN-10: its Forever data is the class training); a lesson
-- it does not list falls back to the game's spell check.
T.WT_LACKS = {available = true, missingReqs = true}
T.WT_KNOWN = {known = true, knownPet = true}
local function wtStatus()
    local list = FS.game.wtSpells()
    if not list then return nil end
    local st = {}
    for _, s in ipairs(list) do if tonumber(s.id) then st[tonumber(s.id)] = s.status end end
    return st
end
function T.classDue(c)
    c = c or me()
    if not (c.class and c.level) then return nil end
    local rows = FS.ask('Trainer data', 'upTo', c.class, c.level, c.side) or {}
    local byId, lack = {}, {}
    local isMe = c.key == nil or c.key == FS.game.me()                    -- WhatsTraining sees the one playing
    local wt = isMe and wtStatus() or nil
    local function knows(id)
        local s = wt and wt[id]
        if s then return T.WT_KNOWN[s] == true end
        return FS.game.knowsSpell(id)
    end
    for _, l in ipairs(rows) do
        byId[l.spell] = l
        local s = wt and wt[l.spell]
        if s then lack[l.spell] = T.WT_LACKS[s] == true else lack[l.spell] = FS.game.knowsSpell(l.spell) == false end
    end
    local ok = {}
    local function can(id, depth)
        if ok[id] ~= nil then return ok[id] end
        if depth > 20 then return false end
        local l = byId[id]
        local res = l ~= nil
        if res then
            if l.talent and not l.needs then res = false end                     -- a talent's own: never a lesson
            for _, n in ipairs(l.needs or {}) do
                if knows(n) ~= true and not (lack[n] and can(n, depth + 1)) then res = false end
            end
        end
        ok[id] = res
        return res
    end
    local out = {cost = 0, level = 0, names = {}, lessons = {}}
    for _, l in ipairs(rows) do
        if lack[l.spell] and can(l.spell, 0) then
            local name = FS.game.spellName(l.spell) or ('spell ' .. l.spell)
            if not portalLesson(l, name) and not learnedNow(name) then
                out.lessons[#out.lessons + 1] = {spell = l.spell, name = name, level = l.level, cost = l.cost or 0}
                out.names[#out.names + 1] = name
                out.cost = out.cost + (l.cost or 0)
                if l.level > out.level then out.level = l.level end
            end
        end
    end
    return out
end

-- TRAIN-16: a mage's teleports and portals at or under his level that he lacks, each at the portal trainer of its city
-- (Teleport: Darnassus at Elissa Dumas in Darnassus); a portal trainer's own read wins (its level, its cost after the
-- reputation discount). {{spell, name, level, cost, trainer}}.
local mapNames
function T.portalsDue(c)
    c = c or me()
    if c.class ~= 'MAGE' or not c.level then return {} end
    mapNames = mapNames or FS.ask('Quest data', 'mapNames') or {}
    local trainers = T.trainers('portal', c.class, c.side)
    local out = {}
    for _, l in ipairs(FS.ask('Trainer data', 'upTo', 'MAGE', 60, c.side) or {}) do
        local name = l.side and FS.game.spellName(l.spell)
        local city = name and portalLesson(l, name) and name:match('^%a+: (.+)$')
        if city and FS.game.knowsSpell(l.spell) == false and not learnedNow(name) then
            local trainer
            for _, t in ipairs(trainers) do
                if tostring(mapNames[t.map] or ''):find(city, 1, true) then trainer = t; break end
            end
            local read = trainer and T:charSaved().portal and T:charSaved().portal[name]
            local at = tonumber(read and read.level) or l.level
            local cost = tonumber(read and read.cost) or l.cost or 0
            if at <= c.level then out[#out + 1] = {spell = l.spell, name = name, level = at, cost = cost, trainer = trainer} end
        end
    end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.name < b.name end)
    return out
end

-- TRAIN-08, 09, 12, Q-SPELL-16: what a trainer's record says is owed at his level: what it listed between the level it
-- was read at and his level now, and what the visit left that it could not pay for (an available one he could have
-- bought was his choice). The pet's record: his own last read at a pet trainer, else ArthasForever2's.
function T.owed(rec, level, keep)
    local read = tonumber(rec.level) or 0
    local left, leftList, newList = 0, {}, {}
    for _, s in ipairs(rec.services or {}) do
        local lv = tonumber(s.level) or 0
        if lv >= 1 and s.category ~= 'used' and keep(s) and not learnedNow(s.name) then
            if lv <= read then
                if s.category == 'available' then left = left + (s.cost or 0); leftList[#leftList + 1] = s end
            elseif lv <= level then
                newList[#newList + 1] = s
            end
        end
    end
    local due = {cost = 0, level = 0, names = {}}
    local function add(s)
        due.cost = due.cost + (s.cost or 0)
        if (s.level or 0) > due.level then due.level = s.level end
        due.names[#due.names + 1] = s.name
    end
    if left > (rec.money or 0) then for _, s in ipairs(leftList) do add(s) end end
    for _, s in ipairs(newList) do add(s) end
    return due
end
function T.petRecord()
    local best
    for _, r in pairs(T:charSaved().reads or {}) do
        if r.kind == 'pet' and (not best or (r.at or 0) > (best.at or 0)) then best = r end
    end
    if best then return best end
    local carried = T:charSaved().carried
    local tr = carried and carried.trainRecord
    return type(tr) == 'table' and type(tr.pet) == 'table' and tr.pet or nil
end
-- TRAIN-12c (12-02: "you didn't have me upgrade my pet spells when i hit 24"; "just let me know when pet training is
-- available"): a pet trainer's window lists only what he can buy now (his reads at Karrina Mekenda at 24 and Quel'dora
-- Quickgale at 14 held nothing at all), so the ranks of the levels after a read come from the guide's pet trainer list.
local function guidePet(c)
    for _, t in ipairs(T.trainers('pet', c.class, c.side)) do
        local out = {}
        for _, L in ipairs(FS.ask('World', 'lessons', t.npc) or {}) do
            local lv = tonumber(L.level) or 0
            if isPet(L) and lv > 0 then
                out[#out + 1] = {name = L.name, level = lv, cost = tonumber(L.cost) or 0, category = 'unavailable'}
            end
        end
        if #out > 0 then return out end
    end
    return nil
end
function T.petDue(c)
    c = c or me()
    if c.class ~= 'HUNTER' or (c.level or 0) < T.PET_FROM then return nil end
    local rec = T.petRecord()
    if not rec then return nil end                                -- TRAIN-10: never read, nothing owed
    local guide = guidePet(c)
    if guide then
        local read, merged, listed = tonumber(rec.level) or 0, {}, {}
        for _, s in ipairs(rec.services or {}) do
            merged[#merged + 1] = s
            listed[tostring(s.name) .. '|' .. tostring(s.level)] = true
        end
        for _, s in ipairs(guide) do
            if s.level > read and not listed[s.name .. '|' .. s.level] then merged[#merged + 1] = s end
        end
        rec = {level = rec.level, money = rec.money, services = merged}
    end
    return T.owed(rec, c.level, isPet)
end
-- TRAIN-12c: once a level, a chat line that pet lessons are due and where the pet trainers are (the row itself shows
-- only in a town with one, TRAIN-03).
function T.sayPet(c, pet)
    if not (pet and pet.cost > 0) then return end
    local s = T:charSaved()
    local key = tostring(c.level) .. '|' .. names(pet.names)
    if s.petSaid == key then return end
    s.petSaid = key
    mapNames = mapNames or FS.ask('Quest data', 'mapNames') or {}
    local list = {}
    for _, t in ipairs(T.trainers('pet', c.class, c.side)) do
        if mapNames[t.map] then list[#list + 1] = {t = t, d = FS.ask('Travel', 'yards', t) or 1e9} end
    end
    table.sort(list, function(a, b) if a.d ~= b.d then return a.d < b.d end return tostring(a.t.name) < tostring(b.t.name) end)
    local where, seen = {}, {}
    for _, e in ipairs(list) do                                       -- the three nearest, one a town
        local town = mapNames[e.t.map]
        if #where < 3 and not seen[town] then
            seen[town] = true
            where[#where + 1] = tostring(e.t.name) .. ' in ' .. tostring(town)
        end
    end
    FS.game.say("Pet training is ready: " .. names(pet.names) .. ' (' .. gold(pet.cost) .. ').'
        .. (#where > 0 and (' Nearest pet trainers: ' .. table.concat(where, ', ') .. '; it shows on your To do there.') or ''))
end

-- TRAIN-13: riding, known from the skill line or the spell book; neither read: nothing said.
function T.ridingDue(c)
    c = c or me()
    local level = c.level or 0
    if level < T.RIDING[1].level or not (c.skills or c.spells) then return nil end
    local r = c.skills and c.skills.Riding and c.skills.Riding.rank or 0
    for _, step in ipairs(T.RIDING) do
        if level >= step.level and r < step.rank and not FS.ask('Characters', 'knows', step.name) then
            local cost = step.cost
            for _, rd in pairs(T:charSaved().reads or {}) do
                for _, s in ipairs(rd.kind == 'riding' and rd.services or {}) do
                    if s.name == step.name and (s.cost or 0) > 0 then cost = s.cost end
                end
            end
            return {name = step.name, cost = cost, npc = T.RIDING_TRAINERS[c.race or '']}
        end
    end
    return nil
end

-- GEAR-07, SKILL-03: the weapon skills a held better weapon waits for (Dual Wield is a class lesson, not a master's).
function T.weaponSkills()
    local out, seen = {}, {}
    for _, x in ipairs(FS.ask('Gear', 'learn') or {}) do
        if x.skill and x.skill ~= 'Dual Wield' and not seen[x.skill] then
            seen[x.skill] = true
            out[#out + 1] = {skill = x.skill, item = x.item}
        end
    end
    return out
end
-- GEAR-07a: a weapon master that teaches it, read at its window (its fee), else the guide's that teach it. GEAR-07b
-- (12-01, his "Learn Thrown · Woo Ping": "HE DOESN'T offer throwe, only polearms at level 20"): a master whose window
-- he read without the skill, or whom the guide lists without it, is never sent to for it.
local function weaponMasters(skill, c)
    local read, others, without = {}, {}, {}
    for npc, r in pairs(T:charSaved().reads or {}) do
        if r.kind == 'weapon' then
            local has = false
            for _, s in ipairs(r.services or {}) do
                if s.name == skill then
                    has = true
                    if s.category ~= 'used' and r.map then
                        read[#read + 1] = {npc = tonumber(npc), name = r.name, map = r.map, x = r.x, y = r.y, cost = s.cost}
                    end
                end
            end
            if not has then without[tonumber(npc) or -1] = true end
        end
    end
    if #read > 0 then return read, true end
    for _, t in ipairs(T.trainers('weapon', c.class, c.side)) do
        local teaches = FS.ask('World', 'weaponSkills', t.npc)
        local listed = false
        for _, s in ipairs(teaches or {}) do if s == skill then listed = true end end
        if not without[tonumber(t.npc) or -1] and (teaches == nil or listed) then others[#others + 1] = t end
    end
    return others, false
end

------------------------------------------------------------------------------------------------------ the rows
-- TRAIN-19: the build's next talent while a point is free: {name, rank (the one it reaches), max, tree, row, node, config,
-- free}; nil without a build for his class, a point free or the talents read (T.talentWhy says which).
local function nextOf(build, now, why)
    for _, b in ipairs(build) do
        local n = now.nodes[b[1]]
        if not n then return nil, 'the game has no talent ' .. b[1] end
        if n.rank < b[2] then
            return {name = b[1], rank = n.rank + 1, max = n.max, tree = b[3], row = b[4], node = n.node,
                    config = now.config, free = now.free, why = why}
        end
    end
    return nil, 'the build is done'
end
-- TRAIN-19g: whether a build holds every point he has spent (each talent no higher than the build takes it);
-- TRAIN-19q1: `kept` talents (the build's before a change) hold too
local function holds(build, now, kept)
    local top = {}
    for _, b in ipairs(build) do top[b[1]] = math.max(top[b[1]] or 0, b[2]) end
    for _, b in ipairs(kept or {}) do top[b[1]] = math.max(top[b[1]] or 0, b[2]) end
    for name, n in pairs(now.nodes or {}) do
        if (n.rank or 0) > (top[name] or 0) then return false end
    end
    return true
end
-- The two builds' names inside a sentence ("single target or AoE", "shadow or healing").
function T.buildWords(names)
    local say = names.say or {}
    return say[1] or names.first:lower(), say[2] or names.second
end
-- TRAIN-19c, 19q: where the builds part, {"shadow, healing or discipline", "shadow takes X next, healing takes Y next, ..."}
function T.forkWords(tal)
    local one, two = T.buildWords(tal.names)
    local sides = {{one, tal.a}, {two, tal.b}}
    if tal.third then sides[3] = {tal.third.say or tal.third.name:lower(), tal.c} end
    local said, nexts = {}, {}
    for _, s in ipairs(sides) do
        if s[2] then
            said[#said + 1] = s[1]
            nexts[#nexts + 1] = s[1] .. ' takes ' .. s[2].name .. ' next'
        end
    end
    local words = #said > 2 and (table.concat(said, ', ', 1, #said - 1) .. ' or ' .. said[#said]) or table.concat(said, ' or ')
    return words, table.concat(nexts, ', ')
end
-- TRAIN-19c: where his class's two builds part and he has picked neither, {fork = true, a = the first's next, b = the
-- second's, names = the class's second-build entry}. TRAIN-19g (12-05: the priest's two part at the first point, and
-- Brightwell's 5 points are Shadow's): unpicked, a character whose spent points only one build holds follows that one.
function T.talentDue(c)
    c = c or me()
    local build = T.TALENT_BUILDS[c.class or '']
    if not build then
        -- TRAIN-19m (12-11, Lenna's hunter at 34: "she can't press the 2nd todo to place her talent point"): no build
        -- for his class, a point free is still the Quick button's: its press opens the talent window for his own pick
        T.talentWhy = 'no build for ' .. tostring(c.class)
        local now = FS.game.talentNow(c.level)
        if now and (now.free or 0) > 0 then return {open = true, free = now.free} end
        return nil
    end
    local now, why = FS.game.talentNow(c.level)
    T.talentRead = now and {spent = now.spent, game = now.game, byLevel = now.byLevel, free = now.free} or why
    if not now then T.talentWhy = why; return nil end
    local second = T.TALENT_SECOND[c.class or '']
    -- TRAIN-19q: the third build picked (the priest's Discipline): points spent outside it ask a reset at his class
    -- trainer first (TRAIN-19l's errand), then it is followed
    local third = second and T.TALENT_THIRD[c.class or '']
    if third and FS.setting('Training', 'talentBuild') == 3 then
        if (now.spent or 0) > 0 and not holds(third.build, now, third.kept) then
            T.talentWhy = nil
            local from = (holds(build, now) and second.first) or (holds(second.build, now) and second.second) or nil
            return {reset = true, free = now.free, spent = now.spent,
                    lev = {switch = true, say = from, into = third.name}}
        end
        if (now.free or 0) <= 0 then T.talentWhy = 'no point free'; return nil end
        local due, whyNot = nextOf(third.build, now, third.why)
        T.talentWhy = (not due) and whyNot or nil
        return due
    end
    -- TRAIN-19k: the class's leveling build first, while every point spent is its own; from its last level a reset
    local lev = T.TALENT_LEVELING[c.class or '']
    local leveling = false
    if lev then
        local spent = (now.spent or 0) > 0
        local its = spent and holds(lev.build, now) and not holds(build, now) and not (second and holds(second.build, now))
        if (c.level or 0) >= lev.untilLevel then
            if its then
                T.talentWhy = nil
                return {reset = true, lev = lev, free = now.free, spent = now.spent}
            end
        elseif its or not spent then
            leveling = true
        end
    end
    if (now.free or 0) <= 0 then T.talentWhy = 'no point free'; return nil end
    if leveling then
        local due, whyNot = nextOf(lev.build, now, lev.why)
        T.talentWhy = (not due) and whyNot or nil
        return due
    end
    local pick = second and FS.setting('Training', 'talentBuild') or 1
    if lev and pick ~= 1 and pick ~= 2 then pick = lev.after end              -- TRAIN-19k: past it, unpicked: `after`
    if second and pick ~= 1 and pick ~= 2 and (now.spent or 0) > 0 then
        local a, b = holds(build, now), holds(second.build, now)
        if a ~= b then pick = a and 1 or 2 end
        -- TRAIN-19q: points only the third build holds follow it, unpicked
        if third and not a and not b and holds(third.build, now, third.kept) then
            local due, whyNot = nextOf(third.build, now, third.why)
            T.talentWhy = (not due) and whyNot or nil
            return due
        end
    end
    -- TRAIN-19k6: a second build for his second set of talents is not asked about before its level (the warlock's 40)
    if second and second.from and (c.level or 0) < second.from and pick ~= 2 then pick = 1 end
    local first = T.TALENT_WHY[c.class or '']
    local due, whyNot
    if pick == 2 then
        due, whyNot = nextOf(second.build, now, second.why)
    else
        due, whyNot = nextOf(build, now, first)
        if pick ~= 1 then
            local other = nextOf(second.build, now, second.why)
            -- TRAIN-19q: the third build's next asked beside them where it parts too
            local more = third and nextOf(third.build, now, third.why)
            local function differ(x, y) return x and y and (x.name ~= y.name or x.rank ~= y.rank) end
            if due and (differ(due, other) or differ(due, more)) then
                T.talentWhy = nil
                return {fork = true, a = due, b = other, c = more, names = second, third = third, free = now.free}
            end
            if not due then due = other or more end
        end
    end
    T.talentWhy = (not due) and whyNot or nil
    return due
end

-- QUEST-06z (12-06, his pick "Talent first, out of combat"): out of a fight a free talent point's Quick rank: after
-- QUEST-22e's "Not here" (1), ahead of a quest's item at its place (QUEST-06y, 2) and the rest (9); in a fight the 9.
T.QUICK_CALM = 1.5
local raised = {}
local function raise(key, need) raised[key] = true; T:need(key, need) end
function T.update()
    local c = me()
    local want = {}
    local function keep(key) want[key] = true end
    if c.level and not FS.ask('Characters', 'resting') then                 -- OTHER-09: nothing for a Resting character
        local purse = money(c)
        local due = T.classDue(c)
        -- 11-29 ("or training skills for that matter"): in Crafting Mode no trainer trip of any kind; a trainer's window he
        -- opens himself still learns on his press (TRAIN-05, below)
        local crafting = FS.ask('Crafting', 'on') == true
        -- TRAIN-19: a talent point free: the build's next talent, anywhere (Crafting Mode too: no trip)
        -- TRAIN-19f (12-05: "talent point todos should only show on the 2nd todo. the main todo is only designated for
        -- quests in any mode"): the talent is the Quick button's, in every mode, never a row or the To do's
        local tal = T.talentDue(c)
        if tal and tal.reset then
            -- TRAIN-19k: the leveling build's points still spent at its last level: the row asks for the reset
            -- TRAIN-19l (12-07, "forever resets talents at your class trainer"): in a town with his class trainer (or
            -- one within reach, TRAIN-03b) the reset is an errand at that trainer, as his class training is; elsewhere
            -- the Quick button's quiet line names his class trainer
            keep('talent')
            local why
            if tal.lev.switch then                                                      -- TRAIN-19q: a build he switched to
                why = string.format('You follow the %s build now and your %d points are in %s: reset your talents (%s '
                    .. 'the first time, more each one after) and they come back for %s (TRAIN-19q)', tal.lev.into,
                    tal.spent or 0, tal.lev.say and ('the ' .. tal.lev.say .. ' build') or 'other talents',
                    gold(T.RESET_FIRST), tal.lev.into)
            else
                why = string.format('Your %s build was to level %d: reset your talents (%s the first time, '
                    .. 'more each one after) and the %d points come back for %s (TRAIN-19k)',
                    tal.lev.say, tal.lev.untilLevel - 1, gold(T.RESET_FIRST), tal.spent or 0, tal.lev.into)
            end
            local t = not crafting and T.inTown(T.trainers('class', c.class, c.side), true)
            if resetHere then
                raise('talent', {words = 'Talent reset here: press, then Accept (' .. gold(T.RESET_FIRST) .. ' the first time)',
                                 urgency = 'now', quick = true, quickFirst = true,
                                 why = why .. '. The press picks the trainer\'s "unlearn my talents"; the game then asks you '
                                     .. 'to accept its price (TRAIN-19l)'})
            elseif t then
                raise('talent', {words = 'Talent reset · ' .. tostring(t.name), urgency = 'soon',
                                 place = placeOf(t), minutes = FS.ask('Travel', 'minutes', t),
                                 why = why .. '. Forever resets talents at your class trainer: talk to ' .. tostring(t.name)
                                     .. ' and press this row (TRAIN-19l)'})
            else
                raise('talent', {words = 'Talent reset at your ' .. className(c.class) .. ' trainer ('
                                     .. gold(T.RESET_FIRST) .. ' the first time), then ' .. tal.lev.into,
                                 urgency = 'soon', quick = true,
                                 why = why .. '. Forever resets talents at your class trainer: in a town with one, this '
                                     .. 'is an errand there (TRAIN-19l)'})
            end
        elseif tal and tal.open then
            keep('talent')                                                                              -- TRAIN-19m
            raise('talent', {words = 'Talent point free: press to open your talents', urgency = 'now', quick = true,
                             quickCalm = T.QUICK_CALM,                                                   -- QUEST-06z
                             act = T.talentsAct(),                                                       -- TRAIN-19p
                             why = string.format('%d point%s free, and the addon has no %s build: the press opens your '
                                 .. 'talent window to place it yourself (TRAIN-19m)', tal.free, tal.free == 1 and '' or 's',
                                 className(c.class))})
        elseif tal and tal.fork then
            -- TRAIN-19c: where the two builds part, the row asks; his pick on its menu (right-click)
            keep('talent')
            local one, two = T.buildWords(tal.names)
            local why
            if tal.third and tal.c then                                                      -- TRAIN-19q: three
                local all, nexts = T.forkWords(tal)
                one, two = all, nil
                why = 'Your builds part here: ' .. nexts .. '. Press to pick; the Menu\'s "Talent build" changes it later '
                    .. '(TRAIN-19c, TRAIN-19f, TRAIN-19q)'
            else
                why = string.format('Your two builds part here: %s takes %s next, %s takes %s. Press to '
                    .. 'pick; Settings, Training, "Talent build" changes it later (TRAIN-19c, TRAIN-19f)',
                    one, tal.a.name, two, tal.b.name)
            end
            raise('talent', {words = 'Talent: ' .. one .. (two and (' or ' .. two) or '') .. '? (press to pick)',
                             urgency = 'now', quick = true, quickCalm = T.QUICK_CALM,                   -- QUEST-06z
                             why = why})
        elseif tal then
            keep('talent')
            local what = tal.name .. ' ' .. tal.rank .. '/' .. tal.max
            local win = T.byWindow(what)                                                                -- TRAIN-19p
            raise('talent', {words = 'Talent: ' .. what .. (win and ' · press to open your talents' or ''),
                             urgency = 'now', quick = true, quickCalm = T.QUICK_CALM,                    -- QUEST-06z
                             act = win and T.talentsAct() or nil,
                             why = tal.tree .. ' tree, row ' .. tal.row .. ': ' .. tostring(tal.why or 'the build')
                                 .. (win and '. The game would not take it from the addon: the press opens your talent '
                                     .. 'window with it ringed, for your own click' or '') .. ' (TRAIN-19)'})
        end
        -- TRAIN-01, 02, 03, 04: his class trainer's row, only in a town with one, with the gold
        if due and #due.lessons > 0 and not crafting and not (open and open.kind == 'class') then
            local t = T.inTown(T.trainers('class', c.class, c.side), true)
            if t and purse >= due.cost then
                keep('class')
                raise('class', {words = 'Train level ' .. due.level .. ' spells · ' .. tostring(t.name), urgency = 'soon',
                                place = placeOf(t), minutes = FS.ask('Travel', 'minutes', t),
                                why = names(due.names) .. ': ' .. gold(due.cost) .. ' at ' .. tostring(t.name)
                                    .. ' (TRAIN-01, TRAIN-03)'})
            end
        end
        -- TRAIN-12: a hunter's pet skills, the same way
        local pet = T.petDue(c)
        if not crafting and not open then T.sayPet(c, pet) end                -- TRAIN-12c
        if pet and pet.cost > 0 and not crafting and not (open and open.kind == 'pet') then
            local t = T.inTown(T.trainers('pet', c.class, c.side), true)
            if t and purse >= pet.cost then
                keep('pet')
                raise('pet', {words = "Train your pet's skills · " .. tostring(t.name), urgency = 'soon', place = placeOf(t),
                              minutes = FS.ask('Travel', 'minutes', t),
                              why = "Your pet's skills (" .. names(pet.names) .. '): ' .. gold(pet.cost) .. ' (TRAIN-12)'})
            end
        end
        -- TRAIN-16 (11-27: "2. trip of its own"): each teleport or portal due is a trip from anywhere, with the gold
        for _, p in ipairs(crafting and {} or T.portalsDue(c)) do
            local key = 'portal:' .. p.spell
            if p.trainer and not (open and open.kind == 'portal' and open.npc == p.trainer.npc) then
                keep(key)
                local who = tostring(p.trainer.name)
                local town = mapNames and mapNames[p.trainer.map]
                if purse >= p.cost then
                    raise(key, {words = 'Learn ' .. p.name .. ' · ' .. who, urgency = 'now', place = placeOf(p.trainer),
                                minutes = FS.ask('Travel', 'minutes', p.trainer),
                                why = p.name .. ' (level ' .. p.level .. '): ' .. gold(p.cost) .. ' at ' .. who
                                    .. (town and (' in ' .. town) or '') .. ', a portal trainer (TRAIN-16)'})
                else
                    raise(key, {words = 'Save for ' .. p.name, urgency = 'someday', wait = 'Waits for gold',
                                why = p.name .. ' costs ' .. gold(p.cost) .. ' at ' .. who .. '; you have ' .. gold(purse)
                                    .. ' to spend (TRAIN-02, TRAIN-16)'})
                end
            end
        end
        -- GEAR-07, SKILL-03: "Learn X" at a weapon master, in a town with one, once the fee is there
        for _, w in ipairs(crafting and {} or T.weaponSkills()) do
            local key = 'weapon:' .. w.skill
            local list, read = weaponMasters(w.skill, c)
            local t = not (open and open.kind == 'weapon') and T.inTown(list)
            local fee = (t and t.cost) or T.WEAPON_FEE
            if t and purse >= fee then
                keep(key)
                raise(key, {words = 'Learn ' .. w.skill .. ' · ' .. tostring(t.name), urgency = 'soon', place = placeOf(t),
                            minutes = FS.ask('Travel', 'minutes', t),
                            why = 'To wield ' .. tostring(FS.ask('Item data', 'name', FS.game.itemId(w.item))) .. ': '
                                .. (read and (gold(fee) .. ' at ' .. tostring(t.name))
                                    or ('a weapon master; its window tells whether it teaches ' .. w.skill)) .. ' (GEAR-07, SKILL-03)'})
            end
        end
        -- TRAIN-13: riding at 40 and 60, at his race's riding trainer, in its town
        local rd = T.ridingDue(c)
        if rd and rd.npc and not crafting and not (open and open.kind == 'riding') then
            local n = FS.ask('Quest data', 'npc', rd.npc)
            local t = n and n.map and T.inTown({{npc = rd.npc, name = n.name, map = n.map, x = n.x, y = n.y}})
            if t and purse >= rd.cost then
                keep('riding')
                raise('riding', {words = 'Train riding · ' .. tostring(t.name), urgency = 'soon', place = placeOf(t),
                                 minutes = FS.ask('Travel', 'minutes', t),
                                 why = rd.name .. ' (the mount comes with it): ' .. gold(rd.cost) .. ' (TRAIN-13)'})
            end
        end
        -- PROF-08, PROF-02a: a gathering profession at its cap trains its next rank
        for key in pairs(T.rankRows and T.rankRows(purse, crafting) or {}) do keep(key) end
        -- TRAIN-05: at the trainer's window, one press learns what the purse covers
        local here = open and T.atWindow()
        if here then
            keep('learn')
            raise('learn', {words = here.words, urgency = 'now', why = here.why, act = here.act})
        end
    end
    for key in pairs(raised) do
        if not want[key] then raised[key] = nil; T:drop(key) end
    end
end

--------------------------------------------------------------------------------------------------- the window
-- What the window open now teaches him that he wants: his class trainer every lesson available, the pet trainer the
-- pet's, a portal trainer its teleports and portals, a weapon master only the skill a held weapon waits for (SKILL-03),
-- the riding trainer riding (TRAIN-06: never another trainer's).
local function wanted(s)
    if not open then return false end
    if open.kind == 'class' or open.kind == 'portal' then return true end
    if open.kind == 'pet' then return isPet(s) end
    if open.kind == 'riding' then return isRiding(s) end
    if open.kind == 'weapon' then
        for _, w in ipairs(T.weaponSkills()) do if w.skill == s.name then return true end end
    end
    return false
end
local function plan()
    local purse = money()
    local buy, short = {}, {}
    local list = FS.game.trainerServices()
    for i = #list, 1, -1 do                                    -- Q-SPELL-06: from the last index to the first
        local s = list[i]
        if s.category == 'available' and wanted(s) then
            if s.cost <= purse then buy[#buy + 1] = s; purse = purse - s.cost else short[#short + 1] = s.name end
        end
    end
    return buy, short
end
-- A lesson by its name and level (this client gives no rank: two ranks of a pet skill differ by their level).
local function lesson(s) return tostring(s.name) .. ' (level ' .. tostring(s.level or '?') .. ')' end
T.lesson = lesson
-- TRAIN-05a (12-01: "The game blocked ForeverSquire (f())" at his pet trainer: BuyTrainerService is the game's own on
-- Forever): the row names the lessons and the next to click; with his test switch on, while the window has a wanted
-- lesson selected, the To do presses the trainer's own Train button for it (a secure /click: one lesson a press).
function T.atWindow()
    if not open or FS.game.trainerShown() == false then return nil end
    local buy = plan()
    if #buy == 0 then return nil end
    local cost, list = 0, {}
    for i = #buy, 1, -1 do cost = cost + buy[i].cost; list[#list + 1] = lesson(buy[i]) end
    local first = buy[#buy]                                       -- the list's first wanted (plan() goes last to first)
    local sel = FS.game.trainerSelected()
    local chosen
    for _, s in ipairs(buy) do if s.index == sel then chosen = s end end
    local button = T:setting('trainButton') and FS.game.trainButton()
    if button and chosen then
        return {words = 'Learn ' .. lesson(chosen) .. ' · the Train button (' .. gold(chosen.cost) .. ')',
                why = 'Wanted here: ' .. table.concat(list, ', ') .. ' (' .. gold(cost) .. '). The game buys lessons only '
                    .. "by its own Train button: this press clicks it for the selected one (TRAIN-05a)",
                act = {type = 'macro', macrotext = '/click ' .. button}}
    end
    return {words = 'Learn ' .. #buy .. (#buy == 1 and ' lesson' or ' lessons') .. ': click ' .. lesson(first) .. ', then Train',
            why = table.concat(list, ', ') .. ' (' .. gold(cost) .. '). The game lets only your own click on Train buy a '
                .. 'lesson (TRAIN-05a)'}
end

-- TRAIN-05, TRAIN-07, TRAIN-11, Q-SPELL-04, Q-SPELL-06: his press learns every wanted lesson the purse covers, marked at
-- once; the trainer is read again half a second later, and the chat says what is left.
-- TRAIN-05a: the press (no Train button armed) says what to click; nothing is bought or marked by the addon (the
-- trainer read after his own click says what was learned)
function T.buy()
    if not open then return end
    local here = T.atWindow()
    if here and here.act then T:after(T.READ_DELAY, T.read, 'trainer read'); return end     -- the Train button did it
    local buy, short = plan()
    if #buy == 0 then
        FS.game.say(#short > 0 and 'Not enough gold to learn anything here yet.' or 'Nothing left to learn here.')
        return
    end
    local list = {}
    for i = #buy, 1, -1 do list[#list + 1] = lesson(buy[i]) end
    FS.game.say('The game lets only your own click buy a lesson: click ' .. lesson(buy[#buy]) .. " in the trainer's list, "
        .. 'then Train. To learn here: ' .. table.concat(list, ', ') .. '.')
    if #short > 0 then FS.game.say('Still to learn, when the gold is there: ' .. table.concat(short, ', ') .. '.') end
end

-- The window read: who it is, what kind of trainer, and its list as shown (kept a trainer each: TRAIN-06's records, the
-- pet's, TRAIN-16's portal lessons kept after he learns them, the weapon masters' skills and fees).
function T.read()
    if not open or not open.npc then return end                          -- TRAIN-12b: no NPC, no trainer of ours
    local services = FS.game.trainerServices()
    local c = me()
    if FS.game.tradeskillTrainer() then open.kind = 'profession'; T.update(); return end      -- a profession's: not ours
    open.kind = T.kindOf(open.npc, services, c.class)
    if open.kind == 'pet' and c.class ~= 'HUNTER' then open.kind = 'other' end            -- TRAIN-12: hunters only
    local s = T:charSaved()
    s.reads = s.reads or {}
    local here = FS.ask('Travel', 'here') or {}
    local list = {}
    for _, sv in ipairs(services) do
        list[#list + 1] = {name = sv.name, level = sv.level, cost = sv.cost, category = sv.category}
    end
    if open.npc and open.kind ~= 'other' then
        s.reads[tostring(open.npc)] = {name = open.name, kind = open.kind, level = c.level, money = FS.game.money(),
                                       at = FS.game.time(), map = here.map, x = here.x, y = here.y, services = list}
        if open.kind == 'portal' then                               -- TRAIN-16: remembered after it is learned
            s.portal = s.portal or {}
            for _, sv in ipairs(list) do s.portal[sv.name] = {level = sv.level, cost = sv.cost, npc = open.npc} end
        end
        local n = 0
        for _ in pairs(s.reads) do n = n + 1 end
        if n > T.READS_KEEP then
            local oldest
            for k, r in pairs(s.reads) do if not oldest or (r.at or 0) < (s.reads[oldest].at or 0) then oldest = k end end
            s.reads[oldest] = nil
        end
    end
    T:announce('read', open.npc, open.kind)
    T.update()
end

-- What is due for a spell book of the UI (UI-60): the class lessons, the pet's, the teleports, and what the purse holds.
T:answer('due', function()
    local c = me()
    return {class = T.classDue(c), pet = T.petDue(c), portals = T.portalsDue(c), riding = T.ridingDue(c), purse = money(c)}
end)
T:answer('open', function() return open end)
T:answer('kindOf', T.kindOf)
T:answer('debug', function()
    local d = T.classDue() or {}
    local reads = {}
    for npc, r in pairs(T:charSaved().reads or {}) do reads[#reads + 1] = tostring(r.name) .. ' (' .. tostring(npc) .. ', ' .. tostring(r.kind) .. ')' end
    table.sort(reads)
    local acc = T:saved()
    return {classDue = d.names, classCost = d.cost, open = open, reads = reads,
            talents = {why = T.talentWhy, read = T.talentRead, try = T.talentTry, blocked = acc.talentBlocked,
                       learned = acc.talentLearned, build = FS.setting('Training', 'talentBuild'),
                       ways = acc.talentWays}}                                          -- TRAIN-19, 19c, 19t
end)

T.def.init = function(m)
    local b = m:imported()                   -- ArthasForever2's trainer records (training, trainerReads, trainRecord)
    local chars = m:charsSaved()
    if not (b and chars) then return end
    for key, rec in pairs(b.trainRecord or {}) do
        local v = type(rec) == 'table' and (rec.v or rec) or nil
        if type(v) == 'table' then
            chars[key] = chars[key] or {}
            chars[key].carried = chars[key].carried or {}
            chars[key].carried.trainRecord = v
        end
    end
end

local queued = false
local function soon()
    if queued then return end
    queued = true
    T:task(function() queued = false; T.update(); return nil end, {label = 'training'})
end
for _, e in ipairs({'Core.ready', 'Characters.levelUp', 'Characters.spells', 'Characters.skills', 'Characters.profSkills', 'Characters.changed',
                    'Travel.town', 'Gear.changed', 'Crafting.changed', 'Game.wtChanged'}) do
    T:listen(e, soon)
end
-- TRAIN-03b: out of a town, walking within reach of his class trainer (a hunter's pet trainer too) or out of it works the
-- rows out again; only the trainers on the map he stands on are measured, nothing more while he moves
local nearWas = false
function T.nearTrainer()
    local c = me()
    local here = FS.ask('Travel', 'here')
    if not (c.class and here and here.map) or FS.ask('Travel', 'inTown') == true then return false end
    for _, kind in ipairs(c.class == 'HUNTER' and {'class', 'pet'} or {'class'}) do
        for _, t in ipairs(T.trainers(kind, c.class, c.side)) do
            if t.map == here.map and FS.ask('Travel', 'near', t) then return t.npc or true end
        end
    end
    return false
end
T:listen('Travel.changed', function()
    local now = T.nearTrainer()
    if now ~= nearWas then nearWas = now; soon() end
end)
T:listen('TRAINER_SHOW', function()
    local npc, _, name = FS.game.npc()
    -- TRAIN-12b (12-01, his "Learn 8 lessons: click Great Stamina (level 1)" after he had trained his pet: the window his
    -- Beast Training spell opens fires the trainer's events with no NPC, lists the pet's skills for training points, and
    -- closes with no TRAINER_CLOSED): a trainer window with no NPC is no trainer of ours; nothing is read or raised
    open = {npc = npc, name = name, kind = (not npc) and 'other' or nil, at = FS.game.now()}
    if not npc then T.update(); return end
    T:after(T.READ_DELAY, T.read, 'trainer read')                  -- Q-SPELL-04
end)
local updating = false
T:listen('TRAINER_UPDATE', function()
    if not open or updating then return end
    updating = true
    T:after(T.READ_DELAY, function() updating = false; T.read() end, 'trainer read')
end)
T:listen('TRAINER_CLOSED', function() open = nil; soon() end)
-- TRAIN-07b: a lesson learned with the window open (his own click too) reads the trainer again
T:listen('LEARNED_SPELL_IN_TAB', function() if open then T:after(T.READ_DELAY, T.read, 'trainer read') end end)
-- TRAIN-19l: the open talk window's "unlearn my talents" option (the game's own words name both), else nothing.
function T.unlearnOption()
    for _, o in ipairs(FS.game.gossipOptions() or {}) do
        local n = tostring(o.name or ''):lower()
        if n:find('unlearn', 1, true) and n:find('talent', 1, true) then return o end
    end
    return nil
end
T:listen('GOSSIP_SHOW', function()
    local here = T.unlearnOption() ~= nil
    if here ~= resetHere then resetHere = here; soon() end
end)
T:listen('GOSSIP_CLOSED', function() if resetHere then resetHere = false; soon() end end)
T:listen('Director.pressed', function(owner, key)
    if owner ~= 'Training' then return end
    if key == 'learn' then T.buy() end
    if key == 'talent' then T.learnTalent() end
end)
-- TRAIN-19c: the talent row's right-click menu offers his class's two builds (the one followed marked); a pick is kept
-- for the character, said in chat, and the row works itself out again in place.
-- TRAIN-19q: a third build (the priest's Discipline) is offered beside them; the Menu's "Talent build" offers the same
-- list at any time (T:answer 'builds').
local function buildItems()
    local pick = FS.setting('Training', 'talentBuild')
    local items = {}
    for _, b in ipairs(T.buildsOf(me().class)) do
        items[#items + 1] = {words = b.name .. (pick == b.n and ' (following)' or ''), id = 'build' .. b.n, n = b.n}
    end
    return items, pick
end
T:answer('rowMenu', function(row)
    if type(row) ~= 'table' or row.owner ~= 'Training' or row.key ~= 'talent' then return nil end
    local items = buildItems()
    if #items == 0 then return nil end
    return {title = {'Talent build'}, items = items}
end)
function T.pickBuild(n)
    local b = T.buildsOf(me().class)[n]
    if not b then return false end
    FS.setSetting('Training', 'talentBuild', n)
    FS.game.say(string.format('Talent build: %s. The talent row follows it (the Menu\'s "Talent build" changes it).', b.name))
    soon()
    return true
end
T:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by ~= T.name or owner ~= 'Training' or key ~= 'talent' then return end
    local n = tonumber(tostring(choice or ''):match('^build(%d)$'))
    if n then T.pickBuild(n) end
end)
-- TRAIN-19q: the Menu's "Talent build: <the one followed>..." line and its list ({words, n}), for a class with two or more
T:answer('builds', function()
    local items, pick = buildItems()
    if #items == 0 then return nil end
    local on = items[pick] and T.buildsOf(me().class)[pick].name or nil
    return {following = on, items = items}
end)
T:answer('pickBuild', function(n) return T.pickBuild(tonumber(n)) end)

-- FIGHT-07n (12-16: "for healers that are spec'd for healing or a hybrid healing (like brightwell) keep 2 stacks of water
-- in the bags for dungeons"): the builds that heal, by their number (the priest's healing, TRAIN-19g, and Discipline,
-- TRAIN-19q). A character heals when the build he picked is one of them; unpicked, the one logged in heals when every
-- build that holds his spent points is one (TRAIN-19g's, 19q's unasked follow), read from the game every T.HEALS_KEEP s.
T.HEALS = {PRIEST = {[2] = true, [3] = true}}
T.HEALS_KEEP = 30
local healsMemo
function T.heals(key)
    local c = (key and FS.ask('Characters', 'char', key)) or me()
    local set = T.HEALS[c.class or '']
    if not set then return false end
    local pick = tonumber(FS.settingOf('Training', 'talentBuild', key)) or 0
    if pick > 0 then return set[pick] == true end
    if key and key ~= FS.game.me() then return false end
    local t = FS.game.now()
    if healsMemo and healsMemo.level == c.level and t - healsMemo.at < T.HEALS_KEEP then return healsMemo.v end
    local now = FS.game.talentNow(c.level)
    local v = false
    if now and (now.spent or 0) > 0 then
        local any = false
        v = true
        for _, b in ipairs(T.buildsOf(c.class)) do
            if holds(b.build, now, b.kept) then any = true; if not set[b.n] then v = false end end
        end
        v = v and any
    end
    healsMemo = {at = t, level = c.level, v = v}
    return v
end
T:answer('heals', function(key) return T.heals(key) end)

-- TRAIN-19: his press learns the build's next talent the way the talent window does. When the game refuses an addon
-- that (the call blocked: remembered for the account, never tried again) or the point is not there a moment later, the
-- talent window opens with a gold ring around the talent, and a chat line names its tree and row.
-- TRAIN-19p: the window is never opened by the addon's code: the row's next press opens it (the game's own talent
-- button, clicked by the secure button) and the talent is ringed there.
function T.talentsAct()
    local b = FS.game.talentsButton()
    return b and {type = 'macro', macrotext = '/click ' .. b} or nil
end
-- Whether this talent is placed by his own click in the window: the game refused it from the addon (once, or the call
-- blocked for the account)
function T.byWindow(what)
    return (T.talentTry ~= nil and T.talentTry.window == what) or T:saved().talentBlocked ~= nil
end
function T.talentWindow(due, what, waits)
    T.talentTry = T.talentTry or {}
    T.talentTry.window = what
    if waits then                                                                     -- TRAIN-19t: bought, not applied
        FS.game.say(what .. ' is placed but waits to be applied: press Apply Changes in the talent window. '
            .. (T.talentsAct() and 'Press the Quick button to open it.' or 'Open your talents.')
            .. ' Your press shows the addon how your game applies talents.')
    else
        FS.game.say('Learn ' .. what .. ' in the talent window: ' .. due.tree .. ' tree, row ' .. due.row .. '. '
            .. (T.talentsAct() and 'Press the Quick button to open it.' or 'Open your talents to place it.'))
    end
    soon()
end
function T.talentCheck(due, what, applied)
    local now = FS.game.talentNow(me().level)
    local n = now and now.nodes[due.name]
    if applied == false then                                                          -- TRAIN-19t: still waiting
        if T.talentTry then T.talentTry.after = 'waiting' end
        T.talentWindow(due, what, true)
        return
    end
    if n and n.rank >= due.rank then
        T:saved().talentLearned = FS.game.time()
        FS.game.say('Learned ' .. what .. '.')
        soon()
        return
    end
    if T.talentTry then T.talentTry.after = n and n.rank or 'unread' end
    T.talentWindow(due, what)
end
function T.learnTalent()
    local due = T.talentDue(me())
    if not due then return end
    if due.reset then                                                                 -- TRAIN-19k
        -- TRAIN-19l: with the class trainer's talk window open, the press picks its "unlearn my talents"
        local o = T.unlearnOption()
        if o then
            FS.game.selectGossipOption(o)
            FS.game.say(string.format('Talent reset: accept the price the game asks (%s the first time, more each one '
                .. 'after); then this row follows %s.', gold(T.RESET_FIRST), due.lev.into))
            return
        end
        FS.game.say(string.format('Reset your talents at your %s trainer: talk to the trainer and press this row (%s the '
            .. 'first time, more each one after); then this row follows %s.', className(me().class), gold(T.RESET_FIRST),
            due.lev.into))
        return
    end
    if due.open then                                                                  -- TRAIN-19m
        -- TRAIN-19p: the press itself opened the window (the game's own button); the addon's code never does
        FS.game.say(string.format('%d talent point%s free: %s %s in the talent window.', due.free,
            due.free == 1 and '' or 's', T.talentsAct() and 'place' or 'open your talents and place',
            due.free == 1 and 'it' or 'them'))
        return
    end
    if due.fork then
        local one, two = T.buildWords(due.names)
        if due.third and due.c then                                                   -- TRAIN-19q
            local _, nexts = T.forkWords(due)
            FS.game.say('Pick a talent build first, in the menu under the Quick button (' .. nexts .. ').')
        else
            FS.game.say(string.format('Pick a talent build first, in the menu under the Quick button (%s: %s next; %s: %s next).',
                one, due.a.name, two, due.b.name))
        end
        T:announce('pickBuild')                                                     -- TRAIN-19f: the Quick button's menu
        return
    end
    local what = due.name .. ' ' .. due.rank .. '/' .. due.max
    if T.byWindow(what) then                                                          -- TRAIN-19p
        -- the press opened the window (the game's own button): the talent ringed there, for his own click
        T:after(0.3, function()
            T.talentTry = T.talentTry or {}
            T.talentTry.ring = FS.game.talentRing(due.node)
        end, 'talent ring')
        if not T.talentsAct() then FS.game.say('Learn ' .. what .. ' in the talent window: ' .. due.tree .. ' tree, row '
            .. due.row .. '. Open your talents to place it.') end
        return
    end
    if FS.game.inCombat() then FS.game.say('Talents after the fight: ' .. what .. '.'); return end
    local acc = T:saved()
    if not acc.talentBlocked then
        acc.talentWays = acc.talentWays or {}                                         -- TRAIN-19t
        local done, blocked, why = FS.game.learnTalent(due.config, due.node, acc.talentWays, function(applied, way)
            if T.talentTry then T.talentTry.way = way or 'none' end
            T:after(T.TALENT_CHECK, function() T.talentCheck(due, what, applied) end, 'talent check')
        end)
        T.talentTry = {at = FS.game.time(), what = what, done = done, blocked = blocked, why = why}
        if blocked then acc.talentBlocked = FS.game.time() end
        if done then return end
    end
    T.talentWindow(due, what)
end
-- TRAIN-19t: his game's own Apply Changes is watched from login, so the way it applies talents is known
T:listen('PLAYER_ENTERING_WORLD', function()
    local acc = T:saved()
    acc.talentWays = acc.talentWays or {}
    if FS.game.watchTalentCommits then FS.game.watchTalentCommits(acc.talentWays) end
end)
-- TRAIN-19: a talent learned (his own click in the window too) works the row out again, and the ring moves to the next
-- talent while the window shows
for _, e in ipairs({'TRAIT_CONFIG_UPDATED', 'PLAYER_TALENT_UPDATE'}) do
    T:listen(e, function()
        soon()
        T:after(0.3, function()
            local d = T.talentDue(me())
            FS.game.talentRing(d and d.node)
        end, 'talent ring')
    end)
end

------------------------------------------------------------------------------------------------------------- Find
-- The blueprint's Find table: "your class trainer, a profession trainer and its ranks" (UI-14c, UI-44e). find(words):
-- 'class trainer' (or 'trainer', or his class's "mage trainer"), 'weapon master', 'pet trainer', 'portal trainer',
-- '<profession> trainer', and '<rank> <profession> trainer' (who teaches that rank: seen teaching it, else the guide's
-- with it in their lessons; none known: the profession's nearest, said so).
T.FIND_PROFESSIONS = {'Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring', 'Herbalism',
                      'Mining', 'Skinning', 'Cooking', 'First Aid', 'Fishing'}
T.FIND_KINDS = {['class trainer'] = 'class', trainer = 'class', ['weapon master'] = 'weapon', ['weapon trainer'] = 'weapon',
                ['pet trainer'] = 'pet', ['portal trainer'] = 'portal'}
T.FIND_TITLES = {weapon = 'Weapon Master', pet = 'Pet Trainer', portal = T.PORTAL_TITLE}
-- UI-14c, Q-CRAFT-25: each rank, the cap it trains to, and the skill and level it is learned at (keyed by the cap before
-- it) when the trainer's own lesson does not say; Apprentice at any skill.
T.RANK_WORDS = {'Apprentice', 'Journeyman', 'Expert', 'Artisan'}
T.RANK_CAP = {Apprentice = 75, Journeyman = 150, Expert = 225, Artisan = 300}
T.RANK_AT = {[75] = {skill = 50, level = 10}, [150] = {skill = 125, level = 20}, [225] = {skill = 200, level = 35}}
-- PROF-09, 09a: ranks no trainer gives; that profession's own module answers find('<rank> <profession>') with a result of
-- kind 'rank' (its place, skill, level and words).
T.RANK_ELSEWHERE = {Cooking = {Expert = true, Artisan = true}, ['First Aid'] = {Expert = true, Artisan = true},
                    Fishing = {Expert = true, Artisan = true}}

local function profOf(word)
    for _, p in ipairs(T.FIND_PROFESSIONS) do if p:lower() == word then return p end end
end
local function trainerResult(id, title)
    local n = FS.ask('World', 'npc', id)
    if not (n and n.map and n.x) then return nil end
    return {kind = 'trainer', name = n.name, words = tostring(n.name) .. ' (' .. title .. ')', from = n.from,
            place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = id, kind = 'trainer'}}
end
local function findSideOk(side)
    local mine = FS.game.side()
    return not side or side == 'AH' or tostring(side):find(mine, 1, true) ~= nil
end
function T.professionTrainers(prof, only)
    local out = {}
    for _, t in ipairs(FS.ask('World', 'trainersOf', prof) or {}) do
        if findSideOk(t.side) and (not only or only[t.npc]) then
            local r = trainerResult(t.npc, prof .. ' trainer')
            if r then out[#out + 1] = r end
        end
    end
    return out
end
-- A profession's rank lesson: its first word is the rank's, it makes no item, and it names the profession (Q-CRAFT-25).
local function rankLesson(idx, prof, word)
    local stem = prof:lower():sub(1, 3)
    for name, L in pairs(idx and idx.byName or {}) do
        if name:match('^(%S+)') == word:lower() and not L.item and name:find(' ' .. stem, 1, true) then return L end
    end
end

-- UI-14c: a profession's ranks for the character playing: {{word, cap, skill, level, learned, ready, special, npcs, text}}.
function T.ranks(prof)
    local c = me()
    local rank, max = FS.ask('Characters', 'skill', prof)
    rank, max = rank or 0, max or 0
    local level = c.level or 1
    local idx = FS.ask('Craft routes', 'lessons', prof)
    local out = {}
    for _, w in ipairs(T.RANK_WORDS) do
        local cap = T.RANK_CAP[w]
        local at = T.RANK_AT[cap - 75] or {}
        local special
        if T.RANK_ELSEWHERE[prof] and T.RANK_ELSEWHERE[prof][w] then
            local words = (w .. ' ' .. prof):lower()
            for _, r in ipairs(FS.ask(prof, 'find', words) or {}) do
                if r.kind == 'rank' then special = r; break end
            end
            special = special or {name = w .. ' ' .. prof, text = 'not from a trainer'}
            special.words = words
        end
        local L = not special and rankLesson(idx, prof, w) or nil
        local need = (special and special.skill) or (L and (L.skill or 0) > 0 and L.skill) or at.skill or (w == 'Apprentice' and 0) or nil
        local lv = (special and special.level) or (L and (L.level or 0) > 0 and L.level) or at.level or nil
        local e = {word = w, cap = cap, skill = need, level = lv, special = special, prof = prof, learned = max >= cap,
                   npcs = L and L.npcs or nil}
        e.ready = not e.learned and (need == nil or rank >= need) and (lv == nil or level >= lv)
        local head = string.format('%s (to %d)', w, cap)
        local how = special and (': ' .. tostring(special.text or 'not from a trainer')) or ''
        if e.learned then e.text = head .. ': learned'
        elseif e.ready then e.text = head .. how .. (special and ', now' or ': train now')
        else
            local wants = {}
            if need and rank < need then wants[#wants + 1] = string.format('at %d (you are %d)', need, rank) end
            if lv and level < lv then wants[#wants + 1] = string.format('level %d', lv) end
            e.text = head .. (special and (how .. ', ') or ': train ') .. table.concat(wants, ' and ')
        end
        out[#out + 1] = e
    end
    return out, rank, max
end

T:answer('ranks', function(prof) return (T.ranks(prof)) end)

-- PROF-08, PROF-02a (11-30 later: "why haven't you had me level up skinning i've been stuck at 75": the rank rows were
-- built for the six crafts only, inside their routes): Mining, Herbalism and Skinning at a cap under 300 train the next
-- rank once his level allows it, when the character levels that profession and is not in Crafting Mode. In a town with a
-- trainer of it: "Train Journeyman Skinning · <trainer>"; elsewhere the row names the nearest trainer and stays quiet
-- (no trip of its own, NEEDS: nothing sends him to town); short of the fee it waits for the gold (MONEY-20b).
T.GATHER_RANKS = {'Mining', 'Herbalism', 'Skinning'}
T.RANK_FEE = {Journeyman = 500, Expert = 5000, Artisan = 50000}       -- the guide's fee when no trainer list names it
function T.rankRows(purse, crafting)
    local kept = {}
    if crafting then return kept end
    local c = me()
    for _, prof in ipairs(T.GATHER_RANKS) do
        local rank, max = FS.ask('Characters', 'skill', prof)
        if rank and max and max > 0 and rank >= max and max < 300
                and FS.ask('Craft routes', 'levels', FS.game.me(), prof) ~= false then
            local nextR
            for _, e in ipairs((T.ranks(prof))) do if e.cap == max + 75 and not e.special then nextR = e end end
            if nextR and not nextR.learned then
                local key = 'rank:' .. prof
                local name = nextR.word .. ' ' .. prof
                local L = rankLesson(FS.ask('Craft routes', 'lessons', prof), prof, nextR.word)
                local fee = (L and L.cost) or T.RANK_FEE[nextR.word] or 0
                local best, bestD
                for _, r in ipairs(FS.ask('Training', 'find', (nextR.word .. ' ' .. prof .. ' trainer'):lower()) or {}) do
                    local d = r.place and FS.ask('Travel', 'yards', r.place)
                    if d and (not bestD or d < bestD) then best, bestD = r, d end
                end
                local why = string.format('%s %d of %d: no skill comes until %s is trained (PROF-08)', prof, rank, max, name)
                local need
                if nextR.level and (c.level or 1) < nextR.level then
                    need = {words = 'Train ' .. name, urgency = 'someday',
                            wait = string.format('%s needs level %d', name, nextR.level), why = why}
                elseif open and open.kind == 'profession' then
                    need = {words = 'Train ' .. name .. ' in the trainer window', urgency = 'now',
                            why = why .. ': press Train on it in the window (' .. gold(fee) .. ')'}
                elseif purse < fee then
                    need = {words = 'Train ' .. name, urgency = 'someday',
                            wait = string.format('Waits for gold: %s, you have %s (MONEY-20b)', gold(fee), gold(purse)), why = why}
                elseif best then
                    local here = T.inTown({best.place}) ~= nil                 -- as his class trainer's row: in its town
                    local d = math.floor(bestD + 0.5)
                    need = {words = 'Train ' .. name .. ' · ' .. tostring(best.name), urgency = here and 'soon' or 'someday',
                            place = best.place, minutes = FS.ask('Travel', 'minutes', best.place),
                            why = why .. string.format(': %s at %s, %d yd away%s', gold(fee), tostring(best.name), d,
                                best.why and (' (' .. best.why .. ')') or '')}
                else
                    need = {words = 'Train ' .. name, urgency = 'someday', wait = 'No ' .. prof .. ' trainer known yet',
                            why = why}
                end
                kept[key] = true
                raise(key, need)
            end
        end
    end
    return kept
end
T:answer('find', function(words)
    local c = me()
    local kind = T.FIND_KINDS[words]
    if not kind and c.class and words == (className(c.class) .. ' trainer'):lower() then kind = 'class' end
    if kind then
        local out = {}
        local title = kind == 'class' and ((className(c.class) or 'Class') .. ' trainer') or T.FIND_TITLES[kind]
        for _, t in ipairs(T.trainers(kind, c.class, c.side or FS.game.side())) do
            if t.map and t.x then
                out[#out + 1] = {kind = 'trainer', name = t.name, words = tostring(t.name) .. ' (' .. title .. ')',
                                 place = {map = t.map, x = t.x, y = t.y, name = t.name, npc = t.npc, kind = 'trainer'}}
            end
        end
        return out
    end
    local prof = profOf(words:match('^(.-) trainer$') or '')
    if prof then return T.professionTrainers(prof) end
    local word, rest = words:match('^(%a+) (.-) trainer$')
    prof = rest and profOf(rest)
    if not (prof and word) then return nil end
    local W = word:sub(1, 1):upper() .. word:sub(2)
    for _, e in ipairs((T.ranks(prof))) do
        if e.word == W and not e.special then
            local only
            for _, npc in ipairs(e.npcs or {}) do only = only or {}; only[npc] = true end
            local list = only and T.professionTrainers(prof, only) or {}
            if #list > 0 then
                for _, r in ipairs(list) do r.words = tostring(r.name) .. ' (teaches ' .. W .. ' ' .. prof .. ')' end
                return list
            end
            list = T.professionTrainers(prof)                                -- none known to teach it: the nearest
            for _, r in ipairs(list) do
                r.why = 'None known to teach ' .. W .. ' ' .. prof .. ' yet: the nearest ' .. prof .. ' trainer'
            end
            return list
        end
    end
    return nil
end)
