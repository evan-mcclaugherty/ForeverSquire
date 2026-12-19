# Arthas Forever: economy strategy

Written 2026-10-29, six days before launch. This document owns the buying, selling, holding and
routing rules for the Forever addon. The retail rules in README.md do not apply to Forever; every
rule here replaces them. Update this file when the game teaches us something different.

## 1. What Forever is, and why the retail rules are wrong for it

Forever is a reimagined Classic on the modern (12.1.5-era) client, launching 2026-11-04 at 3 PM PST.
Facts that drive everything below:

- **No API, no token, no boosts.** Every price we know comes from a player scan. All gold enters the
  economy through play. Day one starts at zero supply and zero gold.
- **Per-faction markets.** Each realm has an Alliance house, a Horde house and a neutral house.
  Faction cut 5%, neutral cut 15%. Listings last 2, 8 or 24 hours. Deposit is paid up front and lost
  on expiry. Bids exist alongside buyouts.
- **Reagents trade as commodities, gear as single items.** Commodities post as one auction for the
  full quantity and sell per unit. So "stack size" strategy is gone for materials and the market is
  closer to a true order book than Classic ever was.
- **Content is new.** Nine new dungeons from level 13 (live at launch), three raids on 2026-12-09
  (Barrow Deeps 10, Hyjal Summit 20, Onyxia's Lair 40), two raids plus a legendary questline in
  spring 2027, a revamped iconic raid plus a profession update in summer 2027. Hardcore realm in
  winter. Onyxia needs the Drakefire Amulet (UBRS). Nothing is published about the other two.
- **Professions are rebuilt.** 600 to 900 new recipes spread across every level band, so crafted
  gear and consumables matter while leveling, not only at 60. Three camp objects per profession, the
  advanced ones from dungeon-boss Blueprints. First Aid gains healing potions. New tailoring reagent
  bags, armor kits, dyes, new leather types. Waylaid Supplies crates pay Merchant's Favor for
  recipes, which means standing demand for specific low-level crafted goods even at 60.
- **Legacy system.** Account-wide points from challenges (first point around level 25, or 150 skill
  in a crafting profession). Perks include Bountiful Harvest, up to +100% scarce materials from
  gathering. Alts are rewarded. Expect more gatherers and more alts than Classic had, which means
  scarce-material prices fall faster over time than they did in Classic.
- **Blizzard is hiding the item database.** About 12,500 items were hidden from datamining and item
  stats are deliberately unknown before launch. We cannot pre-compute which crafted items are
  best-in-slot. The addon has to learn it from scans.

What this does to the retail rules:

| Retail rule | Why it breaks | Forever replacement |
|---|---|---|
| Reference price = lower quartile of 30 days of hourly lows | There is no 30 days. Prices move 50% in a day for the first month. | Recency-weighted reference over the last 48 hours of scans, falling back to the last 7 days. |
| Buy candidate needs 72 observations over a week | Nobody has a week of data. | Candidate needs 3 scans by 2 contributors over 12 hours, with a tighter margin requirement instead. |
| Floor = 80% of reference | Reference is itself unstable. | Floor = max(cost basis after cut, vendor after cut, 80% of usual = 7-day lower quartile, else the 48 h reference). The cost part stands 14 days held, slides to the vendor floor by day 45, and drops at once when the 14-day normal sits within 10% of today's cheapest with the trend down 25% or more: nothing to recover to (retail lost 276k learning this, 2026-10-31). |
| Undercut by 1 silver | The house is LIFO (confirmed 2026-10-22): at a price the newest listing sells first, so a copper under the cheapest gives a copper away and is still behind every newer listing at the level. | Match the cheapest level, never undercut (CONTRACT.md §5). Hold when the cheapest competitor is under floor. Post at reference when no competitor exists. |
| 12-hour listings | Durations are 2/8/24. Deposit lost on expiry. | 24 h for anything with a sell-through estimate above 50%, 8 h for fast movers in volatile weeks, never 2 h except bid-only dumps. |
| Junk limit 2 g | 2 g is a fortune in week one. | Junk limit scales with your liquid gold: 0.5% of liquid gold, minimum 5 silver. In launch week nothing is junk unless it is grey (decided 2026-11-04): the prices behind the limit are a day old and thin. |
| Sales speed from hourly API dumps | Scans are irregular, from many players. | Sales speed from listing disappearance between consecutive scans of the same market, weighted by scan gap. |
| Commodities bought through Auctionator | Not needed. | We buy commodities ourselves. |
| Profit assumes resale within 3 days | Early volatility means resale can be days or weeks. | Each candidate carries a horizon: flip (hours), swing (days) or hold (dated event). Capital is budgeted per horizon. |

## 2. The shape of a fresh economy

Classic Fresh and Season of Discovery launches followed the same arc each time, and nothing in
Forever's design changes the mechanics behind it. Dates below assume launch 2026-11-04.

| Window | What the median player is doing | What they need | What they dump |
|---|---|---|---|
| Days 1 to 4 | Levels 1 to 20 | Bags, wands, low enchanting mats, starter profession mats | Grey junk, linen |
| Days 4 to 10 | Levels 20 to 40, first dungeons | Mid bags, dungeon consumables, level 30 to 40 crafted gear, mount gold | Everything: the 40 mount is the first big sink |
| Days 10 to 21 | Levels 40 to 60 | Mageweave and runecloth bags, mithril and thorium gear, elixirs | Mid-level mats, as leveling demand collapses behind the wave |
| Days 21 to 35 | 60 dungeons, pre-raid gear, attunements, epic mount gold | Runecloth for rep, dark iron, arcanite, enchant mats, 60 crafted gear | Farmed 60 mats, to pay for the epic mount |
| Dec 5 to Dec 20 | First raids (unlock Dec 9) | Flasks, protection potions, raid food, resistance gear, enchants | Nothing. Demand peak. |
| Dec 15 to Jan 2 | Winter Veil | Small Egg, holiday cooking mats, event items | |
| Jan to Mar | Alts (Legacy pushes this), Hardcore realm opens, farming | Leveling mats again, now with a second wave | Raid loot overflow |
| Spring 2027 | Two new raids, legendary questline, PvP season | Unknown raid consumables, legendary components, PvP consumables | |
| Summer 2027 | Revamped raid, profession update | Unknown. Profession update may obsolete recipes: liquidate crafted stock before it. | |

The money is made at the **boundaries**: buy what the next window needs during the window before it,
when the current wave is dumping it.

### The capital curve

Gold is the constraint, not knowledge. The plan is a bankroll, not a shopping list:

1. **Week one: velocity.** Only flips that turn over within a day and cost under 2% of liquid gold.
   Bags, enchanting mats, vendor-to-AH arbitrage, mispriced gear. Nothing is held.
2. **Weeks two and three: swings.** Up to 40% of liquid gold in positions that resolve inside a week.
   Buy the mid-level mats the 40 to 60 wave dumps, resell to profession levelers and to the Waylaid
   Supplies crowd.
3. **Weeks three to five: the raid position.** Up to 60% of liquid gold in dated holds that resolve
   at the Dec 9 raid unlock, bought while the 60 rush is dumping farmed materials to pay for epic
   mounts. Sell into Dec 5 to 20.
4. **From December: compounding.** Keep 30% liquid for flips, 40% in swings, 30% in dated holds for
   Winter Veil, Hardcore launch, and spring raids.

The addon enforces these as budget caps. A candidate that would push a horizon over its cap is shown
but not offered.

## 3. What to hold, and when it pays

These are **Classic priors**, tagged with the trigger that pays them and a confidence that reflects
how much Forever is known to have changed. The addon loads this table as the starting weights of the
hold engine and the scans correct it. Nothing here is a fixed instruction; it is the prior.

Confidence: **H** the mechanic is confirmed in Forever, **M** Classic mechanic likely intact,
**L** depends on hidden Forever content.

| Trigger (date) | Category | Items and reasoning | Conf |
|---|---|---|---|
| Launch (Nov 4) | Bag space | Linen and Woolen bags; the new Linen and Woolen Reagent Bags. Every character, every alt, and alts are rewarded. Tailors should craft these from day one. | H |
| Launch | Wands | Lesser and Greater Magic Wand. Casters' best DPS to level 20 in Classic. | M |
| Launch | Enchanting leveling | Strange Dust, Lesser Magic Essence, Greater Magic Essence. Enchanters disenchant to level, so greens are worth more disenchanted than vendored. | M |
| Launch | Scarce low mats | Silver Ore and Bar, Tin, Small Lustrous Pearl, Swiftthistle. Bottlenecks for smithing and engineering leveling. Bountiful Harvest will erode these within weeks: sell early, do not hold. | M |
| Launch | New crafted leveling gear | Armor kits (Forceful), dyes (Cerulean), Discolored Healing Potions (First Aid). Beta listings had these at 70 silver to 1 gold. Unknown depth, learn from scans. | L |
| Day 7 to 14 | Mount wave dump | Everyone sells to afford the level 40 mount. Buy Mageweave, Mithril, Thick Leather, Goldthorn, Fadeleaf, Khadgar's Whisker, Wildvine below trend. Resell to alts and to Waylaid Supplies turn-ins. | M |
| Day 7 onward | Rogue and PvP consumables | Fadeleaf (Blinding Powder), Swiftthistle (Swiftness Potion), Stranglekelp and Oily Blackmouth (Free Action Potion). Persistent demand, spikes with every PvP season refresh. | M |
| Day 14 onward | Runecloth | City reputation turn-ins for cross-race mounts, Runecloth bags, bandages. The most persistent material demand in Classic. Hold a position through spring. | M |
| Day 21 onward | Pre-raid crafted gear mats | Arcanite Bar (transmute cooldown), Arcane Crystal, Thorium, Dark Iron Ore, Devilsaur Leather, Mooncloth (cooldown), Essence of Fire, Air, Water, Earth, Undeath, Righteous Orb, Large Brilliant Shard, Greater Eternal Essence, Illusion Dust. Which recipes are best-in-slot is hidden until 60s reach them; the materials are the safer position. | M |
| Day 21 onward | Cooldown products | Arcanite Bar, Mooncloth. Run the cooldown on every alt that can; it is free gold with a dated payoff. | M |
| Dec 9 raids | Onyxia fire resistance | Greater Fire Protection Potion mats (Elemental Fire, Dreamfoil), fire resistance enchant mats, Dark Iron items. Onyxia is confirmed and is a fire fight in every version. | H |
| Dec 9 raids | General raid consumables | Black Lotus, Dreamfoil, Mountain Silversage, Gromsblood, Plaguebloom, Golden Sansam, Icecap (flasks, Mongoose, Greater Arcane, major potions). Stonescale Oil. Raid food: Nightfin Snapper, Winter Squid, Raptor and Chimaerok meat. Sapper and grenade mats: Solid and Dense stone, Mithril, Thorium, Mageweave. | M |
| Dec 9 raids | Barrow Deeps and Hyjal resistances | Unknown schools. Hold a diversified position across Elemental Fire, Water, Earth and Shadow Oil mats rather than betting on one. The scan feed in the first 48 hours after unlock decides which to double down on. | L |
| Dec 15 to Jan 2 | Winter Veil | Small Egg (gingerbread quest). Holiday Spices are vendor so no hold. Buy eggs in late November. | M |
| Winter | Hardcore realm | Separate economy. Not a position, but if we play it, the same addon runs there from zero. | H |
| Spring 2027 | Legendary questline | Classic legendaries ate Arcanite, Dark Iron, Elementium, Fiery Core, Lava Core, Essence of Fire. A new questline will eat something. Hold Arcanite and Dark Iron through spring. | L |
| Spring 2027 | PvP season refresh | Swiftness, Free Action, Limited Invulnerability potions, Tidal Charm, engineering explosives. | M |
| Summer 2027 | Profession update | Risk event, not an opportunity. Liquidate crafted stock and recipe inventory before it. | H |

Items **not** to hold: grey items, bind-on-pickup anything, crafted gear whose recipe is common,
anything Bountiful Harvest produces (gathered scarce materials trend down over the server's life),
anything a vendor sells in unlimited supply.

### Vendor arbitrage

Limited-supply vendor recipes and patterns, and vendor items that sell on the house above cost, are
the one reliable Classic money maker that needs no capital and no profession. The vendor catalogue
exists for this as much as for convenience. The rule: at any vendor, if an item's vendor cost is
below 60% of its 48-hour reference net of cut, and the item's sell-through is above 50%, buy it. All
of it if limited, up to the daily sales estimate if unlimited.

## 4. Buying rules

Every candidate is one of three horizons. A candidate must pass its horizon's test, the shared
tests, and the bankroll cap.

**Shared tests**
- Reference exists: 3 scans, 2 contributors, 12 hours, in this faction's house.
- Not bait: price not under 20% of reference. A single listing at a tenth of market is a hole in our
  data or a scam, not a deal.
- Not grey, not bind-on-pickup, not a vendor-unlimited item.
- Exposure: our existing position in the item plus this buy stays under the per-item cap (5% of
  liquid gold for flips and swings, 15% for dated holds).

**Flip** (resolve in hours)
- Buy price plus cut leaves at least 25% margin to the second-cheapest listing, not the reference.
- At least 3 units sold per day at or above the resale price.
- Bids: bid at 60% of buyout on auctions ending within 2 hours when the buyout is absent or above
  reference. Track bid outcomes; the ledger treats an outbid as a non-event.

**Swing** (resolve in days)
- Buy price plus cut leaves at least 40% margin to the 7-day reference.
- Price is below the 7-day reference by at least 30% and the 48-hour trend is flat or rising.
- Daily sales times 5 days covers listed supply plus our position.

**Hold** (resolve at a dated trigger)
- Item is on the hold table above, or was promoted by the learning loop.
- Buy price is under the hold's entry price, which is the prior's expected multiple divided by 3
  applied to the current reference (we want a third of the expected move as margin for being wrong).
- Carrying cost counted: bank slot cost amortized, and 2% a week opportunity cost.
- Exit rule attached at purchase: sell at target, sell at trigger date plus 10 days whatever the
  price, or sell if price exceeds target early.

**One button.** At the house, the addon shows the single best action: buy N of item X at price P.
It has already searched, already confirmed the price, and the button is the hardware click Blizzard
requires. The next candidate loads while the purchase confirms. Nothing is typed.

## 5. Selling rules

For everything unbound in bags, mail and the AH alt's bank, the addon decides one of: post, hold,
route to alt, vendor, disenchant, destroy, keep for crafting. It never asks.

**Post**
- Price: matched to the cheapest competitor's level at or above floor (LIFO: never a copper under); at
  reference with no competitor; at the ceiling (130% of reference) when supply listed is under one day of sales.
- Minimum profit per trade max(1 silver, 0.2% of liquid gold) and per listing press max(20 copper, 0.05%):
  presses are the scarce resource (retail: 57% of sales under 50g made 2.6% of income). The floors were
  10s and 2s until 2026-11-09, when the account had 22 silver and nothing qualified; the shares lift them.
- Bid: 85% of buyout on gear, no bid on commodities. A bid under buyout harvests impatient buyers
  without losing the buyout sale.
- Duration: 24 h default. 8 h in the first two weeks for items whose price moved over 20% in the
  last day, so we are not stuck under the market. Deposit is checked against expected loss: if the
  deposit times expected expiry rate exceeds 10% of expected profit, hold instead.
- Quantity: what should sell within the listing's duration, by the sales speed estimate, minus what
  we already have listed. The rest waits.
- Ask-high-first survives from retail: first listing of an item at 115% of reference, then 100%,
  then undercut. It only ever lifts the price.
- Neutral house: post only when the neutral price net of the 15% cut beats the faction price net of
  5% by 10% or more.

**Launch week (first seven days, decided 2026-10-29).** Section 2 says week one is velocity and
nothing is held, so the selling rules follow it: no reference floor (the reference is a day stale
and falling), no ask-high rung (undercut by a copper, or post at reference with no competitor),
every listing 8 hours. The cost-basis floor stays: bought stock is never sold at a loss because
the market dipped. The addon switches back to the normal rules on day eight by itself.

**Evidence gate for spending gold (decided 2026-10-29).** A price only justifies buying, crafting
toward, or vendor arbitrage when two contributors' scans agree and, where the seller count is
known, at least three sellers stand behind it (the Forever client's full scan names no owners and
the feed carries that as 0 sellers: 0 is unknown, and the listings stand in, 2026-11-09). One account
posting high cannot make a market the addon will pay for. Selling needs no such gate: a high reference costs at most an expiry. Fake
scans are handled on the server: a scan that disagrees with two other contributors in the same
half hour by more than 2x is quarantined.

**Hold**: on the hold table with an unmet target, or the price is under floor and the 7-day trend
says it recovers.

**Route**: another character's craft plan needs it, or it is on a profession alt's reagent list.
See section 7.

**Vendor**: the vendor pays within 10% of the house price net of cut and deposit, or the whole
stack is under the junk limit.

**Disenchant**: an enchanter alt exists, the item is green or better, and the expected mats value
net of cut beats the item's house price net of cut.

**Keep for crafting**: a reagent in any active craft plan on this character.

**Grey**: always vendor, never post.

## 6. The learning loop

The priors above are weights. Each scan updates them:

- **Trend.** Per item, per market: 48-hour and 7-day reference, listed supply, seller count,
  disappearance rate. Rising supply with a falling price means the wave has passed.
- **Level wave.** The required level of the items with the most listing churn is the server's
  median level. When the churn peak crosses 40, the mount dump is on. When it crosses 58, the raid
  position opens.
- **Promotion.** An item whose price rose 50% or more over 7 days with falling supply and no hold
  tag gets a provisional hold tag and shows in the Market tab as "learning". A human confirms it or
  the tag expires in 14 days.
- **Trigger review.** Ten days before each dated trigger the addon lists every hold with its entry,
  current price, target and the exit date, and recommends per position: add, hold, or exit early.
- **Post-mortem.** Every closed position records realized against expected. Items that miss twice
  get their prior halved.

## 7. Characters, bankers and routing

**Recommendation: two support alts on day one, a third in week three, profession alts as the Legacy
system rewards them. Not more.**

- **Banker (the AH alt).** Level 1, parked between the mailbox, the bank and the auctioneers in the
  capital with all three adjacent (Ironforge Commons for Alliance, Orgrimmar Valley of Strength for
  Horde, verify on Forever). Since 2026-11-09 it is isolated: it is sent gold and nothing else and
  sends gold and nothing else; it alone buys to sell again (the desktop's candidates, the hold
  engine's positions) and sells what it bought. Every other character sells its own things and
  buys only what its own craft plan needs (the player: "the only thing sent to and sent from the banker
  is nothing but gold... no other character should be buying items from the auction to flip").
- **Vault.** Removed 2026-11-09 ("between all my characters we should have more than enough bank
  space and bag space"). Holds stay on the banker, which never posts them until the engine says so.
- **Why not more at launch.** A new alt is free storage (16 slots plus 24 bank slots plus cheap
  bags) and bank slots cost 10 silver, 1 gold, 10 gold, 25, 25, 25 in Classic. So an alt beats
  buying the fourth bank slot. But each alt costs login time per session and mail round trips. The
  addon's storage planner says when storage is the constraint; add the third alt then, not before.
- **Profession alts.** Forever's Legacy system pays points at level 25, which is also when most
  crafting alts become useful. Pair professions to reagents: the main gathers (Herbalism plus
  Mining is still the gold pairing; Skinning plus Mining if Forever's new leather is as valuable as
  beta suggested). Alts take Tailoring plus Enchanting (bags, wands, disenchanting), then Alchemy,
  then Leatherworking or Blacksmithing once the scan feed shows which new recipes pay.
- **Neutral house alt.** Only worth it with a second account for cross-faction arbitrage, or once
  scans show the neutral spread beating 15% regularly. Not a launch task.
- **Hardcore realm.** Nothing transfers. Separate characters, same addon.

**Routing rules.** Every item in any bag has one destination:

1. A craft plan on character X needs it: route to X.
2. Gear crafted for X, a recipe for X's profession, a campfire item X is short of: route to X;
   cheap greens to the enchanter.
3. Anything else: this character sells it at the house, or vendors it as junk, on the spot.
   (Until 2026-11-09 a profession alt's reagent list claimed reagents, holds went to the vault and
   sellables to the banker.) Nothing is ever routed to the banker but gold.

Gold routes too: every character keeps a working float (repairs, flights, training for the next
two levels) and mails the rest to the banker. The float is computed from the character's level and
the ledger's own history of what it spends.

**The mail module.** At any mailbox, one button:

- **Send** builds the mails by destination, 12 attachments each, sends them one at a time on the
  success event, and records each as an in-transit position so the item never goes missing from the
  books. Gold above the float goes in the first mail to the banker. Postage is 30 copper a mail,
  which the ledger records as expense.
- **Collect** opens every mail in order: sale invoices first (recorded as sales with the house cut),
  expired returns (recorded as expiry with lost deposit), alt transfers (recorded as transfer,
  removed from in-transit), then everything else. It stops when bags are full and says so.
- Nothing is ever sent COD, and mail to names outside our own character list needs a confirmation.
- Same-account mail is instant; a second account's mail takes an hour. The in-transit position
  carries the expected arrival time.

### Your roster (decided 2026-10-29)

Alliance, Normal ruleset. Forever has no realms: the market is region, ruleset and faction, so the
whole Alliance side of US Normal is one house. Three names are reserved: Corwin Idlewood (night elf
druid), Corwin Ashgrove (dwarf shaman), Corwin Tidwell (human paladin). The banker and the vault are
new level 1 characters with any name, created on day one.

| Order | Character | Professions | Why |
|---|---|---|---|
| First, to 60 | Corwin Idlewood, druid | Herbalism + Mining | The supply engine. Never has to kill to gather, stealth skips fights, heals or tanks for the dungeon-boss Blueprints, and herbs plus ore are the two materials with dated demand spikes (raid consumables on Dec 9, arcanite and dark iron for pre-raid gear and the spring legendary). |
| Second, started when the druid hits 40 | Corwin Ashgrove, shaman | Alchemy + Enchanting | Turns the druid's herbs into the Dec 9 consumables, disenchants every green all three characters find, and sells enchants in the city at 60. Both level from mailed materials with no gathering. Alchemy at 150 also unlocks the Legacy system early. Dwarf shaman is new to Forever, so it likely carries its own Legacy challenge. |
| Third | Corwin Tidwell, paladin | Tailoring + Blacksmithing | Bags, reagent bags and the Mooncloth cooldown from cloth everyone loots; plate and weapons from the druid's ore. Slow to level in Classic, strong at 60 where Alliance paladins are wanted in every raid. If the scan feed shows Leatherworking (the profession with the most new recipes) out-earning Blacksmithing, this slot switches. |

Why the druid first and not the paladin: the first three weeks are a supply game, and the druid
produces supply while leveling. The paladin's value is at 60 and in the raid, which is five weeks
away. The shaman starts at the mount dump because that is when herbs and ore get cheap enough to
level Alchemy from the house instead of from the druid's bags alone.

### Savings for training and mounts (added 2026-10-29)

Trading never spends what leveling needs. The addon reads every class trainer you open with the
"unavailable" filter on, so it records every skill, its level and its price before you can learn
it. Riding trainers and mount vendors fill in the two mount milestones (defaults: 100 gold at 40,
1,000 gold at 60, until observed). From the ledger it measures gold earned per played hour and
hours per level, and projects the gold you will have at each upcoming level against the cumulative
cost of getting there. Each level shows covered or short by how much.

The **reserve** is the training cost for the next three levels plus any milestone within five
levels. Buy never spends into it, Mail never sends it away, and the bankroll caps in section 2
apply to gold above it. Mounts are not required on the day they unlock, so the five-level window
is the planning horizon, not a deadline: if the projection says the epic mount is covered by
auction sales before 60, nothing is set aside early and the gold keeps compounding; if it says
short, the reserve starts holding gold back five levels out.

## 8. Expenses and the cost basis

Every item has a cost basis: purchase price, or the reagent cost of a craft, or zero for gathered
and looted items (with the opportunity value shown separately so farming is judged honestly).
Average cost per item per character. Transfers carry the basis with them.

An item leaves the books as one of: sold (profit realized), vendored, disenchanted (basis moves to
the mats), consumed in a craft (basis moves to the product), equipped or used (expense), destroyed
(expense), mailed to a non-own name (gift or trade, expense), traded (trade window, with gold
counter-value). Gold leaves as: house purchase, vendor purchase, repair, flight, training, respec,
bank slot, deposit, postage, trade, mail. Every one of those is observable from events. The
"what was this?" prompt exists only for an item that left the bags with no recognized event in the
same second, and it offers four answers: used it, gave it away, lost it, mistake.

## 9. Things we do not do

- No bots, no automation beyond one hardware click per action. Blizzard enforces this and it is
  the line.
- No market manipulation (buying out a market to relist). It works in Classic for a week and then
  you are the one holding the bag. It is also the fastest way to make enemies on a server you plan
  to play for years.
- No cross-faction trading through a friend's account that we do not control.
