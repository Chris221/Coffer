# Leaderboard PR 1: the farming clock and your own board — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Coffer times each farming activity by zone from this version on and credits sold loot back to the date, zone and activity it was picked up in, and a Board tab ranks your own characters by gold per hour per activity over the last 30 days.

**Architecture:**
- **`Coffer/Farm.lua`** is a pure module that owns one new saved table, `db.farm`. It holds:
  - the clock rule, with its state in memory for the login;
  - credit back, called from `Sessions.Record`;
  - pruning at initial login, the 30-day sums and the zone rule.
- **Game glue:** `Bags.Pickup` and `Events` give it zones and pickups, and zones ride on tally entries and sale records.
- **`Coffer/Board.lua`** is a pure module that ranks entries. PR 2 adds other players' entries to the same function.
- **`Coffer/BoardTab.lua`** draws the tab. Its activity picker reuses the Log's chooser, which becomes a general `UI.OpenMenu`.

**Tech Stack:** Lua 5.1 (WoW addon); tests on Lua 5.4 and Lua 5.1 (`tests/run.lua`, `tests/fake_wow.lua`, `tests/frame_stub.lua`).

**Spec:** `docs/superpowers/specs/2026-12-19-leaderboard-design.md`. This plan covers PR 1 of its Delivery. Sharing, Hide, the settings switch and the test commands are PR 2, with their own plan.

## Global Constraints

- **Lua 5.1:** no `//`, `goto` or `table.unpack`. Two-space indent, LF line endings.
- **Tests pass on both Luas:**
  - Lua 5.4: `lua tests/run.lua`
  - Lua 5.1: `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-leaderboard && lua5.1 tests/run.lua"`
- **Saved data:** everything stays in `CofferDB`, with no schema version bump.
  - New: `db.farm[charKey][day][activity][zone] = { seconds, copper }` (day `"YYYYMMDD"`, zone an integer map number, 0 for unknown).
  - New: `db.chars[key].class` (class file token) and `db.chars[key].level`.
  - New: `db.ui.boardActivity`.
  - New: `z` (integer zone) on tally entries and sale or coin records with a board activity.
- **Constants (spec values):**
  - board activities, in this order: `herbing`, `mining`, `skinning`, `fishing`, `mob`;
  - gap and lead-in cap: 300 s;
  - window: 30 dates (today and the 29 before);
  - ranking floor: 1800 s;
  - gold per hour: `math.floor(copper * 3600 / seconds)`.
- **Game APIs:**
  - Every game API is looked up before use, through `ns.Events.ask` on `ns.Events.api`.
  - No `pcall` around Coffer's own code.
  - The window is built on first open, never at load.
- **Tests build data through Coffer's writers:**
  - the fake world's events;
  - `Farm.Start` and `Farm.Clock`;
  - `Sessions.Begin` and `Sessions.Record`, with records shaped exactly as `Money.Attribute` makes them.

  A literal table is allowed only for a shape no writer makes any more, such as a tally entry from before this version (no `z`).
- **Existing totals never move:** every existing test keeps passing. The only edits allowed to existing tests add `z = <map>` to assertions that compare whole tally entries or records of a board activity.
- **Exact strings:**
  - tab key `board`, label `Board`, the eighth tab, after Records;
  - activity labels from `ns.Labels.origins` (`Herbing`, `Mining`, `Skinning`, `Fishing`, `Mob drops`);
  - `last 30 days`;
  - `(you)`;
  - `under 30 min`;
  - `Unknown zone`;
  - the empty text `No one on the board yet. Farm herbs, ore, leather, fish or mobs for 30 minutes to get on it.`
- **Never name the addon the idea came from,** in code, comments, docs, commits or PRs.
- **CHANGELOG:** user-visible changes go under `### Unreleased`, with no version bump.
- **Commits:** single-line `git commit -m`, no attribution lines. Commit and push after each task (`git push`).

## Review Focus

1. **No map:**
   - Expected: on a client or in a place where `C_Map` is missing or gives no map, a pickup gets zone 0, the board says `Unknown zone`, and nothing errors.
   - Pinned: Task 2, `farm: no map gives zone 0`.
2. **A `/reload` between two pickups:**
   - Expected: the clock restarts at the reload. The next pickup adds only the time since the reload, never the gap from before it.
   - Pinned: Task 2, `farm: a reload restarts the clock`.
3. **The clock going backwards** (the computer's clock changed):
   - Expected: a pickup earlier than the previous one adds 0 seconds, never a negative amount.
   - Pinned: Task 1, `farm: a pickup earlier than the last adds nothing`.
4. **A sale of loot picked by a character since deleted in settings:**
   - Expected: it must not bring that character back onto the board.
   - Pinned: Task 1, `farm: credit for a deleted character is dropped`.
5. **An alt with no class or level saved yet** (not logged in since this version):
   - Expected: its line shows with no level and an uncoloured name, and nothing errors.
   - Pinned: Task 3, `board: a character with no class or level saved`; Task 4's frame test.

---

### Task 1: The farming tally, the clock and credit back (pure)

**Files:**
- Create: `Coffer/Farm.lua`.
- Modify:
  - `Coffer/Sessions.lua`: `Record` calls `ns.Farm.Credit(db, session, rec)` for each record, guarded by `if ns.Farm then`;
  - `Coffer/Chars.lua`: `Delete` sets `db.farm[key] = nil`;
  - `Coffer/Coffer.toc`: `Farm.lua` right after `Records.lua`;
  - `tests/fake_wow.lua`: `FILES` gains `"Farm"` after `"Records"`;
  - `tests/run.lua`: `FILES` gains `"test_farm"` after `"test_records"`.
- Test:
  - `tests/test_farm.lua` (new);
  - `tests/test_chars.lua`.

**Interfaces:**
- Produces (all in `ns.Farm`):
  - `Farm.ORDER`: the list `{ "herbing", "mining", "skinning", "fishing", "mob" }`.
  - `Farm.BOARD`: the same keys as a set.
  - `Farm.GAP = 300`, `Farm.DAYS = 30`, `Farm.MIN = 1800`.
  - `Farm.ZoneOf(mapID, cmap, micro) -> integer`:
    - `cmap` is any table with optional `GetMapInfo(id)`, `GetMapGroupID(id)` and `GetMapGroupMembersInfo(group)`; `micro` defaults to 5.
    - nil `mapID` gives 0.
    - While `GetMapInfo(id).mapType == micro`, step to its `parentMapID`, at most 10 steps.
    - Then, if `GetMapGroupID(id)` gives a group with members, return the smallest member `mapID`.
    - Otherwise return the id.
  - `Farm.Start(char, t)`: resets the clock for `char` at epoch `t`. It runs at a login or `/reload` only, never on a loading screen such as an instance portal.
  - `Farm.Clock(db, char, o, z, t) -> seconds added`. A loot-window pickup (not a guess) of activity `o` at epoch `t`, in zone `z`:
    - **Its own activity's last pickup is within 300 s:** the time added is `t - last`.
    - **Otherwise (the lead-in):** the time added is `min(t - previous, 300)`. `previous` is the previous pickup of any activity, else the `Start` time, else none, which gives 0.
    - A negative gap adds 0.
    - The time is added only when `Farm.BOARD[o]`, to `db.farm[char][DayKey(t)][o][z or 0][1]`.
    - Every call updates both the last pickup of `o` and the previous pickup of any activity.
  - `Farm.Credit(db, session, rec)`. A record with `rec.d > 0`, `Farm.BOARD[rec.o]`, no `rec.est` and a `rec.z` credits `rec.profit or rec.d` to cell `[2]`:
    - **A sale (`rec.item`):** credits picker `rec.c`, on date `rec.day`, else `db.sessions[rec.s].startDay`.
    - **Looted coin (`rec.cat == "loot"`, `rec.ch == "coin"`):** credits `session.char`, on `DayKey(rec.t)`.
    - **Nothing is credited when:**
      - the picker isn't in `db.chars`;
      - the date can't be found;
      - the date is before the 30-date window that ends on `DayKey(rec.t)`.
  - `Farm.Prune(db, now)`: drops dates before the window ending on `DayKey(now)`, and characters left with none.
  - `Farm.Summary(db, char, now) -> acts`. `acts[o] = { sec, cu, zones = { [z] = { sec, cu } } }`, over the window's dates only; activities with nothing are absent.
- Date arithmetic uses `ns.Records.Serial` / `ns.Records.DayOf` (loaded first). "Today" is `ns.DayKey`.

- [ ] **Step 1: Write the failing tests.**
  - Start `tests/test_farm.lua` like `tests/test_records.lua`:
    - load `Core`, `Sessions`, `Query`, `Sales`, `Wealth`, `Records` and `Farm` into one `ns`;
    - `local F, S = ns.Farm, ns.Sessions`;
    - `local T = os.time({ year = 2026, month = 12, day = 15, hour = 12 })`, local noon, so `DayKey(T) == "20261215"` in any zone;
    - `newdb()` returns `ns.InitDB({ chars = { ["Ann-R"] = {}, ["Bob-R"] = {} } })`.
  - The fake map for the zone tests:

```lua
local MAPS = {
  [1448] = { mapID = 1448, name = "Felwood", mapType = 3, parentMapID = 1414 },
  [9001] = { mapID = 9001, name = "Shadow Hold", mapType = 5, parentMapID = 1448 },
  [9002] = { mapID = 9002, name = "Shadow Hold Depths", mapType = 5, parentMapID = 9001 },
  [291] = { mapID = 291, name = "The Deadmines", mapType = 4, parentMapID = 52 },
  [292] = { mapID = 292, name = "The Deadmines", mapType = 4, parentMapID = 52 },
}
local CMAP = {
  GetMapInfo = function(id) return MAPS[id] end,
  GetMapGroupID = function(id) return (id == 291 or id == 292) and 7 or nil end,
  GetMapGroupMembersInfo = function(g) if g == 7 then return { { mapID = 292 }, { mapID = 291 } } end end,
}
```

  - Tests:
    - **`farm: a cave counts as its zone, a dungeon's floors as one place`:**
      - `F.ZoneOf(9002, CMAP) == 1448` and `F.ZoneOf(9001, CMAP) == 1448`;
      - `F.ZoneOf(292, CMAP) == 291` and `F.ZoneOf(291, CMAP) == 291`;
      - `F.ZoneOf(1448, CMAP) == 1448`; `F.ZoneOf(nil, CMAP) == 0`;
      - `F.ZoneOf(1448, {}) == 1448`; `F.ZoneOf(777, CMAP) == 777`.
    - **`farm: pickups of one activity within 5 minutes add the time between them`:** with `F.Start("Ann-R", T)`:
      - `F.Clock(db, "Ann-R", "herbing", 1448, T + 60) == 60` (lead-in since login);
      - `F.Clock(..., T + 180) == 120`;
      - `db.farm["Ann-R"]["20261215"].herbing[1448]` equals `{ 180, 0 }`.
    - **`farm: a gap over 5 minutes adds only the lead-in, capped at 5 minutes`.** With `F.Start("Ann-R", T)`, clock in this order:
      - herbing at `T` (0);
      - mob at `T + 300` (300);
      - herbing at `T + 360`, which returns 60 (lead-in since the mob loot);
      - herbing at `T + 2000`, which returns 300 (capped).
    - **`farm: killing and skinning both count the time`.** With `F.Start("Ann-R", T)`, for `i = 0, 4`: mob at `T + i * 60`, then skinning at `T + i * 60 + 3`. Then:
      - `mob[1448][1] == 240`;
      - `skinning[1448][1] == 243`.
    - **`farm: pickups off the board add no time but count as the previous pickup`.** With `F.Start("Ann-R", T)`:
      - `F.Clock(db, "Ann-R", "container", nil, T + 100) == 0`;
      - then `F.Clock(db, "Ann-R", "herbing", 1448, T + 160) == 60`;
      - `db.farm["Ann-R"]["20261215"].container == nil`.
    - **`farm: the time lands in the zone and on the date of the pickup that adds it`.** With `late = os.time({ year = 2026, month = 12, day = 15, hour = 23, min = 58 })` and `F.Start("Ann-R", late - 60)`:
      - fishing in 1448 at `late`, then in 1440 at `late + 240`;
      - `db.farm["Ann-R"]["20261215"].fishing[1448]` equals `{ 60, 0 }`;
      - `db.farm["Ann-R"]["20261216"].fishing[1440]` equals `{ 240, 0 }`.
    - **`farm: a pickup earlier than the last adds nothing`:** with `F.Start("Ann-R", T)`, herbing at `T + 100` returns 100, then herbing at `T + 50` returns 0.
    - **`farm: without Start the first pickup gets no lead-in`:** `F.Clock(db, "Ann-R", "mining", 1448, T) == 0`.
    - **`farm: a sale credits the picker on the pickup date, in the pickup zone`.** Set up `s = S.Begin(db, "Ann-R", T, true, false)`, then `s2 = S.Begin(db, "Ann-R", T + 86400, true, false)`. Record in `s2`:
      - `{ t = T + 86400, d = 150, cat = "vendor", ch = "vendor", item = 765, n = 10, o = "herbing", s = s.id, h = true, c = "Ann-R", z = 1448 }` credits `db.farm["Ann-R"]["20261215"].herbing[1448]` with `{ 0, 150 }`;
      - the same with `day = "20261216"` credits that date instead;
      - the same with `c = "Bob-R"`, recorded in a Bob session, credits Bob.
    - **`farm: guesses, other activities and items from before this version credit nothing`.** Each of these, recorded as above, leaves `db.farm` empty (`next(db.farm) == nil`):
      - the sale with `est = true`;
      - the sale with no `z`;
      - the sale with `o = "bought", cost = 100, profit = 50`;
      - the sale with `o = "container"`.
    - **`farm: a pickup older than the window credits nothing`:** the sale record at `t = T + 31 * 86400` with `day = "20261215"` leaves `db.farm` empty.
    - **`farm: credit for a deleted character is dropped`:** with `db.chars["Bob-R"] = nil` first, the sale with `c = "Bob-R"` leaves `db.farm["Bob-R"] == nil`.
    - **`farm: looted coin credits at once, in its zone`:** `S.Record(db, s, { { t = T + 30, d = 37, cat = "loot", ch = "coin", o = "mob", s = s.id, z = 1448 } })` gives `db.farm["Ann-R"]["20261215"].mob[1448]` equal to `{ 0, 37 }`.
    - **`farm: prune drops dates before the window and empty characters`:**
      - Ann clocks herbing on `T - 40 * 86400` and on `T - 10 * 86400` (each after a `Start` 60 s before);
      - Bob clocks only on `T - 40 * 86400`;
      - after `F.Prune(db, T)`, Ann keeps only the later date and `db.farm["Bob-R"] == nil`.
    - **`farm: the summary adds up the window by activity and zone`:**
      - Ann has 180 s in 1448 on `T`, 300 s in 1440 on `T - 5 * 86400`, and 500 s on `T - 40 * 86400` (not pruned);
      - plus a 150-copper sale credited to 1448 on `T`;
      - `F.Summary(db, "Ann-R", T).herbing` equals `{ sec = 480, cu = 150, zones = { [1448] = { sec = 180, cu = 150 }, [1440] = { sec = 300, cu = 0 } } }`.
  - In `tests/test_chars.lua`, **`chars: deleting a character drops its farming tally`.** Clock for `Alt` through `Farm.Start`/`Farm.Clock`; after `Chars.Delete(db, "Alt", "Main")`, `db.farm.Alt == nil` and `db.farm.Main` is unchanged.
- [ ] **Step 2: Run the suite on Lua 5.4.** Expected: the new tests FAIL (`ns.Farm` is nil).
- [ ] **Step 3: Implement `Coffer/Farm.lua`**, plus the `Sessions.Record` hook, the `Chars.Delete` line and the TOC, `fake_wow` and `run.lua` entries.
  - The header comment says it is pure (no frames, no game API).
  - The clock state is a file-local table keyed by character.
- [ ] **Step 4: Run both suites.** Expected: all pass, 0 failed, on Lua 5.4 and 5.1.
- [ ] **Step 5: Commit and push:** `git commit -m "Farm: a per-activity clock by zone, gold credited back to the pickup's date and zone, kept 30 days"`.

### Task 2: Zones on pickups, the clock in the game, class and level

**Files:**
- Modify:
  - `Coffer/Tally.lua`: `Tally.Add` merges two entries only when `last.z == entry.z` too;
  - `Coffer/Money.lua` (it stays unaware of Farm):
    - `fromEntries` copies `e.z` to the record when the entry has one;
    - the looted-coin record in `positive` carries `z = ctx.zone`, which is nil unless Events set it;
  - `Coffer/Bags.lua`: `Bags.Pickup`, the loot-window branch only (branch "1." in `Bags.Pickup`). When `not p.est`:
    - the entry gets `z = E.Zone()` when `ns.Farm.BOARD[p.o]`;
    - then call `ns.Farm.Clock(db, base.c, p.o, z, epoch)` for any `p.o`, inside an `if db then` guard like the one around `Report.Remember`, since `db` can be nil there. `epoch` is `tonumber(E.ask(E.api.time))`;
  - `Coffer/Events.lua`:
    - **`E.Zone() -> integer`:**
      - It returns `ns.Farm.ZoneOf(<GetBestMapForUnit("player")>, <proxy>, Enum.UIMapType.Micro)`.
      - Every `C_Map` call goes through `ask`, and the proxy carries only the functions the client has.
      - It returns 0 without `C_Map.GetBestMapForUnit`.
    - **`buildCtx`:** for `kind == "loot"` and the coin-share context, it sets `ctx.zone = E.Zone()`, only when `ns.Farm.BOARD[ctx.lootOrigin]`. Coin from a chest gets no zone, which keeps the log small.
    - **`onMoney`:** after `Sessions.Record`, `ns.Farm.Clock(d, state.charKey, r.o, r.z, r.t)` runs for each record with `cat == "loot"`, `ch == "coin"` and a `z`.
    - **`PLAYER_ENTERING_WORLD`:**
      - calls `ns.Farm.Start(key, t)` only when `isInitialLogin or isReloadingUi`. A loading screen fires it with both false, and the farming clock must run on across it;
      - on an initial login, calls `ns.Farm.Prune(d, t)` next to `Sessions.Compact`;
      - saves `char.class` (the second value of `UnitClass("player")`) and `char.level` (`UnitLevel("player")`), each feature-detected and kept when the client gives nil.
    - **`handlers.PLAYER_LEVEL_UP(level)`** sets `char.level` when `tonumber(level)`;
  - `tests/fake_wow.lua`:
    - `api.C_Map` with `GetBestMapForUnit` (returns `w.map`, default `1448`), `GetMapInfo`, `GetMapGroupID` and `GetMapGroupMembersInfo` over the same `MAPS` as Task 1 plus `[1440] = { mapID = 1440, name = "Ashenvale", mapType = 3, parentMapID = 1414 }`;
    - `api.UnitClass` returns `"Druid", w.class or "DRUID", 11`; `api.UnitLevel` returns `w.level or 60`;
  - existing tests: add `z = 1448` to assertions that compare whole board-activity tally entries or records and now fail only for the missing `z` (about 20 in `tests/test_events.lua`).
- Test:
  - `tests/test_farm.lua` (event section);
  - `tests/test_tally.lua`;
  - `tests/test_money.lua`.

**Interfaces:**
- Consumes: all of Task 1.
- Produces: `ns.Events.Zone()`; `z` on tally entries, sale records and coin records; `db.chars[key].class` and `.level`.

- [ ] **Step 1: Write the failing tests.** The event tests use `new_world`.
  - Copy test_events.lua's `loot(w, slots)`.
  - Add a helper: `herb(w, n)` fires `UNIT_SPELLCAST_SUCCEEDED("player", "cast", 2366)`, waits 0.3, loots `{ id = 765, n = n, guid = "GameObject-0-1-2-3-4-5" }`, waits 0.2, `w:add(765, n)`, then fires `LOOT_CLOSED`.
  - Tests:
    - **`farm: a herb carries its zone and a vendor sale credits its pickup date and zone`:**
      - login; `w:wait(400)`; `herb(w, 3)`, then read `t1 = w.api.time()`; `w:wait(120)`; `herb(w, 3)`, then read `t2`;
      - expect `w:char().tally.bags[765][1].z == 1448`;
      - then `MERCHANT_SHOW`, `w:sell(765)`;
      - expect `w:db().farm["Mainy-Realm"][day].herbing[1448]` to equal `{ 300 + (t2 - t1), 30 }`: the first pickup's lead-in is capped at 300. `day = w.ns.DayKey(w.api.time())`. The fake `time()` is whole seconds, so read times rather than assume them.
    - **`farm: a cave counts as the zone around it`:** with `w.map = 9001` before `herb(w, 1)`, the entry's `z == 1448`.
    - **`farm: no map gives zone 0`:**
      - with `w.api.C_Map = nil` after login, `herb(w, 2)` gives `z == 0` with no error;
      - and the clock wrote to `farm[...][day].herbing[0]`.
    - **`farm: looted coin from a mob counts time and gold at once`:**
      - login; `w:wait(90)`; loot `{ { n = 0, guid = "Creature-0-1-2-3-4-5" } }`, `w:pay(37)`, `LOOT_CLOSED`;
      - the coin record has `z == 1448`;
      - `farm[...][day].mob[1448]` equals `{ 90, 37 }`.
    - **`farm: guessed pickups and items from before this version credit nothing`:**
      - `w:add(765, 2)` with no loot window (a guess) gives no `db.farm` time; selling it gives no `db.farm` gold;
      - a herb picked through `herb(w, 2)` whose tally entry has `z` removed by hand (an old save's shape), then sold: no gold either.
    - **`farm: herbs mailed to an alt and sold there credit the picker`:**
      - on Forever, Mainy herbs 4 and mails them to Alty;
      - Alty takes the mail and sells them at a merchant;
      - `farm["Mainy-Realm"][day].herbing[1448][2] == 20`; `farm["Alty-Realm"] == nil`.
      - Build it as `events: items mailed to alt keep origin` does.
    - **`farm: a Log fix moves later credit and leaves credit already given`:**
      - herb 4, sell 2 to a vendor: herbing has the gold of 2;
      - `Log.Fix` that sale to `mining`, as `tests/test_log.lua` does;
      - sell the other 2: mining in 1448 gains their gold, and herbing keeps the first 2's gold and all its seconds.
    - **`farm: herbs moved through the warband bank and sold by an alt credit the picker`:**
      - `client = "retail"`; Mainy herbs 4 and deposits them;
      - Alty (`new_world({ client = "retail", db = w:db(), name = "Alty", warband = w.warband })`) logs in, withdraws and sells them;
      - `farm["Mainy-Realm"][day].herbing[1448][2] == 20`; `farm["Alty-Realm"] == nil`.
      - Build it as `test_events.lua`'s warband tests do.
    - **`farm: an AH sale split across two pickups credits each its share`:**
      - herbs picked in 1448 and, after `w.map = 1440`, more of the same item;
      - list them all in one auction and take the sale mail, as `test_events.lua`'s AH sale tests do;
      - each zone's `[2]` is its count's share of the net, and the two shares sum to the net.
    - **`farm: a reload restarts the clock`:**
      - read `t0 = w.api.time()` after login;
      - `herb(w, 1)` and read `t1`; `w:wait(60)`;
      - read `tR`, then `w:fire("PLAYER_ENTERING_WORLD", false, true)`; `w:wait(60)`;
      - `herb(w, 1)` and read `t2`;
      - the herbing seconds are `(t1 - t0) + (t2 - tR)`, not `t2 - t1`: the second pickup's lead-in runs from the reload, and nothing comes from before it.
    - **`farm: a loading screen keeps the clock running`:**
      - read `t0` after login; `herb(w, 1)` and read `t1`; `w:wait(60)`;
      - `w:fire("PLAYER_ENTERING_WORLD", false, false)`, an instance portal; `w:wait(60)`;
      - `herb(w, 1)` and read `t2`;
      - the herbing seconds are `(t1 - t0) + (t2 - t1)`: the second pickup gets the whole gap since the first.
    - **`farm: the tally drops old dates at initial login, not on a reload`:**
      - `Farm.Start`/`Farm.Clock` a date 40 days back;
      - a reload keeps it; `w:login()` drops it.
    - **`farm: class and level are saved at login and on level-up`:**
      - with `w.level = 12`, login gives `w:char().class == "DRUID"` and `.level == 12`;
      - `w:fire("PLAYER_LEVEL_UP", 13)` gives `.level == 13`.
  - In `tests/test_tally.lua`, **`tally: entries in different zones stay apart`:**
    - `Tally.Add` twice with the same fields except `z = 1448` and `z = 1440` gives two entries;
    - the same `z` merges into one.
  - In `tests/test_money.lua`, **`money: a sale record keeps its entry's zone`:** through `Money.Attribute` with a vendor `ctx.sold`, a tally entry with `z = 1448` gives the record `z = 1448`, and one without `z` gives a record without `z`.
- [ ] **Step 2: Run on Lua 5.4.** Expected: the new tests FAIL.
- [ ] **Step 3: Implement** the changes listed under Files.
- [ ] **Step 4: Run both suites.**
  - Expected: the new tests pass, and only old assertions comparing whole board-activity entries fail, each for the missing `z`.
  - Add `z = 1448` to exactly those, then run both suites again: all pass on Lua 5.4 and 5.1.
- [ ] **Step 5: Commit and push:** `git commit -m "Farm: zones on pickups and sales, the clock on loot and coin, class and level saved"`.

### Task 3: Ranking (pure)

**Files:**
- Create: `Coffer/Board.lua`.
- Modify:
  - `Coffer/Coffer.toc`: `Board.lua` right after `Farm.lua`;
  - `tests/fake_wow.lua`: `FILES` gains `"Board"` after `"Farm"`;
  - `tests/run.lua`: `"test_board"` after `"test_farm"`.
- Test: `tests/test_board.lua` (new).

**Interfaces:**
- Consumes: `Farm.Summary`, `Farm.MIN`, `Farm.ORDER`.
- Produces:
  - `Board.Rate(cu, sec) -> integer`: `math.floor(cu * 3600 / sec)`, and 0 when `sec <= 0`.
  - `Board.Own(db, now, currentKey) -> entries`. One entry per key in `db.farm` that is also in `db.chars`: `{ key, name, class, level, you = true, current = key == currentKey, acts = Farm.Summary(db, key, now) }`.
    - `name` is the key without its realm.
    - It adds ` (*)`, the game's other-realm mark, when the realm differs from `currentKey`'s.
  - `Board.Rows(entries, o) -> ranked, under`:
    - `ranked`:
      - holds entries with `acts[o].sec >= Farm.MIN`, as `{ entry, perHour, sec, cu, zone }`;
      - is sorted by `perHour` descending, then `sec` descending, then `name` ascending.
    - `under`:
      - holds `you` entries with `0 < acts[o].sec < Farm.MIN`, in the same shape;
      - is sorted by `sec` descending;
      - drops other players' short entries.
    - `zone` is the zone with the highest rate among zones with `sec >= Farm.MIN`. When none qualifies, it is the zone with the most `sec`. A tie goes to the lower zone number.
    - Each row also carries `zones`: a list of `{ zone, perHour, sec }`, most `sec` first, for the tooltip.

- [ ] **Step 1: Write the failing tests.** Entries come from `Board.Own` over a db written with `Farm.Start`/`Farm.Clock` and `Sessions.Record` sale records, as in Task 1. A helper `farmFor(db, char, zone, minutes, copper)`:
  - clocks herbing once a minute for `minutes` minutes after a `Start`;
  - then records one herbing sale of `copper` credited to that zone.

  Tests:
  - **`board: ranked by gold per hour, under 30 minutes kept apart`:**
    - Ann 60 min and 1000c; Bob 30 min and 800c; Cid 20 min and 5000c;
    - `ranked` names are `{ "Bob", "Ann" }`, with `perHour` `{ 1600, 1000 }`;
    - `under` names are `{ "Cid" }`.
  - **`board: ties go to more time, then the name`:**
    - Ann 60 min and 1000c; Abe 30 min and 500c (both 1000/h); Zed 60 min and 1000c;
    - the order is `Ann, Zed, Abe`.
  - **`board: the best zone needs 30 minutes, else the most time`:**
    - Ann: 40 min in 1448 for 1000c, and 20 min in 1440 for 1000c; her `zone == 1448`;
    - Bob: 20 min in 1448 and 25 min in 1440 (45 min in all); his `zone == 1440`.
  - **`board: other players' short entries are left out`:** an entry `{ name = "Peer", acts = ... }` with 20 min and no `you` is in neither list.
  - **`board: an activity with no time has no row`:** `Board.Rows(entries, "mining")` gives two empty lists.
  - **`board: a character with no class or level saved`:** `Board.Own` gives `class == nil`, `level == nil` and no error.
  - **`board: a character on another realm is marked`:** with `currentKey = "Ann-R"`, a farming `Cy-Other` gives `name == "Cy (*)"`, and `Bob-R` gives `name == "Bob"`.
- [ ] **Step 2: Run on Lua 5.4.** Expected: FAIL (`ns.Board` is nil).
- [ ] **Step 3: Implement `Coffer/Board.lua`**, with the header comment "Pure: no frames, no game API".
- [ ] **Step 4: Run both suites.** Expected: all pass on both Luas.
- [ ] **Step 5: Commit and push:** `git commit -m "Board: rank characters by gold per hour for an activity, with their best zone"`.

### Task 4: The Board tab, the shared chooser, docs

**Files:**
- Create: `Coffer/BoardTab.lua`.
- Modify:
  - **`Coffer/LogTab.lua`:** extract `UI.OpenMenu(row, title, items)` from `UI.OpenFixMenu`. `items` is a list of `{ text, current, pick = function() end }`.
    - It keeps the same frame (`CofferFixMenu`, `UI.FixMenu`), the gold current mark, the catcher and Escape.
    - `UI.OpenFixMenu` becomes a caller, and the existing Log tests pass unchanged.
  - **`Coffer/Coffer.toc`:** `BoardTab.lua` right after `RecordsTab.lua`.
  - **`README.md`:** a **Board** bullet after Records in "The window".
    - It says what is ranked, the clock rule in a sentence, gold credited back to the pickup's date and zone, the last 30 days, the 30-minute floor, and that only farming from this version on counts.
    - A sentence says sharing with your guild and friends comes in a later version. Delete it in PR 2.
  - **`CHANGELOG.md`:** under Unreleased, after the Records line, `- A Board tab ranks your characters by gold per hour for herbing, mining, skinning, fishing and mob drops over the last 30 days, with the zone each does it best in. Coffer now times each of those activities by zone and credits what their loot sells for back to when it was picked up`.
- Test: `tests/test_frame.lua`.

**Interfaces:**
- Consumes:
  - `Board.Own`, `Board.Rows`, `Farm.ORDER`;
  - `UI.AddTab({ key, label, empty, lines, allTime = true })`;
  - `UI.Coin`, `UI.Duration`, `ns.Labels.origins`;
  - `C_Map.GetMapInfo` through `ns.Events.ask` for zone names, with `Unknown zone` for 0 or no name;
  - `RAID_CLASS_COLORS[class]` (feature-detected) for name colours.
- Produces: the `board` tab.
  - `db.ui.boardActivity` (default `"herbing"`; an unknown saved value falls back to it).
  - Lines:
    1. A clickable row whose text is the activity's label with ` v`, and `right = "last 30 days"`. Its click calls `UI.OpenMenu` with the five activities, the current one marked; a pick saves the activity and refreshes.
    2. One row per ranked line:
       - text `N. <name>  lvl <level>  <zone name>`, with no `lvl` part when the level is unknown, and `  (you)` on your own characters;
       - `right = UI.Coin(perHour) .. "/h · " .. UI.Duration(sec)`;
       - a tip listing every zone as `<zone name>  <rate>/h  <duration>`.
    3. Grey rows for `under`: `<name>  <zone name>  under 30 min`.
    4. With no ranked and no under lines at all, one grey line:
       - when no activity has anyone, the empty text;
       - otherwise `No one on the board for <Label> yet.`

    The tab's `empty` is the spec's empty text (used only if `lines` returns nothing).

- [ ] **Step 1: Write the failing frame tests** in a `boardWorld(fn)` built like `recordsWorld`:
  - the fake world logs in as Mainy;
  - it herbs every 2 minutes 18 times (`herb` as in Task 2, with `w:wait(120)` between) and sells the herbs at a merchant;
  - a second world on the same db logs in as Bob, herbs 3 times 2 minutes apart, and logs out (simply stop using it);
  - `loadBoard(w)` loads up to `RecordsTab.lua`, then `Farm.lua`, `Board.lua` and `BoardTab.lua` as `loadRecords` does;
  - the tab opens with `UI.state.tab = "board"`.

  Tests:
  - **`frame: the Board tab ranks your characters`:**
    - `UI.frame.tabBar[8]:GetText() == "Board"`;
    - row 1's text starts with `Herbing` and its right text is `last 30 days`;
    - the Mainy row contains `(you)` and its right text starts with `UI.Coin(Board.Rows(Board.Own(d, now, key), "herbing")[1].perHour) .. "/h"`;
    - a grey Bob line contains `under 30 min`.
  - **`frame: the activity picker switches the board`:**
    - clicking row 1 shows `UI.FixMenu` with five shown buttons reading `Herbing`, `Mining`, `Skinning`, `Fishing`, `Mob drops`, Herbing marked current;
    - clicking `Mining` sets `d.ui.boardActivity == "mining"`;
    - the list then holds the picker and the line `No one on the board for Mining yet.`
  - **`frame: the Board greys the range buttons`:**
    - on Board, every `UI.frame.tabs` button except the one whose `value == "all"` has `disabled == true`;
    - after `UI.state.tab = "log"` and `UI.Refresh()`, none is disabled.
  - **The window's minimum width stays 520.** `fitTabs` has no per-tab minimum: at 520 each of eight tabs gets `floor((520 - 24 - 4 * 7) / 8) = 58` px, against 67 px with seven. The tabs fit; whether every label reads whole on the templated clients is the in-game checklist's question.
  - **`frame: eight tabs fit the window at its smallest`:** the plain-button check from `frame: the tabs fit the window at its smallest`, in `boardWorld` (8 tabs). Also one templated case from the templated-client fit test.
  - **`frame: an alt with no class or level saved`:** remove Bob's `class` and `level` from `d.chars` (an alt not logged in since this version). The Bob line still draws with no `lvl`.
  - **`frame: an empty board says how to get on it`:** in a world that has farmed nothing, the Board shows the picker line and one grey line with the spec's empty text.
- [ ] **Step 2: Run on Lua 5.4.** Expected: FAIL (no `board` tab).
- [ ] **Step 3: Implement** `BoardTab.lua`, `UI.OpenMenu`, README and CHANGELOG.
- [ ] **Step 4: Run both suites.** Expected: all pass on both Luas.
- [ ] **Step 5: Commit and push:** `git commit -m "Board tab: your characters ranked per farming activity, with an activity picker"`.

---

## After the tasks (controller)

- **Read-only real-save check:**
  - Copy all five clients' current `SavedVariables\Coffer.lua` into the scratchpad. Never touch the live files, and never while WoW runs.
  - Load each copy with `ns.InitDB`, then run `Farm.Prune`, `Board.Own` and `Board.Rows` for every activity.
  - Run a fake login with the copy as `CofferDB` and record one sale of an old tally entry (no `z`).
  - Check:
    - no error;
    - `db.farm` stays empty for old data;
    - `Query.View(db, { range = "all" })` totals are identical before and after;
    - each `Board` call takes under 20 ms.
- **Year check:** time `Board.Own` + `Board.Rows` over three characters × 30 dates × 5 activities × 10 zones, written with `Farm.Clock`. It must be under 20 ms on both Luas.
- **Before the PR:** merge `origin/main` in, run both suites, and grep the diff for the idea source's name (expect 0 hits).
- **The PR:** base `main`, titled `Leaderboard PR 1: the farming clock and your own board`. The body holds the in-game checklist below.

## In-game checklist (for the PR)

Load the branch: point the five `Interface\AddOns\Coffer` junctions at `C:\Users\Chris\Documents\GitHub\Coffer-leaderboard\Coffer`, then fully restart each client (exit and start the game again). The branch adds files to `Coffer.toc`, which the game reads only at startup, so a `/reload` would not load them. On each of the five clients:

- [ ] **Tabs:** at the smallest window size, all eight tabs sit inside the window, Board is last, and every label reads whole. If one is cut short, say which client: the fix would be a wider minimum window.
- [ ] **Farming puts you on the board:** farm one activity (herbs, ore, skins, fish or mobs) for at least 30 minutes.
  - Board shows you on that activity with `(you)`, your level and the zone you farmed in.
  - With less than 30 minutes you show greyed with `under 30 min`.
- [ ] **Selling raises the rate:** sell some of that loot to a vendor or on the auction house. Your gold per hour on Board goes up, and the hover lists the zone with its rate and time.
- [ ] **Caves and dungeons:**
  - herb or mine inside a cave: the time counts for the zone outside;
  - farm mobs across two floors of one dungeon: one place on the board.
- [ ] **Alts:** log onto an alt that has farmed, then back. Both show, each marked `(you)`, with their levels.
- [ ] **Dungeons:** farm mobs, take a portal into a dungeon, and keep killing. The time on either side of the loading screen joins up, with no new 5-minute lead-in.
- [ ] **The picker:** clicking the top line lists the five activities, and picking one switches the board.
- [ ] **The range buttons** grey out on Board and come back on other tabs.
- [ ] **No Lua errors** on Retail, Mists, Era, TBC Anniversary or Forever.
