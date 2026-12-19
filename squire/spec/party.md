# ForeverSquire Party, Dungeons and the Calendar (build step 13)

Party carries his ArthasForever2 decisions (QUEST-13a..q, JOURNEY-08) rebuilt on needs and the compiled journey, with the
design he chose on 11-28: one journey for two at any level gap, Help folded into it.

## The game adapter's part (Foundation/GameParty.lua)

- The roster: the others in his party or raid, each with its name as his own is read (first and last, never the realm,
  QUEST-13h), level, class, leader, online. `groupChannel` is PARTY or RAID.
- Addon messages (Q-OTHER-05): the prefix is registered at PLAYER_LOGIN; `sendAddon` says whether the game took a message,
  and `'throttle'` when the game's own answer (Enum.SendAddonMessageResult, read by name) held it back for going too fast.
- Where a party member stands (Q-MAP-12, Q-MAP-01): the game's map position for the unit, else its world position; nothing
  inside an instance.
- Sharing a quest (QUEST-13d, 13p): the game's own word on whether it can be shared, and the share itself (the quest
  selected in the log, then pushed). No window is opened or closed (Q-SEC-22).
- The instance he is in (QUEST-10e): its kind, name and id.
- The calendar (Q-OTHER-11, Q-EVT-15): the ask, whether its window is up, the realm's clock, and the holidays of the months
  shown and after, read without moving the month it shows.

## Party link (Services/PartyLink.lua)

**Job:** talks with the partner's copy in his party: who it is, its level, quest log, finished quests and where it stands.

**The link** (QUEST-13a): party addon messages under our own prefix `FSQ1` (ArthasForever2's `AF2P` talks only to
ArthasForever2), each cut to the game's 255 letters (a list goes in parts of 200 letters), sent a quarter second apart,
and one the game held back tried again a second later, five times at most.
- **H** hello: class, race, class ids, level, experience and its bar, map and spot, the log's and the finished list's sizes,
  the measured play (QUEST-13i), his full key ("First Last-Realm") and whether he leads the party.
- **L** the log (each quest open, complete or failed); **D** the finished quests; **Q** asks for everything.
- **R** readiness to leave town (QUEST-13m): ready, things left, the next, at the meeting spot, the phase.
- **P** his spot (Q-MAP-12), once a second while he moves and once when he stops.
- **I** and **J**: the journey the leading copy has (its header, then its steps, 80 at most).

**Rules:**
- His own messages come back as an echo and are dropped (Q-OTHER-05). Another character of the same first name is someone
  else: partners are told apart by the full name (QUEST-13h).
- Partner mode is for two: the first other copy heard is the partner. A different copy takes its place only when the partner
  has been unheard for 2 minutes or is out of the party (QUEST-13h).
- What the partner told is kept in the saved file (Q-SV-04), so a reload keeps it, and the app reads it from the leader's
  file for the journey for two. It is forgotten when the partner leaves the party, and at login when he is in no group
  (QUEST-13k). ArthasForever2's look each minute is not ported: nothing runs on a clock; the roster's changes, every login
  and loading screen do it.
- Told again as it changes: hello on a level, a new zone and experience at most every 30 s; the log when it changes; the
  finished list a second after a turn-in.
- The copy with more measured play leads (QUEST-13i: turn-ins and kills alone, every character's on this PC); the same,
  the party leader; no leader known, the name first in order.
- Her spot: the game's own reading of the party member first; else what her copy told, good for 6 s while she moved and
  until the next while she stands (ArthasForever2 sent it every 5 s standing; a still spot needs no clock here).

**Asks:** `partner` (in his party now; her lists are in `who`), `known` (all that is kept), `who` (her as Quest data's
offeredTo reads a character), `inParty (name)`, `leads`, `measured`, `partnerAt` (place, yards), `journey`, `debug`.

**Announces:** `Party link.joined (name)`, `.left (name)`, `.heard (kind)`, `.asked`, `.journey (stamp, interim)`.

## Party (Modes/Party.lua), a mode

**Job:** play together: one journey for two, leave town together, meet, then go; a dungeon waiting for both first.

**Shows:** Now needs, its steps and the leaving kit (`kit = true` soon needs); everything else of his waits on one line,
"Your own: N for later" (QUEST-13l).

**Taking over** (11-28): Party takes over from the mode he was in when his partner's copy is heard in his party. End (his
own mode picked under Mode, or `/fsparty end`) gives that mode back; Resume (Party picked, or `/fsparty resume`) returns;
leaving the party gives it back. A new partner is a new party. The Director keeps the mode taken over from
(`<Mode>.takeOver`, `<Mode>.giveBack`).

**The journey for two** (11-28): one journey at any level gap.
- Quests the lower one can take (its required level reached), never above the higher one's level, highest first; a quest
  both can take before one only the lower one can.
- Each step says whose it is: for both, or the lower one's. On the lower one's, the higher one helps: its rows read
  "Help Lenna: ...", done when her copy says so.
- The app compiles it (a Sync of kind `journey2`). Only the leading copy asks and reloads; the other gets the steps over the
  link. The ask is made once the partner's log and finished quests are heard, when there is none for the two, when the lower
  one has passed the level it was planned from, or when every step is done; once each, so a missing app never loops.
- Until it is there, the leader's own journey leads, skipping the quests the partner cannot take; the other copy follows the
  same steps, skipping what it cannot take itself. A chain's next step counts as open once the journey has turned in the
  step before it. A quest the journey never picks up (one he carried in) joins the other's steps once it is in its log
  too: shared, it joins.

**Leaving town** (QUEST-13l, 13m):
- In a town, only what leaving needs: the Director's Now needs and the leaving kit, a bank drop-off when fewer than 6 bag
  slots are free (ours), the shares between them (QUEST-13d: a quest in his log she can take and has not, never one the
  game says cannot be shared, QUEST-13p), her quests he can take at a giver he can reach ("Pick up X · giver (Lenna has
  it)", taken at once when she shares it), and his hand-ins here.
- Then "Meet Lenna at Dungar Longdrink": the town's flight master, or the first stop when it is on his map.
- Both there (he within 20 yd, she there by her copy's word or within 20 yd of him), the journey leads, and stays leading
  in that town for 10 minutes (ours). Each copy tells the other how far it is (R), and the top row says it: "Party with
  Lenna Marvel (20) · Lenna: 2 left (Repair at Bryan Cross) · 140 yd".
- Out of town: the shares and her quests to pick up, the dungeon waiting for both, then the journey.

**A dungeon waiting for both** (JOURNEY-08): a dungeon waiting for him (one of its quests in his log, the lowest first, its
best quest at most 3 levels over him) that she has quests of too leads: its quests he can share with her, then what he
lacks (its quests open to him and the earlier steps they need), then his help with what she lacks, then "Go to The
Stockade together with Lenna" at its entrance, until they are inside. A line in chat says it once.

**Wants quests** (`wantsQuest`): the journey's pickups that are his, a quest in her log he can take, the waiting dungeon's
pickups; only while Party is in control.

**Asks:** `steps`, `journey`, `wantsQuest (id)`, `phase`, `debug`. **Announces:** `Party.steps`, `.takeOver`, `.giveBack`,
`.ready (info)`, `.journey (steps)`.

## Dungeons (Services/Dungeons.lua)

**Job:** Forever's dungeons for any character (his own, or his partner's as the link tells it).
- Each dungeon of his side (QUEST-10b: not one whose entrance is in the other side's capital, or whose quests are all the
  other side's) starting no more than 10 levels over him, and where each of its quests stands: done, in the log, to pick
  up (from whom, outside the dungeon), an earlier step first (QUEST-10h: the journal's chains, QuestieDB's), from level N,
  picked up inside, from an item, closed and why. The journal's quests (QUEST-10a); QuestieDB stays the source of who gives
  a quest, where, and whether it is open to a character (QUEST-07e).
- What can be gathered for one now (QUEST-10c): its quests open now, the steps open now, what waits for a level.
- Ready (QUEST-09a, 09b): every quest for it he can gather now is in his log, at least one; a quest whose earlier step is
  open or in his log is still to gather. Said once in chat, and noted on the To do (a note: never the button's): "The
  Stockade is ready: 5 quests in your log, best at 27". In a party with his partner the party is right for it only when it
  is ready for her too ("... is ready for you and Lenna"); until then Party's dungeon rows fetch what is missing.
- Inside one (QUEST-10e): the next objective left of his log's quests of it, in the order it is walked, on the To do
  ("Kill Targorr the Dread · boss 1 of 6 · What Comes Around..."; no place, the game gives none inside). The order is the
  bosses as he met them on his last run there (their kill lines), the rest in the journal's order.
- Runs (QUEST-10f): counted on entering, the first entry after an hour out of it.

**Asks:** `me`, `board (who)`, `pass (who)`, `waiting (who)`, `ready (who)`, `gather (name, who)`, `state (name, quest, who)`,
`questIds (name)`, `ofQuest (quest)`, `entrance (name)`, `runOrder (name)`, `here`, `runs`, `debug`.
**Announces:** `Dungeons.entered (name)`, `Dungeons.left (name)`.

## Calendar (Services/Calendar.lua)

**Job:** Forever's calendar: the holidays on now and soon, in the realm's time, to show what is on.
- Asked on entering the world, read 4 s later and again when the game answers (at most once a minute), never while the
  calendar window is up (Q-EVT-15, SKILL-08a).
- This month and the next; a holiday of several days is kept once; its times are realm times, kept in his clock: the realm's
  lead on his clock is its date and time against his, to 15 minutes (Q-OTHER-11).
- Find answers "holiday", "event", "calendar" or a holiday's own words: "Darkmoon Faire: Elwynn Forest · on now, until Sun
  29 at 23:59". Nothing to go to, and no job: the Darkmoon Faire's turn-ins are retired (11-15).

**Asks:** `holidays`, `on`, `soon`, `holiday (words)` ({title, start, finish, on}: the fishing tournament's realm time for a
fishing module), `realmOffset`, `find`, `debug`.

## The journey compiler for two (forever/squire_journey.py, in the app)

**Asked by:** a Sync of kind `journey2` from Party on the leading copy (forever/squire_link.py ANSWERERS).

**Reads:** the leader's own state as for one character; the partner's from the leader's file (Party link's record: level,
experience, race and class, map and spot, log, finished quests). What the link does not carry (flight points, fights,
level bars) is the leader's.

**Plans** the lower one's next two levels from where the leader stands, as the one-character compiler does, with:
- quests the lower one can take, at most the higher one's level (past JOURNEY-11's 2 over the lower one when the higher
  one is further up);
- each zone's quests tried both-first, then the highest level, then the most experience;
- kills priced on the leader's fights in a group once 10 kill cycles are measured, else alone (QUEST-13g);
- each step marked `for = 'both'` or `'low'`.

**Writes** Data/Journey.lua's `FS.journeys2`, by the two keys in order ("A + B"), beside the solo `FS.journeys` (each answer
keeps the other's), and `squire-journeys2.json` in the app's folder.

## Tests

`squire/tests/test_party_link.py`, `test_party.py`, `test_party_dungeons.py`, `test_party_calendar.py` (two copies in one
party: what one sends the other hears, through squire/tests/fakeparty.lua), and the app's in `test_journey_compiler.py`
and `test_app_link.py`.
