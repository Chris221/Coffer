# /coffer bug implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `/coffer bug` and a "Report a problem" link open Snag's report box for Coffer. Coffer hands Snag a context block of its recent gold changes and item pickups, so a player's "this looks wrong" report can be acted on.

**Architecture:**
- A new pure module `Coffer/Report.lua` builds the context string from saved data.
- `Bags.Pickup` keeps a 20-entry pickup buffer.
- `Events.lua` owns `E.ReportProblem()`, used by the slash command and the window link, and registers the context with `SnagAPI` at load.
- `SnagAPI` is read through `E.api`, so tests fake it per world.

**Tech Stack:** Lua 5.1 (the game) and 5.4 (tests).

**Spec:** C:\Users\Chris\Documents\GitHub\Snag-player-reports\docs\superpowers\specs\2026-12-18-player-reports-design.md. Read "Coffer", "Coffer's context block" and call 6. Snag's side is in that repo's plan; this plan only needs the `SnagAPI` contract below.

**Worktree:** C:\Users\Chris\Documents\GitHub\Coffer-bug (branch `feat/coffer-bug`, cut from `feat/multi-client`). Commit and push are allowed. Don't merge or tag.

## Global Constraints

- **`SnagAPI` contract (from Snag):** the global table `SnagAPI` with `API == 1`, `ReportProblem(folder)` and `SetContext(folder, fn)`. `fn()` returns one string.
- **Without a usable `SnagAPI`:**
  - `E.ReportProblem()` prints exactly `Coffer: to report a problem, install or update Snag. It makes a report to paste at bugs.chrissiena.com.`
  - A Lua error from `ReportProblem` is caught and printed as the same line.
- **Context format.**
  - First line, the summary: `Coffer <version> on <client> (<interface>), probe <on|off>`.
  - Then up to 20 gold lines and 20 pickup lines, merged by time, oldest first and newest last:
    - gold: `HH:MM:SS gold <d> <cat>`, where `<d>` is signed copper, as in `14:46:20 gold -24 vendorbuy`;
    - pickup: `HH:MM:SS item <id> x<n> <origin>`, with ` (guess)` when `est`, as in `14:34:23 item 2450 x1 herbing`.
  - Records missing `t` are skipped.
- **Never print** `c`, `sid`, `s`, `ch` or any name. Only `t, d, cat, item, n, o, est` are read.
- **Client names** by interface number:
  - 16000-16999: `forever`
  - 10000-19999: `era`
  - 20000-29999: `tbc`
  - 50000-59999: `mists`
  - 100000 and up: `retail`
  - anything else: `unknown`
- **Version:** `(api.C_AddOns and api.C_AddOns.GetAddOnMetadata or api.GetAddOnMetadata)("Coffer", "Version")`, or `?` when missing.
- **Time of day:** `E.ask(E.api.date, "%H:%M:%S", t)`, falling back to `os.date("%H:%M:%S", t)`.
- **`CofferDB.recentPickups`:** entries `{ t = epoch, item, n, o, est }`, oldest first, capped at 20 by dropping the oldest.
- **Lua 5.1 only.**

## Review Focus

1. **Saved data from 1.0.0** (no `recentPickups`, and events without some fields) builds a context with no error. Task 1.
2. **A character with no gold changes or pickups yet** gets a context that is just the summary line. Task 1.
3. **Snag missing, old (no `SnagAPI` or no `API`), or raising inside `ReportProblem`** gives the install line and no Lua error. Task 2.
4. **Snag loading after Coffer** (no `OptionalDeps` effect): the context is still registered by the first report or at `PLAYER_ENTERING_WORLD`. Task 2.
5. **No player or alt names in the context**, even when records carry `c`. Task 1.

---

### Task 1: Report.lua and the pickup buffer

**Files:**
- Create: `Coffer/Report.lua`, `tests/test_report.lua`
- Modify:
  - `Coffer/Coffer.toc`: add `Report.lua` after `Bags.lua`.
  - `tests/fake_wow.lua`: add `"Report"` to `FILES` after `"Bags"`.
  - `tests/run.lua`: add `"test_report"` to `FILES`.
  - `Coffer/Core.lua`: `InitDB` defaults `recentPickups` to `{}`.
  - `Coffer/Bags.lua`: `Bags.Pickup`'s `add()` appends to `db.recentPickups`.
- Test: `tests/test_report.lua`, `tests/test_load.lua` (InitDB), `tests/test_events.lua` (the pickup buffer)

**Interfaces:**
- Produces:
  - `ns.Report.RECENT = 20`.
  - `ns.Report.Client(interface: number|nil) -> string`.
  - `ns.Report.Context(db, opts) -> string`, where `opts = { version = string, interface = number|nil, probe = bool, clock = function(t) -> "HH:MM:SS" }`.
  - `ns.Report.Remember(db, entry)` appends to `db.recentPickups`, creating it if missing, and trims to `RECENT`.

- [ ] **Step 1: Write the failing tests** in `tests/test_report.lua` (`load_addon` Core then Report):
  - `report: client names by interface`: `Client(16001)` is `"forever"`, `11509` is `"era"`, `20506` is `"tbc"`, `50504` is `"mists"`, `120107` is `"retail"`, `nil` is `"unknown"`.
  - `report: summary only when nothing happened`: `Context({ events = {} }, {version="1.1.0", interface=120107, probe=false, clock=fmt})` equals `"Coffer 1.1.0 on retail (120107), probe off"`.
  - `report: gold and pickups merged by time, newest last, no names`:
    - events `{ {t=100,d=-24,cat="vendorbuy",c="Mainy-Realm",sid=1,ch="vendor"}, {t=300,d=500,cat="vendor"} }`;
    - recentPickups `{ {t=200,item=2450,n=1,o="herbing"}, {t=400,item=765,n=3,o="unknown",est=true} }`;
    - `clock` returns `"T"..t`;
    - the lines after the summary are exactly `T100 gold -24 vendorbuy`, `T200 item 2450 x1 herbing`, `T300 gold 500 vendor` and `T400 item 765 x3 unknown (guess)`;
    - the result contains no `Mainy`.
  - `report: only the last 20 of each`: 30 events and 25 pickups give 41 lines (1 + 20 + 20). The oldest gold line kept is event 11.
  - `report: old saved data`: no `recentPickups` and an event without `t` gives no error, and that event is skipped.
  - `report: Remember keeps 20, oldest dropped`.
  - Add `eq(db.recentPickups, {})` to `test_load.lua`'s InitDB test.
  - `events: pickups are remembered for reports` in `test_events.lua`: after `herbs(w, 5)`, `w:db().recentPickups[#...]` has `item == 765`, `n == 5` and `o == "herbing"`, plus a `t`.
- [ ] **Step 2: Run them and expect failures.** `lua tests/run.lua test_report`.
- [ ] **Step 3: Implement.**
  - In `Bags.Pickup`, `add()` calls `ns.Report.Remember(db, { t = tonumber(E.ask(E.api.time)), item = itemID, n = count, o = o, est = extra and extra.est or nil })` after `Tally.Add`, when `db` exists.
  - `Context` sorts merged entries by `t`, and keeps input order when equal.
- [ ] **Step 4: Run both Lua versions and expect a pass.** `lua tests/run.lua`, then `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-bug && lua5.1 tests/run.lua"`.
- [ ] **Step 5: Commit.** `git commit -m "Report: a context block of recent gold changes and pickups, and a 20-pickup memory"`

### Task 2: `/coffer bug` and the SnagAPI hookup

**Files:**
- Modify: `Coffer/Events.lua`:
  - `E.ReportProblem()`;
  - `commands.bug`;
  - a `HELP` line `"  /coffer bug - report something Coffer got wrong (needs Snag)"` before the probe line;
  - context registration in `ADDON_LOADED` and again at `PLAYER_ENTERING_WORLD`.
- Test: `tests/test_events.lua`, `tests/test_ui.lua` (the slash help test lists `bug`)

**Interfaces:**
- Consumes: `ns.Report.Context`, `ns.Report.Client` (Task 1).
- Produces:
  - `E.ReportProblem()`: used by Task 3's link.
  - `E.ContextText() -> string`: gathers `opts` from `E.api` (version, `select(4, GetBuildInfo())`, `state.probe`, the clock) and calls `Report.Context(db(), opts)`.

- [ ] **Step 1: Write the failing tests** in `tests/test_events.lua`, using `new_world` with `w.api.SnagAPI` set to a fake that records its calls:
  - `bug: /coffer bug opens Snag's report box for Coffer`: `w.ns.Events.Slash("bug")` gives `ReportProblem` the argument `"Coffer"` once.
  - `bug: Coffer gives Snag its context at load`:
    - after `w:login()`, `SetContext` was called with `"Coffer"` and a function;
    - calling that function returns a string starting with `Coffer `, and containing `item 765 x5 herbing` after `herbs(w, 5)`.
  - `bug: without a usable SnagAPI, one install line`. Each of these prints exactly the install line from Global Constraints, with no error:
    - `SnagAPI` nil;
    - `{}` (no `API`);
    - `{API=1, ReportProblem=function() error("x") end}`.
  - Extend the help test in `tests/test_ui.lua` so `bug` is among the listed commands.
- [ ] **Step 2: Run them and expect failures.**
- [ ] **Step 3: Implement.**
  - `E.ReportProblem` checks `type(api) == "table" and api.API and type(api.ReportProblem) == "function"`, then `pcall`s it, and prints the line when the check fails or the call errors.
  - Registration uses `SetContext("Coffer", E.ContextText)` inside `pcall`, at both events. `E.ReportProblem` also registers it right before opening the box, so a late-loading Snag still gets it.
- [ ] **Step 4: Run both Lua versions and expect a pass.**
- [ ] **Step 5: Commit.** `git commit -m "/coffer bug opens Snag's report box with Coffer's recent activity"`

### Task 3: The window link and the docs

**Files:**
- Modify:
  - `Coffer/UI.lua`:
    - in `build()`, a small `Button` with the text "Report a problem" at the body's BOTTOMRIGHT;
    - shrink the list's height by 18 so they don't overlap;
    - `OnClick` calls `ns.Events.ReportProblem()`.
  - `README.md`:
    - a `/coffer bug` row in the Commands table, after `/coffer help`;
    - in "Bugs and ideas", one sentence: anything that looks wrong, type `/coffer bug` (or click "Report a problem") and paste the report at bugs.chrissiena.com, with Snag installed.
  - `CHANGELOG.md`, under `### Unreleased`: "Report a problem from the window or with `/coffer bug`: Snag makes a report with Coffer's recent activity to paste at bugs.chrissiena.com. Retail, Mists, Classic Era and TBC Anniversary are new, so please report anything odd there".
- Test: `tests/test_frame.lua`

- [ ] **Step 1: Write the failing test.** `frame: the Report a problem link opens Snag's box`, using `withFrameApi`:
  - after the window is built, `texts()` contains `Report a problem`;
  - firing that button's `scripts.OnClick()` with `w.api.SnagAPI` faked calls `ReportProblem("Coffer")`.
- [ ] **Step 2: Run it and expect a failure.** `lua tests/run.lua test_frame`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run both Lua versions and expect a pass.**
- [ ] **Step 5: Commit.** `git commit -m "Window: Report a problem link; README and changelog for /coffer bug"`

### Finish

- [ ] Push `feat/coffer-bug`. It merges after `feat/multi-client`, and only when Chris says so.
