# Accountant pack PR 4: Records and streaks — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Records tab with the best session, day, reset week, gold per hour, most gold and biggest AH sale, plus streaks of profitable days and profitable reset weeks, for the picked character(s) over all time.

**Architecture:** A pure data module, `Coffer/Records.lua`, works every record out when the tab is shown, from what Coffer already keeps: sessions and their `extraDays`, daily totals (`db.days`), the wealth rebuild (`Wealth.Model`) and the sales list (`db.sales`). The only new saved data is `db.records[char]`: a character's best session and best gold per hour, saved when a session folds into daily totals and beats them. `Coffer/RecordsTab.lua` adds a list tab and reads the reset weekday from the game.

**Tech Stack:** Lua 5.1 (WoW addon), tests on Lua 5.4 and Lua 5.1 (`tests/run.lua`, `tests/fake_wow.lua`, `tests/frame_stub.lua`).

**Spec:** `docs/superpowers/specs/2026-12-18-accountant-pack-design.md`: Part 4 (Records and streaks), "Deleting a character", "Testing" PR 4, "Docs".

## Global Constraints

- **Lua 5.1:** no `//`, `goto` or `table.unpack`.
- **Tests must pass on both Luas:**
  - Lua 5.4: `lua tests/run.lua`
  - Lua 5.1 in WSL: `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-accountant-records && lua5.1 tests/run.lua"`
- **Saved data:** everything stays in `CofferDB`, with no new saved variable and no schema version bump.
  - The one new table is `db.records[charKey] = { best = <kept>, rate = <kept> }`, where `<kept> = { earned, active, id, start, name, day }`.
  - It is made on first use.
- **Game APIs:**
  - Every game API is looked up before use.
  - Game calls go through `ns.Events.ask` on `ns.Events.api`, as elsewhere.
  - No `pcall` around Coffer's own code.
- **Window and files:** the window is built on first open, never at load. Line endings are LF, with two-space indent.
- **CHANGELOG:** user-visible changes go under `### Unreleased`, with no version bump.
- **Never name any other addon that ideas came from,** in code, comments, docs, commits or PRs.
- **Tests build their data through Coffer's own writers:** `Sessions.Begin/Record/Touch/Tick/Compact`, `Sales.Add`, `Wealth.Reading`, and logging in the fake world.
  - A literal table is allowed only where no writer makes that shape, such as a pooled legacy day or `db.chars[key].lastMoney`.
  - It must match what the writer would store.
- **Exact strings:**
  - The tab key is `"records"`, with the label `Records`, after Wealth on the bar.
  - The empty text is `No records yet.`
  - The record labels are `Best session`, `Best day`, `Best week`, `Best gold/hour`, `Most gold`, `Biggest AH sale`.
  - The streak labels are `Profitable days` and `Profitable weeks`.
  - A record with no data shows `-`.
- **Spec values:**
  - Best gold/hour needs at least 30 minutes (1800 s) of active time.
  - The region fallback is: Americas and Oceania Tuesday; Europe Wednesday; Korea, Taiwan and China Thursday; unknown Tuesday.
  - Records ignore the range buttons and follow the character picker.
- **Same totals everywhere:** "earned" and "cash net" must come from the same buckets and the same rules the Earned and Spent tabs use (Task 1 adds the shared helpers to `Query.lua`).

## Rulings already made (Claude's calls; listed in the PR)

1. **Earned** for a bucket is the sum of its activity cells, leaving out Other income (`income`) and Gear resold (`gear`, `gear*`), exactly as `Query.View`'s total. **Cash net** for a bucket is every cash cell except `transfer`, which equals `Query.View`'s `net`. Both live in `Query.lua` as `Query.Earned(bucket)` and `Query.CashNet(bucket)`, so the tabs can't drift apart.
2. **A record needs more than 0.** Best session, day, week and gold/hour need earned above 0. Most gold needs a wealth model with data. Biggest AH sale needs a sale with net above 0. Otherwise the line shows `-`.
3. **Ties: the earlier one keeps the record,** as a record stands until it is beaten. This applies to every record and to the longest streak.
4. **A played date** has a session bucket (its start date, or one of its `extraDays`) or an own daily total for the picked character(s). Pooled legacy days (several characters in one daily total) count only on All characters, as everywhere else.
5. **The reset weekday** comes from the game's countdown when there is one: the weekday of the local date of `now + seconds`, for 0 < seconds ≤ 7 days.
   - Otherwise it comes from the region's reset time, read in local time:
     - Americas (1): Tue 15:00 UTC;
     - Europe (3): Wed 04:00 UTC;
     - Korea (2), Taiwan (4) and China (5): Wed 23:00 UTC;
     - unknown: as Americas.
   - This gives the spec's weekdays in each region's own time zones. *It differs from the spec in one case:* an Oceanic player on a client without the countdown gets Wednesday, their local reset date, instead of Tuesday.
   - Retail, Mists and Forever have the countdown (installed addons call it there). Era and TBC Anniversary are expected to use the fallback.
6. **Calendar dates are counted by arithmetic** (a day serial from `"YYYYMMDD"`), not by `time()`/`date()`. Week grouping and walking dates are then independent of time zones and clock changes. Only "today" (`ns.DayKey(now)`) and the reset weekday read the clock.
7. **Saved bests at folding.** In `Sessions.Compact`, before a session is removed:
   - **Best session:** if the session's earned is above 0 and above its character's saved `best.earned`, it becomes `best`.
   - **Best gold/hour:** if its active time is at least 1800 s and its gold/hour is above the saved one's, it becomes `rate`.
   - Nothing else is ever saved.
   - A saved best is shown alongside live sessions, but can't be opened: its session is gone.
8. **Gold/hour** is `floor(earned * 3600 / active)`, the same as the Per hour card.
9. **Most gold** walks every date from the model's first date to today: the characters' gold plus the warband bank, as the Wealth tab shows for that picker. Today uses the gold now.
10. **Biggest AH sale** is the `db.sales` entry with the largest `d` for the picked character(s). An unmatched sale shows the name from its mail (`nm`).
11. **Clicking.**
    - Best session and Best gold/hour open their session when it is still kept, as History does. Opening one from Records is a small addition: the spec names only best session.
    - "< Back" returns to the tab the session was opened from (Records or History), through a new `UI.OpenSession(id, from)`.
12. **Layout.** It is a list tab (`lines`), in this order:
    - a grey first line `All time · <This character | All characters | name>`;
    - a grey `Records` heading, then the six records;
    - a grey `Streaks` heading, then the two streaks.

    Each record row has its label and a grey detail on the left and its value on the right. A streak row shows `current N` on the right and `longest M · <dates>` in grey on the left.
13. **Character names** show in record details on All characters only, as History does. A session's name, when it has one, shows in quotes.
14. **No cache.** Records are rebuilt on each window refresh, as the Wealth tab is. A year of data must take under 20 ms on both Luas, which is checked after the build.
    - Most gold asks for the warband bank on every date, so `Wealth.Model`'s `m.warband` finds its reading by binary search instead of scanning the readings from the first (Task 2).
15. **The tabs fit the window.** A seventh tab is more than the bottom edge holds at the smallest width: plain buttons are 90 px each, and the game's tab templates size each tab to its label and never shrink it.
    - When the tabs and the gaps between them are wider than the window less 24 px, every tab is capped at an equal share.
    - This is checked again on every resize.
    - Templated tabs get `PanelTemplates_TabResize(b, 0, nil, nil, share)` (its maximum width). Plain buttons get `SetWidth(share)`.
    - A label too long for its share is cut by the game, as on any narrow tab. It leaves room for the leaderboard tab later.

## Review Focus

1. **An alt's last session stays open** (Coffer closes it only when that alt logs in again). It must count with its recorded active time, never running on to now, and as played only on its own dates. Test in Task 2.
2. **A session over midnight.** Best session counts both dates together. Best day and the streaks count each date's own bucket. Test in Tasks 2 and 3.
3. **Clients without the countdown, `GetCurrentRegion` or either** (Era, TBC). There must be no error and the weekday falls back as in ruling 5. A countdown of 0, below 0, over 7 days or not a number is ignored. Tests in Tasks 1 and 4.
4. **A pooled legacy day.** On This character it is neither played nor counted; on All characters both. Test in Task 3.
5. **Deleting a character in settings** removes its saved records, and All characters stops counting it. Tests in Tasks 1 and 2.

---

### Task 1: Shared totals, reset weeks and saved bests

**Files:**
- Create: `Coffer/Records.lua`
- Modify:
  - `Coffer/Query.lua` (two helpers);
  - `Coffer/Sessions.lua` (`Compact` keeps bests);
  - `Coffer/Chars.lua` (`Delete` drops `db.records[key]`);
  - `Coffer/Coffer.toc` (`Records.lua` right after `Wealth.lua`);
  - `tests/fake_wow.lua` (FILES gains `"Records"` after `"Wealth"`);
  - `tests/run.lua` (FILES gains `"test_records"` after `"test_wealth"`).
- Test:
  - `tests/test_records.lua` (new);
  - `tests/test_query.lua`;
  - `tests/test_chars.lua`.

**Interfaces:**
- Produces:
  - `Query.Earned(bucket) -> copper` and `Query.CashNet(bucket) -> copper` (ruling 1). A bucket is a session, an `extraDays` bucket or a daily total.
  - `Records.Serial(day) -> integer` (days since 1970-01-01 for `"YYYYMMDD"`), `Records.DayOf(serial) -> "YYYYMMDD"`, and `Records.Weekday(day) -> 1..7` (1 = Sunday, as `date("*t").wday`).
  - `Records.ResetWday(seconds, region, now) -> 1..7` (ruling 5).
    - It uses the game's `date` looked up at call time (`_G.date`, else `os.date`), so tests can fix the zone.
    - The fallback reference instants are:
      - region 1 and unknown: `1797346800` (Tue 2026-12-15 15:00 UTC);
      - region 3: `1797393600` (Wed 2026-12-16 04:00 UTC);
      - regions 2, 4 and 5: `1797462000` (Wed 2026-12-16 23:00 UTC).
  - `Records.WeekStart(day, wday) -> "YYYYMMDD"`: the latest date on or before `day` whose weekday is `wday`.
  - `Records.Keep(db, s)`: ruling 7, called by `Sessions.Compact` (guarded `if ns.Records then`, so `test_sessions.lua`, which loads no Records, still runs).
    - It works out earned with `Query.Earned` over the session and its `extraDays`, and active time as `s.active` plus each extra bucket's `active`.
    - A kept entry is `{ earned, active, id, start, name, day }`, where `day` is `s.startDay`.

- [ ] **Step 1: Write the failing tests.** Start `tests/test_records.lua` like `tests/test_wealth.lua`:
  - load Core, Sessions, Query, Sales, Wealth and Records;
  - add the `at(day, hour, min)` helper;
  - add a writer-built `play` helper;
  - add a `zone(offsetHours, fn)` helper that swaps `_G.date` for `function(fmt, t) return os.date("!" .. fmt, (t or os.time()) + offsetHours * 3600) end` and restores it after `fn`, even on error (the `pcall` pattern of `test_query.lua`'s zone test).

```lua
-- A login of `char` at `hour` on `day`, active `mins` minutes, earning `earned` (a quest: an activity)
-- and spending `spent` (a repair). Built only through Coffer's writers.
local function play(db, char, day, hour, mins, earned, spent)
  local t = at(day, hour)
  local s = S.Begin(db, char, t, true, false)
  if earned then S.Record(db, s, { { t = t + 60, d = earned, cat = "quest", o = "quest" } }) end
  if spent then S.Record(db, s, { { t = t + 120, d = -spent, cat = "repair" } }) end
  for m = 5, mins or 0, 5 do S.Touch(s, t + m * 60, false) end
  return s
end
```

  Tests:
  - `records: calendar dates count across months and years`:
    - `DayOf(Serial("20261231") + 1) == "20270101"` and `DayOf(Serial("20240228") + 1) == "20240229"`;
    - `Weekday("20261215") == 3` and `Weekday("19700101") == 5`.
  - `records: the reset weekday comes from the game's countdown`, in `zone(0)` with `now = 1797336000` (Tue 12:00 UTC):
    - `ResetWday(3 * 3600, nil, now) == 3`;
    - `ResetWday(2 * 86400, 3, now) == 5` (the countdown wins over the region).
  - `records: without a countdown, the region gives the weekday in local time`:
    - `zone(-5)`: region 1 gives 3 and nil gives 3;
    - `zone(1)`: region 3 gives 4;
    - `zone(9)`: region 2 gives 5;
    - `zone(8)`: regions 4 and 5 give 5;
    - `zone(10)`: region 1 gives 4 (Oceania);
    - a countdown of `0`, `-5`, `8 * 86400` or `"x"` falls back to the region.
  - `records: reset weeks run from reset day to the day before the next`:
    - `WeekStart("20261215", 3) == "20261215"`;
    - `WeekStart("20261221", 3) == "20261215"`;
    - `WeekStart("20261222", 3) == "20261222"`;
    - `WeekStart("20261215", 4) == "20261209"`.
  - `records: a folding session keeps its character's best session and gold per hour`.
    - In `newdb()` (`ns.InitDB({})`), Ann plays these on dates more than 90 days before `later`:
      - A: earned 1000, 30 min;
      - B: earned 500, 60 min;
      - C: earned 2000, 10 min;
      - D: spent 50 only.
    - Then `S.Begin(db, "Ann-R", later, true, false)` and `S.Compact(db, later)`. Expect:
      - `db.records["Ann-R"].best` to be `{ earned = 2000, active = 600, id = C.id, start = C.start, day = C.startDay }`;
      - `.rate.id == A.id` (B is 500 g/h and A is 2000 g/h; C is under 30 min).
    - A second character with only spending gets no `db.records` entry.
    - A session named with `s.name = "Silk run"` keeps `name = "Silk run"`.
  - In `tests/test_query.lua`, `query: Earned and CashNet agree with the views`. One session records:
    - quest +500 (`o = "quest"`);
    - mail +100 (`cat = "mail"`, no `o`: Other income);
    - a gear sale +200 (`cat = "vendor"`, `o = "gear"`, `item = 765`, `n = 1`);
    - a repair −50;
    - a warband transfer −300 (`cat = "transfer"`, `ch = "warband"`).

    Expect `Q.Earned(s) == 500`, `Q.CashNet(s) == 750 == Q.View(db, {}).net` and `Q.Sessions(db)[1].earned == 500`.
  - In `tests/test_chars.lua`, `chars: deleting a character drops its saved records`. Fold a session of Alt through `S.Compact`, so `db.records.Alt` exists. Then `Chars.Delete(db, "Alt", "Main")` leaves `db.records.Alt == nil` and `db.records.Main` unchanged.
- [ ] **Step 2: Run the suite on Lua 5.4.** Expected: the new tests FAIL (`Records` is nil, and so are `Query.Earned` and `CashNet`).
- [ ] **Step 3: Implement.**
  - The `Query` helpers and `Records.lua`'s date functions, `ResetWday`, `WeekStart` and `Keep`.
  - The `Compact` hook, the `Chars.Delete` line, and the TOC, fake_wow and run.lua entries.
  - `Records.lua` header comment: "Pure: no frames, no game API". It reads the clock only through `date` looked up at call time, as `Wealth.lua` does.
- [ ] **Step 4: Run both suites.** Expected: all pass, 0 failed, on Lua 5.4 and 5.1.
- [ ] **Step 5: Commit:** `git commit -m "Records: shared earned and cash net, reset weeks, and bests kept when a session folds"`.

### Task 2: The records

**Files:**
- Modify: `Coffer/Records.lua`, `Coffer/Wealth.lua` (`m.warband` finds its reading by binary search, ruling 14; its behaviour and `test_wealth.lua` stay as they are)
- Test: `tests/test_records.lua`

**Interfaces:**
- Consumes:
  - Task 1's helpers;
  - `Wealth.Model(db, char)` (`m.first`, `m.gold(day) -> copper, byChar`, `m.warband(day)`);
  - `db.sales` entries `{ t, i, n, d, c, sid, nm? }`.
- Produces: `Records.View(db, opts) -> r`, where `opts = { char, now, resetWday }` (char nil means All characters; resetWday defaults to 3). The fields:
  - `r.session = { earned, active, id, char, start, name, day, kept }`, where `kept` is true when `db.sessions[id]` still exists;
  - `r.rate = { perHour, earned, active, id, char, start, name, day, kept }`;
  - `r.day = { earned, day }`;
  - `r.week = { earned, first, last }`: the reset week's first and last dates, `last = first + 6`;
  - `r.gold = { total, day, chars, warband }`, where `warband` is nil when there is no reading;
  - `r.sale`: the `db.sales` entry itself;
  - `r.resetWday`.

  Each record is nil when ruling 2 leaves it empty. Saved bests take `char` from their `db.records` key.

- [ ] **Step 1: Write the failing tests** (fixtures through `play`, `S.Record`, `Sales.Add`, `Wealth.Reading` and `S.Compact`):
  - `records: best session is the highest earned, saved bests included`:
    - Bob's live sessions earn 300 and 700;
    - Ann's session of 900 is folded (`S.Compact` more than 90 days later), and on All characters it wins with `kept == false` and `char == "Ann-R"`;
    - after `Chars.Delete(db, "Ann-R", "Bob-R")`, All characters shows Bob's 700 with `kept == true`;
    - a second session of 700, started later, doesn't take the record.
  - `records: earned is credited by pickup date and leaves out Other income and Gear resold`:
    - session A on Dec 14 runs 30 minutes and records nothing (its Silverleaf pickup is in the tally, not the cash);
    - session B on Dec 16 records the Silverleaf's sale (`cat = "vendor"`, `d = 400`, `o = "herbing"`, `s = A.id`, `item = 765`, `n = 1`) and mail +5000 with no `o`;
    - best session is A with 400, best day `"20261214"`, and the mail counts in neither.
  - `records: a session over midnight is one best session but two days`:
    - a session starts Dec 15 23:30, earning 300 at 23:40 and 500 at 00:20 on Dec 16, active across midnight;
    - best session 800;
    - best day `{ earned = 500, day = "20261216" }`.
  - `records: best day adds the characters together on All characters only`:
    - Ann 300 and Bob 400 on Dec 15, Ann 500 on Dec 16;
    - All characters gives `{ 700, "20261215" }`;
    - Ann gives `{ 500, "20261216" }`.
  - `records: best week follows the reset weekday`:
    - earned 300 on Mon Dec 14, 200 on Tue Dec 15, 200 on Wed Dec 16;
    - `resetWday = 3` gives `{ earned = 400, first = "20261215", last = "20261221" }`;
    - `resetWday = 4` gives `{ earned = 500, first = "20261209", last = "20261215" }`.
  - `records: best gold/hour needs 30 minutes`:
    - a 10-minute session earning 5000 is left out;
    - 60 minutes earning 3000 gives `perHour = 3000`;
    - 30 minutes earning 2000 gives `4000`, and wins;
    - with only the 10-minute session, `r.rate == nil`.
  - `records: an alt's open last session counts its recorded time only`:
    - Bob plays 30 minutes and never logs in again; Ann logs in 3 days later;
    - Bob's `rate.active == 1800`;
    - Bob's played dates hold only his own date (checked in Task 3's streak test).
  - `records: most gold is the richest date, warband included, today with gold now`:
    - Ann has `db.chars["Ann-R"] = { lastMoney = 10000 }`. Her sessions earn +3000 (quest) on Dec 14, spend −4000 (repair) on Dec 15 and earn +500 on Dec 16. `Wealth.Reading(db, 2000, at("20261215"))` is the only reading.
    - At now = Dec 17 noon, expect `r.gold = { total = 15500, day = "20261214", chars = 13500, warband = 2000 }`.
    - With a Dec 17 session earning +10000 and `lastMoney = 20000`, today wins at 22000 (`day = "20261217"`).
    - On All characters, a Bob with `lastMoney = 1000` and a Dec 14 session adds 1000 to that date.
  - `records: biggest AH sale is the largest single sale`:
    - via `Sales.Add`, Ann's sales are 2000 and 8800 and Bob's is 9000;
    - Ann gives 8800, All characters gives 9000;
    - an unmatched sale `{ nm = "Bolt of Silk", d = 9500 }` keeps its `nm`.
  - `records: nothing recorded leaves every record empty`. `Records.View(ns.InitDB({}), {})` has nil `session`, `rate`, `day`, `week`, `gold` and `sale`.
- [ ] **Step 2: Run on Lua 5.4.** Expected: FAIL (`Records.View` is nil).
- [ ] **Step 3: Implement `Records.View`.**
  - **Gather once:** one pass over `db.sessions` (sorted by `start`, then `id`, so ties go to the earlier) and `db.days`, gathering per date `{ earned, net }` and the per-session totals. Pooled days count only when `char` is nil.
  - **Most gold:** walk the serials from `m.first` to today.
- [ ] **Step 4: Run both suites.** Expected: all pass on Lua 5.4 and 5.1.
- [ ] **Step 5: Commit:** `git commit -m "Records: best session, day, reset week, gold per hour, most gold and biggest AH sale"`.

### Task 3: The streaks

**Files:**
- Modify: `Coffer/Records.lua`
- Test: `tests/test_records.lua`

**Interfaces:**
- Consumes: Task 2's per-date gathering (played dates with their cash net, by `Query.CashNet`).
- Produces: `r.days` and `r.weeks`, each `{ current, from, to, longest, first, last }`.
  - `from`/`to` are the current run's first and last date. For weeks, these are the weeks' first dates.
  - `first`/`last` are the longest run's. Both pairs are nil when the run is 0.
  - With no played date at all, `current = 0`, `longest = 0`, and `r.days.played = false` (also `r.weeks.played`).

**The rules** (spec, Streaks):
- A profitable date is a played date with cash net above 0.
- Days not played are skipped.
- A played date that isn't profitable breaks the run.
- **Current:**
  - If the last played date is today and today isn't profitable, the current run is the run through the last played date before today, still alive.
  - If the last played date is today and profitable, today counts.
  - If the last played date is before today, the current run ends at that date. It is 0 when that date lost.
- **Weeks:** the same rules over reset weeks (`Records.WeekStart`).
  - A week is played when any of its dates is played.
  - Its net is the sum of its played dates' nets.
  - "Today" becomes the week holding today.

- [ ] **Step 1: Write the failing tests:**
  - `records: days off neither count nor break a streak` (each date's net from `play`'s earned and spent):
    - profitable Dec 1, 2 and 4, with Dec 3 not played;
    - now is Dec 6;
    - expect `current = 3, from = "20261201", to = "20261204"` and `longest = 3`.
  - `records: a losing played day breaks it`:
    - +, +, − (spending more than earning), +, on Dec 1-4;
    - expect `longest = 2, first = "20261201", last = "20261202"`, `current = 1`.
  - `records: transfers are left out of a day's net`:
    - a day with a warband withdrawal +5000 and a repair −10 loses (net −10);
    - a day with only a mail from another player (+100) is profitable.
  - `records: today counts once it is profitable`:
    - profitable Dec 1-2, then today Dec 3 with only spending: current 2, `to = "20261202"`;
    - then today earns more than it spent (record more income): current 3.
  - `records: the last played day losing ends the current streak`:
    - profitable Dec 1-2, losing Dec 3, now Dec 5;
    - current 0, longest 2.
  - `records: ties keep the earlier longest streak`:
    - two runs of 2 separated by a loss;
    - `first` is the first run's.
  - `records: a pooled legacy day counts on All characters only`.
    - One literal `db.days["20261110"] = { day = "20261110", chars = { ["Ann-R"] = true, ["Bob-R"] = true }, cash = { ["in"] = { quest = { ["-"] = { [0] = { 300, 1 } } } } }, activity = {}, active = 0 }`, the shape `Sessions.Compact` stores. Ann is profitable Nov 9 and 11, and now is Nov 12.
    - All characters: current 3.
    - Ann: current 2 (Nov 10 is not one of Ann's played dates).
  - `records: an alt's open last session is played on its own date only`, continuing Task 2's fixture. Bob's `r.days.to` is his session's date.
  - `records: the weekly streak counts profitable reset weeks`:
    - with `resetWday = 3`, profitable weeks starting Nov 24, Dec 1 and Dec 15 (Dec 8 not played), and the week of Dec 22 with only spending today (Dec 22);
    - expect `r.weeks.current = 3, from = "20261124", to = "20261215"`.
  - `records: no play leaves both streaks at 0`. Expect `{ current = 0, longest = 0, played = false }`.
- [ ] **Step 2: Run on Lua 5.4.** Expected: FAIL (`r.days` is nil).
- [ ] **Step 3: Implement** the streak walk once over the sorted played dates (and once over weeks), with the rules above.
- [ ] **Step 4: Run both suites.** Expected: all pass on both Luas.
- [ ] **Step 5: Commit:** `git commit -m "Records: profitable day and reset week streaks, current and longest"`.

### Task 4: The Records tab, opening a session, docs

**Files:**
- Create: `Coffer/RecordsTab.lua`
- Modify:
  - `Coffer/UI.lua`: `UI.OpenSession(id, from)`, used by History's click too; `UI.WhoLabel(who)` exposing the local `whoLabel`; the Back button returning to `cur.from or "history"`;
  - `Coffer/Coffer.toc` (`RecordsTab.lua` right after `WealthTab.lua`);
  - `README.md`;
  - `CHANGELOG.md`.
- Test: `tests/test_frame.lua`

**Interfaces:**
- Consumes:
  - `Records.View`;
  - `Records.ResetWday`;
  - `UI.AddTab({ key, label, empty, lines })`, with lines `{ kind = "row", text, right, tip, click }` and grey `{ text }` lines;
  - `UI.Coin`, `UI.ItemText`, `UI.Duration`, `ns.state.charKey`.
- Produces:
  - `UI.OpenSession(id, from)` sets the session, the `earned` tab, cleared `expanded` and `logLimit`, `cur.from = from`, and scroll 0, then refreshes.
  - "< Back" clears the session and shows `cur.from` (default `"history"`) through `saveChoice`. That path must clear `sessionID` for any tab, not only History.

- [ ] **Step 1: Write the failing frame tests**, in a `recordsWorld(fn)` built like `wealthWorld`:
  - the fake world logs in;
  - extra sessions are written through `ns.Sessions`;
  - a sale goes through `ns.Sales.Add`;
  - the tab opens with `UI.state.tab = "records"`.

  Tests:
  - `frame: the Records tab lists the records and streaks`:
    - tab bar index 7 reads `Records`;
    - row 1 reads `All time · All characters`;
    - rows include `Records`, `Best session`, `Best day`, `Best week`, `Best gold/hour`, `Most gold`, `Biggest AH sale`, `Streaks`, `Profitable days`, `Profitable weeks`;
    - Best day's right text is `UI.Coin(<its earned>)`;
    - a record with no data has right text `-`;
    - the Profitable days row's right text starts with `current `.
  - `frame: records ignore the range buttons`: `Best day`'s right text is the same on `session` and `all`.
  - `frame: the tabs fit the window at its smallest`, on the plain-button branch (the fake client):
    - after `UI.Toggle()` and a resize to `UI.SIZE.minW`, the last tab's right edge (the first tab's left offset plus the widths and gaps) is within `UI.SIZE.minW - 12`;
    - at 900 px every tab is back to 90 px.
  - `frame: clicking the best session opens it, and Back returns to Records`:
    - after the click, `UI.state.sessionID == <id>` and `UI.state.tab == "earned"`;
    - after `UI.frame.back`'s OnClick, `UI.state.tab == "records"` and `UI.state.sessionID == nil`.
    - From History, Back still returns to `"history"`.
  - `frame: the reset weekday comes from the game's countdown, else the region`:
    - set `w.api.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 2 * 86400 end }`. The Best week tip names the weekday of `os.date("*t", w.api.time() + 2 * 86400)` (the test works the name out the same way, so it holds in any time zone);
    - with neither API there is no error, and the tip names the weekday of `os.date("*t", 1797346800)`.
- [ ] **Step 2: Run on Lua 5.4.** Expected: FAIL (no `records` tab).
- [ ] **Step 3: Implement `RecordsTab.lua`** (lines per ruling 12).
  - **Values:**
    - money as `UI.Coin`;
    - gold/hour as `UI.Coin(perHour) .. "/h"`;
    - streaks as `current N` (`-` when nothing was played).
  - **Details:**
    - dates as `%b %d`;
    - a week as `Dec 15-21`, or `Nov 30-Dec 06` across months;
    - best session: `date · name-without-realm (All characters only) · "session name"`;
    - gold/hour: the date and `UI.Duration(active)`;
    - most gold: its date;
    - biggest sale: `item ×n · date` (the item name from `UI.ItemText`, else `nm`, else `Unknown item`);
    - streak: `longest M · first-last` (for weeks, the last week's last date).
  - **Tips:**
    - each row's full detail;
    - the reset weekday's name on Best week and Profitable weeks (`Weeks start on Tuesday, the weekly reset.`);
    - `Days you didn't play are skipped.` on Profitable days;
    - `Click to open the session.` on a kept session, `Its session is in the daily totals now.` on a saved one.
  - **Reset weekday:** read each draw from `ns.Events.api` through `ns.Events.ask` (`C_DateAndTime.GetSecondsUntilWeeklyReset`, `GetCurrentRegion`, each feature-detected).
  - **UI changes:** `UI.OpenSession`, `UI.WhoLabel`, the Back change, and the tabs fitting the window (ruling 15), run after the tab bar is built and in the window's `OnSizeChanged` handler next to `placeCards`.
  - **README:** a Records bullet after Wealth in "The window". It covers:
    - what each record is;
    - that records ignore the range and follow the character picker;
    - earned, without Other income or Gear resold;
    - reset weeks, and how the reset day is found;
    - the streak rules;
    - that best session and gold/hour keep their best when old sessions are archived.
  - **CHANGELOG:** under Unreleased, after the Wealth line: `- A Records tab: your best session, day, reset week and gold per hour, your most gold and biggest auction sale, and streaks of profitable days and reset weeks`.
- [ ] **Step 4: Run both suites.** Expected: all pass on Lua 5.4 and 5.1.
- [ ] **Step 5: Commit:** `git commit -m "Records tab: records and streaks for the picked characters, the best session a click away"`.

---

## After the tasks (controller)

- **Read-only real-save check:** take fresh read-only copies of all five clients' saves into the scratchpad, and never touch the live files. The 12-18 copies predate `db.warbandGold`, so they would never run the warband path. Run `Records.View` for each save, for every character and All characters. Check:
  - each record against an independent sum over the same buckets;
  - no error;
  - under 20 ms.
- **Year check:** time the synthetic year from PR 3 (3 characters × 366 dates, 270 sessions, 829 folded days), built through the writers, with a warband reading on most dates (each login and bank visit writes one on Retail and Forever). It must be under 20 ms on both Luas.
- **Before the PR:** merge `origin/main` in, and grep for idea-source names (expect 0).

## In-game checklist (for the PR)

Load the branch: `git -C C:\Users\Chris\Documents\GitHub\Coffer switch --detach origin/feat/accountant-records`, then `/reload`. On each of the five clients:

- [ ] **Tab fit:** at the smallest window size (drag the corner in all the way), all seven tabs sit inside the window's width and every label is readable or cleanly cut.
- [ ] **Tab fit after a reopen:** with the window as small as it goes, close and reopen it: the tabs still fit. Then `/reload`: they still fit.
- [ ] **The tab:** Records sits after Wealth on the bar. Its first line says `All time · This character` and follows the picker. Switching Session, Today, Week or All time doesn't change it, while the cards still follow the range.
- [ ] **The records look plausible:**
  - Clicking Best session opens the session its detail names (the date, and the name when it has one). History lists only the latest sessions, newest first, so it may not show it.
  - On a day that sets a new best, Best day shows today, and its figure is Today's Earned card less Other income and Gear resold.
  - Best week spans reset day to the day before the next.
- [ ] **Best week's tip names the right reset weekday:** Tuesday in the Americas, Wednesday in Europe.
  - On Era and TBC, first run `/dump C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset and C_DateAndTime.GetSecondsUntilWeeklyReset()`. A number means the game's countdown runs there; nil means Coffer uses the region.
- [ ] **Clicking:** clicking Best session (and Best gold/hour) opens the session, and Back returns to Records.
- [ ] **Most gold** is at least the Wealth tab's highest bar on All time, and equal to it while All time has 60 dates or fewer (past 60 dates the bars are weekly). **Biggest AH sale** matches the AH Sales tab.
- [ ] **Profitable days:** a day of spending only, today, leaves the current streak as it was.
- [ ] **No Lua errors** on any client: Retail, Mists, Era, TBC Anniversary, Forever.
