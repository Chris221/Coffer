# Accountant pack PR 3: Wealth — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Wealth tab that graphs the characters' gold over the window's range as stacked bars, with the warband bank on top where the game reports its balance.

**Architecture:** A pure data module, `Coffer/Wealth.lua`, works each character's gold backward from its gold now (`char.lastMoney`) through the cash Coffer already recorded: by date from the sessions and daily totals, and by hour from the 30-day log. The warband bank's balance is read in game once in a while (`Events.lua`) and saved one number a day; days between readings follow the warband transfers Coffer recorded. A new tab file, `Coffer/WealthTab.lua`, draws the bars in its own panel, which `UI.lua` shows in place of the list.

**Tech Stack:** Lua 5.1 (WoW addon), tests on Lua 5.4 and Lua 5.1 (`tests/run.lua`, `tests/fake_wow.lua`, `tests/frame_stub.lua`).

**Spec:** `docs/superpowers/specs/2026-12-18-accountant-pack-design.md` — Part 3 (Wealth), "Deleting a character", "Testing" PR 3, "Docs".

## Global Constraints

- Lua 5.1: no `//`, `goto` or `table.unpack`. Tests pass on Lua 5.4 (`lua tests/run.lua`) and on Lua 5.1 in WSL (`MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-accountant-wealth && lua5.1 tests/run.lua"`).
- Everything stays in `CofferDB`. No new saved variable, no schema version bump. New: `db.warbandGold[day] = copper` (day as `ns.DayKey`, `"YYYYMMDD"`).
- Every game API is looked up before use (feature detection). No `pcall` around Coffer's own code; game calls go through `E.ask`, as elsewhere in `Events.lua`.
- The window is built on first open, never at load. Line endings LF, two-space indent.
- User-visible changes go under `### Unreleased` in `CHANGELOG.md`; no version bump.
- Never name, in code, comments, docs, commits or PRs, any other addon that ideas came from.
- Exact strings: the tab key `"wealth"`, label `Wealth`, after AH Sales on the bar; empty text `No gold history yet.`
- Points per range (spec): Session and Today one per hour (Today to now); Week one per date (7); All time one per date, or one per 7 days ending today when there are more than 60 dates. Days with no login keep the previous day's gold.
- Totals must come from the same daily totals the Earned and Spent tabs use (sessions, their `extraDays`, `db.days`); the hourly points use the log (`db.events`) only inside one date.
- `db.warbandGold` belongs to the account: `Chars.Delete` leaves it alone.

## Rulings already made (Claude's calls; listed in the PR)

1. **A day without a warband reading** uses the first reading after it, going back through the warband transfers in between (`W(D) = W(R) + Σ d of warband cells on dates after D up to R`). With no reading after it, it uses the last reading before it, going forward (`W(D) = W(R) − Σ d after R up to D`). The cells are all characters' (the bank is the account's), whatever the character picker says.
2. **A character's gold never shows below zero.** A rebuilt value under zero (some records missing) shows 0.
3. **Pooled legacy days** (one daily total for several characters) are subtracted on All characters only, and start no character's history.
4. **A character is counted from its first date** (its earliest session or own daily total). All characters starts at the earliest of those.
5. **Hourly points** show the gold at the end of each hour; the last one shows it now, or at the session's end. Within a date, the log's entries give the hours: `gold(T) = gold at the end of T's date − Σ d of that date's log entries after T`. A date older than the log shows its end-of-day gold for every hour. An hour belongs to the date it starts on.
6. **Session on All characters** shows the hours of the newest picked session (the one that started last), with every character's gold summed. An opened past session shows its own hours.
7. **The change in the sub line** is the last bar's total minus the first bar's. *Amended in the build: it runs from the gold at the start of the range (before the first date, or at the first hour's start), since the first bar is the gold at the end of its hour or date and its own change was left out.*
8. **Scale:** `low`/`high` are the bars' lowest and highest totals. `pad = floor((high − low) / 5)`, or `floor(high / 20)` when they're equal. The axis runs from `max(0, low − pad)` to `high`, and the top is always at least one copper above the bottom.
9. **Week** starts at the later of today − 6 and the first date with data, so a new character has fewer than 7 bars.
10. **Labels:** a date point `Dec 16`; a weekly point `Dec 18` with the hover title `Week to Dec 18`; an hourly point `14:00` with the hover title `Dec 18 14:00`.
11. **`db.warbandGold` is made on the first reading,** so clients with no warband bank keep no empty table.
12. **A tab can draw in its own panel:** `UI.AddTab`'s `def` may carry `draw(ctx, panel)`, which returns the text for the line under the cards (or nil to keep the usual one). `UI.lua` hides the list and shows that tab's panel, built the first time the tab shows.
13. **No cache:** the series is rebuilt on each window refresh (already throttled, and ticked every 30 s); resizing re-lays out the last series without rebuilding it. The real-data check below must show All time under 20 ms with a year of data.

## Review Focus

1. A rebuild that dips below zero (records missing) shows 0 for that character, never a negative bar. Test in Task 1.
2. A character with sessions but no `lastMoney` is left out with all its cash, so All characters isn't skewed by cash with no gold behind it. Test in Task 1.
3. Clients without the warband API (Era, TBC, perhaps Mists), and a nil, negative or non-number read: nothing is saved, there is no layer, and the sub line has no warband part. Tests in Tasks 2 and 3.
4. An opened past session older than the 30-day log: its hours show the date's end-of-day gold, flat, with no error. Test in Task 2.
5. Many bars at the smallest width (60 bars in a 520 px window) never get narrower than 1 px, and resizing re-lays out the bars. Test in Task 4.

---

### Task 1: The daily rebuild and the warband layer

**Files:**
- Create: `Coffer/Wealth.lua`
- Modify: `Coffer/Coffer.toc` (`Wealth.lua` right after `Sales.lua`), `tests/fake_wow.lua` (FILES gains `"Wealth"` after `"Sales"`), `tests/run.lua` (FILES gains `"test_wealth"`)
- Test: `tests/test_wealth.lua` (new)

**Interfaces:**
- Produces:
  - `Wealth.Reading(db, copper, t)`: saves `db.warbandGold[ns.DayKey(t)] = copper` when `copper` is a number ≥ 0, creating the table on first use. Anything else is ignored. A later reading of the same date replaces the earlier one.
  - `Wealth.Model(db, char) -> m` (`char` nil means All characters):
    - `m.first`: the first date with data in scope (`"YYYYMMDD"`), or nil when there is none.
    - `m.gold(day) -> copper | nil, byChar`: the characters' gold at the end of `day`, or nil before `m.first`. `byChar[key] = copper` for each counted character.
    - `m.warband(day) -> copper | nil`: the warband bank at the end of `day`; nil when there was never a reading.
    - `m.hasWarband`: true when there is at least one reading.

- [ ] **Step 1: Write the failing tests** in `tests/test_wealth.lua`. Load Core, Sessions, Query and Wealth, in the style of `tests/test_sales.lua`. Use these helpers (out cells hold negative copper, as Coffer stores them):

```lua
local function at(day, hour, min)  -- local time on a "YYYYMMDD" date
  return os.time({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                   day = tonumber(day:sub(7, 8)), hour = hour or 12, min = min or 0 })
end
local NOW = at("20261218", 15, 20)
local function newdb() return ns.InitDB({}) end
local function cash(cells)  -- { { dir, cat, ch, copper }, ... }
  local c = {}
  for _, x in ipairs(cells) do
    c[x[1]] = c[x[1]] or {}
    c[x[1]][x[2]] = c[x[1]][x[2]] or {}
    c[x[1]][x[2]][x[3]] = c[x[1]][x[2]][x[3]] or {}
    local e = c[x[1]][x[2]][x[3]][0] or { 0, 0 }
    e[1], e[2] = e[1] + x[4], e[2] + 1
    c[x[1]][x[2]][x[3]][0] = e
  end
  return c
end
local function session(db, id, char, day, cells)
  db.sessions[id] = { id = id, char = char, start = at(day, 12), startDay = day, ["end"] = at(day, 13),
                      cash = cash(cells), activity = {} }
end
local function folded(db, day, char, cells)
  db.days[day .. ":" .. char] = { day = day, chars = { [char] = true }, cash = cash(cells), activity = {} }
end
```

Tests (names and asserts):
- `wealth: a character's gold at the end of each date, back from its gold now`. Ann has `lastMoney = 10000`. A folded day on 16 is `in other 3000`. A session on 17 is `in ah 2000` and `out repair -500`. A session on 18 is `out transfer warband -1000`. Assert:
  - `m.first == "20261216"`;
  - `m.gold("20261218") == 10000`, `m.gold("20261217") == 11000`, `m.gold("20261216") == 9500`;
  - `m.gold("20261215") == nil`.

  Then give the session on 17 an `extraDays["20261218"]` bucket of `in other 250` ("the first fixture with its extra day"), and assert the 18th stays 10000, the 17th becomes 10750 and the 16th 9250.
- `wealth: gold mailed between characters leaves one and reaches the other`. Ann has 4000 and Bob 1600, and each has an empty session on 16. Ann's session on 17 is `out transfer mail -600`; Bob's on 18 is `in transfer mail 600`. For All characters, assert:
  - `{ m.gold("20261218") } == { 5600, { ["Ann-Realm"] = 4000, ["Bob-Realm"] = 1600 } }`;
  - `m.gold("20261217") == 5000`;
  - `m.gold("20261216") == 5600`.
- `wealth: All characters adds them up; a pooled day counts only there`. Ann has 10000 and a session on 16 of `in other 3000`. Bob has 5000 and a session on 17 of `in other 2000`. The pooled day `db.days["20261217"] = { day = "20261217", chars = { ["Ann-Realm"] = true, ["Bob-Realm"] = true }, cash = cash({ { "in", "other", "other", 700 } }), activity = {} }`. Assert:
  - All characters: `first == "20261216"`, `gold("20261217") == 15000`, `gold("20261216") == 9300`;
  - Ann alone: `gold("20261216") == 10000`.
- `wealth: a character with no gold known is left out with its cash`. Ann has `lastMoney = 1000` and a session on 17 of `in other 100`. Cat has `{}` and a session on 17 of `in other 5000`. Assert:
  - All characters: `gold("20261217") == 1000`;
  - `ns.Wealth.Model(db, "Cat-Realm").first == nil`.
- `wealth: gold never shows below zero`. Dee has `lastMoney = 100`, a session on 17 of `out repair -300`, and one on 18 of `in other 500`. Assert `gold("20261218") == 100` and `gold("20261217") == 0`.
- `wealth: the warband bank from its readings and the transfers between`. Ann has `lastMoney = 0` and sessions on 16 (empty), 17 (`out transfer warband -1000`) and 18 (`in transfer warband 400`). With `Reading(db, 50000, at("20261216", 9))`, assert:
  - `hasWarband == true`;
  - `warband("20261216") == 50000`, `warband("20261217") == 51000`, `warband("20261218") == 50600`.

  Add `Reading(db, 60000, at("20261218", 20))` and assert `warband("20261217") == 60400` and `warband("20261215") == 50000`. Add Bob with `lastMoney = 0` and a session on 18 of `out transfer warband -2000`; `ns.Wealth.Model(db, "Ann-Realm").warband("20261217")` becomes `58400`, because the bank is the account's.
- `wealth: no reading, no warband layer`. Assert `hasWarband == false`, `warband("20261218") == nil` and `db.warbandGold == nil`.
- `wealth: a reading must be a number of copper`. `Reading` with `nil`, `-5` and `"12"` leaves `db.warbandGold` nil. `Reading(db, 1, t)` then `Reading(db, 2, t + 60)` leaves `db.warbandGold[ns.DayKey(t)] == 2`.

- [ ] **Step 2: Run to see them fail.** Run `lua tests/run.lua test_wealth`. Expected: FAIL with `attempt to index ... Wealth` (a nil value).

- [ ] **Step 3: Implement `Wealth.Reading` and `Wealth.Model` in `Coffer/Wealth.lua`.**
  - One pass over `db.sessions` (each session's own bucket on `startDay`, plus `extraDays`) and `db.days` (`d.day or key`). It builds the net cash per date per character, plus the pooled days' net.
  - A bucket's net is the sum of every `cash[dir][cat][ch][item][1]`.
  - Only characters with a number `db.chars[key].lastMoney` count.
  - Warband nets per date are the `cash[dir].transfer.warband` cells of every bucket.
  - `m.gold(day)` counts a character only from its own first date (ruling 4). It subtracts the pooled nets after `day` on All characters only (ruling 3) and clamps each character at 0 (ruling 2).
  - Warband follows ruling 1. Days compare as strings (`"YYYYMMDD"`).

- [ ] **Step 4: Run both suites.** Run `lua tests/run.lua` and the Lua 5.1 command. Expected: `0 failed` on both.

- [ ] **Step 5: Commit** `Coffer/Wealth.lua`, `Coffer/Coffer.toc`, `tests/fake_wow.lua`, `tests/run.lua` and `tests/test_wealth.lua` with `git commit -m "Wealth: each character's gold by date, worked back from its gold now, and the warband bank from its readings" -- <paths>`.

---

### Task 2: Points for each range

**Files:**
- Modify: `Coffer/Wealth.lua`
- Test: `tests/test_wealth.lua`

**Interfaces:**
- Consumes: `Wealth.Model` (Task 1); `ns.Query.Select(db, opts)` → `sel.ids` (the picked sessions for the session range and `sessionID`).
- Produces:
  - `Wealth.Series(db, opts) -> series`, with `opts = { range, char, sessionID, now }` and `now` defaulting to the game's `time()`, else `os.time()`. The result is `series = { points, total, warband, change, hasWarband }`:
    - `points[i] = { label, title, chars, warband, total, byChar }`, where `total = chars + (warband or 0)`;
    - `total`, `warband` and `change` describe the last point (ruling 7);
    - with no data in scope, `points = {}`.
  - `Wealth.Scale(points) -> bottom, top, low, high` (ruling 8).
  - `Wealth.SubText(series) -> string`: `"Now " .. Money(total) .. " · warband " .. Money(warband) .. " · " .. sign .. Money(abs(change)) .. " this period"`. `Money` is `ns.Format.Money`, `sign` is `"+"` for a change ≥ 0 and `"-"` below. The warband part is left out when the series has no layer.

- [ ] **Step 1: Write the failing tests**, reusing Task 1's helpers.
  - `wealth: Week has one point per date from the first date`. Use the first Task 1 fixture with its extra day, `range = "week"`, `char = "Ann-Realm"` and `now = NOW`. Assert:
    - labels `{ "Dec 16", "Dec 17", "Dec 18" }` and totals `{ 9250, 10750, 10000 }`;
    - `series.total == 10000` and `series.change == 750`.

    Add a session on `20261201` and assert 7 points from `"Dec 12"`.
  - `wealth: a day with no login keeps the day before`. Sessions on 16 (`in other 300`) and 18 (`in other 200`), with `lastMoney = 1000`. Assert Week totals `{ 800, 800, 1000 }`.
  - `wealth: All time turns weekly past 60 dates`. Sessions on the dates 70 days and 0 days before 18 Dec (use `os.date("%Y%m%d", NOW - 70 * 86400)`; check the date string, not raw seconds, across a clock change). Assert:
    - 11 points, the last with label `"Dec 18"` and title `"Week to Dec 18"`;
    - with the first session 59 days back instead, 60 points with titles equal to their labels.
  - `wealth: Today has one point per hour, from the log`.
    - Setup: Ann has `lastMoney = 10000`, a closed session 1 on 18 Dec (09:00 to 11:00) and an open session 2 started at 13:20 (`db.open["Ann-Realm"] = 2`, no `end`), both with empty cash. `db.events = { { t = at("20261218", 10, 30), d = 200, sid = 1 }, { t = at("20261218", 14, 10), d = -50, sid = 2 } }`.
    - With `range = "today"` and `now = NOW`, assert 16 points, labels `"00:00"` … `"15:00"`.
    - Totals: `points[1].total == 9850`, `points[11].total == 10050`, `points[14].total == 10050`, `points[15].total == 10000`, `points[16].total == 10000`.
    - `points[11].title == "Dec 18 10:00"`.
  - `wealth: Session has the session's hours`. The same world with `range = "session"`: 3 points, totals `{ 10050, 10000, 10000 }`. With session 2 closed (`end = at("20261218", 14, 50)`, `db.open` cleared) and `sessionID = 2`: 2 points, totals `{ 10050, 10000 }`.
  - `wealth: a session older than the log shows its date's end-of-day gold`. Ann has a session on `20261101` (`in other 400`, ended), an empty one on 18 Dec, `lastMoney = 1000` and no log entries. With `sessionID` on the old one, every point's total is `1000`, and there is no error.
  - `wealth: the warband layer in the points`. With the no-login fixture, one reading of 50000 on 18 Dec and Week: each point has `warband == 50000`, `total == chars + 50000`, and `series.hasWarband == true`. With no reading: `warband == nil` and `total == chars`.
  - `wealth: All characters points carry each character's gold`. In Week with the mail fixture: `points[3].byChar == { ["Ann-Realm"] = 4000, ["Bob-Realm"] = 1600 }`.
  - `wealth: the scale sits a little below the lowest total`:
    - `Scale({ { total = 950000 }, { total = 982000 } })` returns `943600, 982000, 950000, 982000`;
    - `Scale({ { total = 5000 }, { total = 5000 } })` returns `4750, 5000, 5000, 5000`;
    - `Scale({ { total = 0 } })` returns `0, 1, 0, 0`.
  - `wealth: the sub line`. The expected text is built with `ns.Format.Money`:
    - `{ total = 982000, warband = 200000, change = 32000, hasWarband = true }` gives `"Now " .. M(982000) .. " · warband " .. M(200000) .. " · +" .. M(32000) .. " this period"`;
    - without the layer and with `change = -5000`: `"Now " .. M(982000) .. " · -" .. M(5000) .. " this period"`.
  - `wealth: nothing in scope gives no points`. An empty db gives `#series.points == 0`.

- [ ] **Step 2: Run to see them fail.** Run `lua tests/run.lua test_wealth`. Expected: FAIL with `attempt to call ... Series` (a nil value).

- [ ] **Step 3: Implement `Wealth.Series`, `Wealth.Scale` and `Wealth.SubText`.**
  - **Dates** step by `time({ year, month, day = day + i, hour = 12 })`, as `Query`'s week range does. Look up `date`/`time` at call time, falling back to `os.date`/`os.time`, as `Query` does.
  - **Hours** start at local hour boundaries (`date("*t")` with `min = 0, sec = 0`) and step by 3600 (ruling 5).
  - **Log entries** count for a character through `db.sessions[ev.sid].char`. Entries whose session is gone are skipped.
  - **Warband by the hour:** the end-of-date warband value plus the `cat == "transfer" and ch == "warband"` entries after `T` on that date.
  - **Session range:** use `sel.ids`, the newest start (ruling 6). The session's stop is `s["end"]`, else `now` when it is open (`db.open[s.char] == s.id`), else `s.last or s.start`.

- [ ] **Step 4: Run both suites.** Expected: `0 failed` on both.

- [ ] **Step 5: Commit** with `git commit -m "Wealth: the points for each range, the scale and the sub line" -- Coffer/Wealth.lua tests/test_wealth.lua`.

---

### Task 3: Reading the warband bank in game

**Files:**
- Modify: `Coffer/Events.lua`, `tests/fake_wow.lua`
- Test: `tests/test_events.lua`

**Interfaces:**
- Consumes: `Wealth.Reading(db, copper, t)` (Task 1).
- Produces: `db.warbandGold` fills in game on Retail and Forever (and wherever else the API exists).

- [ ] **Step 1: Give the fake world the API, then write the failing tests.**
  - **Fake world:** in `new_world`, the `forever` and `retail` clients' `C_Bank` gains `FetchDepositedMoney = function(kind) if kind == api.Enum.BankType.Account then return w.warbandMoney end end`. `w.warbandMoney` is nil unless a test sets it.
  - **Tests** in `tests/test_events.lua`, in its existing style:
    - `events: the warband bank is read at login, on ACCOUNT_MONEY and at the bank`. On a Retail world with `w.warbandMoney = 123456`, log in: `db.warbandGold[today] == 123456`. Set `w.warbandMoney = 200000` and fire `ACCOUNT_MONEY`: it is 200000. Set 210000 and fire `BANKFRAME_OPENED`: it is 210000. Repeat the login part on Forever.
    - `events: no warband bank, no reading`. On an Era world and a TBC world, log in and fire `ACCOUNT_MONEY`: `db.warbandGold == nil`, and there is no error.
    - `events: a missing balance is not saved`. On Retail with `w.warbandMoney = nil`, log in: `db.warbandGold == nil`.

- [ ] **Step 2: Run to see them fail.** Run `lua tests/run.lua test_events`. Expected: the first test FAILS (`db.warbandGold` is nil).

- [ ] **Step 3: Implement it in `Coffer/Events.lua`.**
  - Add one local `readWarband(d)`. It looks up `api.C_Bank`, `api.C_Bank.FetchDepositedMoney` and `api.Enum.BankType.Account`, returning when any is missing. It reads with `tonumber(ask(...))` and saves with `ns.Wealth.Reading(d, copper, epoch())`.
  - Call it in `PLAYER_ENTERING_WORLD` right after the login money check, and in `BANKFRAME_OPENED`.
  - Add `handlers.ACCOUNT_MONEY`: read, then `ns.UI.Refresh()` when the window is shown, as `tick` does. `E.Wire` already registers every handler through `pcall`, so clients without the event are fine.

- [ ] **Step 4: Run both suites.** Expected: `0 failed` on both.

- [ ] **Step 5: Commit** with `git commit -m "Wealth: read the warband bank's gold at login, when it changes and at the bank" -- Coffer/Events.lua tests/fake_wow.lua tests/test_events.lua`.

---

### Task 4: The Wealth tab, and docs

**Files:**
- Create: `Coffer/WealthTab.lua`
- Modify: `Coffer/UI.lua` (tabs with a panel), `Coffer/Coffer.toc` (`WealthTab.lua` right after `SalesTab.lua`), `README.md`, `CHANGELOG.md`
- Test: `tests/test_frame.lua`

**Interfaces:**
- Consumes: `Wealth.Series`, `Wealth.Scale`, `Wealth.SubText` (Task 2); `UI.Coin`; `ctx = { db, char, range, sessionID, view, state }`.
- Produces: `UI.AddTab` accepts `def.draw(ctx, panel) -> subText | nil` (ruling 12).

- [ ] **Step 1: Write the failing frame tests** in `tests/test_frame.lua`.
  - **Loader:** `loadWealth(w)` loads what `loadSales(w)` loads, then `Coffer/WealthTab.lua`, so Wealth is `tabBar[6]`.
  - **Fixture:** build the db directly. The current character has `lastMoney` and today's session; Bob has `lastMoney` and an older session; there is one `db.warbandGold` reading today.
  - **Tests:**
    - `frame: the Wealth tab draws one bar per point and its sub line`. On Week:
      - the list's scroll frame is hidden and the panel shown;
      - the number of shown bars equals `#ns.Wealth.Series(db, { range = "week", char = ... }).points`;
      - `f.sub`'s text equals `ns.Wealth.SubText(series)`.
    - `frame: hovering a bar shows its date, total, warband and characters`. Replace `GameTooltip` with a recorder for `SetOwner`, `SetText`, `AddLine` and `Show`. On All characters, fire the last bar's `OnEnter`. The recorded text holds:
      - the point's title;
      - `"Total " .. UI.Coin(total)`;
      - `"Warband bank " .. UI.Coin(warband)`;
      - one line per character, `<name before "-">  <UI.Coin(gold)>`, richest first.
    - `frame: Wealth with no gold history says so`. With an empty db, the panel's text reads `No gold history yet.` and no bar is shown.
    - `frame: other tabs bring the list back`. Going from Wealth to Log, the panel is hidden, the list's scroll frame is shown, and Log rows draw.
    - `frame: sixty bars fit the smallest window and follow a resize`. Use 60 dates of data at width 520. Every shown bar's width is ≥ 1. After resizing the panel's width (fire its `OnSizeChanged`), the bars are laid out again with the same count.

- [ ] **Step 2: Run to see them fail.** Run `lua tests/run.lua test_frame`. Expected: FAIL (`tabBar[6]` is nil).

- [ ] **Step 3: Implement it.**
  - **`Coffer/UI.lua`:**
    - In `UI.Refresh`, build `ctx` once. When `def.draw` exists, hide `f.list.scroll`, show that tab's panel and hide any other.
    - The panel is made on first use: a `Frame` on `f.body` from `TOPLEFT 12, -128` to `BOTTOMRIGHT -12, 32`.
    - Call `def.draw(ctx, panel)`, and set `f.sub` to its result when that isn't nil.
    - Otherwise hide every panel and show `f.list.scroll` as now.
    - Update the comment above `UI.AddTab`.
  - **`Coffer/WealthTab.lua`:**
    - `draw` calls `Wealth.Series(ctx.db, { range = ctx.range, char = ctx.char, sessionID = ctx.sessionID })` and keeps the series for re-layout.
    - Bars are pooled `Frame`s with `EnableMouse(true)`, each with a gold texture for the characters' part and a blue one for the warband part above it. Heights follow `Wealth.Scale` (the characters' part is cut at the bottom; the warband part starts where it ends, or at the bottom).
    - Bar width is `max(1, floor((width − 70) / n) − 2)`.
    - Labels: the high and low totals (`UI.Coin`) on the left; the first and last points' labels under their bars.
    - Each bar's tooltip is as tested; characters' lines only on All characters.
    - With no points, show the `empty` text and hide the bars.
    - The panel's `OnSizeChanged` re-lays out the last series.
    - Return `Wealth.SubText(series)`, or nil with no points.
    - Register with `UI.AddTab({ key = "wealth", label = "Wealth", empty = "No gold history yet.", draw = draw })`.
  - **README.md**, under "The window", after the AH Sales bullet:

    ```markdown
    - **Wealth** graphs your gold over the range: one bar per hour on Session and Today, per date on Week, and per date on All time (per week past 60 dates). Each bar is your characters' gold, with the warband bank on top in blue where the game reports its balance. This character shows its gold plus the warband bank; All characters adds up everyone's. Hover a bar for its date, the total, the warband bank and, on All characters, each character's gold. The line under the cards gives the total now, the warband bank and the change over the range. Coffer works this out from the gold changes it recorded, back to each character's first session with Coffer, so:
      - Gold mailed to one of your characters is missing until that character takes it.
      - Gold put in the guild bank counts as a drop.
      - Gold from before Coffer was installed isn't known.
    ```
  - **CHANGELOG.md**, under `### Unreleased`, after the AH Sales line: `- A Wealth tab graphs your gold over time, one bar per hour, date or week: your characters' gold with the warband bank on top where the game reports it, and the change over the range`

- [ ] **Step 4: Run both suites.** Expected: `0 failed` on both.

- [ ] **Step 5: Commit** with `git commit -m "Wealth tab: your gold over the range as bars, the warband bank on top" -- Coffer/UI.lua Coffer/WealthTab.lua Coffer/Coffer.toc README.md CHANGELOG.md tests/test_frame.lua`.

---

## Checks before the PR (controller)

- A read-only copy of the Forever save, run with a scratch script:
  - All characters on All time: the last point's characters part equals the sum of `lastMoney`.
  - Report how many character-dates the zero clamp caught, since each one means missing records.
  - `Wealth.Series` on All time takes under 20 ms with a year of copied sessions, on Lua 5.4.
- Merge `origin/main` in; both suites pass.

## In-game checklist (for the PR)

On each client (Retail, Mists Classic, Classic Era, TBC Anniversary, Forever):
- [ ] Wealth sits after AH Sales on the bottom bar, and six tabs fit at the smallest width.
- [ ] This character's last bar is its gold now (plus the warband bank); on All characters, everyone's gold plus the warband bank.
- [ ] Session and Today show one bar per hour, Week one per date, All time one per date.
- [ ] Hovering a bar shows its date or hour, the total, the warband bank and, on All characters, each character.
- [ ] Resizing the window reflows the bars, and other tabs still show their lists.
- [ ] Retail and Forever: the warband layer sits on top. Deposit or withdraw at the warband bank, and the layer and the line under the cards change by that amount.
- [ ] Era and TBC: no warband layer and no errors. Mists: note whether a layer appears.
