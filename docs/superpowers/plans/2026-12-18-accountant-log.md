# Accountant pack PR 1 (Log) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Coffer's window gets tabs along its bottom edge and a Log tab listing every gold change of the last 30 days, with looted coin folded into runs, where a wrongly filed entry (and the rest of its batch) can be moved to the right activity or category and moved back.

**Architecture:** The log stays `db.events`, kept by age (30 days) with a 20,000 safety cap; `Sessions.Record` folds runs of looted coin into one entry. A new pure module `Log.lua` selects, describes and fixes entries. A fix removes the entry's contribution from the cells `Sessions.Record` put it in, changes the entry's classification, and adds it back, so every total follows. A sale's batch (logged sales and held tally entries of the same pickup) moves with it. The window's tab row becomes a bottom tab bar fed by a small tab registry; the Log tab and its fix chooser live in a new `LogTab.lua`.

**Tech Stack:** Lua 5.1 (WoW), the game's frame API (feature-detected), the repo's own test runner (`tests/run.lua`) with `tests/fake_wow.lua` and `tests/frame_stub.lua`.

**Spec:** `docs/superpowers/specs/2026-12-18-accountant-pack-design.md` (Part 0, Part 1, Testing PR 1, Docs). Read it before starting a task.

## Global Constraints

- Lua 5.1 only: no `//`, no `goto`, no `table.unpack`, no integer-only `math` calls. Copper is always an integer.
- Tests pass on both: `lua tests/run.lua` (Lua 5.4) and `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-accountant && lua5.1 tests/run.lua"`.
- Everything stays in `CofferDB`; new fields only, no schema version bump.
- Feature-detect every game API and template before use; no `pcall` around Coffer's own code.
- The window is built on first open, never at load.
- Work only in `C:\Users\Chris\Documents\GitHub\Coffer-accountant` on `feat/accountant-log`. Never touch `C:\Users\Chris\Documents\GitHub\Coffer`.
- Commits: single-line `-m` message, never a heredoc in the same command as `git commit`, no AI attribution lines. Commit by path.
- Line endings LF. Two-space indent, as the existing files.
- User-visible changes go under `### Unreleased` in `CHANGELOG.md`; no version bump.
- Log keeps 30 days (`30 * 86400` seconds by `t`), cap 20,000 entries; coin folds within 300 seconds of the previous coin and within the same local hour (`"%Y%m%d%H"` of the run's first `t`); the Log tab shows 200 lines, then "Show 200 more".

## Review Focus

- **A new coin right after the newest coin entry was fixed:** it must start a new entry, never fold into a fixed one; otherwise undoing the fix would move the new coin too. Test in Task 1.
- **A log entry whose session no longer exists** (data from a deleted character, odd saves): the Log tab skips it without an error, and `Log.Targets` returns nil for it. Test in Task 2.
- **Undo when the same pickup also holds entries genuinely under the target activity:** undo must move back only the entries that carry the fix, never the genuine ones. Test in Task 4.
- **A sale whose pickup home moved or went away:** if the pickup session was folded into daily totals (sold more than 90 days after pickup), the fix finds the credit in `db.days` (test in Task 4). If the picking character was deleted (`Chars.Delete` removes events by `sid`, not `s`, so another character's sale of its items stays logged), the credit has no home: `Log.Targets` returns nil, so no fix can drive a cell negative (test in Task 2).
- **The window refreshes while the fix chooser is open** (money change, the 30-second ticker): no error, and a pick still applies to the entry it was opened for. Test in Task 6.

---

### Task 1: Log storage — 30 days, 20,000 cap, folded coin

**Files:**
- Modify: `Coffer/Sessions.lua` (`Record`, cap, new `PruneLog`, expose `Target`)
- Modify: `Coffer/Events.lua` (`handlers.PLAYER_ENTERING_WORLD`: prune at initial login)
- Modify: `Coffer/Report.lua` (`gold`: folded count)
- Test: `tests/test_sessions.lua`, `tests/test_report.lua`, `tests/test_events.lua`

**Interfaces:**
- Produces:
  - `Sessions.EVENT_CAP = 20000`, `Sessions.LOG_AGE = 30 * 86400`.
  - `Sessions.PruneLog(db, now)`: drops `db.events` entries with `t < now - LOG_AGE`, keeping order.
  - `Sessions.Target(db, current, rec) -> bucket`: today's local `activityTarget`, now public (same behaviour).
  - Folded coin entry fields: `coins` (number of coins folded, absent while 1) and `tLast` (time of the latest coin). `d` is the sum. `n` is untouched (coin records have none).
  - Activity cells are filed under channel `rec.ch or rec.cat` (was `rec.ch or "-"`). Every record with an activity carries a channel today, so nothing recorded changes; Task 3 relies on the rule.

- [ ] **Step 1: Write the failing tests** in `tests/test_sessions.lua`. Change the existing `"sessions: event log capped at 2000"` to 20,000 (`for i = 1, 20005`, `eq(#db.events, 20000)`, `eq(db.events[1].t, 6)`, `eq(db.events[20000].t, 20005)`), and add:

```lua
local function coin(t, d, o, extra)
  local r = { t = t, d = d, cat = "loot", ch = "coin", o = o or "mob" }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
local T0 = os.time({ year = 2026, month = 12, day = 18, hour = 19, min = 0 })

test("sessions: coins within 5 minutes in one session fold into one log entry", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0, true, false)
  S.Record(db, s, { coin(T0 + 10, 30) })
  S.Record(db, s, { { t = T0 + 20, d = -5, cat = "repair" } })   -- an entry in between
  S.Record(db, s, { coin(T0 + 200, 40) })
  S.Record(db, s, { coin(T0 + 450, 50) })                         -- 250s after the last coin
  eq(#db.events, 2)
  local e = db.events[1]
  eq(e.d, 120); eq(e.coins, 3); eq(e.t, T0 + 10); eq(e.tLast, T0 + 450)
  eq(s.activity.mob.coin[0], { 120, 0 })                          -- totals as before
end)

test("sessions: a coin starts a new entry after 5 minutes, another activity, guess or session", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0, true, false)
  S.Record(db, s, { coin(T0 + 10, 1) })
  S.Record(db, s, { coin(T0 + 311, 1) })                          -- 301s later
  S.Record(db, s, { coin(T0 + 320, 1, "container") })
  S.Record(db, s, { coin(T0 + 330, 1, "container", { est = true }) })
  local s2 = S.Begin(db, "Alt-R", T0 + 340, true, false)
  S.Record(db, s2, { coin(T0 + 341, 1, "container", { est = true }) })
  eq(#db.events, 5)
end)

test("sessions: a coin run ends at the top of the hour", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0 - 600, true, false)
  S.Record(db, s, { coin(T0 - 100, 1) })
  S.Record(db, s, { coin(T0 + 100, 1) })                          -- 200s later, next hour
  eq(#db.events, 2)
end)

test("sessions: a coin never folds into a fixed entry", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0, true, false)
  S.Record(db, s, { coin(T0 + 10, 30) })
  db.events[1].fx = { o = "container", cat = "loot", ch = "coin" } -- as Log.Fix leaves it
  S.Record(db, s, { coin(T0 + 20, 30) })
  eq(#db.events, 2)
end)

test("sessions: the log keeps 30 days", function()
  local db = newdb()
  db.events = { { t = 100, d = 1, cat = "other" }, { t = 100 + 30 * 86400, d = 2, cat = "other" } }
  S.PruneLog(db, 101 + 30 * 86400)
  eq(#db.events, 1); eq(db.events[1].d, 2)
end)
```

In `tests/test_report.lua` add `"report: a folded coin entry shows its count"`: a db whose events hold `{ t = 10, d = 120, cat = "loot", ch = "coin", o = "mob", coins = 3 }`; `ns.Report.Context(db, { clock = function() return "T" end })` contains `"T gold 120 loot mob x3"`.

In `tests/test_events.lua` add `"events: the log drops old entries at login, not on a reload"`: `new_world`, login, record an `other` entry by hand into `w:db().events` with `t` 31 days before `w.api.time()`, then `w:fire("PLAYER_ENTERING_WORLD", false, true)` keeps it and `w:login()` (initial) drops it.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `lua tests/run.lua test_sessions` then `lua tests/run.lua test_report` then `lua tests/run.lua test_events`
Expected: the new tests FAIL (no folding, `PruneLog` missing, no `x3`); the cap test FAILS at 2000.

- [ ] **Step 3: Implement in `Coffer/Sessions.lua`**

- `EVENT_CAP` becomes `Sessions.EVENT_CAP = 20000`; add `Sessions.LOG_AGE = 30 * 86400`; rename `activityTarget` to `Sessions.Target` and use it in `Record`.
- `Record`: activity cell channel `rec.ch or rec.cat`. Before appending a copy, if the record is coin (`cat == "loot"` and `ch == "coin"`), look back from the end of `db.events`, at most 50 entries, for the newest coin entry. Fold into it when all hold: same `sid` as `session.id`, same `o`, same `est` (`(a.est or false) == (b.est or false)`), no `fx`, `rec.t - (e.tLast or e.t) <= 300`, and `(date or os.date)("%Y%m%d%H", rec.t) == (date or os.date)("%Y%m%d%H", e.t)`. Folding adds `d`, sets `coins = (coins or 1) + 1` and `tLast = rec.t`, and appends nothing. The cash and activity roll-up above it is unchanged.
- `Sessions.PruneLog(db, now)` as in Interfaces.

`Coffer/Events.lua`: in `PLAYER_ENTERING_WORLD`, inside `if isInitialLogin then`, call `ns.Sessions.PruneLog(d, t)` after `Compact`.

`Coffer/Report.lua`: `gold(e, at)` appends `" x" .. e.coins` when `tonumber(e.coins)`.

- [ ] **Step 4: Run all tests on both Lua versions**

Run: `lua tests/run.lua` and the WSL `lua5.1` command from Global Constraints.
Expected: `N passed, 0 failed` on both.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Sessions.lua Coffer/Events.lua Coffer/Report.lua tests/test_sessions.lua tests/test_report.lua tests/test_events.lua
git commit -m "Log: keep 30 days (cap 20,000), fold runs of looted coin into one entry" -- Coffer/Sessions.lua Coffer/Events.lua Coffer/Report.lua tests/test_sessions.lua tests/test_report.lua tests/test_events.lua
```

---

### Task 2: Log data — choosing, describing and offering targets

**Files:**
- Modify: `Coffer/Query.lua` (expose `pick` as `Query.Select`)
- Create: `Coffer/Log.lua`
- Modify: `Coffer/Coffer.toc` (`Log.lua` after `Query.lua`), `tests/fake_wow.lua` (`FILES`: add `"Log"` after `"Query"`)
- Test: create `tests/test_log.lua`; add `"test_log"` to `FILES` in `tests/run.lua` after `"test_query"`

**Interfaces:**
- Consumes: `Query.Select`, `ns.Labels` (`Labels.Origin`, `Labels.Spent`, `Labels.transfers`; defined in `UI.lua`, read at call time).
- Produces (all pure; `ev` is an entry of `db.events`):
  - `Query.Select(db, opts) -> sel`: today's local `pick`, unchanged (`sel.ids`, `sel.include`).
  - `Log.ACTIVITIES = { "herbing", "mining", "skinning", "fishing", "mob", "container", "quest", "crafted", "trade", "mail", "unknown" }`.
  - `Log.SPENT = { "vendorbuy", "repair", "ahdeposit", "ahbuy", "postage", "cod", "training", "flight", "trade", "mail", "transmog", "barber", "reforge", "token", "craftorder", "other" }`.
  - `Log.Entries(db, opts) -> { ev, ... }`: `opts` as `Query.View` (`range`, `char`, `sessionID`, `now`). Keeps entries with `sel.ids[ev.sid]` and `sel.include(ns.DayKey(ev.t))`; skips any whose `db.sessions[ev.sid]` is missing. Newest first by `t`, ties by later position first.
  - `Log.Char(db, ev) -> charKey | nil`: `db.sessions[ev.sid].char`.
  - `Log.Text(ev, itemName) -> string`: what the entry was (table below). `itemName(id)` returns the item's display text.
  - `Log.Original(ev) -> { o, est, cat, ch }`: `ev.fx` when fixed, else the entry's own fields.
  - `Log.Key(c, d) -> key`: the key of a classification `c = { o, est, cat }` for an entry of sign `d`: `"transfer"` when `c.cat == "transfer"`; `"spent:" .. c.cat` when `d < 0`; `c.o .. (c.est and "*" or "")` when `c.o`; else `"income"`. A guessed activity's key is starred (`"herbing*"`).
  - `Log.Current(ev) = Log.Key(ev, ev.d)`; `Log.OriginalKey(ev) = Log.Key(Log.Original(ev), ev.d)`.
  - `Log.Targets(db, ev) -> { key, ... } | nil`: keys are activity keys (plain, or the starred original), `"income"`, `"transfer"` or `"spent:<cat>"`. Nil when not fixable. The list always holds `Log.OriginalKey(ev)` (added after the table's keys when it isn't among them), so a guess can be confirmed (pick the plain activity) and any fix undone (pick the original).

**`Log.Text` wording** (exact; `·` is U+00B7, `×` is U+00D7, as the window already uses). Every optional part is added only when its field is present: real entries can lack `item` (a merchant sale with no sold list, an unmatched AH sale), `n` (a vendor purchase of a free item; an unmatched AH sale's count) and `o`. `Log.Text` never errors on a missing field.

| Entry | Text |
|---|---|
| Coin (`cat` loot, `ch` coin) | `"Looted coin"` + (`" ×" .. coins` when `coins`) + `" · " .. Labels.Origin(o, est)` |
| Vendor sale (`cat` vendor, `d > 0`) | `"Vendor sale"` + (`" · " .. itemName(item)` when `item`) + (`" ×" .. n` when `n`) + (`" · " .. Labels.Origin(o, est)` when `o`) |
| AH sale (`cat` ah, `d > 0`) | as vendor, with `"AH sale"` |
| Quest (`cat` quest) | `"Quest reward · " .. Labels.Origin(o, est)` |
| Commission (`cat` craftorder, `ch` commission) | `"Crafting order commission · " .. Labels.Origin(o, est)` |
| Other income with an activity after a fix | its base from `INCOME_TEXT[original cat]`, then `" · " .. Labels.Origin(o)` |
| Other income (no `o`, `d > 0`, not transfer) | `INCOME_TEXT[cat] .. " · Other income"` where `INCOME_TEXT = { mail = "Mail", trade = "Trade", other = "Other", token = "WoW Token", craftorder = "Crafting order refund", ahbuy = "AH refund", ahdeposit = "AH deposit back" }` (fallback `tostring(cat)`) |
| Transfer | `"Transfer"` + (`" · " .. Labels.transfers[ch]` when known) |
| Spending (`d < 0`) | `Labels.Spent(cat)` + either (`" · " .. itemName(item)` + (`" ×" .. n` when `n`)) when `item`, or (`" · " .. ch` when `ch` and `ch ~= "-"`) |

**`Log.Targets` rules** (by the entry's *original* classification, `Log.Original(ev)`, so the menu stays the same after a fix and the original is always on it for undo):

| Original | Targets |
|---|---|
| `cat` transfer with `ch` warband or guild | nil |
| transfer in (`d > 0`) | `ACTIVITIES` + `"income"` + `"transfer"` |
| transfer out | every `"spent:" .. c` in `SPENT` + `"transfer"` |
| spending (`d < 0`) | every `"spent:" .. c` in `SPENT` + `"transfer"` |
| a sale (`cat` vendor or ah, `d > 0`) with `ev.cost`, or `o` bought or gear | nil |
| a sale otherwise | `ACTIVITIES` |
| other income with an `o` (coin, quest, commission) | `ACTIVITIES` + `"income"` |
| other income without `o` | `ACTIVITIES` + `"income"` + `"transfer"` |

Also nil when `db.sessions[ev.sid]` is missing, and when a sale's pickup home is gone: `ev.s` and `ev.item` are set but `Sessions.Target(db, nil, ev)` returns nil (no pickup session, and no folded day for it).

- [ ] **Step 1: Write the failing tests** in `tests/test_log.lua`. Load `Core`, `Tally`, `Sessions`, `Query`, `UI`, `Log` with `load_addon` (as `test_query.lua` does). Tests:
  - `"log: entries follow the range and character, newest first"`: two characters' sessions, entries today and 3 days ago; `Log.Entries(db, { range = "today", char = "Me-R", now = NOW })` returns only Me-R's today entries, newest first; `range = "all"` with no char returns all of them.
  - `"log: an entry whose session is gone is skipped and not fixable"`: an event with `sid = 99`; `#Log.Entries(db, { range = "all", now = NOW }) == 0`; `Log.Targets(db, ev) == nil`.
  - `"log: a sale whose picking character was deleted can't be fixed"`: a sale by Me-R's session with `s = 7`, `item = 2589`, `c = "Gone-R"`, where no session 7, no `sessionDay[7]` and no `db.days` key exist; `Log.Targets(db, ev) == nil`.
  - `"log: each kind of entry reads as it should"`: one entry per table row above, with `itemName = function(id) return "Item" .. id end`; for example `eq(Log.Text({ cat = "loot", ch = "coin", o = "mob", d = 120, coins = 37 }, name), "Looted coin ×37 · Mob drops")` and `eq(Log.Text({ cat = "ah", ch = "ah", o = "herbing", est = true, item = 765, n = 20, d = 400 }, name), "AH sale · Item765 ×20 · Herbing (estimated)")` and `eq(Log.Text({ cat = "transfer", ch = "warband", d = -5000 }, name), "Transfer · Warband bank")` and `eq(Log.Text({ cat = "flight", ch = "Ironforge", d = -150 }, name), "Flights · Ironforge")`.
  - `"log: entries with missing fields read without errors"`: `eq(Log.Text({ cat = "vendor", ch = "vendor", o = "unknown", d = 30 }, name), "Vendor sale · Already owned")`; `eq(Log.Text({ cat = "vendorbuy", item = 159, d = -5 }, name), "Vendor purchases · Item159")`; `eq(Log.Text({ cat = "ah", ch = "ah", o = "unknown", d = 900 }, name), "AH sale · Already owned")`.
  - `"log: targets for each kind of entry"`: a guessed vendor sale (`o = "herbing", est = true`) gets `Log.ACTIVITIES` followed by `"herbing*"`; a bought sale (`o = "bought", cost = 30`) gets nil; a warband transfer gets nil; a mail-from-player income gets `ACTIVITIES` + income + transfer; a repair gets the 16 `spent:` keys + transfer; a coin gets `ACTIVITIES` + income.
  - `"log: current and original of a fixed entry"`: an entry `{ o = "mob", cat = "vendor", d = 50, fx = { o = "herbing", est = true, cat = "vendor", ch = "vendor" } }` has `Log.Current == "mob"`, `Log.OriginalKey == "herbing*"` and `Log.Original == ev.fx`; an unfixed guessed entry's `Log.Current` is `"herbing*"`.

- [ ] **Step 2: Run to verify they fail**

Run: `lua tests/run.lua test_log`
Expected: FAIL (`Log.lua` missing).

- [ ] **Step 3: Implement `Query.Select` and `Coffer/Log.lua`** with the interfaces and tables above. Add the TOC line and the `FILES` entries.

- [ ] **Step 4: Run all tests on both Lua versions** (commands in Global Constraints). Expected: 0 failed. `test_load`'s TOC check passes with the new file.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Query.lua Coffer/Log.lua Coffer/Coffer.toc tests/fake_wow.lua tests/run.lua tests/test_log.lua
git commit -m "Log: pick, describe and offer targets for log entries" -- Coffer/Query.lua Coffer/Log.lua Coffer/Coffer.toc tests/fake_wow.lua tests/run.lua tests/test_log.lua
```

---

### Task 3: Fixing one entry (no batch)

**Files:**
- Modify: `Coffer/Log.lua`
- Test: `tests/test_log.lua`

**Interfaces:**
- Consumes: `Sessions.Bucket`, `Sessions.Target`, `Sessions.INCOME`, `Log.Targets`, `Log.Original`.
- Produces: `Log.Fix(db, ev, key) -> boolean`. False, changing nothing, when `key` is not in `Log.Targets(db, ev)` or names the entry's current classification (`key == Log.Current(ev)`). So picking a guessed entry's own activity does nothing: it is already filed there. Task 4 extends it to batches through the same function.

**How a fix works** (one local helper, `place(db, ev, sign)`, adds `sign × (copper, n)` into the cells `Sessions.Record` put the entry in, reading the entry's current fields):
- **Bucket:** `session = db.sessions[ev.sid]`; `bucket = Sessions.Bucket(session, ns.DayKey(math.max(session.start, ev.t)))`.
- **Cash cell:** `bucket.cash[ev.d < 0 and "out" or "in"][ev.cat][ev.ch or "-"][ev.item or 0]`, copper `ev.d`, units `ev.n or 0`.
- **Activity cell** (only when `ev.d > 0`): with `ev.o`, in `Sessions.Target(db, bucket, ev)`, key `ev.o .. (ev.est and "*" or "")`, channel `ev.ch or ev.cat`, item `ev.item or 0`, copper `ev.profit or ev.d`, units `ev.n or 0`. Without `ev.o` and with `ev.cat ~= "transfer"`: `bucket.activity[Sessions.INCOME][ev.cat][0]`, copper `ev.d`, units `ev.n or 0`.
- **Pruning:** a cell left at `{0, 0}` with no `k` or `p` is removed, then any table emptied above it up to `activity` / `cash[dir]`. (Fixable entries never carry `k` or `p`: those come only with a cost.)
- **Fix:** `place(db, ev, -1)`; change the entry; `place(db, ev, 1)`.
- **Changing the entry:** on the first fix, `ev.fx = { o = ev.o, est = ev.est, cat = ev.cat, ch = ev.ch }` (never mutated afterwards). Then by `key`:
  - an activity: `o = key`, `est = nil`; `cat` = original `cat`, or `"other"` when the original was a transfer; `ch` = original `ch` (nil when the original was a transfer).
  - `"income"`: `o = nil`, `est = nil`; `cat`, `ch` as for an activity.
  - `"transfer"`: `o = nil`, `est = nil`, `cat = "transfer"`, `ch = nil`.
  - `"spent:<c>"`: `cat = c`; `ch` = original `ch` (nil when the original was a transfer).
- **Undo:** when `key == Log.OriginalKey(ev)`, restore all four original fields (the guess mark included) and set `fx = nil`. Picking the plain activity of a guessed entry (`"herbing"` for `"herbing*"`) is an ordinary fix: it confirms the guess and drops the mark, and the starred original undoes it.

- [ ] **Step 1: Write the failing tests** in `tests/test_log.lua`. Build each world with `S.Begin` and `S.Record` (so the cells are exactly what the game would write), then fix `db.events[i]`:

```lua
test("log: other income fixed to an activity leaves Other income, cash unchanged", function()
  local db, s = world()                                   -- helper: newdb + S.Begin(db, "Me-R", NOW - 600, true, false)
  S.Record(db, s, { { t = NOW - 60, d = 500, cat = "mail" } })
  local before = Q.View(db, { range = "all", now = NOW })
  truthy(L.Fix(db, db.events[1], "mob"))
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.net, before.net); eq(v.cashIn, before.cashIn)
  eq(#v.earned, 1); eq(v.earned[1].origin, "mob"); eq(v.earned[1].copper, 500)
  eq(s.activity.income, nil); eq(s.activity.mob.mail[0], { 500, 0 })
  eq(db.events[1].fx, { cat = "mail" })
end)

test("log: other income to Transfer and back", function()
  -- cashIn drops by 500 and transfersIn grows by 500; net drops by 500 (cash net leaves out
  -- transfers); then Fix(ev, "income") restores s exactly (compare deepcopy) and clears fx.
end)

test("log: spending moved to another category and to Transfer", function()
  -- a repair of -300 to "spent:vendorbuy": spent rows move, v.net unchanged;
  -- then to "transfer": v.net grows by 300, transfersOut by 300; then "spent:repair" restores exactly.
end)

test("log: coin fixed to Other income and back", function()
  -- a folded coin entry (two coins, 30 + 40) to "income": activity[income].loot[0] = {70, 0};
  -- then to "mob" restores s exactly.
end)

test("log: a guessed sale with no pickup moves its credit and keeps its cash", function()
  -- record { t, d = 60, cat = "vendor", ch = "vendor", item = 2589, n = 3, o = "herbing", est = true }
  -- (no s): Fix to "mob" -> s.activity["herbing*"] == nil, s.activity.mob.vendor[2589] == {60, 3},
  -- s.cash["in"].vendor.vendor[2589] unchanged; Fix back to "herbing*" restores est = true and s exactly.
end)

test("log: confirming a guess drops the mark, and the guess undoes it", function()
  -- the same sale: Fix(ev, "herbing*") returns false (current); Fix(ev, "herbing") returns true,
  -- ev.o == "herbing", ev.est == nil, s.activity.herbing.vendor[2589] == {60, 3}, ev.fx set;
  -- Fix(ev, "herbing*") restores s exactly and clears fx.
end)

test("log: a fix refuses targets the entry does not offer", function()
  -- a bought sale (o = "bought", cost = 30) and a warband transfer: Fix returns false and
  -- deepcopy(db) is unchanged; a repair refuses "mob"; a sale refuses "income".
end)
```

Write the bodies left as comments in full, with these values.

- [ ] **Step 2: Run to verify they fail**

Run: `lua tests/run.lua test_log`
Expected: the new tests FAIL (`Log.Fix` missing).

- [ ] **Step 3: Implement `Log.Fix`** for a single entry as described above.

- [ ] **Step 4: Run all tests on both Lua versions.** Expected: 0 failed.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Log.lua tests/test_log.lua
git commit -m "Log: move one entry to another activity or category, and back" -- Coffer/Log.lua tests/test_log.lua
```

---

### Task 4: Batches — a fixed sale moves the rest of its pickup

**Files:**
- Modify: `Coffer/Log.lua` (`Fix` gathers and moves the batch)
- Modify: `Coffer/Tally.lua` (`Tally.Add`: entries with different `fx` never merge)
- Modify: `Coffer/Money.lua` (`fromEntries`: a record carries its entry's `fx`)
- Test: `tests/test_log.lua`, `tests/test_tally.lua`, `tests/test_money.lua`

**Interfaces:**
- Consumes: Task 3's `Log.Fix` and its `place` helper.
- Produces: `Log.Batch(db, ev) -> events, held`. `events` is the list of logged entries to move (always including `ev`); `held` the list of tally entries to relabel. Tally entries carry `fx = { o, est }` (the original activity and guess mark), never mutated in place. A sale record made from such an entry carries a full fix, `fx = { o = e.fx.o, est = e.fx.est, cat = r.cat, ch = r.ch }`, the same shape `Log.Fix` writes, so the later sale shows the marker and `Log.Original` and undo work on it.

**What the batch is** (only for a sale with an `item`; anything else is `{ ev }`, `{}`):
- **Matching** an entry (logged or held) means: same `item`; same current `o` and `est` (as `(est or false)`); and the same `fx` (both absent, or equal `o` and `est`). The `fx` test is what keeps undo from touching entries genuinely under the target activity.
- **Tracked pickup** (`ev.s` present): also same `s`, `day` and `c`.
  - Logged: sales in `db.events` (`cat` vendor or ah, `d > 0`, fixable per `Log.Targets`).
  - Held: every character's `tally.bags[item]` and `tally.listed[item].entries`, every `db.transit[char][item]`, and `db.warband[item]`.
- **Untracked** (`ev.s` absent): the seller is `Log.Char(db, ev)`. Also `s` absent.
  - Logged: sales whose `Log.Char` is the seller.
  - Held: the seller's `tally.bags[item]` and `tally.listed[item].entries` only.
- **Moving:** each logged entry goes through Task 3's move (each in its own session's bucket, its credit in its own `Sessions.Target`). Each held entry gets `o = key`, `est = nil`, `fx = { o, est }` (first fix), or on undo (`key` is its original key, `fx.o .. (fx.est and "*" or "")`) its original `o` and `est` back and `fx = nil`.

- [ ] **Step 1: Write the failing tests.**

In `tests/test_tally.lua`: `"tally: entries with different fixes don't merge"`: `Tally.Add(char, 2589, { o = "mob", n = 2, s = 1, c = "Me-R", fx = { o = "herbing", est = true } })` then the same without `fx`: `#char.tally.bags[2589] == 2`; adding a third with an equal `fx` (a new table with the same fields) merges into the first.

In `tests/test_money.lua`: `"money: a sale of a fixed held entry carries the fix"`: a char whose bags hold `{ o = "mob", n = 5, s = 1, c = "Me-R", fx = { o = "herbing", est = true } }` for item 2589; `Money.Attribute(65, { kind = "merchant", sold = { { 2589, 5, 13 } }, now = 10 }, char)` returns one record with `o == "mob"`, `est == nil`, `fx == { o = "herbing", est = true, cat = "vendor", ch = "vendor" }`.

In `tests/test_log.lua` (a world of two characters, Me-R and Alt-R, item 2589, each sale recorded through `S.Record` with the `s`, `day`, `c` its tally entry had):
- `"log: a fixed sale moves its pickup's other sales and held units everywhere"`: pickup `s = 1`, `c = "Me-R"`, `o = "herbing"`, `est = true`. Two logged sales of it (one in each character's session), held units in Me-R's bags and listed, in `db.transit["Alt-R"][2589]` and in `db.warband[2589]`; plus a held entry from another pickup (`s = 2`) and one genuine `o = "mob"` entry from pickup `s = 1`. After `Fix(sale1, "mob")`:
  - both sales' credit moved in session 1's bucket;
  - all four held batch entries are `o = "mob"`, `est = nil`, `fx = { o = "herbing", est = true }`;
  - the `s = 2` entry and the genuine mob entry are untouched.
- `"log: undo moves back only the fixed entries"`: after the fix above, `Fix(sale1, "herbing*")`:
  - `deepcopy` of `db.sessions`, every character's tally, `db.transit` and `db.warband` equal what they were before the fix;
  - the genuine mob entry is still `o = "mob"` with no `fx`.
- `"log: an untraced sale moves that character's untraced units and sales only"`:
  - Untraced held entries (`o = "unknown"`, `est = true`, no `s`) on Me-R (bags and listed), on Alt-R, in `db.transit` and in `db.warband`.
  - Two logged untraced sales by Me-R in two different sessions, and one by Alt-R.
  - After `Fix(meSale1, "mob")`:
    - Me-R's held entries and both Me-R sales move, each sale's credit in its own selling session's bucket;
    - Alt-R's, transit's and warband's entries and Alt-R's sale are untouched.
- `"log: a sale whose pickup session was folded is fixed in the daily totals"`: the pickup session ends more than 90 days before `NOW` and `S.Compact(db, NOW)` folds it; a sale recorded after with that `s`, `day` and `c` credits `db.days[day .. ":Me-R"]`. `Fix` moves the credit there (`db.days[key].activity.mob.vendor[2589]`), and undo restores `db.days` exactly.

- [ ] **Step 2: Run to verify they fail**

Run: `lua tests/run.lua test_tally`, `lua tests/run.lua test_money`, `lua tests/run.lua test_log`
Expected: the new tests FAIL.

- [ ] **Step 3: Implement.**
  - `Tally.Add`'s merge test also needs equal `fx`: both absent, or both present with equal `o` and `est`.
  - `Money.fromEntries` sets `r.fx = { o = e.fx.o, est = e.fx.est, cat = r.cat, ch = r.ch }` when `e.fx` is present.
  - `Log.Batch` and the batch loop in `Log.Fix` as described above.

- [ ] **Step 4: Run all tests on both Lua versions.** Expected: 0 failed. Also run `lua tests/run.lua test_events` once on its own, to be sure no recording path changed.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Log.lua Coffer/Tally.lua Coffer/Money.lua tests/test_log.lua tests/test_tally.lua tests/test_money.lua
git commit -m "Log: a fixed sale moves the rest of its batch, held or sold, and undo moves back only the fixed ones" -- Coffer/Log.lua Coffer/Tally.lua Coffer/Money.lua tests/test_log.lua tests/test_tally.lua tests/test_money.lua
```

---

### Task 5: The window's bottom tab bar

**Files:**
- Modify: `Coffer/UI.lua` (`TABS` → registry, `build`, `UI.Refresh`, `UI.Toggle`, `list:Show` and the row scripts for a generic `"row"` line)
- Test: `tests/test_frame.lua`

**Interfaces:**
- Consumes: nothing new.
- Produces:
  - `UI.AddTab(def)`: appends `def = { key = string, label = string, lines = function(ctx) -> lines, empty = string }` to the tab list. Call at load, before the window is built. The built-in tabs stay `earned`, `spent`, `history`, in that order, with no `lines`.
  - `ctx = { db, char, range, sessionID, view, state }`: `char` from `charFilter()`, `view` the `Query.View` result Refresh already computes, `state` the window state `UI.state`.
  - A generic list line `{ kind = "row", text, icon, right, click = function(line, row), tip = function(tooltip, line) }`. `right` is a ready string shown where money goes. A row with `click` highlights on hover. History-style stripes.
  - `f.tabBar`: the tab buttons in order, each with `.value` (the tab key).
  - `f.back`: the "< Back" button.

**The bar:**
- **Template, by client** (a missing template makes `CreateFrame` error, so pick by client, as BugSack does): the client is `ns.Report.Client(interface)`, with `interface` the fourth value of `_G.GetBuildInfo()`.
  - Retail and Forever: `PanelTabButtonTemplate` (BugSack 12.1.13 uses it on both).
  - Mists, Era and TBC: `CharacterFrameTabButtonTemplate` (BugSack uses it there; installed addons use it on all five clients).
  - Unknown client, or no `GetBuildInfo`: `UIPanelButtonTemplate`.
- **Names:** buttons are `"CofferFrameTab" .. i`, so `PanelTemplates_*` find them.
- **Placement:**
  - The first tab hangs below the frame's bottom-left (`"TOPLEFT", f, "BOTTOMLEFT"`).
  - Each next tab sits right of the one before, overlapping as that template expects: negative x for the two tab templates, `+4` for plain buttons.
  - Pixel values are the builder's.
- **Selection:**
  - Where `PanelTemplates_SetNumTabs`, `PanelTemplates_SetTab` and `PanelTemplates_TabResize` exist, use them: `f.numTabs`, select the current tab, size each to its text.
  - Otherwise the current tab `LockHighlight`s, as the range buttons do.
- **Staying on screen:** `f:SetClampRectInsets(0, 0, 0, -<tab height>)` where it exists.
- **Inside the window:** the old tab row and its separator go. The separator moves to y `-122` and the list's top to y `-128`, so the list gains that height.
- **"< Back":**
  - A `UIPanelButtonTemplate` button at the top left, shown only while a session is open (`cur.sessionID`).
  - The run name label, box and save button move right to make room.
  - Click: `cur.sessionID = nil`, `cur.tab = "history"`, saved as `saveChoice` does, then `UI.Refresh()`.
  - Clicking the History tab also leaves an open session, as today.
- **A saved tab no tab has** (for example from a later PR's branch) opens Earned.
- **Smallest width:** keep `UI.SIZE.minW` at 520. The PR's in-game checklist asks Chris to check that the tabs fit at that width; the leaderboard will make eight.

- [ ] **Step 1: Update and write the tests** in `tests/test_frame.lua`.
  - In `"frame: builds and shows every tab without errors"`, `f.views[2]` becomes the Spent tab in `f.tabBar`, and `f.views[3].scripts.OnClick()` becomes `f.back.scripts.OnClick()`, then `eq(UI.state.tab, "history")`.
  - Add `"frame: the tab bar uses the client's tab template"`. Wrap `CreateFrame` to record each button's template by name, and set `GetBuildInfo = function() return "x", "1", "d", interface end` in the extra globals. `CofferFrameTab1` uses `PanelTabButtonTemplate` for 120107 and 16001; `CharacterFrameTabButtonTemplate` for 50504, 11509 and 20506; `UIPanelButtonTemplate` for 30400 and with no `GetBuildInfo`. In each case clicking `f.tabBar[2]` sets `UI.state.tab == "spent"`.
  - Add `"frame: PanelTemplates select the current tab where the client has them"`. Stub `PanelTemplates_SetNumTabs`, `PanelTemplates_SetTab` and `PanelTemplates_TabResize` to record calls: after Toggle the last `SetTab` is `(UI.frame, 1)`, after clicking Spent it is `(UI.frame, 2)`, and `UI.frame.numTabs == 3`.
  - Add `"frame: a registered tab shows its lines and runs their click and tooltip"`. `UI.AddTab({ key = "t", label = "T", lines = function(ctx) return { { kind = "row", text = "hello", right = "1g", click = function() clicked = true end, tip = function(tip) tipped = true end } } end })` before Toggle. Select it: `f.list.rows[1].label:GetText() == "hello"`, `f.list.rows[1].money:GetText() == "1g"`. `OnMouseUp` sets `clicked`, and `OnEnter` sets `tipped`. A `lines` returning `{}` shows the tab's `empty` text.
  - Add `"frame: an unknown saved tab opens Earned"`: `w:db().ui = { tab = "wealth" }` before the first Toggle leaves `UI.state.tab == "earned"`.
  - Add `"frame: the clamp includes the tabs where the client can"`: record `SetClampRectInsets` calls; the fourth value is negative.

- [ ] **Step 2: Run to verify they fail**

Run: `lua tests/run.lua test_frame`
Expected: the new and updated tests FAIL (`f.tabBar`, `f.back`, `UI.AddTab` missing).

- [ ] **Step 3: Implement** the registry, the bar, "< Back", the `"row"` line kind and the saved-tab fallback in `Coffer/UI.lua`, keeping `UI.lua`'s growth small.

- [ ] **Step 4: Run all tests on both Lua versions.** Expected: 0 failed (including `test_options` and `test_clients`, which build the window too).

- [ ] **Step 5: Commit**

```bash
git add Coffer/UI.lua tests/test_frame.lua
git commit -m "Window: tabs along the bottom edge, a tab registry, and Back from a past session" -- Coffer/UI.lua tests/test_frame.lua
```

---

### Task 6: The Log tab and the fix chooser

**Files:**
- Create: `Coffer/LogTab.lua` (after `UI.lua` in `Coffer/Coffer.toc`)
- Modify: `Coffer/UI.lua` (`Labels.channels` gains `loot = "looted coin"` and `quest = "quest reward"`, for coin or quest money moved to Other income)
- Modify: `README.md`, `CHANGELOG.md`
- Test: `tests/test_frame.lua`

**Interfaces:**
- Consumes:
  - `UI.AddTab`, the `"row"` line, `ctx` (Task 5);
  - `Log.Entries`, `Log.Text`, `Log.Char`, `Log.Targets`, `Log.Current`, `Log.Original`, `Log.Fix` (Tasks 2 to 4);
  - `UI.Coin`, `Labels`.
- Produces: the `"log"` tab (label `"Log"`); `UI.FixMenu` (the chooser frame, built on first use, for tests).

**The tab:**
- **`lines(ctx)`:** `Log.Entries(ctx.db, { range = ctx.range, char = ctx.char, sessionID = ctx.sessionID })`, the first `ctx.state.logLimit or 200` of them, one `"row"` line each.
  - When there are more, a last row `"Show 200 more"` whose click adds 200 to `state.logLimit` and refreshes.
  - `state.logLimit` resets to nil when the range, character or tab changes (do it in `saveChoice` and `chooseWho`).
  - `empty = "No gold changes in this range."`
- **A row's text:**
  - The time: `date("%H:%M", t)` for Session and Today, `date("%b %d %H:%M", t)` otherwise, in grey.
  - Two spaces, then `Log.Text(ev, itemName)`, where `itemName` is the window's item text: link or name, as the Earned items use.
  - When `ev.fx`, a light-blue `*`.
  - On All characters (`ctx.char == nil`), the character's name before the realm, in grey.
- **A row's icon:** the item's icon when `ev.item`; else the activity's icon (`Labels.Icon(o)`), the category's (`Labels.Icon(cat, true)`), or for transfers and other income `Labels.Icon("income")`.
- **`right`:** `"+" .. UI.Coin(d)` green for money in, `"-" .. UI.Coin(-d)` red for money out, both grey for transfers.
- **`tip`:**
  - the full date `"%b %d %Y %H:%M"`, and for a folded coin `"<coins> coins, HH:MM - HH:MM"`;
  - for a sale with `s`: "Picked up in <session name or start label> on <char>", with the session, or the date when it was folded;
  - for a sale with no `s`: "Coffer didn't see where these came from";
  - when `est`: "Coffer guessed this activity from the item's type";
  - when `cost`: cost and profit, with `UI.Coin`;
  - when `fx`: "You moved this from <original label>. Pick that again to undo.";
  - when fixable: "Click to file it elsewhere."
- **`click`:** only when `Log.Targets(db, ev)` isn't nil; opens the chooser for `ev`.

**The chooser** (Coffer-drawn on every client; no `MenuUtil`):
- **The frame:** built on first use as `CofferFixMenu`, `DIALOG` strata, a dark background texture, a title line (the entry's text), and one button per target.
  - Activity labels from `Labels.Origin`, `"Other income"`, `"Transfer"`, spending labels from `Labels.Spent`.
  - A starred key reads `Labels.Origin(o, true)`, for example "Herbing (estimated)".
  - The current one (`Log.Current`) is in gold, and the original (`Log.OriginalKey`) ends with "(Coffer's)"; on an entry never fixed they are the same button.
- **Placement:** below the clicked row, clamped to the screen.
- **Closing:**
  - It is in `UISpecialFrames`, so Escape closes it.
  - A full-screen transparent button just below it closes it on any click elsewhere.
  - It hides with the main window.
- **A pick:** `Log.Fix(db, ev, key)`, hide, `UI.Refresh()`. It holds the entry table it was opened for, so a refresh in between changes nothing about the pick.

- [ ] **Step 1: Write the failing tests** in `tests/test_frame.lua`, using `new_world` and the real recording paths:
  - `"frame: the Log tab lists gold changes newest first"`. Loot coin twice within a minute (the `loot` helper in `test_events.lua` is local: copy its few lines), sell a stack at a merchant, then repair.
    - Repair the way `test_events.lua`'s repair tests do.
    - Toggle, select the Log tab: three rows, the first the repair (`"Repairs"`), the last `"Looted coin ×2 · Mob drops"`.
    - Each row's `right` holds the coin text.
  - `"frame: clicking a sale opens the chooser and a pick files it elsewhere"`. Sell an item that was already in the bags at login, so its activity is a guess (`est`).
    - Click its row: `UI.FixMenu:IsShown()`, with 12 buttons: the 11 activities, then Coffer's starred guess.
    - Click the "Quests" button (an activity Coffer never guesses from an item's type): the Earned tab shows Quests with that sale's copper, the log row ends with the marker, and the menu is hidden.
    - Open it again and pick the original activity (the button ending "(Coffer's)"): the marker goes and Earned is back as it was.
  - `"frame: a refresh while the chooser is open doesn't change the pick"`. Open the chooser on the sale, `w:pay(-10)` (a refresh runs), pick "Mob drops": the sale moved, and the new money change is unaffected.
  - `"frame: Show 200 more"`. 250 `other` entries recorded by hand through `S.Record`: 201 rows (200 + "Show 200 more"); its click shows 250; switching range resets it to 200.
  - `"frame: a warband transfer row has no click"`. Its `line.click == nil`.

- [ ] **Step 2: Run to verify they fail**

Run: `lua tests/run.lua test_frame`
Expected: the new tests FAIL (no Log tab).

- [ ] **Step 3: Implement `Coffer/LogTab.lua`**, the TOC line and the two channel labels.

- [ ] **Step 4: Docs.**
  - `README.md` "The window":
    - say the tabs run along the bottom;
    - add a **Log** bullet: what it lists (30 days, folded coin), the marker, clicking to file an entry elsewhere, what a batch is (including "everything of that item Coffer couldn't trace on that character"), what can't be fixed and why, and undo by picking Coffer's choice again;
    - History's "click History to return" becomes "click Back".
  - `CHANGELOG.md` under `### Unreleased`:
    - "The window's tabs now sit along its bottom edge, and a Back button returns from a past session"
    - "A Log tab lists every gold change of the last 30 days (looted coin from one run of kills is one line). Click an entry to file it under the right activity or category; a sale takes the rest of its batch with it, the same item from the same pickup, held or already sold, and picking Coffer's choice again puts it back"

- [ ] **Step 5: Run all tests on both Lua versions.** Expected: 0 failed.

- [ ] **Step 6: Commit**

```bash
git add Coffer/LogTab.lua Coffer/Coffer.toc Coffer/UI.lua tests/test_frame.lua README.md CHANGELOG.md
git commit -m "Log tab: every gold change of the last 30 days, click an entry to file it elsewhere" -- Coffer/LogTab.lua Coffer/Coffer.toc Coffer/UI.lua tests/test_frame.lua README.md CHANGELOG.md
```

---

## After the tasks

- Whole-branch review (subagent-driven-development's final review) and one fix wave. As part of it, copy Forever's saved `Coffer.lua` (read-only; WoW may be running) into the scratchpad, never into the repo: it holds character names and Coffer is public. Run a scratchpad script that puts every logged entry through `Log.Text` and `Log.Targets`, and through `Log.Fix` to each target and back (checking `deepcopy` equality after the undo and that no cell goes negative).
- `git fetch` and `git merge origin/main` (no rebase, no force-push); tests on both Lua versions.
- Push `feat/accountant-log`, open the PR against `main` with:
  - the in-game checklist for the five clients, including dragging the window to the bottom edge of the screen (the clamp's sign can only be checked in game) and the tabs fitting at the smallest width;
  - how to load the branch in game, with a warning: once he plays on it, stay on it (later, the top of the PR stack) until it merges. Switching the main checkout back to `main` trims the month of log to 2,000 entries at the next gold change, and `main`'s tally merges fixed held items back into unfixed ones.
