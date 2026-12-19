# Arthas Forever: the contract behind the 2026-10-31 upgrade

Kept in the project so the rules and shapes below outlive the session that wrote them. Each section says
which part of the code owns it. Where the code and this file disagree, fix one of them the same day.

Project: `C:\Users\you\Documents\ArthasForever` (addon under `AddOns\ArthasForever`, desktop under `forever\`,
server `forever\server.py`, tests under `tests\` run with `python -m unittest discover -s tests` from the project
root; addon tests use `tests\wow_mock.lua` through lupa). The retail project `C:\Users\you\Documents\ArthasMarket`
is the reference for every rule named "retail": its `AddOns\ArthasMarketLedger\Pricing.lua` and `Window.lua`, and
`pricing.py` / `analysis.py`, hold the measured constants and the comments explaining each one. Read those before
re-implementing a rule; copy the rule and the reason, adapt the numbers to a copper economy.

Four streams run at once on disjoint files. Do not edit a file another stream owns. If you need something from
another stream, code against this contract and note the assumption in your report.

| Stream | Owns |
|---|---|
| S1 scan identity | `Env.lua`, `Scan.lua`, `Sync.lua`, `DB.lua`, `Data.lua`, `Identity.lua`, `tests\wow_mock.lua` (additive only), `tests\test_addon.py` scan tests |
| S2 desktop + server | everything under `forever\`, `build_app.py`, `install_addon.py`, `build\defaults.json`, `publish.json`, `tests\test_server.py`, `tests\test_velocity.py`, `tests\test_app.py`, `tests\test_recipes.py`, `SERVER.md`, `CONTRIBUTOR-GUIDE.md` |
| S3 house rules + gear | `House.lua`, new `Gear.lua`, new `Jobs.lua`, `Merchant.lua`, `Market.lua`, `tests\test_house.py` |
| S4 ledger + holds + mail + core | `Ledger.lua`, `Inventory.lua`, `Holds.lua`, `Mail.lua`, `Bus.lua`, `Core.lua`, `Savings.lua`, `Storage.lua`, `Alerts.lua`, `tests\test_holds.py`, `tests\test_savings_mail.py`, `tests\test_addon.py` (non-scan tests) |
| S5 UI (after S3) | `UI.lua`, `Settings.lua`, `ArthasForeverCraft\*`, `tests\test_craft.py`, the `.toc` files |

## 1. Item identity (everyone)

Gear on Forever carries a random suffix ("of the Bear") and a level requirement; two rolls of one item are
different goods with different prices. From now on every price, scan row, queue entry, hold and ledger item is
keyed by the **item key**, a string:

- `"2589"` for an item whose item string has suffix 0;
- `"1234:-17"` (id, colon, suffixID) when the 8th field of the item string is non-zero (Classic suffix ids can be
  negative). The enchant field is ignored for identity.
- `"727:12759"` (id, colon, first bonus ID) when the suffix field is empty and the item string carries bonuses:
  Forever writes its rolls that way (`item:727::::::::14:1486:::1:12759`, Notched Shortsword of Holy Wrath;
  2026-11-10). Same shape, so the server and desktop take it unchanged.

Helpers S1 adds to `Env.lua` (S3 and S4 may call them; if they are not there yet, write a local fallback that
returns `tostring(itemID)`): `E.itemKey(linkOrId)` (link, item string or number → key), `E.keyId(key)` (the
numeric id), `E.itemString(link)`, and `E.itemMeta(linkOrKey)` → `{lvl=requiredLevel, ilvl=itemLevel, q=quality,
cls=classID, sub=subClassID, bind=bindType, name=name}` or nil when the item is not cached (all through
`C_Item.GetItemInfo`/`GetItemInfoInstant`, pcall-wrapped, never erroring).

Every public function that took an itemID keeps accepting a number (meaning key = tostring(id)) and also accepts a
key string. `NS.Scan.price(key, market)`, `NS.Sync.price(key, market)`, `NS.Inventory.count(key)`,
`NS.Inventory.where(key)`, `NS.Inventory.unitCost(key)`, `NS.API.*` likewise.

## 2. Scan record v2 (S1 writes, S2 reads)

```
scan = {v=2, id=market..':'..at, market, at, by=<contributor key, NOT the character name>, n, partial, ms, build,
        rows = {"<key>,<count>,<buyout>,<minBid>,<bidAmount>,<timeLeft>,<self>", ...},
        sellers = {[key]=n}, items = {[key] = {lvl=, ilvl=, q=, cls=, sub=, bind=}}}
```
`rows` keep the old order; only the first field changes from itemID to key. `items` holds meta per key where the
client had it cached (missing entries are fine). `by` is `NS.Identity.contributor()` which S1 adds: a stable random
token stored in the DB (`D.db.meta.contributor`), never the character name. v1 scans may still exist in saved data;
S2's importer must accept both (v1 rows have a bare id).

## 3. Wire format to the server and the feed (S2)

Upload `{"schema":2,"contributor":..., "scans":[{id, market, at, n, partial,
  items:{ "<key>": [min, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls] }}]}` (meta fields may be null).
Server keeps accepting schema 1 (integer keys, 7 fields). `obs.item` becomes TEXT. Nothing identifies the character.

Feed row per key: `{ref, ref7, low7, normal, lastday, trend, last, p5, p20, qty, listings, sellers, scans,
contributors, at, v, h, lvl, ilvl, q, cls}` where
- `ref` 48 h median of p5 (one vote per contributor per 15-minute window, see §7), `ref7` 7-day median,
- `low7` lower quartile of p5 over 7 days (retail's "usual" price), `normal` 14-day median of p5 (retail's "normal"),
- `lastday` median p5 of the last 24 h, `trend` percent change from the first to the second half of the history
  medians (integer, negative = falling), `h` daily points `[daysAgo, medianP5, lowP5, medianQty]` for up to 30 days
  from the server's `daily` table (kept indefinitely, see §7).

`Data.lua` (S2 writes, S1 reads): `ArthasForeverData = {schema=2, generated, importedScans, ackLedgerSeq,
feed[market]={at,newest,scans,contributors}, prices[market][key]={ref,ref7,low7,normal,lastday,trend,last,p5,p20,
qty,listings,sellers,scans,at,c,src,s,v,h,lvl,ilvl,q,cls}, candidates[market]={ {key, qty, maxUnit, target,
horizon='swing'|'flip', why, expect, depth, atUnits}, ... }}`. `candidates` is the desktop's buy list (§6).

## 4. Jobs (S3 defines `Jobs.lua`; S3, S4 register providers; S5 draws)

```
NS.Jobs.provider(name, fn)            -- fn(list) appends job tables
NS.Jobs.list() -> jobs                -- providers run, then sorted by KIND_ORDER
NS.Jobs.current() -> jobs[1]
NS.Jobs.KIND_ORDER = {scan=1, buy=2, sell=3, cancel=4, junk=5, arbitrage=6, mail=7, craft=8}
job = {kind, key, item=<numeric id>, name, icon, link,
       lines = {l1, l2},              -- plain text, colour escapes allowed
       value = 'text for the queue column',
       ready = bool,                  -- the button is live
       primary = {label=, enabled=, run=function() end},
       menu = { {key=, label=, enabled=, run=function() end}, ... },
       status = 'last message about this job' }
```
Providers must be cheap (called on every redraw, once a second) and pure: a provider reads state, never searches.
The one button calls `job.primary.run()`; the menu calls `entry.run()`. A job only appears where it can be done
(buy/sell/cancel at the house, junk/arbitrage at a merchant, mail at a mailbox, craft at a profession window, scan
at the house when the group's last scan is over 15 minutes old).

## 5. Rules S3 implements (retail-proven; copy the reasons into comments)

- **LIFO:** at a price level the newest listing sells first. Match the cheapest competitor's level
  (`Pricing.At`), never undercut by a copper. "Ahead of us" counts strictly cheaper stock only. The premium rungs
  (115% then 100% of usual) are allowed only where the stock priced under the rung clears within the listing by the
  sales-speed estimate; otherwise match. A place back in the queue must pay at least 2% more than the front.
- **Floor** = max(cost basis after the cut, vendor after the cut, 80% of usual) where usual = `low7` when present,
  else `ref`. **Cost hold slide:** full cost for 14 days held, sliding linearly to the vendor floor by day 45
  (`HoldShare`). **No recovery in sight:** when `normal` is within 10% of today's cheapest and `trend <= -25`, the
  cost drops out of the floor (the 80%-of-usual and vendor floors stay); the card says so. Launch week (first 7
  days) keeps the cost floor as the strategy says.
- **Minima scaled to liquid gold** (liquid = gold minus the Savings reserve, across own characters):
  min profit per trade = max(1 silver, 0.2% of liquid); min profit per listing press = max(20 copper, 0.05% of
  liquid); junk limit = max(20 copper, 0.5% of liquid). Nothing under these is offered. (Floors 10s, 2s, 5s until
  2026-11-09.)
- **Sell-through:** your own sales ÷ (sales + expiries) per key after 3 finished listings scales the sales-speed
  estimate; speed trust is otherwise 0.5 (calibrate later). An item whose 115% ask came back twice gets no premium.
- **Forecast stamps:** every `ah_posted` carries `{expect=price, usual, lowest, plan, hours}` and every buy
  `{expect_unit=target, max_unit, live_low, live_units, live_low_units, min_profit}` so the desktop can audit.
- **Stuck listings:** once the sell queue is empty, a listing with more cheaper stock ahead than sells in the time
  it has left (margin 1.25, 1.5 when its deposit is over 1% of its worth) is offered for cancel and relist at the
  highest level that clears within 8 hours, never below floor, never when the deposit is over 2% of its worth, never
  twice in 24 h, never more than 15% under the price the chain started from, never while the listing is under 6 h old.
  Relist price remembered 6 h. No premium ask where the deposit is over 2% of the price.
- **Reliable worth:** `NS.API.Worth(key)` values a held item only when it sells at least once a day and `usual` is
  under the max unit price; capped at today's cheapest; else 0. The Characters page and any net-worth figure use it.
- **Buyout resets:** when `last` ≥ 1.5 × `ref7` and listings at the new level are thin, the item is marked reset for
  6 hours: stock is listed at the halfway point of the jump and at least 15% under the cheapest, and nothing of it is
  bought. Detection lives in `Market.lua` (`NS.Market.reset(key)`), use in `House.lua`.
- **One-press buy:** when the card in front has a live reading, the tick requests the commodity quote itself
  (`StartCommoditiesPurchase`); `COMMODITY_PRICE_UPDATED` makes the button "Buy N for X"; one press confirms. If the
  game refuses the timer's request (`ADDON_ACTION_BLOCKED`/`FORBIDDEN` naming CommoditiesPurchase, or no answer in
  6 s), fall back for the session to press-for-price then press-to-buy, and on the buy press request the next
  card's price too. `/af onepress` resets the memory. A quote over the limit is cancelled before anything is spent.
  Realm items: `PlaceBid` buys the whole auction; check its total against the remaining want × maxUnit and against
  liquid gold first. Every house call checks `IsThrottledMessageSystemReady` where it exists.
- **Dip, not a new price:** a candidate (desktop or hold) is bought only when `lastday ≥ 85% of normal` or no
  `normal` exists yet; otherwise it is skipped with the reason.
- **Volume share and concentration:** a buy never exceeds 10% of a day's estimated sales (25% at ≤70% of normal,
  50% at ≤50%), and the position in one key never exceeds 20% of liquid gold (holds keep their own 15%).
- **Gear (`Gear.lua`):** bind type read (bind-on-pickup never sells, never mails); identical copies (same key) share
  one card and post one per press; sell-through and expiry streaks by key; when a weapon or armor piece (quality
  green or blue) has no sales history it is priced by a ladder of item level: 5× level when alone, else match the
  cheapest up to 10× level, then 3×, 2×, 1× on each expiry, then the greater of the vendor price and the disenchant
  value, then vendor; give up after 3 runs (`post_confirmed` older than its duration + 2 h count as runs even when no
  mail was seen). Disenchant value from a static table by item level band and quality (Classic dust/essence/shard
  yields and probabilities; price the mats from the feed). Bids at 85% of buyout on gear stay. Level requirement is
  recorded on every posted and bought gear key for the level-wave model.
- `NS.House.neverSell(key, on)` and `NS.House.keep(key, on)` exist and persist; `/af neversell <id>` (S4 wires).
- Seller count for realm items comes from the search results' distinct owners when available, else nil (not rows).

## 6. Desktop candidates (S2)

`forever/analysis.py` (new): from the local merged feed, per market, candidates = items where
`p5 ≤ 70% of low7` (swing) with `lastday ≥ 85% of normal`, `trend` not under -25, trusted (2 contributors, 3
sellers; a seller count of 0 is unknown and the listings stand in), `h` has at least 3 days, and `(low7 × (1 - cut) - p5) × qty ≥ min profit per trade`; qty = min(10% of
estimated daily sales from `v`, 20% of liquid gold ÷ p5 where liquid gold is known from `chars`, 200). Written to
`Data.lua.candidates[market]` with `why` text and the forecast fields. Flip candidates (second-cheapest listing at
least 25% above the cheapest after the cut) when the feed carries p5 and p20 that far apart. No candidate for keys
the user holds enough of (chars bags/bank + auctions from the ledger snapshot).

## 7. Server (S2)

- Accept schema 1 and 2; keys TEXT; meta columns nullable.
- Reject `at` more than 10 minutes in the future; dedupe identical snapshots across contributors (same market,
  |Δat| ≤ 60 s, ≥95% of shared keys with equal p5) as `known`; one vote per contributor per 15-minute window in every
  median; quarantine on p5 as well as min; velocity by median; feeds carry an `ETag` and honour `If-None-Match`.
- **Daily table** `daily(market, item, day, p5_med, p5_low, qty_med, scans, contributors)` rebuilt from obs for the
  last 2 days on every prune and kept indefinitely; raw `obs`/`scans` pruned after 14 days as now; `h` served from
  `daily` for 30 days; `normal`, `trend`, `low7` computed from obs where 7 days exist else from daily.
- Security: the device header is required once an invite is bound (a missing header is refused as `device`);
  `/index.json` returns the invite list only to admin invites (a new `admin` column; grandfather "Owner"); strip and
  never store character names; cap decompressed upload bodies at 8 MB; lock the feed cache; `/app.json` includes an
  Ed25519 signature over `version|url|size|sha256` made by `build_app.py --publish` with a private key file named in
  `publish.json` (`sign_key`, generated by `build_app.py --keygen`); the app verifies it against a public key baked in
  `defaults.json` and refuses unsigned or bad updates when a key is baked in. `pip install cryptography` is done.
- `GET /backup.sqlite` for admin invites streams a consistent `VACUUM INTO` copy; `python -m forever.sync --backup`
  saves it under `%LOCALAPPDATA%\ArthasForever\server-backups\` keeping the last 7.
- Desktop: prune `scan_rows` older than 14 days; `importedScans` lists only ids from the last 14 days; `ackLedgerSeq`
  per SavedVariables file (max per install id, not across accounts); feed download only when the ETag changed;
  `app.json` checked every 5 minutes, not 15 s; the "every 15 s" toggle saved; fix the sold-out velocity bug (an item
  present in the previous scan and absent now counts its whole previous quantity as sold if the gap allows); add
  the missing index for `scan_rows (scan_id)`.

## 8. UI (S5, after S3)

Superseded 2026-11-04: the window is the SPEC section 6 rail design again (left rail of pages, header, page, action bar; no queue view). The jobs registry below still feeds the counter pages. What follows describes the 10-31 window as built.

One window, fixed height, no rail of tabs. Top strip: name, gold / on sale / mail / stock (reliable worth), data age.
Card: kind label with a colour per kind (buy blue, sell green, cancel amber, junk grey, arbitrage teal, mail purple,
craft orange, scan white), icon, title with the quality colour, two lines, the one button (named
`ArthasForeverPrimary`), a grey last-message line. Under it a fixed scrolling area holding the queue (names and values,
mouse wheel) OR one of the views: Market, Positions (holds), Characters, Craft plan, Settings, Details (the numbers
behind the card: gold per character, reserve, caps, lists, recent messages). Views open from small footer buttons
and from the ··· menu on the card; the queue comes back with the same button. Retail's `Panel.lua` is the model.
Font: the game's narrow font at 12-16; no arrows or check marks in text (they draw as boxes); counts as 236k / 1.2M.
Key bindings keep their names. `Settings.lua` becomes the Settings view. The Craft addon registers a `craft` job
provider and a `craft` view through `ArthasForever.UI.view(name, def)` and `ArthasForever.Jobs.provider(...)`.
