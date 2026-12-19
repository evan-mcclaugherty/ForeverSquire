# Arthas Forever: how to set it up and keep it running

Arthas Forever is a small program plus a World of Warcraft: Forever addon. The addon scans the
auction house when you visit it. The program sends a summary of those scans to a shared server and
brings back everybody's merged prices, so the addon can tell you what things are worth, what to buy,
and what to post. The more people who run it, the fresher the prices are for everyone.

## What you receive

One zip file, made for you by name. Inside: **ArthasForever.exe**, a **READ ME FIRST.txt**, and
this guide. The addon is inside the program; you never install it by hand. The server address and
your invite are already inside it. The invite is tied to the first computer the program runs on,
so please do not pass the file on: it would not work for anyone else, and the server would count
the attempt against your invite.

## Setting it up (two minutes)

1. Open the zip (or just the file, if you were sent the program on its own).
2. Double-click **ArthasForever.exe**. No need to unzip first; Windows runs it from inside the zip. The first time, Windows may show a blue "Windows protected
   your PC" box because the program is not signed with a paid certificate. Click **More info**,
   then **Run anyway**. This happens once.
3. It asks to install. Click **Yes**. It copies itself to `Documents\Arthas Forever`, puts a
   shortcut on your desktop and in the Start menu, sets itself to start with Windows, and opens.
   You can delete the zip afterwards.
4. The window should show your game folder next to **Forever client**, ending in `_forever_`. If it
   says "Not found", click **Choose folder** and pick that folder (it is inside your World of
   Warcraft folder). The addon installs itself; the log says so.
5. Start the game, or type `/reload` in chat if it is already running. `/af` opens the addon's window.

That is the whole setup.

## Using it

- **You do not have to open it.** It starts with Windows and sits in the system tray, the little
  frost star by the clock. Right-click it to open the window, sync now, or quit. Closing the
  window hides it to the tray again. Every 15 seconds it looks for new data from the game and
  sends new scans at once. It fetches the latest prices right after sending, and otherwise every
  five minutes.
- **At the auction house**, the addon scans by itself when you open the house, once every 15
  minutes at most. You will see "Scanning ..." then "Scan done" in chat.
- **Scans leave the game only when it saves**, which is when you log out or type `/reload`. If you
  want your scan to reach the server right away, type `/reload` after it finishes.
- The window shows the last pass, how many scans you have sent, and the feed: how many items have
  prices, how many people contributed, and how fresh it is.
- **Crafting:** open each of your profession windows once. The addon's Craft page (`/af craft`)
  then says what is worth crafting at today's prices and what levels your skill cheapest, builds a
  shopping list, and crafts the planned batch with one press at the profession window.

## Updating

You do not have to look for updates.

- **The program** asks the server for the newest version every five minutes while it runs. When
  there is one, the **This app** line counts down 30 seconds and then the program updates itself:
  it downloads the new version, checks its size, its checksum and the signature on the
  announcement, closes, swaps itself, and opens again. Your settings and data are kept. **Update
  now** skips the wait; **Not now** holds it off for an hour if you are in the middle of
  something. An announcement that is not signed with the project's key is refused and the line
  says so; nothing is downloaded.
- **The addon** is inside the program. Every time the program starts, it checks the addon in your
  game folder and installs the newer one if it has it, then tells you in the log. All you do is
  type `/reload` in the game, or restart the game, to load it.

So an update is: let it happen, then type `/reload` in the game. You never download the
addon separately. **Reinstall addon** is only for when something has gone wrong with the files.

## If Windows refuses an update

Some Windows 11 PCs run **Smart App Control**, which can refuse to start a program it does not
recognise. If that happens to an update, nothing breaks: the program notices the new version did not
start, puts the old one back, and keeps running. The window and the tray tooltip then say
"Windows refused version x". To take updates again, turn Smart App Control off: Settings, Privacy &
security, Windows Security, App & browser control, Smart App Control settings, Off. It is a one-way
switch (Windows only lets you turn it on again by reinstalling), and everything else in Windows
Security stays on. Then press **Update now**.

## Loading the newest prices in the game

Prices reach the addon when the game reloads. When newer merged data exists than your game last
loaded, a **Sync for latest** button appears at the bottom of the addon window, wherever the window
opens: the auction house, a vendor, the mailbox, a profession window. Press it and the game reloads
its interface with the newest prices. It is never automatic, so it never interrupts a trade or a
fight, and it stays hidden when there is nothing new.

## AFK logout alarm

The game logs an idle character out after thirty minutes. In the last thirty seconds the addon
sounds an alarm every three seconds, ten times, and says so in chat. Any movement clears it. A
parked banker with the auction house open also rescans by itself every fifteen minutes. Both can be
switched off on the addon's Settings page.

## What is sent, and what is not

- Sent, per scan: the auction house it was (region, ruleset and faction), when, and one line per
  item: the cheapest price, the price of the fifth and twentieth unit, how many were listed, by how
  many sellers, how fast it seems to sell, and the item's level, quality and type. That is what
  anyone standing at the auction house can see. Raw listings never leave your PC.
- Sent with every request, so the server knows which copy is calling: your **invite code**, a
  **fingerprint of your computer** (a one-way hash of the Windows machine id and your Windows
  account name; it cannot be turned back into either), and your **computer name** (so the person
  who invited you sees "bound to ROBIN-PC" rather than a hash).
- Not sent: your character names, your gold, what you bought or sold, your bags, your mail, your
  chat. That stays on your PC. The server never stores a character name.
- Back from the server: everybody's merged prices, and nothing about anybody else's characters.
- There is no account and no password. If you get a new computer, ask for your invite to be moved.
- The program checks the game's saved data every 15 seconds and asks the server for prices every
  five minutes (at once after it sends a scan); the **every 15 s** box on the Last pass line
  pauses that, and the setting is remembered.

## If something is off

- **"Forever client not found"**: click **Choose folder** and pick the `_forever_` folder.
- **"server unreachable"** in the log: the server is down or your internet is. The program keeps
  working from your own scans until it is back.
- **"REFUSED" on the Invite line**: the server does not accept this copy. Usually it means the
  invite is in use on another computer. Ask the person who gave you the program; they can move or
  renew your invite, and the program picks it up by itself within ten minutes.
- **The addon does not load in game**: open the game's AddOns list on the character screen and make
  sure Arthas Forever is ticked. Then `/reload`. If it is missing, click **Reinstall addon**.
- **Start with Windows** and **Closing hides to the tray** can be turned off on the window's Windows line.
- **Open log** shows what the program has been doing. **Open data folder** opens where it keeps its
  settings and database if you ever need to send them to the person who gave you the program.
