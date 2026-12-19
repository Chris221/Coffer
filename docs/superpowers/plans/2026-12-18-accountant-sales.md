# Accountant pack PR 2 (AH Sales) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Coffer keeps every auction house sale forever, one entry per sale mail, and a new AH Sales tab shows, for the window's range and character, one line per item (units sold, average price, the low-high range and profit each from dated sales, the net total), with each item's dated sales a click away.

**Architecture:** `Money.Attribute` returns a second value: one sale summary per AH sale mail, built in `ahSale` from the records it makes. `Events` hands those to a new pure module `Sales.lua` (`Sales.Add`), which stamps the seller and session and appends to `db.sales`. On the first load with this code, `Sales.Seed` copies the AH sales already in the log, once. `Sales.View` builds the tab's rows: totals from the daily totals' AH cash (so they reach back to the first day), the low-high range and profit from the dated sales. The tab itself lives in a new `SalesTab.lua`, registered with `UI.AddTab` like the Log tab.

**Tech Stack:** Lua 5.1 (WoW), the game's frame API (feature-detected), the repo's own test runner (`tests/run.lua`) with `tests/fake_wow.lua` and `tests/frame_stub.lua`.

**Spec:** `docs/superpowers/specs/2026-12-18-accountant-pack-design.md`: Part 2 (AH Sales), "Deleting a character", Testing PR 2, Docs. Read Part 2 before starting a task.

## Global Constraints

- Lua 5.1 only: no `//`, no `goto`, no `table.unpack`, no integer-only `math` calls. Copper is always an integer.
- Tests pass on both: `lua tests/run.lua` (Lua 5.4) and `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-accountant-sales && lua5.1 tests/run.lua"`.
- Everything stays in `CofferDB`; new fields only, no schema version bump.
- Feature-detect every game API and template before use; no `pcall` around Coffer's own code.
- The window is built on first open, never at load.
- Work only in `C:\Users\Chris\Documents\GitHub\Coffer-accountant-sales` on `feat/accountant-sales`. Never touch `C:\Users\Chris\Documents\GitHub\Coffer` or `C:\Users\Chris\Documents\GitHub\Coffer-accountant`.
- Commits: single-line `-m` message, never a heredoc in the same command as `git commit`, no AI attribution lines. Commit by path.
- Line endings LF. Two-space indent, as the existing files.
- User-visible changes go under `### Unreleased` in `CHANGELOG.md`; no version bump.
- AH Sales shows net copper (after the AH cut), lines sorted by net total, highest first; the tab's empty text is exactly `No auction sales yet.`; the undated line reads exactly `+ N earlier units sold, no dates`; unmatched sales gather on one `Unknown item` line.

### The sale entry (`db.sales[i]`)

Short field names, because the list is kept forever (about 30 sales a day). Absent fields are nil, never `false` or `0`.

| Field | Meaning |
|---|---|
| `t` | time of the sale (the money change), epoch seconds |
| `i` | item ID; absent when Coffer couldn't match the mail to a listing |
| `nm` | the item name from the mail; only on an unmatched sale |
| `n` | units sold (sum of the sale's records' `n`) |
| `d` | net copper after the AH cut (sum of the sale's records' `d`) |
| `c` | seller, the character key; absent when unknown (a seeded entry whose session is gone) |
| `sid` | the session the sale was recorded in; absent when unknown |
| `k`, `kn`, `kd` | for the units whose cost Coffer knew: their total cost, how many there were, and what they sold for (net). All three absent when no unit had a cost |
| `e` | true when any of that cost was estimated (`costEst`) |

A sale's units can come from several pickups (several tally entries), some bought and some looted, so the cost is kept for the costed units only, the way the activity cell's `k = { n, c, g }` does.

### Rulings already made (Claude's calls; listed in the PR)

- Money stays pure: `Money.Attribute(delta, ctx, char, alts)` returns `records, sales`; `Events` adds seller and session through `Sales.Add`. `Sessions.Record` and `Log.Fix` don't change.
- An unmatched sale's mail name is also kept on its log record (`nm`), and the Log reads it ("AH sale · Mystery ×2 · …").
- Seeding runs once, at `ADDON_LOADED` right after `ns.InitDB`, guarded by `db.salesSeeded` (not by `db.sales == nil`). It groups AH sale log entries by (time, item, seller) across the whole log. The seller comes from the entry's session, else from `db.sessionDay`; when neither is known, the sale is kept with no `c` and shows only under All characters. An old record with `profit` but no `cost` (Chris's save has two) has cost `d - profit`.
- The Session range and an opened past session take dated sales by `sid` (`sel.ids`), not by day: `Query.Select`'s day filter accepts every day for those, so a day filter would pull in other sessions' sales.
- Sales are appended in time order, so `Sales.View` reads `db.sales` from the end and stops once past the range (with a margin), except for All time.
- The tab's expanded items live in the window's existing `expanded` table under `"sale:" .. item` (0 for Unknown item), so `UI.Reset` clears them like the Earned tab's.
- The tab key is `"sales"`, label `AH Sales`, after Log on the bar.

## Review Focus

- **The Session range and an opened past session:** dated sales from other sessions on the same day must not appear, and "+ N earlier" must not be hidden by them. Test in Task 3.
- **Two sale mails of one item taken in one money change** (`ctx.mails`): two sales, never one. Test in Task 1.
- **A /reload, a later login, or a load after a sale was already recorded:** the log is never seeded twice and no sale is counted twice. Test in Task 2.
- **A sale mixing costed and uncosted units:** profit each counts only the costed units; the line never shows a profit made up from units with no cost. Tests in Tasks 1 and 3.
- **Daily totals counting fewer units than the dated sales** (odd saves; a sale with no daily total): the row stays, "+ N earlier" is never negative, and a row with 0 units shows no average (no division by zero). Test in Task 3.

---

### Task 1: Record each AH sale

**Files:**
- Modify: `Coffer/Money.lua` (`fromEntries`, `ahSale`, `positive`, `Money.Attribute`)
- Create: `Coffer/Sales.lua` (`Sales.Add`)
- Modify: `Coffer/Events.lua` (`onMoney`)
- Modify: `Coffer/Log.lua` (`sale`: the mail name when there is no item)
- Modify: `Coffer/Coffer.toc` (`Sales.lua` after `Log.lua`), `tests/fake_wow.lua` (`FILES`: `"Sales"` after `"Log"`), `tests/run.lua` (`FILES`: `"test_sales"` after `"test_log"`)
- Test: `tests/test_money.lua`, `tests/test_sales.lua` (new), `tests/test_events.lua`, `tests/test_log.lua`

**Interfaces:**
- Produces:
  - `Money.Attribute(delta, ctx, char, alts) -> records, sales`: `sales` is a list (empty when no AH sale mail was paid), one table per AH sale mail, in mail order: `{ t, i?, nm?, n, d, k?, kn?, kd?, e? }` (the table above, without `c` and `sid`).
  - The unmatched AH sale record gains `nm = inv.name` (when the invoice has a name).
  - `ns.Sales` with `Sales.Add(db, session, sales)`: appends each sale to `db.sales` (creating it), with `c = session.char` and `sid = session.id`. A nil or empty `sales` does nothing.
- Consumes: `Tally.Take` pads a short take with an untraced entry, so a matched sale's records always sum to `inv.count` units.

- [ ] **Step 1: Write the failing tests.** In `tests/test_money.lua`, make the `attr` helper return both values (`return recs, sales`) and add:

```lua
test("money: an ah sale mail is one sale, across its pickups", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 3, s = 2, c = "A" })
  T.Add(c, 7, { o = "mob", n = 1, s = 4, c = "A" })
  T.List(c, 7, "Copper Ore", 4)
  local inv = { name = "Copper Ore", count = 4, gross = 400, cut = 20, deposit = 15 }
  local r, sales = attr(395, { kind = "mail", invoice = inv, session = 50 }, c)
  eq(sales, { { t = r[1].t, i = 7, n = 4, d = 380 } })
end)

test("money: a sale keeps the cost of the units that had one", function()
  local c = {}
  T.Add(c, 8, { o = "ah", n = 2, c = "A", cost = 100 })
  T.Add(c, 8, { o = "mob", n = 3, s = 2, c = "A" })
  T.List(c, 8, "Thing", 5)
  local inv = { name = "Thing", count = 5, gross = 500, cut = 25, deposit = 0 }
  local r, sales = attr(475, { kind = "mail", invoice = inv }, c)
  eq(sales, { { t = r[1].t, i = 8, n = 5, d = 475, k = 200, kn = 2, kd = 190 } })
end)

test("money: an estimated craft cost marks the sale", function()
  local c = {}
  T.Add(c, 9, { o = "crafted", n = 2, c = "A", mc = 40, mest = true })
  T.List(c, 9, "Bolt", 2)
  local inv = { name = "Bolt", count = 2, gross = 300, cut = 15, deposit = 0 }
  local _, sales = attr(285, { kind = "mail", invoice = inv }, c)
  eq(sales[1].k, 80); eq(sales[1].kn, 2); eq(sales[1].kd, 285); eq(sales[1].e, true)
end)

test("money: an unmatched sale keeps the mail's name", function()
  local inv = { name = "Mystery", count = 2, gross = 100, cut = 5, deposit = 0 }
  local r, sales = attr(95, { kind = "mail", invoice = inv }, {})
  eq(r[1].nm, "Mystery")
  eq(sales, { { t = r[1].t, nm = "Mystery", n = 2, d = 95 } })
end)

test("money: two sale mails taken at once are two sales", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 4, s = 2, c = "A" })
  T.List(c, 7, "Copper Ore", 2)
  T.List(c, 7, "Copper Ore", 2)
  local m = function() return { invoice = { name = "Copper Ore", count = 2, gross = 200, cut = 10, deposit = 0 } } end
  local _, sales = attr(380, { kind = "mail", mails = { m(), m() } }, c)
  eq(#sales, 2)
  eq(sales[1].n, 2); eq(sales[1].d, 190); eq(sales[2].n, 2); eq(sales[2].d, 190)
end)

test("money: money that is not an ah sale has no sales", function()
  local _, sales = attr(500, { kind = "loot" }, {})
  eq(sales, {})
end)
```

(If `mails` entries need a `money` field for `ahSale`'s caller, follow what `positive` reads; the sale summary's `n` and `d` above don't change.)

Create `tests/test_sales.lua` (load `Core`, `Tally`, `Sessions`, `Query`, `UI`, `Log`, `Sales` as `test_log.lua` does, clearing `_G.Coffer_OnCompartmentClick` the same way; `newdb()` and `session(db, id, char, start)` as there):

```lua
test("sales: Add stamps the seller and session", function()
  local db = newdb()
  local s = { id = 3, char = "Ann-Realm" }
  ns.Sales.Add(db, s, { { t = 100, i = 7, n = 4, d = 380 }, { t = 100, nm = "Mystery", n = 2, d = 95 } })
  eq(db.sales, { { t = 100, i = 7, n = 4, d = 380, c = "Ann-Realm", sid = 3 },
                 { t = 100, nm = "Mystery", n = 2, d = 95, c = "Ann-Realm", sid = 3 } })
  ns.Sales.Add(db, s, {})
  ns.Sales.Add(db, s, nil)
  eq(#db.sales, 2)
end)
```

In `tests/test_events.lua`, after `"events: mailbox AH sale recorded once on take"`, add `"events: an AH sale mail is one sale in the sales list"`: the same steps (post 10, take the mail, `w:pay(980)`), then `eq(#w:db().sales, 1)` and `eq(sale.i, 765); eq(sale.n, 10); eq(sale.d, 950); eq(sale.c, w:key()); eq(sale.sid, w.ns.state.session.id)`. In `"events: two identical AH sales both count"` add `eq(#w:db().sales, 2)`.

In `tests/test_log.lua`, add to the wording tests: `eq(Log.Text({ t = 1, d = 95, cat = "ah", ch = "ah", n = 2, o = "unknown", nm = "Mystery" }, name), "AH sale · Mystery ×2 · " .. ns.Labels.Origin("unknown"))`.

- [ ] **Step 2: Run the tests to see them fail.** `lua tests/run.lua` — the new tests fail (`sales` is nil; `nm` missing; `Sales` not loaded).

- [ ] **Step 3: Implement.**
  - `fromEntries` returns nothing new; `ahSale` builds the sale from the records it appended for that invoice (only `cat == "ah"`, never the deposit record): `n` and `d` summed; `k`, `kn`, `kd` summed over records with `cost` (`kd` from their `d`); `e = true` when any of those has `costEst`. Unmatched: the record gets `nm = inv.name`, the sale `nm = inv.name`, no `i`. `ahSale` appends the sale to a `sales` list passed in by `positive`; `Money.Attribute` creates that list and returns `out, sales` on every path.
  - `Sales.lua`: header comment in the style of `Log.lua`; `Sales.Add(db, session, sales)` copies each sale table's fields into a new table with `c` and `sid` added.
  - `Events.onMoney`: `local records, sales = ns.Money.Attribute(...)`; after `ns.Sessions.Record(...)`, `ns.Sales.Add(d, state.session, sales)`.
  - `Log.lua` `sale()`: when there is no `ev.item` and `ev.nm`, add `" · " .. ev.nm` where the item name would go.

- [ ] **Step 4: Run both suites.** Both end `0 failed`.

- [ ] **Step 5: Commit.** `git add Coffer/Money.lua Coffer/Sales.lua Coffer/Events.lua Coffer/Log.lua Coffer/Coffer.toc tests/fake_wow.lua tests/run.lua tests/test_money.lua tests/test_sales.lua tests/test_events.lua tests/test_log.lua` then `git commit -m "AH Sales: record each sale mail in a permanent sales list" -- <same paths>`.

---

### Task 2: Seed the list from the log once; deleting a character drops its sales

**Files:**
- Modify: `Coffer/Sales.lua` (`Sales.Seed`)
- Modify: `Coffer/Events.lua` (`handlers.ADDON_LOADED`)
- Modify: `Coffer/Chars.lua` (`Chars.Delete`)
- Test: `tests/test_sales.lua`, `tests/test_events.lua`, `tests/test_chars.lua`

**Interfaces:**
- Produces: `Sales.Seed(db) -> boolean`: when `db.salesSeeded` is not set, appends one sale per group of AH sale log entries (`cat == "ah"`, `d >= 0`) with the same `t`, `item` (or none) and seller, in log order, sets `db.salesSeeded = true` and returns true; otherwise changes nothing and returns false. Seller: `db.sessions[ev.sid].char`, else the character part of `db.sessionDay[ev.sid]` (`"YYYYMMDD:Name-Realm"`), else none. `sid = ev.sid`. Cost per entry: `ev.cost`, else `ev.d - ev.profit` when `ev.profit` is set; such an entry adds to `k`, `kn` (`ev.n`), `kd` (`ev.d`); `e` when any has `costEst`.
- Consumes: `Sales.Add`'s sale shape (Task 1).

- [ ] **Step 1: Write the failing tests** in `tests/test_sales.lua`:

```lua
local function ah(t, sid, item, n, d, extra)
  local e = { t = t, d = d, cat = "ah", ch = "ah", item = item, n = n, o = "mining", sid = sid }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

test("sales: the log seeds the list once, one sale per time and item", function()
  local db = newdb()
  session(db, 1, "Ann-Realm", 1000)
  db.events = {
    ah(1100, 1, 7, 3, 285), ah(1100, 1, 7, 1, 95),            -- one mail split across two pickups
    { t = 1100, d = 15, cat = "ahdeposit", ch = "ah", sid = 1 }, -- its deposit back: not a sale
    ah(1100, 1, 8, 2, 200),                                     -- another item, same second
    ah(1200, 1, 7, 2, 190),                                     -- the same item later
    ah(1300, 1, nil, 2, 95, { o = "unknown" }),                 -- unmatched, no name in old logs
    { t = 1400, d = 50, cat = "vendor", ch = "vendor", item = 7, n = 1, o = "mining", sid = 1 },
  }
  eq(ns.Sales.Seed(db), true)
  eq(db.sales, {
    { t = 1100, i = 7, n = 4, d = 380, c = "Ann-Realm", sid = 1 },
    { t = 1100, i = 8, n = 2, d = 200, c = "Ann-Realm", sid = 1 },
    { t = 1200, i = 7, n = 2, d = 190, c = "Ann-Realm", sid = 1 },
    { t = 1300, n = 2, d = 95, c = "Ann-Realm", sid = 1 },
  })
  eq(db.salesSeeded, true)
  db.events[#db.events + 1] = ah(1500, 1, 7, 1, 95)
  eq(ns.Sales.Seed(db), false)
  eq(#db.sales, 4)
end)

test("sales: seeding finds the seller of a folded session, and keeps a sale with none", function()
  local db = newdb()
  db.sessionDay = { [5] = "20261201:Bob-Realm" }
  db.events = { ah(1100, 5, 7, 1, 95), ah(1200, 9, 7, 1, 95) }
  ns.Sales.Seed(db)
  eq(db.sales[1].c, "Bob-Realm"); eq(db.sales[1].sid, 5)
  eq(db.sales[2].c, nil); eq(db.sales[2].sid, 9)
end)

test("sales: seeding keeps the cost of the costed units, old profit-only records too", function()
  local db = newdb()
  session(db, 1, "Ann-Realm", 1000)
  db.events = {
    ah(1100, 1, 7, 2, 200, { o = "bought", cost = 120, profit = 80 }),
    ah(1100, 1, 7, 1, 100, { o = "bought", profit = -25 }),         -- older record: cost = d - profit
    ah(1100, 1, 7, 3, 300),                                         -- no cost
    ah(1200, 1, 9, 2, 300, { o = "crafted", cost = 80, profit = 220, costEst = true }),
  }
  ns.Sales.Seed(db)
  eq(db.sales[1], { t = 1100, i = 7, n = 6, d = 600, c = "Ann-Realm", sid = 1, k = 245, kn = 3, kd = 300 })
  eq(db.sales[2].e, true)
end)
```

In `tests/test_chars.lua`: `"chars: deleting a character drops its sales"` — `db.sales` holds one sale with `c = "Alt-Realm"`, one with `c = "Main-Realm"`, one with no `c`; after `Chars.Delete(db, "Alt-Realm", "Main-Realm")` only the other two remain, in order; and `Chars.Delete` on a db without `sales` still works.

In `tests/test_events.lua`: `"events: the first load seeds the sales list from the log once"` — a world made with `new_world({ db = saved })`, whose `saved` table (before login) has a session and two AH sale events for one mail; after login `#db.sales == 1` and `db.salesSeeded == true`; firing `ADDON_LOADED` for Coffer again (a reload) leaves `#db.sales == 1`; a world whose saved data has `salesSeeded = true` and those events gets no sales from them.

- [ ] **Step 2: Run the tests to see them fail.**

- [ ] **Step 3: Implement** `Sales.Seed`; call `ns.Sales.Seed(E.api.CofferDB)` in `handlers.ADDON_LOADED` right after `ns.InitDB`; in `Chars.Delete`, rebuild `db.sales` without the entries whose `c == key` (only when `db.sales` exists), next to where it rebuilds `db.events`.

- [ ] **Step 4: Run both suites.** Both end `0 failed`.

- [ ] **Step 5: Commit.** `git commit -m "AH Sales: seed the list from the log once; deleting a character drops its sales" -- Coffer/Sales.lua Coffer/Events.lua Coffer/Chars.lua tests/test_sales.lua tests/test_events.lua tests/test_chars.lua` (after `git add` of the same paths).

---

### Task 3: The tab's rows (`Sales.View`)

**Files:**
- Modify: `Coffer/Sales.lua` (`Sales.View`)
- Test: `tests/test_sales.lua`

**Interfaces:**
- Consumes: `ns.Query.Select(db, opts) -> sel` with `sel.list` (the buckets in range: sessions, their `extraDays`, folded `db.days`), `sel.ids` (`[sessionID] = startDay` of the sessions picked) and `sel.include(dayKey) -> bool`; `ns.DayKey(t)`.
- Produces: `Sales.View(db, opts) -> rows`, `opts = { range, char, sessionID, now }` as `Query.Select` takes them (`now` defaults to the game's `time()`, else `os.time()`). One row per item, sorted by `copper` descending, then `item` ascending:

```lua
row = {
  item = 765,        -- 0: Unknown item
  n = 140,           -- units sold, from the daily totals
  copper = 15120,    -- net total, from the daily totals
  avg = 108,         -- math.floor(copper / n); nil when n == 0
  low = 95, high = 120,          -- copper per unit, from the dated sales in range; nil when none
  profit = 110,      -- per costed unit: math.floor((Σkd - Σk) / Σkn + 0.5) over the dated sales in range; nil when Σkn == 0
  profitEst = true,  -- any of those costs estimated; nil otherwise
  costed = 40,       -- Σkn; nil when 0
  sales = { ... },   -- the dated sale entries in range, newest first (equal times: the later entry first)
  undated = 80,      -- math.max(0, n - Σ n of sales)
}
```

- **Totals:** over `sel.list`, every `b.cash["in"].ah[ch][item] = { copper, n }` (every channel; today it is always `"ah"`), item `0` being unmatched sales.
- **Dated sales in range:** a sale counts when the character matches (`opts.char == nil`, or `sale.c == opts.char`) and:
  - Session range or `opts.sessionID`: `sel.ids[sale.sid]`.
  - Today or Week: `sel.include(day)` of its local date (`ns.DayKey(t)`, looked up once per 900-second step of `t`, as `Log.Entries` does).
  - All time: always.
- **Reading back:** walk `db.sales` from the end. For Today stop at the first sale with `t < now - 2 * 86400`, for Week at `t < now - 8 * 86400`, for a session range at `t <` the earliest `start` of the sessions in `sel.ids`; All time reads everything.
- A sale's unit price is `math.floor(d / n)`; a sale with `n == 0` gives no unit price.
- A dated sale whose item has no daily total still gets a row, with `n` and `copper` summed from its dated sales.
- Unmatched sales (no `i`) go to item 0.

- [ ] **Step 1: Write the failing tests** in `tests/test_sales.lua`. Helpers: `bucket(cash)` gives `{ cash = { ["in"] = { ah = { ah = cash } } }, activity = {}, active = 0 }`; a session with id, char, start, `startDay` and that cash; a folded day `db.days["20261208:Ann-Realm"] = { day = "20261208", chars = { ["Ann-Realm"] = true }, cash = ..., activity = {}, active = 0 }`. Use `NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15 })` and pass `now = NOW`.

```lua
test("sales view: totals come from the daily totals, folded days included", function()
  -- session 1 (today, Ann): Silverleaf 10 for 950; folded Dec 8 (Ann): Silverleaf 5 for 500; no dated sales
  local rows = ns.Sales.View(db, { range = "all", now = NOW })
  eq(#rows, 1)
  eq(rows[1].item, 765); eq(rows[1].n, 15); eq(rows[1].copper, 1450); eq(rows[1].avg, 96)
  eq(rows[1].low, nil); eq(rows[1].profit, nil); eq(rows[1].sales, {}); eq(rows[1].undated, 15)
end)

test("sales view: low-high and profit from the dated sales; undated units", function()
  -- totals: Swiftthistle 140 units for 15120 (session 1, Ann)
  -- dated (session 1, Ann): t=NOW-100 ×20 d=2200; t=NOW-50 ×40 d=4080 k=2400 kn=40 kd=4080 e=true
  local row = ns.Sales.View(db, { range = "all", now = NOW })[1]
  eq(row.avg, 108); eq(row.low, 102); eq(row.high, 110)
  eq(row.profit, 42); eq(row.profitEst, true); eq(row.costed, 40)
  eq(row.sales[1].t, NOW - 50); eq(row.sales[2].t, NOW - 100)
  eq(row.undated, 80)
end)

test("sales view: the Session range takes only that session's sales", function()
  -- Ann's session 1 (morning) and session 2 (afternoon, open), both today, each with one dated sale
  -- of item 765 and a daily total for it (session 1: ×2 for 200, session 2: ×3 for 330)
  local rows = ns.Sales.View(db, { sessionID = 2, now = NOW })
  eq(#rows[1].sales, 1); eq(rows[1].sales[1].sid, 2); eq(rows[1].n, 3); eq(rows[1].undated, 0)
  rows = ns.Sales.View(db, { range = "today", now = NOW })
  eq(#rows[1].sales, 2); eq(rows[1].n, 5)
end)

test("sales view: range and character filter the dated sales", function()
  -- dated sales of 765: Ann yesterday (×1 d=90), Ann today (×1 d=100), Bob today (×1 d=120); totals to match
  eq(#ns.Sales.View(db, { range = "today", char = "Ann-Realm", now = NOW })[1].sales, 1)
  eq(#ns.Sales.View(db, { range = "week", char = "Ann-Realm", now = NOW })[1].sales, 2)
  eq(#ns.Sales.View(db, { range = "week", now = NOW })[1].sales, 3)
end)

test("sales view: unmatched sales gather on item 0 and keep their names", function()
  -- totals: item 0, 3 units for 135; dated: { t = NOW - 200, nm = "Mystery", n = 2, d = 95 } and
  -- { t = NOW - 100, n = 1, d = 40 } (seeded, no name)
  local row = ns.Sales.View(db, { range = "all", now = NOW })[1]
  eq(row.item, 0); eq(row.n, 3); eq(row.sales[1].nm, nil); eq(row.sales[2].nm, "Mystery")
end)

test("sales view: odd data never goes negative or divides by zero", function()
  -- totals 765: 2 units for 200; dated 765: ×5 d=500; dated 999 (no total): ×3 d=300;
  -- totals item 0: 0 units for 0
  local rows = ns.Sales.View(db, { range = "all", now = NOW })
  eq(#rows, 3)
  eq(rows[1].item, 999); eq(rows[1].n, 3); eq(rows[1].copper, 300); eq(rows[1].avg, 100); eq(rows[1].undated, 0)
  eq(rows[2].item, 765); eq(rows[2].n, 2); eq(rows[2].undated, 0)
  eq(rows[3].item, 0); eq(rows[3].avg, nil); eq(rows[3].undated, 0)
end)
```

Fill in the setup each comment describes, with these exact numbers. Every dated sale in these tests belongs to an Ann session that has the matching daily total, unless the comment says it has none.

- [ ] **Step 2: Run the tests to see them fail.**

- [ ] **Step 3: Implement** `Sales.View`.

- [ ] **Step 4: Run both suites.** Both end `0 failed`.

- [ ] **Step 5: Commit.** `git commit -m "AH Sales: per-item rows from the daily totals and the dated sales" -- Coffer/Sales.lua tests/test_sales.lua` (after `git add`).

---

### Task 4: The AH Sales tab, and docs

**Files:**
- Create: `Coffer/SalesTab.lua`
- Modify: `Coffer/UI.lua` (`list:Show`: a `"row"` line with `sub = true` is drawn like an item line: indented 22 and in the small font)
- Modify: `Coffer/Coffer.toc` (`SalesTab.lua` after `LogTab.lua`)
- Modify: `README.md` ("The window": an **AH Sales** bullet after Log; the intro's tab mention stays generic), `CHANGELOG.md` (one line under `### Unreleased`, after the Log line)
- Test: `tests/test_frame.lua`

**Interfaces:**
- Consumes: `Sales.View` (Task 3); `UI.AddTab`, `UI.ItemText(id) -> text, icon`, `UI.Coin`, `UI.Signed`, `UI.Refresh`; `ctx = { db, char, range, sessionID, view, state }`; `ctx.state.expanded`.
- Produces: the tab `{ key = "sales", label = "AH Sales", empty = "No auction sales yet.", lines = lines }`.

**Lines** (grey is `|cff999999`, as in LogTab.lua):
- **Item line:** `{ kind = "row", icon, text, right = UI.Coin(row.copper), click, tip }`.
  - Icon and name: `UI.ItemText(row.item)`. For item 0: `Unknown item` and `Interface\\Icons\\INV_Misc_QuestionMark`.
  - Text: the name, two spaces, then grey `sold <n>`. Add `   avg <coin>` when `avg`. Add ` (<low>-<high>)` when `low`, or ` (<low>)` when `low == high`. Add ` · profit <~ when profitEst><UI.Signed(profit)> each` when `profit`. Then the expand marker the Earned lines use (`  |cff999999+|r`, or `-` when open).
  - The click toggles `state.expanded["sale:" .. row.item]` and calls `UI.Refresh()`.
  - The tip shows the game's item tooltip when `tooltip.SetItemByID` exists and the item isn't 0, else the name. Then `Profit counts the <costed> units whose cost Coffer knows.` when `costed` is less than the dated units, then `Click to see each sale.`
- **When open, one sub line per dated sale:** `{ kind = "row", sub = true, text, right = UI.Coin(sale.d) }`.
  - Text: grey `%b %d %H:%M` of `t`, two spaces, the mail name and a space (item 0 only, when `nm`), `×<n>`, then two spaces and `<UI.Coin(floor(d / n))> each` when `n > 0`.
  - Then, when `undated > 0`: `{ kind = "row", sub = true, text = GREY .. "+ " .. undated .. " earlier units sold, no dates|r" }`.

- [ ] **Step 1: Write the failing tests** in `tests/test_frame.lua`, next to the Log tab tests. Load `Coffer/Sales.lua` and `Coffer/SalesTab.lua` in a `loadSales(w)` like `loadLog`. Record data straight into the world after `w:login()`: `local d, s = w.ns.Events.db(), w.ns.state.session`; `w.ns.Sessions.Record(d, s, { { t = s.start + 60, d = 950, cat = "ah", ch = "ah", item = 765, n = 10, o = "herbing" } })`; `w.ns.Sales.Add(d, s, { { t = s.start + 60, i = 765, n = 10, d = 950 } })`.
  - `"frame: the AH Sales tab lists one line per item"`:
    - with `UI.state.tab = "sales"`, one row whose text contains `Silverleaf`, `sold 10`, `"avg " .. UI.Coin(95)` and `"(" .. UI.Coin(95) .. ")"`, and whose money is `UI.Coin(950)` (`UI.Coin` colours the g/s/c letters, so build expected text with it; use `find(x, 1, true)`);
    - clicking it shows a second row with `sub == true` whose text contains `×10` and `UI.Coin(95) .. " each"`;
    - clicking again leaves one row.
  - `"frame: AH Sales shows Unknown item and undated units"`:
    - record an unmatched sale (no item, `n = 2`, `d = 95`, `o = "unknown"`) with no `Sales.Add`;
    - the row reads `Unknown item` and `sold 2`;
    - opened, its only sub row reads `+ 2 earlier units sold, no dates`.
  - `"frame: AH Sales with no sales says so"`: one row reading `No auction sales yet.`
  - `"frame: the tab bar has AH Sales after Log"`: `UI.frame.tabBar[5]` has text `AH Sales`.

- [ ] **Step 2: Run the tests to see them fail.**

- [ ] **Step 3: Implement** `SalesTab.lua` (header comment as LogTab.lua's), the `sub` rows in `UI.lua`, the TOC line, then the docs:
  - README bullet, in the style of the Log bullet: **AH Sales** lists what you sold on the auction house in the range, one line per item, biggest total first: units sold, the average price each and the net total after the AH cut. Sales from now on, and those in the last 30 days' log when you update, also give the lowest and highest price each and, for items you bought or crafted with a known cost, the profit on one. Click an item to see each dated sale; older sales are counted in the totals but have no dates. Sales Coffer couldn't match to an item are under Unknown item.
  - CHANGELOG: `- An AH Sales tab lists what you sold on the auction house, one line per item: units, average price, the range of prices and profit each where known, and each sale's date and price a click away`

- [ ] **Step 4: Run both suites.** Both end `0 failed`.

- [ ] **Step 5: Commit.** `git commit -m "AH Sales tab: one line per item with its sales a click away" -- Coffer/SalesTab.lua Coffer/UI.lua Coffer/Coffer.toc README.md CHANGELOG.md tests/test_frame.lua` (after `git add`).

---

## In-game checklist (for the PR)

On each client (Retail, Mists Classic, Classic Era, TBC Anniversary, Forever):
- [ ] AH Sales sits after Log on the bottom bar; five tabs fit at the smallest width.
- [ ] After the update, the tab lists the AH sales from the log at once (no sale counted twice after a `/reload`).
- [ ] Take an AH sale mail: its item's line grows by that sale; opened, the newest sub line matches the mail (units, net, price each).
- [ ] Session, Today, Week and All time change the lines; All characters adds alts' sales.
- [ ] An item with older sales shows `+ N earlier units sold, no dates`.
- [ ] A bought or crafted item shows profit each; an estimated cost shows `~`.
- [ ] Hover an item: the game's item tooltip, then Coffer's lines.
