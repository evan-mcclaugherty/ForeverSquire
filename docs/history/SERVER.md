# The Forever scan server

Forever has no Blizzard auction API, so the only market data is what characters scan at the house,
once per 15 minutes per house. One player's scans are a thin, patchy record; a group's scans,
merged, are a live market. This server is the merge point. It runs on the same box as the retail
collector (see `ArthasMarket/SERVER.md` and `RUNBOOK.md` for logging in and the box itself) as a
second, independent service.

| | |
|---|---|
| **Address** | `http://203.0.113.10/API_SECRET/api` |
| **Code on the server** | `/opt/arthas/forever_server.py` (a copy of `forever/server.py`) |
| **Data** | `/var/lib/arthas/forever/forever.sqlite3` (+ `app.json`, `app-dev.json`: the announcements) |
| **Service** | `arthas-forever` (systemd), listening on `127.0.0.1:8081` only |
| **Route** | Caddy proxies `/<api secret>/api/*` to it and serves `/<api secret>/ArthasForever.exe` from `/srv/arthas/forever-pub` |
| **Retail feed** | `/srv/arthas/feed` (the retail collector's files), served under `/retail/` to market invites (`--retail-feed`) |
| **Apps** | `/srv/arthas/apps`: `market.json`, `market-dev.json`, `ArthasMarket[-dev].exe` ..., served under `/apps/` (`--apps-dir`) |
| **Shared with the collector** | `/var/lib/arthas/wanted-realms.json` (written here, `--wanted-realms`) and `/var/lib/arthas/realms.json` (written by the collector) |
| **Needs** | Python 3 standard library, nothing to install |

## What moves

**Up:** after every `/reload` or logout the program on each contributor's PC reads the addon's
scans and sends a summary per scan (`schema 2`): the market, the scan time, and for each item key
(`"2589"`, or `"1234:-17"` for gear with a random suffix) the cheapest unit price, the price of the
fifth and twentieth unit, quantity, listings, number of sellers, the sales-speed estimate, and the
item's level requirement, item level, quality and class where the game had them cached. Raw
listings never leave the PC. A scan summary is what anyone standing at the house can see; no
character, gold or ledger data is in it, and the scan's `by` field (the addon's contributor token)
is not sent at all. Exactly three things identify the sender, all in request headers:

- `X-Arthas-Key`: the invite code (the contributor token, made on the server by `--invite`);
- `X-Arthas-Device`: a one-way hash of the Windows machine id and the account name;
- `X-Arthas-Device-Name`: the computer name, so the invite list reads "bound to ROBIN-PC".

The server stores the invite's name you chose, the fingerprint, the computer name and request
counts. It never stores a character name: the `by` column exists for old rows and is blanked on
start.

**Down:** per market (`region:ruleset:faction`, for example `US:Normal:Alliance`) a feed with one
row per item key: `ref` (48-hour median of the fifth-unit price), `ref7` (7-day median), `low7`
(7-day lower quartile: retail's "usual" price), `normal` (14-day median), `lastday` (median of the
last 24 hours), `trend` (percent change from the first half to the second half of the daily medians
over up to 30 days; negative is falling), the newest scan's `last`, `p5`, `p20`, `qty`, `listings`,
`sellers` and `at`, how many `scans` and `contributors` stand behind it, `v` (units an hour x 100),
`lvl`/`ilvl`/`q`/`cls`, and `h`: up to 30 daily points `[daysAgo, medianP5, lowP5, medianQty]`.
Every median counts one vote per contributor per 15-minute window, so a PC that scans every minute
does not outvote one that scans every quarter hour. The program writes it all into `Data.lua`
(schema 2, keyed by item key) with `c` (contributor count) and `src="feed"` on each price, plus
its own buy list under `candidates`.

0.6.x copies ask for the feed without `?schema=2` and get the old shape: integer keys only and
three-field history points. They upload `schema 1` (seven fields, integer keys), still accepted.

**Rules the server applies:**
- a scan stamped more than ten minutes in the future is rejected (`check the clock`); more than a
  week off either way, rejected;
- a scan already known by id, a second scan from the same contributor for the same market within a
  minute, or the **same snapshot** from another contributor (same market, within a minute, 95% of
  the shared keys at the same fifth-unit price) is answered as `known` and not stored twice;
- a scan is **quarantined** (kept, never fed) when at least two other contributors scanned the same
  market within half an hour and the median price ratio against each of them is outside 0.5 to 2,
  on the cheapest unit or on the fifth unit. The first scan of a window is always accepted; it
  takes two disagreeing peers to call one wrong;
- raw observations and scans older than 14 days are deleted; the **daily table** (per market, item
  and day: median and lower-quartile fifth-unit price, median quantity, scans, contributors) is
  rebuilt from them for the last two days on every prune and kept for good, and the feed's history
  comes from it;
- feeds are rebuilt at most every five minutes and after any new scan, carry an `ETag`, and answer
  `304 Not Modified` to `If-None-Match`, so a pass that finds nothing new downloads nothing;
- decompressed upload bodies are capped at 8 MB (50 scans per request).

## Invites: who may use it

Nothing but the version check answers without an invite. An invite is a 24-character code the
server knows by a name you chose. `Invite-A-Friend.bat` (or `python build_app.py --invite "Robin"`)
registers it and builds a personal copy with the code inside; the friend types nothing.

- The **first computer** that uses an invite is bound to it. Any other computer presenting the same
  code is refused with `device`, counted against the invite with the computer name it came from,
  and the app on that computer stops talking to the server and says so. A request with no
  fingerprint header at all is refused with `device` as well: nothing can be bound to it, and once
  an invite is bound a missing header is not a way around the binding. The real computer is not
  affected.
- `python build_app.py --list` shows every invite: bound computer, last seen, requests, refusals,
  channel, whether it is an admin, and which game it is for with its realm (`forever`,
  `market@Illidan`, `both@Arthas`). `--revoke Robin` switches one off (refused with `revoked`);
  `--rebind Robin` forgets the bound computer, for a friend with a new PC.
- **Games and realms:** every invite is for `forever`, `market` (Arthas Market, the retail app) or
  `both`. Invites made here are Forever invites; the retail project's `build_app.py --invite`
  registers `--game market --realm <realm>`. An invite used on the other game's endpoints is
  refused with `game` (`/retail/*` are market endpoints; `/index.json`, `/scans`, `/feed/*` and
  `/backup.sqlite` are Forever's). "Owner" is `both`, on Arthas. The realm is what the retail
  collector collects for that person; the realm names on every unrevoked invite are written to
  `wanted-realms.json` each time the invites change, and the collector reads that file every hour.
- **Admins:** `/index.json` returns the invite list only to admin invites (everyone else gets the
  markets and app counts), and `GET /backup.sqlite` answers only admins. "Owner" is an admin by
  name; `python build_app.py --admin Robin` makes another, `--admin Robin --off` unmakes.
- A refused copy retries every ten minutes, so a revoke or rebind takes effect without anyone doing
  anything. Its window shows the refusal and a box to paste a new code.
- **Rate limits:** six requests per invite per 15 seconds (since app 0.7.2 a copy asks for the feed only right after an upload and otherwise every five minutes, so a quiet copy makes about two requests per five minutes; a pass is at most three: upload, feed,
  and every five minutes the version check), and ten per minute per address for anything without a
  valid invite. Over the limit is 429 and the app slows down.
- Each copy offsets its passes by a few seconds derived from its invite, so copies do not all
  call at the same moment.
- Never test with a real person's invite from another machine: the test binds it. Use a throwaway
  invite (`--invite test`) and revoke it after.

What this does not do: it cannot keep the code private (the addon is plain Lua, and the program can
be unpacked), and it cannot stop a friend handing a working computer to someone else. It makes a
forwarded copy useless and a shared code useless off its first computer, which is the realistic bar.

## Signed updates

`/app.json` carries `sig`: an Ed25519 signature over `version|url|size|sha256`. Every build bakes
the public key into `defaults.json` (`update_key`) and refuses an announcement that is unsigned or
signed with another key, logs why, and shows it on the "This app" line. So whoever can write
`app.json` on the box, or sit between the box and a copy on plain http, cannot hand the group a
program. Builds from before the key have no `update_key` and take the announcement on its sha256
alone, as before.

The private key lives next to the SSH key, never in the project:

```powershell
# PC, once ever. Writes "C:\Users\you\Documents\keys\arthas-forever-update.key",
# records its path in publish.json as sign_key, and puts the public key into build\defaults.json.
# Refuses to overwrite an existing key: every copy out there trusts it.
python build_app.py --keygen
```

`--publish` signs with it and refuses to publish without it. Losing the key means every copy with
the public key baked in stops taking updates until it is reinstalled from a new zip.

## Endpoints

```
GET  /app.json                newest version, download url, size, sha256, sig (open; counts the caller as connected)
GET  /apps/<name>.json        an announcement from the apps dir: market.json, market-dev.json, forever.json, forever-dev.json (open)
GET  /apps/<file>             a program download streamed from the apps dir, ETag, 304 on If-None-Match (open)
GET  /index.json              markets, scans, connected apps (invite required); invites with bound computer and refusals (admin invites)
POST /scans                   {"schema":2,"contributor":...,"scans":[...]}  (invite required; gzip body accepted; schema 1 still accepted)
GET  /feed/<market>.json      gzip body, ETag, 304 on If-None-Match (invite required); ?schema=2 for item keys and the four-field history
POST /discoveries             {"schema":1,"records":[{kind,ident,at,data}]} what a player's addon recorded: vendor, trainer, flight (ident: npc id), mailbox, bank, house (ident: continent:x:y); 1-500 a request, 64 KB a record (invite required; gzip body accepted)
GET  /discoveries.json        everyone else's, the newest of each kind+ident: {"schema":1,"records":[...]}, gzip, ETag, 304 (invite required)
GET  /backup.sqlite           a consistent VACUUM INTO copy of the database, streamed (admin invites)
GET  /retail/index.json       the retail collector's index as published, ETag, 304 on If-None-Match (market invites)
GET  /retail/<file>           delta-/levels-/base- files exactly as stored: application/gzip, no Content-Encoding (market invites)
GET  /retail/realms.json      {"realms": {"Arthas": 69, ...}, "wanted": ["Arthas", "Illidan"]} (market invites)
Headers on every request but /app.json and /apps/*: X-Arthas-Key, X-Arthas-Device (required), X-Arthas-Device-Name.
```

`/apps/` and `/retail/` serve one file at a time: a name is `[A-Za-z0-9._-]+`, nothing hidden,
nothing above the directory, and `/retail/` or `/apps/` alone is 404, never a listing. The open
routes share `/app.json`'s budget (60 requests per address per minute). `/retail/` has its own
budget, 600 requests per invite per minute, because a sync after a night away is the index, every
missed hour, the ladder and sometimes the whole base in one go; the Forever budget (six per 15
seconds) would cut that off at the seventh file. `forever[-dev].json` under `/apps/` falls back to
the `app.json`/`app-dev.json` that `/app.json` serves, so `build_app.py --publish` needs no change.

## The retail feed through this server

The retail desktop app used to read the collector's files straight off Caddy at the retail secret
path; that path stays until every copy has moved, but new copies read the same files through
`/retail/` with an invite, so a forwarded zip is useless and a revoke works. Two small files tie
the two services together, both in `/var/lib/arthas`:

- **`wanted-realms.json`**, written by this server on every change to the invites (and on start):
  `{"wanted": ["Arthas", "Illidan"], "at": 1761900000}`, the realm names on every unrevoked
  invite, sorted. The collector reads it every cycle and collects `US-connected-<id>` for each.
- **`realms.json`**, written by the collector when it resolves a new name through Blizzard's API:
  `{"realms": {"Arthas": 69, "Illidan": 57}, "at": 1761900000}`. This server reads it to answer
  `/retail/realms.json`; the app keeps a copy in its feed folder and lets the person choose a realm
  from it. A name Blizzard does not know is logged by the collector and left out of `realms`, so
  check both after inviting someone on a realm you have not collected before.

The paths are `--wanted-realms` (default `/var/lib/arthas/wanted-realms.json`; `realms.json` is
read from beside it), `--retail-feed` (default `/srv/arthas/feed`) and `--apps-dir` (default
`/srv/arthas/apps`), the same on the CLI and the service.

## Joining as a contributor

Double-click `Invite-A-Friend.bat`, type the name, send the zip it makes to that person and nobody
else. They double-click the program and click Yes. For the project itself, on the PC that runs the
client (the key is already grandfathered as "Owner"):

```powershell
python -m forever.sync --feed http://203.0.113.10/API_SECRET/api --once
```

The address is remembered in `%LOCALAPPDATA%\ArthasForever\config.json`. From then on
`python -m forever.sync` (or `--once`) uploads new scans and refreshes the feed on every pass, and
falls back to local scans when the server cannot be reached. `--feed off` forgets the address.

## Backups

```powershell
# PC (an admin invite): saves %LOCALAPPDATA%\ArthasForever\server-backups\forever-YYYYMMDD-HHMMSS.sqlite3,
# checks it opens and passes quick_check, keeps the last 7.
python -m forever.sync --backup
```

The server makes the copy with `VACUUM INTO` into a temporary file beside the database, streams it
and deletes it, so the copy is consistent even while uploads land.

## Checking it

From anywhere, in a browser:

```
http://203.0.113.10/API_SECRET/api/app.json
```
(the index needs an invite: `python build_app.py --list` from the project shows the same and more)

On the box:

```bash
systemctl is-active arthas-forever
journalctl -u arthas-forever -n 15 --no-pager
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever list
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever admin "Robin" on
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever invite "Sam" --game market --realm "Area 52"
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever realm "Sam" Illidan
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever game "Sam" both
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever announce market-dev /tmp/market-dev.json
cat /var/lib/arthas/wanted-realms.json /var/lib/arthas/realms.json
```

`invite` prints the code; `realm <name|code> none` forgets a realm; `announce` checks the file is
JSON with a `version` and writes it to the apps dir as `<name>.json`. The `--data`, `--wanted-realms`
and `--apps-dir` paths are the ones the service uses, so a CLI change is seen by the running
server at once (the invites live in the database, the wanted file is rewritten by the CLI).

## Updating the code

From your PC (the key and address are in `ArthasMarket/RUNBOOK.md`):

```powershell
scp -i "C:\Users\you\Documents\keys\server-ssh.key" C:\Users\you\Documents\ArthasForever\forever\server.py ubuntu@203.0.113.10:/tmp/forever_server.py
```

On the box:

```bash
sudo cp /opt/arthas/forever_server.py /opt/arthas/forever_server.py.bak
sudo cp /var/lib/arthas/forever/forever.sqlite3 /var/lib/arthas/forever/forever.sqlite3.bak-before-keys
sudo install -o root -g root -m 644 /tmp/forever_server.py /opt/arthas/forever_server.py
sudo systemctl restart arthas-forever && journalctl -u arthas-forever -n 5 --no-pager
```

The first start after this version migrates the database in place: `obs.item` becomes TEXT (the
same digits), the meta and `admin` columns are added, "Owner" becomes an admin, the `daily` table is
created and filled on the first upload; the `realm` and `games` columns are added to the invites
(every existing invite is `forever`, the player's is `both` on Arthas) and `wanted-realms.json` is
written. Rollback: copy the `.bak` back and restart (the migrated database still works with the
old code, apart from suffix keys, which it never had). The Caddy route is untouched by a code
update: `/retail/` and `/apps/` sit under the proxied `/<api secret>/api/` path.

**Once, for the retail feed and the apps dir** (on the box, before the restart above): the apps
directory has to exist, and the service has to be allowed to write `/var/lib/arthas` (the wanted
file) and read `/srv/arthas`. If `systemctl cat arthas-forever` shows `ProtectSystem=strict`
without `/var/lib/arthas` in `ReadWritePaths`, add a drop-in; it appends to the list.

```bash
sudo mkdir -p /srv/arthas/apps && sudo chown arthas:arthas /srv/arthas/apps
systemctl cat arthas-forever | grep -E 'ExecStart|ProtectSystem|ReadWritePaths'
sudo mkdir -p /etc/systemd/system/arthas-forever.service.d
sudo tee /etc/systemd/system/arthas-forever.service.d/retail.conf >/dev/null <<'EOF'
[Service]
ReadWritePaths=/var/lib/arthas
EOF
sudo systemctl daemon-reload && sudo systemctl restart arthas-forever && journalctl -u arthas-forever -n 5 --no-pager
ls -la /var/lib/arthas/wanted-realms.json /srv/arthas/apps
```

The start line says what it serves: `serving /var/lib/arthas/forever on 127.0.0.1:8081; retail feed
/srv/arthas/feed, apps /srv/arthas/apps, wanted realms /var/lib/arthas/wanted-realms.json`. Check
that the feed answers through the API with a throwaway invite (never a real person's: the first
computer to present a code is bound to it):

```bash
# server: a market invite for the check, the two routes, then the invite is switched off
CODE=$(sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever invite "check" --game market --realm Arthas)
curl -s -H "X-Arthas-Key: $CODE" -H "X-Arthas-Device: check" -H "X-Arthas-Device-Name: box" http://127.0.0.1:8081/retail/realms.json; echo
curl -s -o /dev/null -w '%{http_code} %{content_type}\n' -H "X-Arthas-Key: $CODE" -H "X-Arthas-Device: check" http://127.0.0.1:8081/retail/index.json
curl -s http://127.0.0.1:8081/apps/market.json; echo
sudo -u arthas python3 /opt/arthas/forever_server.py --data /var/lib/arthas/forever revoke "check"
```

`realms.json` should name Arthas with its id and list `check`'s realm under `wanted`; the index
should be `200 application/json`; `market.json` is `{}` until the retail `--publish` has run.

Then publish the matching program so the copies start sending schema 2:

```powershell
python build_app.py --check --publish                      # dev channel: The player's copy
python build_app.py --check --publish --release            # the player's copy, then everyone invited (stable)
```

## Not yet

- Contributor weighting beyond quarantine; a contributor whose scans keep being quarantined is still
  accepted scan by scan.
- The light tray sync agent for contributors who do not want the Python project (M7).
- TLS. The feed is public market data behind a long random path, as for the retail feed; the
  signature on the announcement is what protects updates on plain http.
