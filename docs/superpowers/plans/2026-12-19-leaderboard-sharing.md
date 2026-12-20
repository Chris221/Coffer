# Leaderboard sharing (PR 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Players who turn sharing on send their characters' 30-day farming rates to their guild and online
friends who use Coffer, over Coffer's own addon messages, and see theirs on the Board tab; three slash
commands let one player test it all alone.

**Architecture:** `Share.lua` is pure: what an update holds, the wire format, the trust checks and the saved
lines of other players. It loads right after `Board.lua`. `Comm.lua` is the game glue: the prefix, the send
queue, who gets what, the receive events, hello / answer / update / stop, and the `/coffer board` commands.
It loads right after `Events.lua` and before `Hooks.lua`, so `E.Wire` registers its events. `Board.lua` gains
other players' entries; `BoardTab.lua`, `UI.lua` and `Options.lua` gain the sharing line, Hide, the setting
and hidden players. Tests drive two or more fake worlds joined by a fake message bus.

**Tech Stack:** Lua 5.1 WoW addon (five clients); tests on Lua 5.4 and Lua 5.1.

**Spec:** `docs/superpowers/specs/2026-12-19-leaderboard-design.md`: "Addon messages on the five clients",
"Sharing", "Settings", "Testing alone", "Testing" (PR 2) and "Docs". Task 8 writes this plan's calls into it.

## Global Constraints

- Lua 5.1 only: no `//`, `goto` or `table.unpack` (use `unpack or table.unpack`, as Events.lua does).
- Work in `C:\Users\Chris\Documents\GitHub\Coffer-sharing` on `feat/leaderboard-sharing` (this replaces the
  spec's Coffer-leaderboard path). Both suites pass after every task:
  `lua tests/run.lua` from the worktree root, and
  `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-sharing && lua5.1 tests/run.lua"`.
  670 tests pass today.
- Git: commit by path; single-line `-m` messages; never a heredoc in a `git commit` command; no AI or
  attribution lines; never merge or tag. The branch has no upstream: the first push is
  `git push -u origin feat/leaderboard-sharing`. Codex also edits Coffer: run `git status` first and commit
  only your own files.
- Never name the addons the idea came from, anywhere. Copy no other addon's code.
- **With sharing off, Coffer sends no addon message.** The two exceptions are the player's own
  `/coffer board check`, and the "stop" that goes out as sharing is turned off. The only routes are
  `GUILD` and `WHISPER` addon messages and Battle.net game data; never party, raid, instance or channels.
- Never send gold held, bags, bank, auctions, an alt's name or an alt's realm.
- Every game API is looked up before use and called through `ns.Events.ask` on `ns.Events.api`. Event
  arguments are read through `ns.Events.plain`. No `pcall` around Coffer's own code.
- **The receive path never raises an error, whatever the input.** Event dispatch is unprotected, so an
  error there would reach every Coffer user in a guild.
- Everything saved stays in `CofferDB`. `ns.InitDB` creates `peers` and `hidden`. No schema version bump.
- No existing total moves: Earned, Spent, History, Log, AH Sales, Wealth, Records and your own board.
  Every existing test still passes.
- User-visible changes go under `### Unreleased` in CHANGELOG.md. No version bump and no release prep.
  `PROBE_CAP` stays as it is.
- Load order, in `Coffer/Coffer.toc` and in `tests/fake_wow.lua`'s `FILES`: `Share.lua` right after
  `Board.lua`; `Comm.lua` right after `Events.lua`.
- Snyk doesn't support Lua, so no scan applies. Say so in reports.

### Exact values

| Name | Value |
|---|---|
| `Comm.PREFIX` | `"CofferBoard"` |
| `Share.VERSION` | `"1"` |
| `Share.MAX_CHARS`, `Share.MAX_ZONES`, `Share.MAX_NAMES` | 20, 30, 30 |
| `Share.MAX_LEVEL`, `Share.MAX_SEC`, `Share.MAX_DIGITS` | 200, 2592000 (30 days), 12 |
| `Share.MAX_PARTS`, `Share.CHUNK`, `Share.NAME_MAX`, `Share.ID_LEN` | 20, 220, 64, 10 |
| `Share.JOIN_TIMEOUT`, `Share.MAX_PARTIALS`, `Share.AGE` | 60 s, 300, 30 × 86400 s |
| `Share.CLASSES` | WARRIOR PALADIN HUNTER ROGUE PRIEST DEATHKNIGHT SHAMAN MAGE WARLOCK MONK DRUID DEMONHUNTER EVOKER |
| `Share.CODES` | herbing `h`, mining `m`, skinning `s`, fishing `f`, mob `b` |
| `Share.CLIENT_CODES` (keys from `Report.Client`) | retail `r`, mists `m`, era `e`, tbc `t`, forever `f`, unknown `u` |
| Comm timing | `SEND_GAP` 1 s; back-off 2 s doubling to 30 s; `MAX_TRIES` 5; `HELLO_DELAY` 5 s; answer after `math.random(2, 8)` s; `FIRST_UPDATE` 60 s; `UPDATE_GAP` 300 s; `CHECK_WAIT` 10 s; `ROSTER_WAIT` 30 s; `MAX_UNKNOWN` 50 whispers held for at most 60 s |

### The wire (Task 1 builds it; every later task uses it)

```
1H<c><id>                          hello: I'm here, send me your update
1U<c><id>,<mid>,<i>,<n>:<chunk>    part i of n of update <mid>
1S<c><id>                          stop: drop my lines
1C<c><nonce>                       check: only the player who sent it keeps it
```

- `1` is the format version. `<c>` is the sender's client letter. A message whose letter isn't the
  receiver's own is dropped: Battle.net reaches other game versions.
- Field limits:
  - `<id>` is the player id, exactly `ID_LEN` characters from `[A-Za-z0-9]`.
  - `<mid>` has 1-4 digits.
  - `<i>` and `<n>` have 1-2 digits each, with 1 ≤ i ≤ n ≤ `MAX_PARTS`.
  - `<nonce>` has 1-9 digits.
  - A message longer than 255 bytes is dropped.

The update payload (the chunks joined in order):

```
payload := "" | record { ";" record }
record  := char | name
char    := role class "," level { "/" act }
role    := "N" (the character being played) | "A" (an alt)
class   := "" | a token in CLASSES                 -- "" when the client never gave one
level   := "" | digits in 1..200
act     := code sec ":" cu { "," zone ":" sec ":" cu }   -- the activity's 30-day totals, then its zones
zone    := ["-"] 1-7 digits                        -- a map number, 0, or minus an instance number
name    := "I" digits "=" escaped                  -- the name of the instance with that number
```

- **Order and trimming.**
  - Characters come named first, then by total seconds over all activities (most first), then by key.
    At most `MAX_CHARS` go.
  - Each activity's zones come most seconds first; at most `MAX_ZONES` go.
  - An activity always carries its full 30-day totals, so trimming zones never changes a rate.
- **Fit.** While the payload is longer than `MAX_PARTS × CHUNK`, the zone cap per activity steps down:
  30, 20, 10, 5, 3, 1, 0.
- **Names.**
  - An `I` record goes out for each negative zone in the payload whose name is in `db.instances`: at
    most `MAX_NAMES`, those whose zones have the most seconds in the payload, each cut to `NAME_MAX`
    bytes before escaping.
  - In `escaped`, every byte outside 0x20-0x7E, and each of `% ; , : / = |`, is written as `%` plus two
    uppercase hex digits.
  - A decoded name has bytes below 0x20 and every `|` removed, is cut to `NAME_MAX` bytes (never inside a
    UTF-8 sequence), and is dropped if nothing is left.
- **The whole update is dropped when:**
  - a field breaks the grammar;
  - a number has more than `MAX_DIGITS` digits;
  - any seconds figure is more than `MAX_SEC`, or a zone has more seconds than its activity;
  - a level is outside 1-200, or a class isn't in `CLASSES`;
  - there are more than `MAX_CHARS` characters, or more than one `N`;
  - an activity has more than `MAX_ZONES` zones;
  - an activity appears twice in one character, or a zone twice in one activity;
  - there are more than `MAX_NAMES` names.
- **What the sender never sends.** The receiver's limits can't drop an honest update: a class token not
  in `CLASSES` goes as `""`, a level outside 1-200 as `""`, and characters, zones and names are capped as
  above.
- **Reading numbers.** A number is read only after it matches `^%d+$` (zones `^%-?%d+$`). `tonumber`
  alone accepts hex, exponents and spaces.

### Saved and in memory

- **Saved:**
  - `db.settings.share` is true while sharing is on. `db.settings.shareGuild`, `shareFriends` and
    `shareBnet` say who gets it (Task 5); each is on unless it is `false`.
  - `db.shareID` is the player id, made the first time sharing is turned on: `ID_LEN` random `[A-Za-z0-9]`.
  - `db.peers[id] = { name, heard, chars, names }`:
    - `name` is the display name of the character that sent it;
    - `heard` is the epoch of its last update;
    - `chars` is a list of `{ named, class, level, acts }`, with `acts` in `Farm.Summary`'s shape
      (`acts[o] = { sec, cu, zones = { [z] = { sec, cu } } }`);
    - `names` is `{ [instanceID] = name }`.
  - `db.hidden[id] = name`.
- **In memory only** (`Comm.state`): the queue, friends known to use Coffer this login, partial updates,
  the echo player, the made-up players and a pending check.
- **A recipient** is one of: `{ kind = "guild" }`, `{ kind = "whisper", name = "Name-Realm" }`,
  `{ kind = "bn", id = gameAccountID }`.

## Review Focus

1. **Garbage, cut-off or hostile text on Coffer's prefix** (a newer format, part 0 or 99, `1e999`, `0x1F`,
   a 300-byte line): no Lua error, and nothing saved. Tested in Task 1 (fuzz) and Task 4 (through the event).
2. **A big guild sending at once,** with several players' parts interleaved: each update is put back
   together on its own, and one missing part drops only its own update. Task 4.
3. **Turning sharing off while update parts are still queued:** only the stops go out after that, and
   they wait out a lockdown. Task 3.
4. **Forever's names:** the realm functions give `""` and senders read `Name-CAMWOWUS1Realm2PvP`. A
   friend's whisper still matches the friend `Name`, and no other-realm mark shows while your own realm is
   unknown. Task 4.
5. **A Battle.net friend on another game version, or in another game:** never sent to (Task 3), and
   dropped when they send (Task 4).

Also pinned, from the plan review: the guild roster loads after login, so guildmates' whispered answers
can arrive before Coffer can tell they're guildmates (Task 4 holds the hello for the roster and keeps
early whispers to check again). A lockdown that holds an update's parts for longer than `JOIN_TIMEOUT`
would leave receivers with half an update, so the rest of it is dropped and sent again later (Task 3).

---

### Task 1: Share.lua: what an update holds, and the wire

**Files:**
- Create: `Coffer/Share.lua`, `tests/test_share.lua`
- Modify: `Coffer/Coffer.toc`, `tests/fake_wow.lua` (`FILES`), `tests/run.lua` (`"test_share"` after
  `"test_board"`)

**Interfaces:**
- Consumes:
  - `Farm.Summary(db, char, now)`, `Farm.ORDER`, `Farm.BOARD`;
  - `db.chars[key].class / .level`, `db.instances`.
- Produces:
  - `Share.Payload(db, now, currentKey) -> p`, where
    `p = { chars = { { named, class, level, acts } }, names = { [id] = name } }`. It covers each key in
    `db.farm` with any seconds or copper in the window. Class and level come from `db.chars`. The names
    are only those of negative zones in `acts`.
  - `Share.Encode(p) -> string`: the grammar above, with its order, trimming and fit.
  - `Share.Decode(s) -> p | nil`: validated; the same shape as `Share.Payload` gives.
  - `Share.Parts(payload, client, id, mid) -> { string }`: the type-U messages.
  - `Share.Message(kind, client, value) -> string`, with kind `"hello"`, `"stop"` or `"check"`, and
    `value` the id, or the nonce for a check.
  - `Share.Parse(text) -> m | nil`, where `m = { kind, client, id, mid, i, n, chunk, nonce }` and kind is
    `"hello" | "part" | "stop" | "check"`.
  - `Share.Join(buffers, from, m, now) -> payload | nil`. It keeps part `m` under `from .. ":" .. m.id ..
    ":" .. m.mid`, returns the joined string once all `n` parts are in (removing that buffer), and drops
    the buffer whose last part came longest ago when there are more than `MAX_PARTIALS`. A 1-part
    update returns at once and never makes or drops a buffer.
  - `Share.Expire(buffers, now)`: drops each buffer that has had no new part for `JOIN_TIMEOUT`.
  - `Share.NewID(random) -> string`: `random(1, 62)` picks each character.

- [ ] **Step 1: Write the failing tests** in `tests/test_share.lua`. The data is built with Coffer's own
  writers: fake-world loot and kills, and `Farm.Clock` / `Farm.Credit` for many characters or zones.
  Another player's update is made only by `Share.Encode`.
  - `share: an update round-trips`. Mainy herbs in two zones and kills in the Deadmines (`w.instance`),
    and the alt Alty (`new_world({ name = "Alty", db = w:db() })`) mines.
    `eq(Share.Decode(Share.Encode(p)), p)`. Mainy is the only `named`. `p.names[36] == "The Deadmines"`.
  - `share: an update without the character being played`. When the character you're on hasn't farmed,
    the update has no `N` record, and it decodes with every character `named = false`.
  - `share: the sender stays inside the receiver's limits`. 35 dungeons, each with a name over 64 bytes,
    give an update that decodes, with 30 names of at most 64 bytes (the 30 with the most seconds). A
    saved class `"MADEUP"` goes as `""`, and the update decodes.
  - `share: an update holds no names, realms or gold`. The encoded text contains neither `"Alty"`,
    `"Mainy"` nor `"Realm"`. Decoded characters carry only `named, class, level, acts`.
  - `share: characters and zones are trimmed to the limits`. 25 characters and 40 herbing zones give
    20 characters, the named one first, 30 zones, and herbing totals equal to the untrimmed totals.
  - `share: a long update fits in MAX_PARTS`. With 20 characters × 5 activities × 30 zones,
    `#Share.Parts(...) <= 20`, every part is ≤ 255 bytes, and every activity's totals survive.
  - `share: instance names are escaped and cleaned`.
    - `"Hellfire Citadel: Ramparts;|cffff0000x"` decodes to `"Hellfire Citadel: Ramparts;cffff0000x"`.
    - 40 Cyrillic letters (80 bytes) decode to at most 64 bytes, with no broken character at the end.
  - `share: messages parse`. H, S, C and U messages round-trip through `Message` / `Parts` and `Parse`.
  - `share: parts join in any order, never with one missing, and expire`.
    - Parts 2, 1, 3 join.
    - With part 2 missing, nothing joins, and `Expire` at `JOIN_TIMEOUT` drops the buffer.
    - Two senders' interleaved parts join separately.
    - A 301st buffer drops the one whose last part came longest ago.
    - A 1-part update joins at once and leaves the buffers as they were.
  - `share: bad updates are dropped`. `Decode` returns nil for each of these, and for the other rules
    above:
    - `"X"`;
    - zone seconds above the total;
    - level 201;
    - class `KNIGHT`;
    - `-1`, `1.5`, `0x1F`, `1e999` and `2592001` as seconds;
    - a 13-digit copper figure;
    - 21 characters, or two `N`;
    - 31 zones, an activity twice, or a zone twice;
    - 31 names;
    - an unknown activity code.

    `Parse` returns nil for:
    - version `2`, or an unknown type;
    - a 9-character id, or an id containing `-`;
    - part 0, `i > n`, or `n = 21`;
    - a 256-byte text.
  - `share: no input raises an error`. Seed with `math.randomseed(1)`. Make 2000 random strings (0-300
    bytes, any byte value), plus valid messages with random bytes changed, cut short or repeated. Run
    each through `Parse`, `Join` and `Decode` inside `pcall` (in the test only): none errors, and `Decode`
    gives nil or a table.
- [ ] **Step 2: Run the suite; the new tests fail** (`Share` is nil).
- [ ] **Step 3: Implement `Coffer/Share.lua`** with the exact values and the wire above, and add it to the
  toc and to `FILES`.
- [ ] **Step 4: Both suites pass.**
- [ ] **Step 5: Commit** `git commit -m "Add the leaderboard's update format and its checks" -- Coffer/Share.lua Coffer/Coffer.toc tests/test_share.lua tests/fake_wow.lua tests/run.lua`.
  Push with `-u` the first time.

### Task 2: Other players' lines, saved

**Files:**
- Modify: `Coffer/Share.lua`, `Coffer/Core.lua` (InitDB), `Coffer/Board.lua`, `Coffer/Events.lua` (the
  initial-login prune block)
- Test: `tests/test_share.lua`, `tests/test_board.lua`, `tests/test_load.lua`

**Interfaces:**
- Consumes: `Share.Decode`'s `p`.
- Produces:
  - `Share.Apply(db, id, name, p, now)`: `db.peers[id] = { name, heard = now, chars = p.chars, names = p.names }`,
    replacing everything that player had.
  - `Share.Stop(db, id)`.
  - `Share.PrunePeers(db, now)`: drops peers whose `heard < now - AGE`. It runs in Events' `isInitialLogin`
    block only.
  - `Share.Hide(db, id, name)`, `Share.ShowHidden(db)` and `Share.HiddenCount(db) -> number`.
  - `Board.Peers(db, extra) -> entries`. It makes one entry per character of each saved peer whose id is
    not in `db.hidden`, then the same for each player in `extra` (a list of
    `{ id, name, heard, chars, names, mark }`, with mark `"echo"` or `"test"`).
    - Each entry is
      `{ key = id .. "#" .. i, name, class, level, you = false, peer = id, heard, names, mark, acts }`.
    - `name` is the player's name for the `named` character and `"alt of " .. name` for the others.
    - For mark `"echo"`, the player's name first gains `" (echo)"`.
  - `Board.Rows` is unchanged; it ranks these entries alongside `Board.Own`'s.

- [ ] **Step 1: Write the failing tests.**
  - `share: an update replaces all of a player's lines` (switching characters). Bob's update has 3
    characters; the next update from the same id comes from Bobalt with 2. `peers[id]` now has 2
    characters, and its name is Bobalt.
  - `share: stop removes a player's lines`.
  - `share: players not heard from for 30 days go at initial login only`. One peer was heard 30 days and
    1 second ago, another 29 days ago. A reload (`w:fire("PLAYER_ENTERING_WORLD", false, true)`) keeps
    both; an initial login drops the old one.
  - `share: Hide hides every line of a player, and Show them again brings them back`. Covers
    `Board.Peers` and `HiddenCount`.
  - `board: other players rank with your characters`. Bob's two lines ("Bob", "alt of Bob") rank with
    yours by rate. A peer character under 30 minutes isn't listed.
  - `load: an old save gains peers and hidden` (in test_load's style).
- [ ] **Step 2: Run; the new tests fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Both suites pass.**
- [ ] **Step 5: Commit** `"Save other players' leaderboard lines"` by path.

### Task 3: Comm.lua: the sender

**Files:**
- Create: `Coffer/Comm.lua`, `tests/fake_social.lua`, `tests/test_comm.lua`
- Modify:
  - `Coffer/Coffer.toc`;
  - `tests/fake_wow.lua` (`FILES`);
  - `tests/run.lua` (`"test_comm"` after `"test_events"`);
  - `Coffer/Events.lua`: `ADDON_LOADED` calls `ns.Comm.Loaded()`; `PLAYER_ENTERING_WORLD` calls
    `ns.Comm.Entered(isInitialLogin, isReloadingUi)` once `state.charKey` is set; `tick` calls
    `ns.Comm.Tick()`. Each call is guarded by `if ns.Comm then`.

**The fake bus** (`tests/fake_social.lua`):
- `social_bus() -> bus`.
- `bus:join(w, opts)` adds the social game API to `w.api`. The opts are:
  - `guild` (a guild name, or nil);
  - `friends` (a list of `"Name-Realm"`);
  - `bnet` (a list of `{ id, name, realm, client = "WoW", project }`);
  - `project`, `interface`, `id` (this world's own Battle.net game account id);
  - `result`: a value or `function(chatType, target)` that `SendAddonMessage` returns;
  - `lockdown`: nil means the client has no `InChatMessagingLockdown`;
  - `trial`, `veteran` (nil means that function is missing);
  - `bnLegacy`: `BNSendGameData` instead of `C_BattleNet.SendGameData`;
  - `rosterDelay`: seconds after `C_GuildInfo.GuildRoster()` before the roster lists anyone and
    `GUILD_ROSTER_UPDATE` fires (default 0: at once).
- The functions it adds:
  - `C_ChatInfo.RegisterAddonMessagePrefix`, `SendAddonMessage` and `InChatMessagingLockdown`;
  - `IsInGuild`, `GetNumGuildMembers`, `GetGuildRosterInfo` and `C_GuildInfo.GuildRoster`;
  - `C_FriendList.GetNumFriends` and `GetFriendInfoByIndex` (`{ name, connected }`);
  - `BNGetNumFriends`;
  - `C_BattleNet.GetFriendNumGameAccounts`, `GetFriendGameAccountInfo`, `GetGameAccountInfoByID` and
    `SendGameData`;
  - `IsTrialAccount`, `IsVeteranTrialAccount`, `WOW_PROJECT_ID`, `BNET_CLIENT_WOW = "WoW"`,
    `GetBuildInfo` and `GetNormalizedRealmName`.
- A friend is `connected` while a world of that name is joined and `bus.online[name] ~= false`.
- Every send is recorded in `w.sent` (`{ via = "addon" | "bn", prefix, text, chatType, target }`) and
  delivered at once, through the receiver's own `w:fire`:
  - `GUILD` reaches every other world in the same guild, and the sender too when `bus.guildEcho` is true;
  - `WHISPER` reaches the world whose `"Name-Realm"` or bare name matches, the sender included;
  - Battle.net reaches the world with that game account id, as `BN_CHAT_MSG_ADDON` with
    `senderID` = the sender's id.
- `bus:wait(dt)` runs `w:wait(dt)` on every joined world.

**Interfaces:**
- Consumes: `Share.Message`, `Share.Parts`, `Share.Encode`, `Share.Payload`, `Share.NewID`,
  `Report.Client`, `ns.Events.ask / plain / now / db / state`.
- Produces:
  - `Comm.PREFIX` and `Comm.state`.
  - `Comm.Loaded()` registers the prefix wherever the function exists, whatever the setting.
  - `Comm.CanShare() -> bool`: false when `IsTrialAccount()` or `IsVeteranTrialAccount()` answers true
    (each looked up).
  - `Comm.Sharing() -> bool`: `db.settings.share == true and Comm.CanShare()`.
  - `Comm.SetSharing(on) -> bool`.
    - Turning on returns false (and changes nothing) when it can't share. Otherwise it makes `db.shareID`
      if missing, sets the setting, calls `Comm.Hello()` and refreshes the window and the settings page.
    - Turning off empties the queue (keeping check entries), clears the setting, and queues `stop` to the
      guild and the known friends.
  - `Comm.Recipients() -> { recipient }`:
    - the guild when `IsInGuild()`;
    - each connected character friend not in the guild roster;
    - each online Battle.net game account whose `clientProgram == BNET_CLIENT_WOW` (else `"WoW"`) and,
      where both exist, whose `wowProjectID == WOW_PROJECT_ID`, as long as its character is neither in
      the guild nor a character friend.

    Names are compared with `Comm.SameName`.
  - `Comm.SameName(a, b, home) -> bool`.
    - Split each name at its first `-`. The base names must be equal.
    - Realms compare lowercased with spaces removed.
    - When one side has no realm, they match if the other's realm is `home`, or `home` is unknown
      (nil or `""`).
    - `home` is a non-empty `GetNormalizedRealmName()`, never `E.RealmName()`, which falls back to the
      GUID's server number.
  - `Comm.Hello()`: a hello to every recipient, one queued message each.
  - `Comm.SendUpdate(to)`: the current update's parts to one recipient.
  - `Comm.Broadcast()`: the update to the guild and to each known friend (`Comm.state.known`).
  - `Comm.Send(to, text, opts)`, with opts `test` and `stop`. It queues only when `Comm.Sharing()` or
    one of those opts is set. The pump sends one message per `SEND_GAP` (through `C_Timer.After`).
    Before each send:
    - while `C_ChatInfo.InChatMessagingLockdown` exists and answers true, it waits (no try counted);
    - it checks the sharing gate again.

    Routes: `GUILD` and `WHISPER` go through `C_ChatInfo.SendAddonMessage(PREFIX, text, chatType, target)`;
    Battle.net through `C_BattleNet.SendGameData(id, PREFIX, text)`, else `BNSendGameData(id, PREFIX, text)`.
    Result codes:
    - a number is a code: 0 is sent;
    - 3, 8 and 9 retry after a back-off (2 s, doubling to 30 s, back to 2 s after a send), and the
      message is dropped after `MAX_TRIES`;
    - 11 waits as a lockdown;
    - any other number is dropped;
    - a non-number counts as sent.

    The parts of one update share a group. When a lockdown (or result 11) has held a part for more than
    `JOIN_TIMEOUT`, the rest of that group is dropped and `Comm.state.lastPayload` is cleared, so the next
    `Comm.Tick` sends the update again.
  - **Probe lines.** Through `ns.Events.probe(text)`, which writes only while the probe is on:
    - each send: `board send <route> <type> result <code or "-">`;
    - each message received: `board got <route> <type> from <sender>`;
    - each one dropped: `board drop <route> <reason>`, where `<reason>` is a short word such as
      `prefix`, `parse`, `client`, `own`, `stranger`, `limits` or `off`.

    Real games are checked by reading these lines from a read-only copy of the save afterwards.

- [ ] **Step 1: Write the failing tests** in `tests/test_comm.lua`, with two or three worlds on the bus.
  - `comm: nothing is sent with sharing off`.
    - Setup: A and B share a guild, A has a character friend and a Battle.net friend, and A's sharing
      is off.
    - Run: an initial login, a loading screen, a reload, a farmed kill and its sale, 10 minutes of
      `bus:wait` with `ns.Events.Tick()` every 30 s, `FRIENDLIST_UPDATE` after a friend comes online, and
      direct calls to `Comm.Hello()` and `Comm.Broadcast()`.
    - Expect: `#A.sent == 0`. (Task 4 adds "a hello received" to this test.)
  - `comm: the prefix is registered at load whatever the setting`.
  - `comm: Trial and Veteran accounts can't turn sharing on`. With trial true, `SetSharing(true)` is false
    and nothing is set or sent; the same with veteran. A client with neither function can share.
  - `comm: the player id is made once`. It is 10 characters from `[A-Za-z0-9]`, and turning sharing off
    and on again keeps it.
  - `comm: one message a second`. Five queued messages go out over 4 s, one per second.
  - `comm: throttled sends back off and retry`. Results 3, 8 and 9 each retry after 2 s, then 4 s;
    a message that keeps failing is dropped after five tries; the next one still goes out.
  - `comm: a boolean or no return counts as sent`.
  - `comm: sending waits out the lockdown`. While lockdown is true, nothing goes out for 10 s; the
    message goes once it lifts. Result 11 waits the same way. Without the function, it goes at once.
  - `comm: who gets a hello`.
    - The guild gets one message.
    - An online friend outside the guild gets a whisper; a friend who's also in the guild gets none,
      and neither does an offline friend.
    - A same-version Battle.net friend gets Battle.net game data; one on another project, one in another
      game, and one whose character is in the guild get nothing.
    - Every `chatType` is `GUILD` or `WHISPER`. `bnLegacy` uses `BNSendGameData`.
  - `comm: a long lockdown drops the rest of an update and sends it again`. A 3-part update has part 1
    sent; a lockdown then lasts 90 s. Parts 2 and 3 are dropped, and the next tick after the lockdown
    sends all 3 parts again.
  - `comm: the probe logs sends and drops`. With the probe on, a send writes `board send guild H`, and a
    whisper from a stranger writes `board drop whisper stranger`. With it off, nothing is written.
  - `comm: turning sharing off sends only stops` (Review Focus 3).
    - Setup: sharing is on, and `Comm.Broadcast()` queues a 3-part update.
    - `SetSharing(false)` before the queue drains: after `bus:wait(60)`, every message sent after the
      switch is a `1S`, to the guild and the known friends.
    - With lockdown on at the switch, the stops wait until it lifts.
- [ ] **Step 2: Run; the new tests fail.**
- [ ] **Step 3: Implement `Coffer/Comm.lua`, `tests/fake_social.lua` and the Events calls,** and add
  `Comm.lua` to the toc and `FILES`.
- [ ] **Step 4: Both suites pass**, with every existing test unchanged.
- [ ] **Step 5: Commit** `"Add the leaderboard's sender"` by path.

### Task 4: Receiving, and the conversation

**Files:** Modify `Coffer/Comm.lua` and `tests/fake_social.lua` as needed. Test: `tests/test_comm.lua`.

**Interfaces:**
- Consumes: Task 3's sender; `Share.Parse / Join / Expire / Decode / Apply / Stop`.
- Produces:
  - **Handlers.** `ns.Events.handlers` gets, at load: `CHAT_MSG_ADDON(prefix, text, channel, sender)`,
    `BN_CHAT_MSG_ADDON(prefix, text, channel, senderID)`, and `FRIENDLIST_UPDATE`,
    `BN_FRIEND_INFO_CHANGED` and `BN_FRIEND_ACCOUNT_ONLINE`, which call `Comm.FriendsChanged()`.
  - **What's accepted.**
    - The prefix is `PREFIX`; `Share.Parse` works; the client letter is your own.
    - Your own id (`db.shareID`) is dropped. The one exception is echo (Task 7), which reads
      `Comm.state.echo`.
    - A check is handled only by Task 7.
    - `GUILD`: accepted.
    - `WHISPER`: only from a guild member (roster) or a character friend.
    - Battle.net: only when `GetGameAccountInfoByID(senderID)` shows `"WoW"` on your game version (where
      both exist); its `characterName` and `realmName` name the player.
    - Anything else is dropped.
  - **`Comm.DisplayName(full, home) -> string`.** The base name, plus `FOREIGN_SERVER_LABEL` (else
    `" (*)"`) when a realm is given, `home` is known and they differ (realms compared as in
    `Comm.SameName`, with the same `home`).
  - **A hello** adds the sender to `Comm.state.known` (whisper or Battle.net). With sharing on, it
    schedules `Comm.SendUpdate` to the sender after `math.random(2, 8)` s, with one pending answer per
    target. A guild or whisper hello is answered by whisper to the sender; a Battle.net one by Battle.net.
  - **A part** goes to `Share.Join(Comm.state.partials, from, m, now)`, where `from` is the channel plus
    the sender. A whole payload then goes through `Share.Decode` and
    `Share.Apply(db, m.id, Comm.DisplayName(...), p, epoch)`; the sender is added to known, and
    `ns.UI.Refresh()` runs when it exists.
  - **A stop** goes to `Share.Stop`, then the refresh.
  - **`Comm.Entered(initial, reload)`.**
    - It asks for the guild roster (`C_GuildInfo.GuildRoster`, else `GuildRoster`).
    - On an initial login or a reload, with sharing on: the hello waits at least `HELLO_DELAY` and, in a
      guild, for the first `GUILD_ROSTER_UPDATE` after the request (or `ROSTER_WAIT` at most). Then come
      `Comm.Hello()`, a snapshot of the online friends, and `state.nextUpdate = now + FIRST_UPDATE`.
    - After a loading screen: nothing.
  - **Whispers from someone not yet known.** A whisper whose sender is neither on the roster nor a
    friend yet is kept (at most `MAX_UNKNOWN`, each for at most 60 s), and checked again at each
    `GUILD_ROSTER_UPDATE` and `FRIENDLIST_UPDATE`. One that's still unknown after 60 s is dropped.
  - **`Comm.SetSharing(true)`** now also sets the snapshot and `nextUpdate = now + FIRST_UPDATE`.
  - **`Comm.FriendsChanged()`:** with sharing on, once the login hello has gone, a hello to each friend
    who wasn't online in the last snapshot.
  - **`Comm.Tick()`:**
    - `Share.Expire`;
    - with sharing on and `now >= nextUpdate`: encode the current payload, and if it differs from
      `lastPayload`, `Comm.Broadcast()`;
    - then set `lastPayload` and `nextUpdate = now + UPDATE_GAP`.
  - **`mid`:** a counter per login, starting at `math.random(1, 9999)` and going back to 1 after 9999.

- [ ] **Step 1: Write the failing tests** (two or three worlds on the bus).
  - `comm: a hello gets an answer, and it shows`. A and B share a guild, both with sharing on. A logs in,
    and its hello reaches the guild after 5 s. B answers by whisper within 2-8 s. `A.db.peers[B's id]`
    has B's characters under B's name, and B's alt shows as `"alt of Bob"` in `Board.Peers`.
  - `comm: each hello is answered on its own route`. Guild → whisper; whisper → whisper; Battle.net →
    Battle.net.
  - `comm: hellos go out at login and reload, not after a loading screen`.
  - `comm: answers that come before the guild roster still count`. With `rosterDelay = 12`, A's hello
    waits for the roster. Then, with the roster held back again, B's whispered answer arrives before it:
    A keeps the whisper, and B's lines are saved once `GUILD_ROSTER_UPDATE` fires. A whisper from a
    stranger is still dropped after 60 s.
  - `comm: a friend coming online gets a hello`.
  - `comm: your update goes out a minute after login, then at most every 5 minutes when it changes`.
    Over 20 minutes of ticks with farming in between: the first update comes at 60 s or later; none
    comes sooner than 300 s after the last; none while the figures stay the same.
  - `comm: stop removes your lines on other clients`.
  - `comm: who is listened to`.
    - Accepted: the guild channel; a whisper from a friend; a whisper from a guild member; Battle.net
      from a same-version friend.
    - Dropped: a whisper from a stranger; Battle.net from another project; `PARTY`, `RAID`,
      `INSTANCE_CHAT` and `CHANNEL`; another client's letter.
    - Ignored: another prefix.
  - `comm: your own messages are dropped`. With `bus.guildEcho = true`, A's own update never reaches
    A's `db.peers`.
  - `comm: with sharing off you still get guild updates and send nothing`. This adds "a hello received"
    to Task 3's test.
  - `comm: interleaved updates from several players join separately` (Review Focus 2). B's and C's
    parts are interleaved, and one of C's is dropped: B's lines are saved and C's aren't, and C's buffer
    is gone after 60 s.
  - `comm: Forever names match` (Review Focus 4).
    - With both realm functions giving `""`, friend `Bob` whispering as `Bob-CAMWOWUS1Realm2PvP` is
      accepted and shown as `Bob`, with no mark.
    - With your own realm known as `Realm`, a guild update from `Bob-Other` shows as `Bob (*)`, or
      with `FOREIGN_SERVER_LABEL` when it's set.
  - `comm: hostile text through the event raises no error` (Review Focus 1). Task 1's fuzz strings are
    fired as `CHAT_MSG_ADDON` on `GUILD` with the prefix: no error, and `db.peers` is unchanged.
  - `comm: alt names never travel`. No text in `A.sent`, over a whole conversation, contains an alt's
    name.
- [ ] **Step 2: Run; the new tests fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Both suites pass.**
- [ ] **Step 5: Commit** `"Share leaderboard lines with your guild and friends"` by path.

### Task 5: Who to share with, and the offline line

Added on 2026-12-19 at Chris's request, after the plan was approved: three choices for who gets your
rates, and hiding the game's "player not found" line when it follows one of Coffer's own whispers.

**Files:**
- Modify: `Coffer/Comm.lua`, `Coffer/Events.lua` (`E.SystemFilter`)
- Test: `tests/test_comm.lua`

**Interfaces:**
- Consumes: Tasks 3-4's recipients, answers, known friends, `Comm.SameName`, `lastPayload` and the owed
  resend.
- Produces:
  - **Routes.** `Comm.Route(kind) -> bool` and `Comm.SetRoute(kind, on)`, where kind is `"guild"`,
    `"friends"` or `"bnet"`. They read and write `db.settings.shareGuild`, `shareFriends` and
    `shareBnet`. Each route is on unless its field is `false`, so every save starts with all three on.
  - **Who gets what.** Recipients, answers to a hello, and `Comm.Broadcast` follow the routes:
    - the guild channel only with the guild route on;
    - a character friend by whisper only with the friends route on, and then also when they're in your
      guild if the guild route is off;
    - a Battle.net friend only with the Battle.net route on, and only when no route that's on already
      reaches their character (the guild, or a character friend);
    - a hello is answered only when a route that's on reaches its sender: a guild member with the guild
      route, a character friend with the friends route, a Battle.net friend with the Battle.net route.
  - **Turning a route off** (with sharing on):
    - queues `stop` to that route's players: the guild channel, or each known character friend, or
      each known Battle.net friend;
    - then clears `lastPayload` and owes a resend, so the next `Comm.Tick` sends your update again to
      the routes still on (a guild stop also reaches guildmates who are your friends).
  - **Turning a route on** (with sharing on) sends a hello to that route's players.
  - With sharing off, a route change sends nothing. Receiving doesn't change: what reaches you still
    shows, whatever the routes say.
  - **Known friends who went offline.** `Comm.Broadcast` and the stops skip a known character friend
    who isn't `connected` now, and a known Battle.net account that isn't online now.
  - **The offline line.** Comm remembers each name it whispers, with the time.
    - `Comm.HideSystem(msg) -> bool` is true when `msg` is the game's "player not found" line for a
      name Coffer whispered in the last 5 seconds (names compared with `Comm.SameName`).
    - The line's format is the game's `ERR_CHAT_PLAYER_NOT_FOUND_S` (a `%s` format), else
      `"No player named '%s' is currently playing."`. Magic characters in it are escaped before it's
      turned into a pattern.
    - A match doesn't forget the name, because the filter runs once per chat frame. The name also leaves
      the known friends.
    - `E.SystemFilter` calls it inside its existing `xpcall`, before the sale note, and returns `true`
      (hide the line) when it answers true.

- [ ] **Step 1: Write the failing tests.**
  - `comm: each route can be turned off`.
    - With all three on, a hello reaches the guild, a character friend and a Battle.net friend.
    - With the guild route off, no guild message goes out, and a character friend who's in the guild
      now gets a whisper.
    - With the friends route off, no whisper; with the Battle.net route off, no Battle.net message.
    - A save without the fields starts with all three on.
  - `comm: a hello is answered only on a route that's on`. With the guild route off, a guild member's
    hello gets no answer; a friend's still does.
  - `comm: turning a route off tells those players and resends to the rest`. Turning the guild route off
    sends a `1S` to the guild, and the next tick sends your update by whisper to a guildmate who is also
    your friend.
  - `comm: turning a route on says hello there`. With sharing off, route changes send nothing.
  - `comm: offline known friends aren't whispered`. A known friend logs off (`bus.online[name] = false`);
    the next `Comm.Broadcast` and the stops skip them.
  - `comm: the offline line after Coffer's whisper is hidden`.
    - After Coffer whispers Bob, `E.SystemFilter(nil, "CHAT_MSG_SYSTEM", "No player named 'Bob' is currently playing.")`
      returns true, and Bob leaves the known friends.
    - The same line for a name Coffer didn't whisper, or 6 seconds after the whisper, returns false.
    - With `ERR_CHAT_PLAYER_NOT_FOUND_S` set to another language's format, that format is matched.
    - A sale line still gets its note, as before.
- [ ] **Step 2: Run; the new tests fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Both suites pass.**
- [ ] **Step 5: Commit** `"Choose who to share with, and hide Coffer's offline-whisper line"` by path.

### Task 6: The Board tab and settings

**Files:**
- Modify: `Coffer/BoardTab.lua`, `Coffer/UI.lua`, `Coffer/Options.lua`
- Test: `tests/test_frame.lua`, `tests/test_options.lua`

**Interfaces:**
- Consumes: `Board.Peers`, `Share.Hide / ShowHidden / HiddenCount`, `Comm.Sharing / CanShare / SetSharing`,
  `Comm.Route / SetRoute` and `Comm.Extra()`. `Comm.Extra()` gives the echo and made-up players (Task 7) as `Board.Peers`'s
  `extra`, and `{}` until then. It is looked up through `ns.Comm`.
- Produces:
  - **`UI.ZoneName(z, names)`.** For a negative `z`: `ns.Events.InstanceName(-z)`, else `names[-z]`,
    else `"Unknown zone"`. Positive zones are unchanged.
  - **Right-click.** UI.lua's row `OnMouseUp(row, button)`: when the button is `"RightButton"` and the
    line has `line.menu`, it calls `line.menu(line, row)` before the other branches.
  - **Another player's line on the board.**
    - Text: `n. <class-coloured name>  lvl L  <zone>`, then `"  (test)"` for made-up players and
      `"  1 day ago"` / `"  N days ago"` when last heard before today. Days are counted as
      `Records.Serial(DayKey(now)) - Records.Serial(DayKey(heard))`.
    - The right side is the same as for your own lines.
    - Hover: the zones (named with that player's `names`), then `"Last heard " .. ns.Date("%b %d %H:%M", heard)`.
    - `menu`: `UI.OpenMenu(row, <player name>, { { text = "Hide " .. <player name>, pick = … } })`.
      The pick calls `Share.Hide` and refreshes. Your own lines have no menu.
  - **The sharing line**, always the tab's last line (after the empty text too). Exact text:
    - off: `Sharing is off: nobody sees your rates. Click to share.` Its hover:
      `Coffer sends nothing while sharing is off. Your guild's updates still reach you; your friends' reach you once you share.`
    - on, with all three routes on: `Sharing your rates with your guild and friends who use Coffer. Click to stop.`
    - on, with some routes off: `Sharing your rates with <who> who use Coffer. Click to stop.` Here
      `<who>` lists the routes that are on, in this order: `your guildmates`, `your friends`,
      `your Battle.net friends`. Two are joined with ` and `; three never occur here.
    - on, with every route off: `Sharing is on, but no one is ticked in settings, so nothing goes out. Click to stop.`
    - Trial or Veteran: `Trial and Veteran accounts can't send addon messages, so this account can't share.`
      This line has no click.

    A click toggles sharing through `Comm.SetSharing`.
  - **Settings**, after the realm-time box:
    - **Sharing box:** `Share my farming rates on the leaderboard` (`Options.shareCheck`).
    - **The line under it:** `Sends your characters' class, level and 30-day time and gold for each farming activity and zone to your guild and online friends who use Coffer. Never your gold, your items or your alts' names.`
    - **Who gets it:** three boxes under it, indented: `With my guild`, `With my friends` and
      `With my Battle.net friends` (`Options.routeChecks`). Each shows `Comm.Route` and calls
      `Comm.SetRoute`. They are greyed while sharing is off or can't be turned on.
    - **On a Trial or Veteran account:** the box is disabled and greyed, and the line under it reads the
      Trial text.
    - **Hidden players:** `Hidden players: N`, and a `Show them again` button (`Share.ShowHidden`),
      disabled at 0.
    - The reset button moves below these.
    - `Options.RefreshPanel` sets them all. The tab and the settings page refresh each other when
      sharing is toggled.

- [ ] **Step 1: Write the failing tests.**
  - `frame: other players' lines on the board`.
    - Setup: a peer saved by `Share.Apply` from another world's `Share.Encode` → `Share.Decode`, heard
      3 days ago.
    - Lines: `"Bob"` and `"alt of Bob"`, with `"3 days ago"`.
    - Hover: `"Last heard"`, and a dungeon zone named from the peer's own `names`, though your
      `db.instances` doesn't have it.
  - `frame: right-click Hide hides a player's lines`.
    - Right-clicking Bob's line opens a menu titled `"Bob"`. Picking `"Hide Bob"` removes both of Bob's
      lines and sets `db.hidden`.
    - Right-clicking your own line opens nothing.
  - `frame: the sharing line turns sharing on and off`.
    - Off text → click → on: `db.settings.share` is true and a hello is queued.
    - Click again → off.
    - On a Trial account, the line has the Trial text and a click does nothing.
    - With the guild route off, the on-text reads `Sharing your rates with your friends and your Battle.net friends who use Coffer. Click to stop.`
      With every route off, it reads the "no one is ticked" text.
  - `options: the sharing box and hidden players`.
    - The box shows `db.settings.share`, and clicking it toggles sharing through `Comm.SetSharing`.
    - A Trial account disables it and shows the Trial text.
    - The three route boxes show `Comm.Route`, clicking one calls `Comm.SetRoute`, and they're greyed
      while sharing is off.
    - `"Hidden players: 2"`; Show them again clears it and greys the button.
  - The existing test that all eight tabs fit at the smallest width still passes.
- [ ] **Step 2: Run; the new tests fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Both suites pass.**
- [ ] **Step 5: Commit** `"Show other players and the sharing switch on the Board tab"` by path.

### Task 7: The test commands

**Files:**
- Modify: `Coffer/Comm.lua`, `Coffer/Events.lua` (HELP)
- Test: `tests/test_comm.lua`, `tests/test_events.lua`

**Interfaces:**
- Produces:
  - **`ns.commands.board(rest)`**, with `check`, `echo` and `fake`; anything else prints the three board
    HELP lines.
  - **The HELP lines**, added after the probe line:
    - `  /coffer board check - test whether your guild messages and a whisper to yourself come back`
    - `  /coffer board echo - show your own shared lines as others would see them (until /reload)`
    - `  /coffer board fake - fill the board with six made-up players (until /reload)`
  - **`check`** runs whether sharing is on or off (`Comm.Send` with `test`).
    - Nonce: `math.random(1, 999999999)`.
    - It sends `1C` to `GUILD` when `IsInGuild()`, and a `WHISPER` to your own `UnitName("player")`
      (plus `"-" ..` a non-empty `GetNormalizedRealmName()`).
    - At once it says `Coffer board check (<Client>): sent a test message to your guild and a whisper to yourself; results in 10 seconds.`
      Outside a guild it says `…sent a whisper to yourself (you're not in a guild); results in 10 seconds.`
    - After `CHECK_WAIT` it says `Coffer board check (<Client>): guild message came back: <g>. Whisper to yourself came back: <w>.`
      Each answer is `yes`, `no`, `not in a guild` or `not sent (result N)`.
    - `<Client>` from `Report.Client`: retail `Retail`, mists `Mists Classic`, era `Classic Era`, tbc
      `TBC Anniversary`, forever `WoW Forever`, else `unknown client`.
    - A check message counts only when it carries your own client letter and your pending nonce (on any
      channel). It is never saved, and every other client drops it.
  - **`echo`** toggles `Comm.state.echo`, which isn't saved.
    - Turned on with sharing on, it whispers your update to yourself at once. While it's on, every
      `Comm.Broadcast` also whispers you.
    - Updates carrying your own id are kept in `Comm.state.echoPlayer` (mark `"echo"`), never in
      `db.peers`.
    - On, it says `Coffer: board echo on until /reload; your own shared lines show as "<name> (echo)".`
      With sharing off it adds ` Sharing is off, so nothing goes out until you turn it on.`
    - Off, it says `Coffer: board echo off.` and drops the echo player.
  - **`fake`** toggles six made-up players with mark `"test"` in `Comm.state.fake`.
    - Each player is built as a payload and passed through `Share.Encode` and `Share.Decode`.
    - Ids: `test000001` … `test000006`. Names: Ashgrove, Bramblewood, Corvina, Dunmere, Elowen, Fenwick.
    - Each has 1-3 characters (some of them alts) with classes from `CLASSES`, levels 20-60, and two or
      three board activities of 40 min to 6 h at 10g-90g an hour.
    - Zones: your current zone (`E.Zone()`), 0 and the Deadmines (`-36`, named `The Deadmines`).
    - All were heard today except one, heard 3 days ago.
    - On, it says `Coffer: six made-up players marked (test) are on the board until /reload.`; off,
      `Coffer: the made-up players are gone.`
  - **`Comm.Extra()`** returns the echo player (when there is one) followed by the made-up players.

- [ ] **Step 1: Write the failing tests.**
  - `comm: board check reports each path`.
    - With `bus.guildEcho = true`, both answers are `yes`; with it false, guild is `no`.
    - Outside a guild: `not in a guild`. A send that returns 10: `not sent (result 10)`.
    - It runs with sharing off, and nothing else is sent. Another world in the guild saves nothing and
      answers nothing.
  - `comm: board echo shows your lines as another player would see them`.
    - With sharing on and echo on, the whisper to yourself fills `echoPlayer`. The board shows
      `"Mainy (echo)"` and `"alt of Mainy (echo)"`, and `db.peers` stays empty.
    - With sharing off, nothing is sent.
  - `comm: board fake fills the board`. Six players marked `(test)`, none saved; a second `fake` removes
    them; Hide works on one.
  - `events: help lists the board commands`.
- [ ] **Step 2: Run; the new tests fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Both suites pass.**
- [ ] **Step 5: Commit** `"Add the board check, echo and fake commands"` by path.

### Task 8: Docs and the spec

**Files:** Modify `README.md`, `CHANGELOG.md` and `docs/superpowers/specs/2026-12-19-leaderboard-design.md`.

- [ ] **Step 1: README.**
  - **Board bullet:** add that guildmates and friends who share show there too.
  - **A Sharing part after the window list:**
    - what's sent and to whom, and when (at login, in answer to a hello, at most every 5 minutes when
      it changes);
    - off by default; turning it off tells everyone online to drop your lines;
    - the three boxes for who gets it (guild, friends, Battle.net friends);
    - Hide;
    - "among friends, not cheat-proof".
  - **Commands:** the three board commands.
  - **Privacy**, rewritten (keep its last sentence, about reports, as it is):
    `Everything stays on your computer, in the CofferDB saved variable, unless you turn on leaderboard sharing. Then Coffer sends your guild and your online friends who use Coffer what the Board shows of your characters: class, level and, for herbing, mining, skinning, fishing and mob drops, the last 30 days' time and gold in each zone, with a random player id that ties your lines together. It never sends your gold, items, auctions or your alts' names. The only message sent with sharing off is /coffer board check's test, to your guild and to yourself.`
- [ ] **Step 2: CHANGELOG**, one line under Unreleased after the Board line:
  `The Board tab can share: turn sharing on and your guild and friends who use Coffer see your characters' rates (never your gold or your alts' names), and you see theirs. Right-click a player to hide them. /coffer board check, echo and fake test it alone`
- [ ] **Step 3: Spec.**
  - In "Trust": zone numbers may be negative (minus an instance number); seconds, copper and levels may
    not.
  - Add `### PR 2 calls (Claude's, 2026-12-19)` with:
    - the client letter in every message;
    - activity totals plus trimmed zones, and the fit rule;
    - instance names as `I` records, cleaned on receipt and kept with the player;
    - the first update to everyone a minute after the login hello, which waits for the guild roster;
    - whispers from senders not yet on the roster are held up to a minute and checked again;
    - the sender caps names at 30 and sends an unknown class or level as blank;
    - a lockdown that splits an update drops the rest and sends it again later;
    - echo also whispers yourself, since your own guild messages may not come back;
    - Hide works on echo and made-up lines too;
    - Chris's additions: the three route boxes, and hiding the game's "player not found" line after
      Coffer's own whisper (also in "Settings");
    - check's result words;
    - the exact limits and timings.
  - In "Constraints": PR 2 works in `Coffer-sharing` on `feat/leaderboard-sharing`.
- [ ] **Step 4: Both suites pass** (the docs change no code).
- [ ] **Step 5: Commit** `"Document leaderboard sharing"` by path.

## After the tasks (the controller)

- **Final review:** a whole-branch review on the most capable model.
- **Real-save check,** on read-only copies of all five clients' saves: a load and an initial login with
  no error; `peers` and `hidden` created; nothing sent with sharing off; every existing total identical.
- **The PR,** with a five-client in-game checklist. `Share.lua` and `Comm.lua` are new in the toc, so
  each client needs a full restart, not `/reload`. On each client:
  - the sharing line and the setting;
  - `/coffer board check`, noting whether the guild message came back (at least one Classic client: no
    addon shows it there);
  - sharing on, then `/coffer board echo`: `<name> (echo)` and `alt of` lines;
  - `/coffer board fake`: six `(test)` players;
  - right-click → Hide on a test line; settings shows `Hidden players: 1`; Show them again;
  - sharing off;
  - no Lua errors.
- **Junctions:** point the five `Interface\AddOns\Coffer` junctions at `Coffer-sharing\Coffer` for
  testing. After the merge (only when told): fast-forward main, point them back, then remove the
  worktree.
