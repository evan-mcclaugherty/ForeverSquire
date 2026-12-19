# Rules review (2026-11-15)

Five readers went through the whole addon: every code comment quoting you, all of TODO.md, and my notes.
That came to about 1,100 rule lines, plus 54 places where two rules disagree and 56 unclear ones.
Most of those turned out to be one rule seen from several files, a stale comment, or something your
latest words or the redesign already settle. What is left for you is below.

**How to answer:** type after `>>` on any line.
- `ok` means my pick (in brackets).
- Parts 1 and 2 need an answer.
- Parts 3 and 4 are for skimming: write on a line only if it is wrong.

---

## Part 1: Two of your rules disagree

D1. **Minimum upgrade before gear is bought or crafted.** You said 10% (11-09), then 20% (11-13). On 11-15
the default became 50% only because your saved setting already said 50; you never chose 50. A piece
already in your bags is worn at any gain (your 11-13 rule), and that part stays. [pick: 20%] >> 50%, a piece already in bags is worn any gain

D2. **Camp items: who keeps five.** Your words (11-14): "if a character can MAKE any camping items they
MUST have ... 5 in their bags." The code gives five to each character that can PLACE one; the Fish
Bowl needs Fishing to place. [pick: each character that can place it, and the maker makes them for
it] >> 5 to the person that can craft it themselves, because only a person that can actually craft it can place it.

D3. **Cheap items that came back unsold.** 11-12: "stop selling or reselling until the 1s floor drops"
(they wait in the bank). 11-13: "why not just vendor items like these?" [pick: if a vendor buys it,
vendor it; if none does, bank it until the deposit drops] >> ok

D4. **Armor type.** 11-07: "cloth only goes to classes that wear cloth ... no uptraveling." 11-15: a
held off-type piece is worn when it scores better. [pick: buy or craft only your own armor type, but
wear any piece already held if it scores better] >> ok

D5. **A click that keeps an item.** In the vendor and mail popups a click keeps it for this visit; the
same click on the Vendor and Mail pages keeps it forever. [pick: a click keeps it this visit; "Never
sell", on the item's hover tooltip, keeps it forever] >> this question is stil unclear to me, or the rule is unclear. so when we go to vendor or mail? the pop up is just window to look and verify items to temporarily take it out of being vendored or mailed. i think "never sell" is too dangerous. thoughts?

D6. **Gear spending caps.** 11-13 ("thats fine"): one piece may take 25% of spare gold, a weapon 50%.
Round 3: "no cap as long as expenses or savings aren't compromised." Gear comes before class training
in the order, so with no cap one piece could take the training gold. [pick: keep 25% / 50% for gear at
your level; gear for later levels only from gold above all savings] >> actually i think class training should come before gear, what do you think? and i want to make sure we keep money aside for buying items and re selling them so that we can actually grow our money so we have more of it. so maybe keep 25% / 50% but i don't want to tie this down to exact percentages. class training, money for flipping is automatic, then gear maybe? you know what i think we need to actually just create a master list of money priorities and really nail that down because i'm getting confused.

D7. **Recipes for Merchant's Favor or for gold.** A comment says Favor comes before the house, but the
code prefers any gold vendor, however far. [pick: a gold vendor in the city you are in comes first;
Favor goes on recipes only Favor sells, or when the gold vendor is a long trip] >> what is a gold vendor? and this is why i think we need a master list of priorities, we should disuss and write this list.

## Part 2: Unclear, or never decided by you

U1. **Artisan crate favor.** I guessed 20 for a white crate and 40 for a green. What did one actually
give you when turned in? >> we don't know yet. but i found this on the internet lets use it until we confirm? :


Merchant's Favor Turn-In Rewards by Tier

• Apprentice Crates (Level 10+):
	• White/Normal: 5 Favor
	• Green/Uncommon: 10 Favor
• Journeyman Crates (Level 10+):
	• White/Normal: 10 Favor
	• Green/Uncommon: 20 Favor
• Expert Crates (Level 20+):
	• White/Normal: 15 Favor
	• Green/Uncommon: 30 Favor
• Artisan Crates (Level 35+):
	• Scales higher (typically yields more than Expert, exact unverified baseline scales past 30+ depending on the specific green/white variant).
Green crates generally reward double the Merchant's Favor of their white counterparts within the same tier, though they often require rarer or more expensive crafted/gathered materials.


U2. **Cooking.** Auto-level is off for Cooking on Bumblewit, Idlewood and Ashgrove, so their meat gets sold.
The redesign levels every skill. Should each character cook its own meat, or mail it to one cook
("mail cooking items to the correct cook", 11-15)? [pick: each cooks its own, with no stamps, unless
only the cook knows the recipe] >> i think there is a misunderstanding, while they all know cooking i still want to designate myself like we do now if its included in the new system. there is no need for more than one cook. mailing items to 1 cook is what is needed for leveling the craft, or for crafting food buffs. so all recipe drops for cooking go to the one cook. i can't unlearn cooking in wow forever to drop it so we need a way to say only 1 cook and disable the other cookers.

U3. **Supplies by class.**
- Health food: classes without a heal (warrior, rogue, hunter, warlock).
- Drink: mana users.
- 5 bandages: classes without a heal.
- Everyone: 5 of the best healing potion and 1 stack of buff food.

[pick: as written] >> ok

U4. **"Caught up" for a profession or gathering skill.** The code aims one level ahead, a comment says
five, and gatherers aim two. [pick: skill at 5 x your level, like weapon skills; past that is getting
ahead] >> this is what i'm thinking about now because when you hit 25 you unlock legacy points and this is crucial to the game.  here's the levels and the professions skill level  associate with the character levels:

Character Leveling Requirements

You earn Legacy Points by leveling any class for the first time:
• Level 25 (Novice milestone)
• Level 45 (Experienced milestone)
• Level 60 (Master milestone - max level)
• Total available from classes: 27 points (3 points per class across all 9 classes).

Profession Skill Level Requirements

You earn Legacy Points through primary crafting and non-gathering professions as you skill them up:
• Skill Level 150 (Journeyman milestone)
• Skill Level 225 (Expert milestone)
• Skill Level 300 (Artisan / max skill milestone)
• Eligible primary professions: Alchemy, Blacksmithing, Engineering, Enchanting, Leatherworking, and Tailoring.

so the idea is that when we hit 25 we are 150, when we hit 45 we are 225, and then at 60 we are 300. however we can accomplish this works for me. am i reading that right? thoughts about how to do it?

U5. **Mount.** The code saves 100g from level 35 and 1000g from level 55. You never set these numbers.
[pick: riding counts as class training (#3), and saving starts 5 levels before. What level and price
is riding on Forever?] >> its 100g for apprentice riding when you hit level 40. its 1000g for journeyman riding and you can buy it when you hit 60. we don't have to pay for the actual mounts themselves.

U6. **Flips.** How much of your spare gold may flips tie up at once? [pick: half] >> i really want to hit the auction house hard so we can get this money ball rolling. i really dont' think the flips should even be "spare gold". so lets discuss further.

U7. **Destroying for room.** May it ever destroy a blue? The loot room never does; the destroy press can.
[pick: never blue or better] >> no destroying blue.

U8. **Smallest sale worth an auction.** You never set this. The code says a listing must net at least
20c. [pick: list at the house only when it nets at least 20c more than a vendor pays, after the cut
and the deposit risk] >> no it needs to be 1 silver as a minimum, and this needs to be adjusted over time as the economy expands and more gold gets into it. this is what the desktop app should fine tune every once in a while? thoughts? 

U9. **Repair.** 60% / 25% / 10% is recorded as confirmed by you, but your words are not on record. [pick:
always repair to full in a city; out in the world, a red line at 25% and the big button to a repairer
at 10%] >> this is just too strict. i'm  near repair all the time. if i'm near a repair, close, and any gear needs a repair, just repair it.

U10. **Darkmoon Faire turn-ins, with no banker.** [pick: each character banks its own in full stacks and
sells them in Faire week] >> completely ditch the darkmoon fair entirely. leave it out of v2.

---

## Part 3: Settled by your latest words or the redesign (skim; write only if wrong)

S1. Camp items: five each, refilled at 1. The comments saying "two" are stale. >>
S2. Spare copies of gear, whether held or made for someone, are spares everywhere: mail, vendor, loot
room and house (your 11-15 extras rule). >>
S3. "Never sell" also means never vendored. The vendor's junk list ignored it, which was a bug. >>
S4. Merchant's Favor items are never destroyed for room. >>
S5. Own food and drink are never mailed away. >>
S6. Rogue kit: a stack in the bags and a stack in the bank, refilled from the bank, made again when the
bank's runs out. "5 left" is only the red warning. Never sold, mailed or destroyed. >>
S7. Poison leveling follows "no greens unless nothing orange or yellow gives the point". >> this was meant for ALL crafts, professions, leveling unless needed to get another recipe or something. greens just waste material.
S8. Pet food: one stack in all. >>
S9. Flint and Tinder stays in the bags of any Cooking character, and is banked once a crafted campfire
kit is in the bags (11-13: "as long as i leave with an actual crafted campfire in my bags"). >> just get out the flint and tinder from bank to make the campfires, then simply put it back when the character has reached the quantity of campfires in bags.
S10. Openable items are opened by whoever holds them, never mailed unopened. >>
S11. Gear for a later level: the copy you keep goes in the bank until its level; spares are sold. >>
S12. Your round-1 order decides professions against training: ready to fight, then gear, then class
training, then profession skill, then Favor, then money. >> we need to create a master list as i stated above.
S13. First Aid can be leveled on every character (11-15). >> as long as the character selects it to be leveled.
S14. Materials come from the house when the gold is there; otherwise gather, craft or farm (round 3). >>
S15. Bank slots are bought whenever the gold allows, with no 10g cap (11-15). >> only when needed to we expand the bank, and always bigger bags FIRST before expanding the bank tabs that cost 10g or more.
S16. Bags are sorted only when their contents changed, at most once a minute when a bag opens. >>
S17. In a city: house buys first, then one collect at the mailbox (your buy, collect, buy, collect
loop). >> 
S18. Leaving a city: everything waiting to sell goes in the bank, whatever the free slots (11-13: "maximum
bagspace whenever i leave a city"). >> just leave me with fighting ready, buffs, camp stuff, stuff like that.
S19. Disenchant when Enchanting leveling needs the materials; otherwise only when the materials beat a
sale plus the stamp. >>
S20. Class training: no trip without the gold. Out in the world it is one quiet line, not a trip. >>
S21. Trips to the house only on the house's own live check, for every kind of buy (materials, bags and
recipes too). >> not sure what this means ? and is this rule going fit our new system?
S22. A house price check counts as live for 1 hour. Older than that, the tooltip says "likely". >>
S23. An item goes to a vendor when the vendor pays at least 90% of what the house would net. >> 
S24. Supplies are topped up to full on every city visit; out in the world, a red line at 5 left. >> no red line, just top me off back in the city.
S25. A town is a place with a mailbox, bank or auction house (11-15). Bank takes and put-aways happen in
any town with a bank. >>
S26. Quest items: as many as your quests ask for are kept, everywhere. >>
S27. A soulbound epic is never destroyed by the addon. >>
S28. Full bags while looting: your loot click destroys the cheapest unclaimed stack and takes the item.
No early clearing (11-15). >> quest items and quest starts from pickup always destroy the cheapest so i can pick them up no matter what. objects that begin or start a quest & quest items picked up.
S29. A house buy for something you need pays at most 15% over the usual price. Crates: the same, at most
10 held. >> no limit on held for crates by number only buy the ability to fill the crates at the exact same time we buy them. i don't want empty crates sitting around. buy the crates and fill them in one go.
S30. A finished step greys out with a check mark and stays until you leave that place (rows never vanish
on a click). >> the point of this is that clicking on a row shouldn't remove it. but completed steps should be removed not greyed out.
S31. Each character sees only its own list. >>
S32. Mail goes when what it gains beats the stamp. This replaces the fixed "10 stamps" floor. >>
S33. Farming suggestions: mobs at most your level ("at most our current level"). >>
S34. Ammo: the quiver or pouch full (else 400), of the best ammo a vendor sells; a stop at half; weaker
ammo vendored or destroyed. >> no because we did a dungeon tonight that pretty much took all the ammo in my partner's bags so again we just need to top off any time we can when we are near a vendor that sells it.

## Part 4: Gone with the banker (skim)

- The banker's 10% tithe, its bags, "the banker only flips", "nothing but gold to the banker", the
  gold ladder's banker rung, and gold mailed to the banker from 1g.
- In their place: whoever is playing flips. Each character keeps its own gold, which is mailed only for
  a priority need it cannot afford (round 3). >>

---

Next: the full rule book (RULES.md, about 450 rules once duplicates are gone, by area, in your words),
built from these answers. Every rule in it becomes a test before any code is written.
