# Coffer leaderboard: design

Date: 2026-12-19. Status: approved by Chris on 2026-12-19 (builder check done; its three questions settled as
Claude's calls, marked below).

## Intent

Coffer answers "where did my gold come from?" for one player. The leaderboard asks the same question of
a guild and its friends: **who farms best, and where?** For each farming activity it ranks guildmates
and friends who use Coffer by their gold per hour at it, and names the zone where each of them does it
best. The point is to copy the best farm, with bragging rights on the side.

It is the next item on the pre-release roadmap (after the accountant pack; then translations and store
screenshots). Nothing is released until the whole roadmap is built: no version bump, no release prep;
user-visible changes go under `### Unreleased` in `CHANGELOG.md`.

The idea came from another addon's guild and friends leaderboard. This design takes only the idea. It
never names that addon and copies none of its code (it has no license).

## What Chris decided (2026-12-19)

- **Rank gold per hour by activity**, not gold held. Opt-in. Addon messages only, to the guild and to
  online friends. Share rates, never your balance. The eighth tab, after Records. *(From the roadmap.)*
- **An activity's gold is what its loot sold for, credited back to when it was picked up** (option A of
  three). Loot still held counts for nothing until it sells; no auction-price guesses. A period's
  figure climbs as its loot sells.
- **Coffer times each activity from this version on** (not "runs that are mostly one activity"). Each
  pickup also notes its zone, so "where" comes with it. The board starts empty and fills as people play.
- **The board ranks players per activity** (not zones per activity): pick an activity, see players
  ranked by gold per hour, each with their best zone; hover for every zone.
- **Sharing sends all your characters.** The one you're on is named; each other one is a separate
  line labelled "alt of <the one you're on>". An alt's own name is never sent. All of a player's lines
  are tied together, so switching characters replaces them rather than doubling them.
- **How sharing works**, accepted as proposed ("Looks right"): who gets it, when, what travels, opting
  in, ageing out and trust, as written below.
- **Built as a small farming tally by date** (approach A of two, below).
- **Testing alone is a constraint** ("I don't have anyone to test with right now"): what one player can
  check alone is designed in (see "Testing alone").

## Goals

- An eighth tab, **Board**, on all five clients (Retail, Mists Classic, Classic Era, TBC Anniversary,
  Forever), ranking players for one farming activity at a time over the last 30 days.
- A per-activity farming clock, by zone, recorded from this version on, with gold credited back to the
  date, zone and activity of each item's pickup when it sells.
- Sharing that is off until turned on, sends only rates, and reaches only the guild and online friends
  who use Coffer.
- Useful alone: your own characters are always on your board, from your own data.

## Non-goals

- Ranking gold held, wealth, totals, or anything from the accountant tabs.
- Quests, Chests & containers, Flipping, Crafted, Trades, Mail, Already owned, Gear resold and Other
  income on the board (see "The board's activities").
- History before this version. Items picked up before it never count.
- Zones on the Earned, Spent or History tabs, or per-activity rates per run in History.
- Party, raid, instance or channel broadcasts; anything beyond the guild and friends.
- A server, website or any sharing outside the game.
- Cheat-proof numbers (see "Trust").
- CSV or any other export (Chris's standing rule).

## Anti-goals (a failure even if it works)

- **Sending anything before the player turns sharing on.** With sharing off, Coffer sends no addon
  message at all, of any kind.
- **Sending gold held, bag or bank contents, auctions, or an alt's name.**
- A Lua error on any client. Every game API is looked up before use (feature detection).
- Breaking the game's addon-message limits: flooding the guild, tripping the server's throttle, or
  sending during Retail's encounter lockdown.
- Changing any existing total: Earned, Spent, History, the Log, AH Sales, Wealth and Records must read
  exactly as before. The farming tally is a separate record.
- A noticeably slow window or login. The board computes on open and on change, never per frame.
- Copying another addon's code, or naming the addon the idea came from.

## Constraints

- Lua 5.1: no `//`, `goto` or `table.unpack`. Tests pass on Lua 5.4 (`lua tests/run.lua`) and on Lua 5.1
  in WSL (`MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-leaderboard && lua5.1 tests/run.lua"`).
- Everything stays in `CofferDB`: no new saved variable, no schema version bump; `ns.InitDB` creates
  what is missing. Each client has its own `CofferDB`, so each client has its own board.
- The window is built on first open, never at load. No `pcall` around Coffer's own code. Game calls go
  through `ns.Events.ask` on `ns.Events.api`, as elsewhere.
- Tests build their data through Coffer's own writers (the fake world's loot and money events,
  `Bags.Pickup`, `Money.Attribute`, `Sessions.Record`), never hand-shaped tables, except where no
  writer makes that shape (another player's incoming message is one such case: it is built by
  Coffer's own encoder).
- Work happens in the `Coffer-leaderboard` worktree on `feat/leaderboard`. Commit and push without
  asking; never merge or tag. Single-line commit messages, no AI attribution.
- PR 2 works in `Coffer-sharing` on `feat/leaderboard-sharing`.

## Addon messages on the five clients (what the design relies on)

From the Warcraft Wiki pages for `C_ChatInfo.SendAddonMessage`, `C_ChatInfo.InChatMessagingLockdown`,
`BNSendGameData` and `C_ChatInfo.RegisterAddonMessagePrefix`, and from how installed addons use them on
Chris's clients (as API references only):

- `C_ChatInfo.SendAddonMessage(prefix, text, chatType, target)` on every client. `GUILD` and `WHISPER`
  are the only chat types the board uses. 255 characters a message; a prefix of at most 16 characters,
  registered each load with `C_ChatInfo.RegisterAddonMessagePrefix`.
- **Whispers reach only the same or connected realms.** Battle.net reaches any realm.
- **Throttle:** each prefix has an allowance of 10 messages, regaining 1 a second (server defaults that
  may change). Classic Era's throttle has been harsher since 1.13.4. Whispers outside instances are
  exempt.
- **The return value** is an `Enum.SendAddonMessageResult` code on clients from 10.2.7 (Retail) and
  4.4.0 (Classic): 0 success, 3 and 8 throttled, 9 general error, 10 not in a guild, 11 lockdown,
  12 target offline. Older builds may return a boolean or nothing. Coffer treats a number as a code and
  anything else as "sent".
- **Retail encounter lockdown** (12.0 and later): `C_ChatInfo.InChatMessagingLockdown()` is true during
  restricted content (boss encounters); a send then returns 11. Coffer checks it before sending and holds
  its queue until it lifts. Where the function is missing, there is no lockdown.
- **Trial and Veteran accounts can't send addon messages**: Retail since 12.1.7 (2026-12-01), Forever
  since 1.60.1 (2026-11-04). They can still receive.
- **Battle.net friends:** `C_BattleNet.SendGameData` where it exists, else `BNSendGameData`
  (gameAccountID, prefix, text; deprecated in 12.0), up to 4078 bytes; the receiver gets
  `BN_CHAT_MSG_ADDON`. A Battle.net friend counts only when their game account is WoW
  (`clientProgram`) on the same game version (`wowProjectID == WOW_PROJECT_ID`, where both exist), so
  Forever talks to Forever and Era to Era.
- **Forever's realm names** read like `CAMWOWUS1Realm2PvP` in the friend and guild APIs, and
  `GetRealmName()` returns `""`. Coffer shows names without realms, and marks a friend from another
  realm with the game's own `FOREIGN_SERVER_LABEL` (else " (*)").
- **Forever's surnames** (seen in game 2026-12-20): chat senders, the guild roster and Battle.net's
  `characterName` write a character as "Name Surname"; `UnitName("player")` gives the two parts. A
  whisper (an addon message's too) reaches only the whole "Name Surname": to "Name" alone the game
  answers "No player named …". So Coffer whispers you by your whole name, and compares names by the
  character name, with the surnames only when both carry one.
- **Your own messages:** the Wiki's own example whispers an addon message to yourself, so a whisper to
  yourself comes back. Whether your own GUILD message comes back is not documented. Installed addons
  drop their own guild messages on Forever (a comment says so) and on Retail and Mists (they filter
  `sender == playerName`); nothing shows it for Era or TBC. **Coffer must not assume it**: the check
  command (below) reports it per client.

## The board's activities

Herbing, Mining, Skinning, Fishing and Mob drops, the activities whose pickups come steadily while you
do them.

- **Left off:** Quests and Chests & containers, because their gold arrives in bursts and no clock is
  honest for them (a turn-in after 20 minutes of killing; a stack of lockboxes opened in town).
  Flipping and Crafted, because they are profit made at the auction house, not time out farming.
  Trades, Mail, Already owned, Gear resold and Other income, because they aren't farming.
- **Looted coin** counts under the activity of the loot window it came from, as Coffer already files
  it: coin from a mob is Mob drops; coin from a chest is Chests & containers and so not on the board.
- **Guesses don't count.** Only pickups whose activity Coffer saw (no `est` mark) start the clock or
  carry a zone. Items Coffer had to guess, and anything picked up before this version, never reach the
  board.

## The farming clock

An activity's clock runs **from one of its pickups to the next, as long as they are no more than 5
minutes apart**. A pickup that comes more than 5 minutes after the previous one of its activity (or is
the first) gets a **lead-in: the time since your previous pickup of any activity, or since you logged
in, up to 5 minutes**.

- A **pickup** is an item entering your bags from a loot window with a board activity (`Bags.Pickup`,
  no `est`), or looted coin filed under one (a `loot`/`coin` record whose `o` is a board activity).
- **Two things done together both count the time.** Killing and skinning: the time between skins counts
  for Skinning and the time between mob loots counts for Mob drops, so a skinner's hour is the
  leather's gold over the time spent skinning, killing included. The same minute can count for two
  activities; each activity's rate is its own gold over its own time.
- **Time in town counts for nothing:** selling, mailing and banking make no pickups.
- **Zone:** each piece of time counts in the zone of the pickup that adds it, and on that pickup's
  local date.
- **The zone** is a game map number, so it reads the same in every language; a receiver names it with
  `C_Map.GetMapInfo(id).name`. It is **the zone as players mean it** *(Claude's call, from the builder
  check)*: the map from `C_Map.GetBestMapForUnit("player")`, walked up through `parentMapID` while it
  is smaller than a zone (`Enum.UIMapType.Micro`, such as a cave or a building interior), so a cave
  in Felwood counts as Felwood. **Inside a dungeon or raid,** every floor counts as one place: the
  instance's first floor map (or another single number per instance the builder finds reliable on all
  five clients, named the same way on every client). No map number (a client without `C_Map`, or a
  place the game won't name): zone 0, shown as "Unknown zone". New entries always carry a zone, 0
  included; an entry with no zone at all is from before this version.
  - **Found in game (Forever, 19 Dec):** inside the Deadmines the game gave no map at all, and in its
    entrance tunnel it gave the Eastern Kingdoms continent map. So *(Claude's call)*: **inside any
    instance** (`IsInInstance`), whatever map the game gives, the zone is **minus the instance's
    number** from `GetInstanceInfo()` (its 8th return; minus, so it never meets a map number), so a
    client that maps some floors and not others can't split a dungeon. This replaces the first-floor
    map above. The game's own name for it is kept in `db.instances[number]` while there, so the board
    names it after you leave. No call names an instance by number on every client, which is why the
    name is kept. An instance the game won't number (no `GetInstanceInfo`, or 0) falls back to the map.
    Outside an instance, where the map is a continent or bigger, the zone is the map at
    your spot on it (`C_Map.GetPlayerMapPosition` and `C_Map.GetMapInfoAtPosition`), walked up as
    above; where the spot finds nothing, the continent stays. Sharing (PR 2) must send an instance's
    name with its number, since the receiver may never have been inside.
- **AFK and idle:** a 5-minute gap is the most any piece can add, which matches Coffer's idle rule.
  The clock's state lives in memory for the login; after a `/reload` or relog the next pickup gets only
  its lead-in. *(Claude's call: no saved clock state.)*

**Why not "each pickup claims the minutes since the last":** a skin comes 3 seconds after the mob's
loot, so Skinning would get 3 seconds and leather would read thousands of gold an hour. That was
Claude's first proposal; the rule above replaced it, and Chris saw the change.

## Gold credited back

- **When loot sells** (to a vendor or on the auction house), each sale record that carries a board
  activity (no `est`), a zone and its picker credits its gold to **the picker's tally, on the pickup's
  date, in the pickup's zone, under the activity the item carries when it sells**.
  - The gold is the record's credit as Earned counts it (`profit` or `d`), so it is the sale net of
    the auction house cut, split across pickups exactly as Coffer already splits it.
  - **The picker** (`c` on the item) gets the credit, wherever the item travelled: mailed to an alt,
    through the warband bank, sold by another character. "Who herbs best" means who picked the herbs.
  - **The pickup's date** is the item's `day`, else its pickup session's `startDay`. A sale whose
    pickup date is no longer in the tally (older than the 30 days kept) is dropped.
  - **A fix in the Log** *(Claude's call, from the builder check)*: held items moved to another
    activity take their later credit with them (the credit follows the item's activity when it sells);
    a fix to a non-board activity takes them off the board. **Credit already on the board stays where
    it is,** and so does time already counted: a fix doesn't reach back into the farming tally, and
    `Log.Fix` is not changed. This is rare by design: fixes are mostly for guessed items, and guesses
    never reach the board. The board and Earned already measure different things (pickup date versus
    sale), so they were never meant to agree line for line.
- **Looted coin** credits at once: to the looter, today, in the current zone, under its activity.
- **Held items carry their zone.** Each new tally entry with a board activity and no `est` gains a short
  zone field (the builder names it, e.g. `z`), copied wherever the entry goes (bags, listed, transit,
  warband) and kept on the sale records made from it. `Tally.Add` merges two entries only when their
  zones match too. Entries without a board activity get no zone, to keep the saved file small.

## The farming tally (approach A)

- **Saved:** `db.farm[charKey][day][activity][zone] = { seconds, copper }` (field and key names are the
  builder's, kept short).
- **Kept for 30 days:** at each initial login, dates older than the 30 counted (today and the 29 before)
  are dropped. A character with no dates left is removed from `db.farm`.
- **Deleting a character** in settings also removes its `db.farm` entry.
- **The 30-day figure** for a character and activity: the sum of seconds and copper over the last 30
  dates, per zone and in total. **Gold per hour** is `floor(copper * 3600 / seconds)`, as the Per hour
  card works it out.

## The Board tab

```
Herbing v                                       last 30 days
 1. Bob                  lvl 58  Felwood      52g/h   4h 20m
 2. Swiss Miss           lvl 60  Felwood      48g/h   6h 10m   (you)
 3. alt of Bob           lvl 41  Arathi       31g/h   1h 05m   3 days ago
 4. Jennifer             lvl 34  Ashenvale    22g/h   0h 50m   (you)
 Sharing is off: nobody sees your rates. Click to share.
```

- **The tab:** the eighth, after Records. Its key is `board`; its label is "Board" *(Claude's call: the
  eight tabs share the bottom edge at the window's smallest width, where "Leaderboard" would be cut)*.
- **The activity picker** at the top chooses Herbing, Mining, Skinning, Fishing or Mob drops; the choice
  is remembered in `db.ui`.
- **One line per character with at least 30 minutes of that activity** in its 30 days, ranked by gold
  per hour, highest first; ties go to more time, then the name.
  - **The name**, in its class colour where the client has class colours: a named character's name
    without its realm (plus the other-realm mark), or "alt of <name>".
  - **Level** and **the best zone:** the zone with the highest rate among those with at least 30
    minutes; if none has 30 minutes on its own, the zone with the most time.
  - **Gold per hour** and **time** for the activity over all zones.
  - **"(you)"** on your own characters; **"N days ago"** on another player's lines when last heard
    before today.
- **Your own characters are always on it,** named, worked out from your own tally, whether or not you
  share. Your own echoed messages are dropped (except with the echo test switch, below).
  - Your characters under 30 minutes show greyed at the bottom with "under 30 min", so you can see
    why a character isn't ranked. *(Claude's call.)*
- **Hover a line:** every zone for that activity, with its rate and time, most time first; for another
  player, when they were last heard from.
- **Right-click another player's line → Hide** hides all of that player's lines (every character they
  share). Settings lists hidden players and can show them again.
- **The range buttons grey out,** as on Records (the tab is `allTime`): the board always covers the last
  30 days, and its first line says so. The character picker still changes the cards.
- **The sharing line** sits at the bottom of the list (or top; builder's choice): "Sharing is off:
  nobody sees your rates. Click to share." or "Sharing your rates with your guild and friends who use
  Coffer. Click to stop." Clicking toggles sharing. On a Trial or Veteran account it reads "Trial and
  Veteran accounts can't send addon messages, so this account can't share." and does nothing.
- **Empty:** "No one on the board yet. Farm herbs, ore, leather, fish or mobs for 30 minutes to get on
  it."

## Sharing

### What travels

For each of the player's characters with any farming in the 30 days:
- whether it is the named character (the one being played) or an alt;
- the named character's name (the sender's own name already travels with the message);
- class (the class file token, e.g. `MAGE`) and level;
- for each board activity and zone: the 30-day seconds and copper.

Plus a **player id**: a random token made once per `CofferDB` the first time sharing is turned on,
which ties a player's lines together. Nothing else: no gold held, items, auctions, alt names, realms of
alts, or anything from the accountant tabs.

Coffer starts saving each character's **class and level** at login and on level-up
(`db.chars[key]`), so alts can be described while you play another character.

### Who gets it

- **Your guild**, on the `GUILD` channel.
- **Online friends who use Coffer:** character friends by `WHISPER` (only those on your realm or
  connected realms are reachable); Battle.net friends on the same game version by Battle.net, on any
  realm.
- **A friend who is also in your guild** is sent to once, through the guild.
- **Never** party, raid, instance, channels, or anyone not in your guild or on your friends list.

### When it goes out (only with sharing on)

- **A hello** at login (a few seconds after entering the world) to the guild and to each online friend,
  and to a friend when they come online. Hellos to many friends are spread out, at most one a second.
- **Your update**, in answer to a hello from someone in your guild or on your friends list: by whisper
  to a guild member or character friend, or by Battle.net to a Battle.net friend. The answer waits a
  random few seconds, so a guild doesn't answer all at once.
- **Your update to everyone**, when your figures change (a pickup adds time, a sale credits gold), at
  most once every 5 minutes, to the guild and to the friends known to use Coffer this login.
- **"Stop" when you turn sharing off:** a short message to the guild and the friends known to use
  Coffer, telling them to drop your lines. Those offline then keep them until they age out.
- **On Retail,** sending waits while the encounter lockdown is on, then resumes.

### Receiving

- **From whom:** your guild channel, a whisper from a guild member or someone on your friends list, or
  a Battle.net friend on the same game version. Anything else is dropped.
- **Your own messages** are dropped, except with the echo test switch.
- **Saved:** other players' lines in `CofferDB` per player id, with when they were last heard, so they
  survive a logout. An update replaces all of that player's lines.
- **Ageing out:** a player not heard from for 30 days is dropped at initial login.
- **With sharing off,** Coffer still listens: guild members' updates sent to everyone still arrive and
  show. It sends nothing, so friends never learn you use Coffer and don't send to you. The tab's
  sharing line says so. *(Claude's call, from the anti-goal "nothing sent before opting in".)*

### Trust

Anyone can edit what their addon sends, and Coffer can't prove a number. The promise is "among
friends", not "cheat-proof". Coffer:
- drops a message that doesn't parse, has an unknown format version, or is incomplete;
- drops impossible values: negative or non-whole seconds, copper and levels (a zone number may be
  negative: minus an instance number), more seconds in an activity than 30 days hold, a level outside
  1-200, an unknown class token, more than 20 characters for one player, more than 30 zones for one
  activity *(limits are Claude's calls)*;
- drops anything from someone outside the guild and friends list;
- keeps one player per sending character (a new id from the same character replaces its old ones) and
  at most 1000 players, the longest unheard going first;
- lets the player hide anyone (right-click → Hide).

### The wire

Left to the builder, within these rules: one prefix of Coffer's own (16 characters at most); a format
version in every message; long updates split into numbered parts that are put back together only when
all arrive within a short time, else dropped; each part at most 255 characters (Battle.net could carry
more, but one format is simpler); a queue that sends at most one message a second per prefix and backs
off on a throttle result; and Coffer's own small sender rather than a messaging library *(Claude's
call: the messages are tiny, and no common library handles Battle.net friends and Retail's lockdown
together)*.

## Settings

- **Share my farming rates on the leaderboard** (off by default), with one line under it on what is
  sent and to whom. The same switch as the tab's sharing line. Disabled with the Trial/Veteran text on
  those accounts.
- **Who gets it:** three boxes under it, **With my guild**, **With my friends** and **With my Battle.net
  friends**, each on unless unticked *(Chris's addition)*. Unticking one tells those players to drop your
  lines and drops what is queued for them; ticking one says hello there. With sharing off, a box change
  sends nothing. The boxes work both ways for friends: with friends or Battle.net off, their lines stop
  reaching you after their next login, since they find you through what Coffer sends them.
- **Hidden players:** how many are hidden, and "Show them again".
- **The offline line:** Coffer hides the game's "No player named ... is currently playing." line when it
  follows Coffer's own whisper to that player within 5 seconds *(Chris's addition)*. It reads the game's
  own localized format (`ERR_CHAT_PLAYER_NOT_FOUND_S`), so it works in every language; one the player
  typed still shows.

## Testing alone

Chris has no one to test with, so these are part of the design:

- **`/coffer board check`:** sends one test message to your guild (when you are in one) and one whisper
  to yourself, then after 10 seconds prints, per path, whether it came back, with the client's name. It
  runs whether or not sharing is on (it is the player's own command; it sends only to the guild and to
  themselves). This is how "do your own guild messages come back?" gets answered on each client.
- **`/coffer board echo`:** a test switch (not saved) that keeps your own messages: with sharing on,
  your update comes back and shows as a second player, "<name> (echo)". The whole path runs in the
  real game: send, receive, put the parts back together, check, show. It also shows exactly what
  others would see of your alts ("alt of ...").
- **`/coffer board fake`:** fills the board with six made-up players, marked "(test)", until `/reload`
  (not saved), so a full board can be seen.
- **What only other players can confirm:** that guildmates and friends receive it, Battle.net friends
  on other realms, a big guild all sending at once, and whether it's fun. Chris's route, as for the
  other clients: it ships, and players report with `/coffer bug`. A second WoW account on his
  Battle.net could cover most of this with two clients side by side.

## Approaches

### Which gold counts toward an activity's hour

- **A. Gold from sales, credited back to when the loot was picked up (picked).** Real gold, no guesses;
  a period's rate climbs as its loot sells.
- B. Loot valued at its auction price when picked up. Instant, but a guess, needs a price addon, and
  players without one can't take part.
- C. Gold as Coffer counts it now, in the session it sold. Meaningless for gathering: a short AH visit
  would show a huge herbing rate.

### How an activity's time is counted

- **Coffer times each activity from this version on (picked).** Honest for mixed farming, and it gives
  "where"; the board starts empty.
- Only runs that are mostly one activity, with the run's whole active time. About a month of history
  on day one, but town trips and mixed runs spoil it, and no "where" for old runs.

### What the board ranks

- **Players per activity (picked).**
- Zones per activity: zones ranked by everyone's combined rate. More a farming guide than a contest.

### Whose rates go out

- **All your characters; the one you're on named, the others "alt of" it (picked, Chris's idea).**
- Just the character you're on.
- All characters, each under its own name.
- All combined into one line (muddies levels and zones).

### Where the clock and its gold are kept

- **A. A small farming tally by date (picked).** Per character, date, activity and zone; the board sums
  30 dates. Tiny, exactly what the board and sharing read, independent of how sessions fold. "Credited
  back to the run" becomes "credited back to the date and zone of pickup", with the same numbers.
- B. Inside each run (session). Keeps "the run" literally and would let History show per-activity
  rates one day, but nobody asked for that, runs over midnight must split, and archiving must handle
  the new figures.

## Delivery

Two stacked PRs *(Claude's call, for Chris to check)*:

1. **The clock and your own board** (`feat/leaderboard`): zones on pickups, the farming clock, gold
   credited back, the tally and its pruning, class and level saved, the Board tab with your own
   characters, settings' hidden-players part left for PR 2. Testable alone, and once merged Chris's
   clients start recording, so there is data by the time sharing lands.
2. **Sharing** (`feat/leaderboard-sharing`, based on PR 1's branch): the sender, receiving, hello and
   update rules, the sharing switch and line, Hide, and the three test commands.

Each has its own plan, CHANGELOG lines, README section and in-game checklist for all five clients.

## Testing

All tests pass on Lua 5.4 and 5.1. The pure parts live in data modules and are tested directly; the tab
gets smoke tests in `test_frame.lua`'s style.

**PR 1:**
- The clock: two pickups of one activity 2 minutes apart add 2 minutes; 6 minutes apart add only the
  lead-in; the lead-in is capped at 5 minutes and measured from the previous pickup of any activity (or
  login); mob loot and skinning interleaved both count; the time lands in the zone and on the date of
  the pickup that adds it; `est` pickups and non-board activities add nothing; coin from a mob counts.
- Credit back: a herb sold to a vendor credits its pickup date, zone and herbing; an AH sale split
  across two pickups credits each its share; an item mailed to an alt and sold there credits the
  picker; an item picked up before this version (no zone) credits nothing; a Log fix moves later
  credit and leaves credit already given; a pickup older than 30 days credits nothing.
- Zones: a cave (a Micro map) counts as its zone; two floors of one dungeon count as one place; no
  `C_Map` gives zone 0. The fake world gains a small `C_Map` (map numbers, types, parents, names).
- `Tally.Add` keeps entries with different zones apart; zones survive listing, unlisting, transit and
  the warband bank.
- Pruning at initial login only; deleting a character drops its tally; the 30-day sums and gold per hour.
- Every existing test still passes and no existing total moves. Assertions that compare whole tally
  entries for board activities gain the zone field (that is the new data, not a changed total).
- Tab: lines, ranking, ties, the 30-minute rule, best zone, "(you)", greyed under-30 lines, the picker,
  the empty text, and all eight tabs fitting at the smallest width on both tab templates.

**PR 2** (two fake worlds, or a fake world plus fake peers whose messages Coffer's own encoder makes):
- Nothing is sent with sharing off, in any path (the anti-goal), including at login and on change.
- Encode then decode gives back the same lines; long updates split and rejoin; a missing part drops
  the update; unknown versions and impossible values are dropped.
- Who is accepted: guild channel; whisper from a friend or guild member; Battle.net friend on the same
  game version; everyone else dropped. A friend in the guild is sent to once.
- "alt of" lines: switching characters replaces a player's lines; alt names never appear in any
  message.
- Hello and answer; the 5-minute update limit; "stop" removes lines; ageing out after 30 days; Hide.
- The queue: one a second, back-off on results 3, 8 and 9, a boolean return treated as sent, and the
  lockdown hold where `InChatMessagingLockdown` exists and its absence elsewhere.
- Trial and Veteran: sharing can't be turned on (`IsTrialAccount`, `IsVeteranTrialAccount`, each
  feature-detected).
- The three test commands, including `check`'s per-path report.

**Real-save check** (each PR): on read-only copies of all five clients' saves, loading and a login run
with no error, old tally entries (no zones) are untouched, and every existing total is identical.

**In the game** (Chris, alone, on each of the five clients, from each PR's checklist): PR 1: farm a
board activity for 30 minutes and see yourself ranked with the right zone; sell some of it and see the
rate rise; an alt shows as yours. PR 2: `/coffer board check` (and note whether guild came back),
`echo` showing a second you with "alt of" lines, `fake` for a full board, the sharing line and setting,
no Lua errors.

## Docs

- README: a **Board** bullet after Records in "The window" (what's ranked, the clock rule in a
  sentence, credit back, 30 days, 30 minutes); a **Sharing** part (what's sent, to whom, when; off by
  default; Hide; trust); the test commands in Commands; and **Privacy** rewritten: nothing is sent
  unless you turn sharing on, and then only what's listed.
- CHANGELOG under Unreleased, a line per PR.

## Calls Claude made, for Chris to check

- The clock rule (gap of 5 minutes, lead-in up to 5 minutes, overlapping activities both count) and no
  saved clock state across a `/reload`.
- Quests and Chests & containers off the board; looted coin counts under its loot window's activity.
- Credit follows the item's activity at sale (a Log fix moves held items' later credit, but never
  credit already on the board); the picker gets the credit.
- Zones as map numbers, as players mean a zone: a cave counts as the zone around it, a dungeon's floors
  as one place; "Unknown zone" when there's none.
- The tab label "Board"; the best zone rule; your under-30 characters shown greyed.
- With sharing off Coffer sends nothing (not even a hello), so friends' lines only reach you once you
  share; guild updates still arrive.
- Turning sharing off sends "stop" so others drop your lines.
- The trust limits (20 characters, 30 zones, level 1-200).
- Coffer's own sender, not a library; one format for whisper and Battle.net.
- Two stacked PRs: the clock and your own board first, sharing second.

### PR 2 calls (Claude's, 2026-12-19)

- **The client letter** (retail `r`, mists `m`, era `e`, tbc `t`, forever `f`, unknown `u`) is in every
  message, and a message with another client's letter is dropped: Battle.net reaches other game versions.
- **Activity totals plus trimmed zones, and the fit rule.** An activity always carries its full 30-day
  totals, so trimming zones never changes a rate. Zones go most seconds first, at most 30 per activity.
  While the payload is longer than 20 parts of 220 characters, the zone cap per activity steps down: 30,
  20, 10, 5, 3, 1, 0.
- **Instance names** go as `I` records for each negative zone in the payload whose name Coffer knows: at
  most 30, those with the most seconds, each cut to 64 bytes. A receiver cleans them (control bytes and
  `|` removed, cut to 64 bytes never inside a UTF-8 sequence) and keeps them with the player.
- **The first update to everyone** goes 60 seconds after the login hello. The hello waits 5 seconds and
  for the guild roster (30 seconds at most), even while the game doesn't yet say you're in a guild; the
  guild gets it if you are in one when it goes. After that, an update goes out when the figures change,
  at most every 300 seconds. An answer to someone's hello goes a random 2 to 8 seconds later.
- **Whispers from senders not yet on the roster** (the roster loads after login) are held, up to 50 of
  them for at most 60 seconds each, and checked again.
- **The sender caps names at 30** and sends an unknown class or level as blank, so the receiver's limits
  can never drop an honest update. Characters are capped at 20, named first, then by total seconds.
- **A lockdown that splits an update** (Retail's encounter lockdown holds sending) drops the rest of it
  and sends the whole again later, since a receiver waits only 60 seconds for the missing parts. That
  resend, and the one after a send throttled until it is dropped, goes once, only to the recipient it
  missed (the guild, or that friend); the others already have it.
- **Echo also whispers yourself,** since your own guild messages may not come back.
- **Hide works on echo and made-up lines too.** The made-up players have ids `test000001` to
  `test000006`, so one hidden stays hidden.
- **Chris's additions:** the three route boxes (each on unless unticked; turning one off tells those
  players to drop your lines and drops what is queued for them; turning one on says hello there; with
  sharing off a box change sends nothing), and hiding the game's "player not found" line after Coffer's
  own whisper, within 5 seconds (see "Settings").
- **Check's result words:** the line reads "Coffer board check (client name): guild message came back: yes,
  no, not in a guild, not sent yet or not sent (result N). Whisper to yourself came back: yes, no, not sent
  yet or not sent (result N)." It is said 10 seconds after the test goes out. The test goes ahead of anything
  else queued except the rest of an update already half sent (ahead of that, a test held by a lockdown
  would keep the update from timing out and being sent again whole); "not sent yet" means it is still
  waiting, for example held by Retail's encounter lockdown.
- **Limits and timings:**
  - Wire: prefix `CofferBoard`, format version `1`, messages at most 255 bytes, a player id of 10
    characters, parts of 220 characters, at most 20 parts, level 1-200, seconds at most 2592000 (30 days),
    numbers of at most 12 digits, at most 20 characters, 30 zones and 30 names, names of 64 bytes.
  - Receiving: parts must all arrive within 60 seconds, at most 300 updates are put back together at
    once, a player not heard from for 30 days is dropped, and at most 1000 players are kept.
  - Sending: one message a second, a throttled one waits 2 seconds, doubling to 30, and is tried at most 5
    times; the login hello after 5 seconds (30 for the roster), the first update after 60, then one every
    300 at most, an answer after 2 to 8, a check's result after 10; a "player not found" line is hidden
    within 5 seconds of Coffer's whisper, and the last 50 names whispered are remembered.

## Left to the builder

- Saved field names (kept short), the wire format, file layout (for example `Farm.lua` for the tally
  and clock, `Board.lua` for the board's figures, `Share.lua` for messages, `BoardTab.lua` for the tab),
  added to the TOC in load order.
- How the clock hooks the pickup and coin paths, and how credit hooks the sale path, as long as existing
  totals don't change.
- Exact text, colours, layout, where the sharing line sits, and the hidden-players UI.
- How the tab avoids recomputing on every refresh tick.
