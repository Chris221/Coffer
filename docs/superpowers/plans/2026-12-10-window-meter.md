# Window meter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle the Coffer window as summary cards + tabbed Details-style bars.

**Architecture:** Pure helpers in `Coffer/UI.lua` (tested on Lua 5.4 through `tests/test_ui.lua`) compute
bars, percents, cards, icons and colours; the frame part of `UI.lua` only draws them.

**Tech Stack:** Lua 5.1 (WoW Forever, Interface 16001), test harness `lua tests/run.lua`.

**Spec:** `docs/superpowers/specs/2026-12-10-window-meter-design.md`

## Global Constraints
- No pcall around Coffer's own code; frames built on first open only.
- Labels unchanged ("Already owned", "Gear resold", "(est.)", "(some est.)").
- Close button keeps hiding the frame directly (combat-safe).
- Commit messages single-line `-m`, no attribution.

## Review Focus
- Total of zero (nothing earned / spent): no divide by zero, bars empty, percent 0.
- Negative or zero copper rows (an origin with only unsold stock): fraction 0, not negative.
- Unknown origin or spent category: still gets a fallback icon and colour.
- No per hour (under minimum active time): card shows a dash-free placeholder ("—" not used; "n/a").
- Item rows under an expanded activity: no bar, no percent.

---

### Task 1: Pure helpers

**Files:** Modify `Coffer/UI.lua`; Test `tests/test_ui.lua`

**Interfaces — Produces:**
- `Labels.icons[origin|cat]`, `Labels.colors[origin]` → `{r,g,b}`; `Labels.Icon(key)`, `Labels.Color(key)` with fallbacks.
- `UI.Bars(lines)` → same lines, each with `copper > 0` line getting `frac` (0..1, top = 1) and `pct`
  (integer percent of the sum of kind ~= "item" lines); others `frac = 0, pct = 0`. Item lines untouched.
- `UI.Cards(view)` → `{ earned, spent, net, perHour }` (perHour may be nil).
- `UI.SubLine(view)` → "Active 1h 52m · Cash in 2g" plus " · Transfers in X / out Y" when non-zero.
- `UI.Lines` origin lines gain `tip` (the old note); `note` dropped from display.

- [ ] Tests: bars top frac 1 and pct sums to ~100; zero total safe; item lines untouched; every
  `Labels.origins` / `Labels.spent` key has icon and colour; unknown key falls back; cards from a view;
  sub line with and without transfers.
- [ ] Implement, run `lua tests/run.lua`, all pass. Commit.

### Task 2: Frame

**Files:** Modify `Coffer/UI.lua` (frame part only)

- [ ] Size 560x440. Cards row (4 tiles, backdrop, label + coin value; net green/red). Sub line.
- [ ] Tabs Earned | Spent | History (buttons, current one disabled, saved in `ui.tab`).
- [ ] One full-width list; bar rows (StatusBar with `Interface\TargetingFrame\UI-StatusBar`, icon,
  name, money, pct); item rows plain; history rows alternating shade.
- [ ] Load-test still passes (`lua tests/run.lua`). Commit.

### Task 3: Docs
- [ ] README / CHANGELOG describe cards, tabs and bars. Commit and push.
