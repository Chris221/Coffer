# Translatable text (translations PR 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every piece of Coffer's own text goes through one lookup, as whole sentences with named blanks. Dates, coin letters and the Auction House mail sender follow the game's language. English players see no change.

**Architecture:** A new `Coffer/Locale.lua`, loaded first, gives `ns.L(english, values)` and `ns.Ln(one, other, n, values)`. Each file's text is moved behind them, one area per task. A test-only "marked" language wraps every looked-up line in `«…»`. A shared test helper collects all visible text (frames, tooltips, chat) and fails on any English left outside a mark.

**Tech Stack:** WoW addon Lua 5.1 (tests on Lua 5.4 and 5.1), the repo's own test runner (`tests/run.lua`), fake client (`tests/fake_wow.lua`) and frame stub (`tests/frame_stub.lua`).

**Spec:** `docs/superpowers/specs/2026-12-20-translations-design.md`

## Global Constraints

- Lua 5.1 only: no `//`, no `goto`, no `table.unpack` (use `unpack`); files UTF-8 with LF line endings.
- English output must not change. The existing tests pass unchanged, except test_query's `startLabel` check, which Task 2 changes.
- Blanks are named, in braces: `{zone}`. Filled by Coffer's own helper, never `string.format`. Text never contains a literal brace.
- Keys are literal English strings at every `L(...)`/`Ln(...)` call (a later scan finds them). No text is looked up while files load: labels become lookups when shown.
- Whole sentences: a sentence built from pieces becomes one line with blanks. List separators (`", "`, `" · "`) are lines too.
- Prefer wording that doesn't change with a count. Where English must change, use `Ln(one, other, n, values)`.
- Game words stay the game's: zone, area, item, mob, player and realm names. "Coffer" is never translated. The addon's name is never written in the plural.
- Translated text is never cut, padded or re-cased by bytes (`:sub`, `#`, `:upper`, `:lower`). The capital card headers are written as capitals.
- Nothing in a language is saved or sent. Saved data and messages between players keep codes.
- Stays English, not through `L`:
  - the probe lines;
  - the bug report's contents;
  - `/coffer board check | echo | fake` and their output;
  - slash command words.
- Buttons, tabs and column headers size to their text, never smaller than today: Save name 104, Back 72, Report a problem 110, range buttons 78. The window's minimum width grows to fit.
- Never name the addons ideas came from, anywhere. Commit by path with a single-line `-m`. No attribution lines.
- Run tests from the repo root:
  - Lua 5.4: `lua tests/run.lua`
  - Lua 5.1: `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-lang && lua5.1 tests/run.lua"`

## Review Focus

1. **A blank's value with `%`, `{` or `}` in it**, such as an item or player name, is inserted as is. Filling never breaks or loops: Task 1, `fill: values are inserted literally`.
2. **English unchanged where the game supplies words.**
   - Each of the 12 months reads exactly as `%b` does today.
   - With the client's coin letters set to g, s and c, money reads exactly as today.
   - Task 2: `date: English month names match %b for all twelve months` and `coins: the client's own letters, g s c when absent`.
3. **Labels frozen at load.** A label table filled while the file loads would stay English forever. Task 3, `marked: labels are looked up when shown`, switches the mark on after loading and expects marked labels.
4. **Text that only appears with certain data.** Examples:
   - a mixed-source drop's "and N more";
   - a crafted item's "One craft … used:";
   - unsold and unpriced notes;
   - the Board's "alt of";
   - a sale with a mob.

   Each marked run must use data that shows them. Tasks 3 and 4 list the data each run needs.
5. **A long label must not overlap the window.** A long label widens the button and the window's minimum width. Task 3, `width: a long label widens its button and the window's minimum`.

---

### Task 1: The lookup and the marked-run helper

**Files:**
- Create: `Coffer/Locale.lua`
- Modify: `Coffer/Coffer.toc` (Locale.lua first after the Libs lines, before Core.lua)
- Modify: `tests/run.lua` (`load_addon` loads `Coffer/Locale.lua` into an `ns` that has no `L` yet, unless the path is Locale.lua itself)
- Modify: `tests/fake_wow.lua` (FILES starts with `"Locale"`)
- Create: `tests/marked.lua` (helper module), `tests/test_locale.lua`
- Modify: `tests/run.lua` FILES (add `"test_locale"` after `"test_load"`)
- Modify: `tests/test_load.lua` if it checks the toc's file list order

**Interfaces:**
- Produces:
  - `ns.L(english, values)`: string.
    - Takes the text for the current column, or `english` when none.
    - With the mark on, it is `mark(english)` instead.
    - It then fills `{name}` blanks from the `values` table: each value goes through `tostring` and is inserted literally. A blank with no value is left as written.
    - `values` may be nil.
  - `ns.Ln(one, other, n, values)`: string. `ns.L(n == 1 and one or other, values)`, where `values.n` defaults to `n`. The `values` table is not changed.
  - `ns.Locale.COLUMNS = { deDE = 1, frFR = 2, esES = 3, esMX = 3, ptBR = 4, itIT = 5, ruRU = 6, koKR = 7, zhCN = 8, zhTW = 9 }`
  - `ns.Locale.add(english, ...)`: stores the nine values as one row.
  - `ns.Locale.Use(code)`: sets the column (nil for English and unknown codes). Returns true when `code` has a column.
  - When the file loads: `Locale.Use(GetLocale and GetLocale())`.
  - `ns.Locale.Mark(fn)`: the test hook; fn(english) returns the shown text, and nil turns it off.
- `tests/marked.lua` produces:
  - `marked.on(ns)` sets the mark to `"«" .. s .. "»"`; `marked.off(ns)`.
  - `marked.tooltip()` returns a GameTooltip recorder (AddLine, AddDoubleLine, SetText and the no-ops the game's tooltip has) plus its `lines` list.
  - `marked.leftover(texts, allow)`: a list of the English words found. It works like this:
    - `texts` is a list of strings.
    - It removes `«…»` spans, colour codes `|cffxxxxxx`/`|r`, texture codes `|T…|t`, and hyperlinks `|H…|h…|h`.
    - It removes every string in `allow`.
    - Always allowed: `Coffer`, `item:%d+`, and a slash command from `/coffer` up to a `:` or the end.
    - It returns each remaining run of two or more ASCII letters.
  - `marked.check(texts, allow)` calls `eq(marked.leftover(texts, allow), {})`.

- [ ] **Step 1: Write the failing tests** in `tests/test_locale.lua`:
  - `L: English when no column` asserts `ns.L("Earned") == "Earned"`.
  - `L: a row's column` adds a row with `Locale.add("Earned", "Verdient", "Gagné", "Ganado", "Ganho", "Guadagnato", "Заработано", "획득", "收入", "收入")` and checks:
    - `Use("deDE")` gives "Verdient";
    - `Use("esMX")` gives "Ganado";
    - `Use("enUS")` returns false and gives "Earned".
  - `fill: named blanks in any order` asserts `L("{b} then {a}", { a = 1, b = "x" }) == "x then 1"`.
  - `fill: values are inserted literally` asserts `L("in {zone}", { zone = "50% {off}" }) == "in 50% {off}"`.
  - `fill: a missing value leaves the blank` asserts `L("in {zone}") == "in {zone}"`.
  - `Ln: one and other` asserts `Ln("1 day ago", "{n} days ago", 1) == "1 day ago"` and `Ln(..., 3) == "3 days ago"`.
  - `mark: every lookup is marked, blanks filled inside` asserts `L("in {zone}", { zone = "Elwynn" }) == "«in Elwynn»"`.
  - `marked.leftover` asserts:
    - `leftover({ "«Earned» 12g", "|cffffffffBag|r" }) == { "Bag" }`;
    - `leftover({ "Mainy" }, { "Mainy" }) == {}`;
    - `leftover({ "item:123", "/coffer alt add <Name>: «adds»" }) == {}`.
- [ ] **Step 2: Run them to see them fail.** Run `lua tests/run.lua test_locale`. It should FAIL, because Coffer/Locale.lua is missing.
- [ ] **Step 3: Implement Locale.lua, the loader change, the toc line and tests/marked.lua** to the interfaces above.
  - Fill with `gsub("{([%a_]+)}", fn)`, where fn returns `tostring(values[name])`, or the blank unchanged when the value is nil. A function replacement inserts values literally.
- [ ] **Step 4: Run both suites.** Both should pass, with every existing test passing unchanged.
- [ ] **Step 5: Commit.** `git add Coffer/Locale.lua Coffer/Coffer.toc tests/run.lua tests/fake_wow.lua tests/marked.lua tests/test_locale.lua tests/test_load.lua && git commit -m "Locale: L/Ln lookup with named blanks, test mark and visible-text check" -- <same paths>`

### Task 2: Game words: dates, coin letters, the Auction House sender

**Files:**
- Modify:
  - `Coffer/Core.lua`: `ns.Date`, the 12-hour AM/PM, `ns.StartText`, and `StampSession`'s `startLabel`.
  - `Coffer/Query.lua`: coin letters at lines 48-50, and the `UI.lua:318` duration letters if they live here.
  - `Coffer/Hooks.lua`: `fromAH`, `isAHReturn`.
  - `CHANGELOG.md`: two Unreleased lines, with no full stop (house style).
- Test:
  - `tests/test_clock.lua`;
  - `tests/test_query.lua` (the `startLabel` check at lines 225-230 becomes "is not saved");
  - `tests/test_events.lua` or wherever auction mail is tested (find with `grep -n "isAHReturn\|Auction House" tests/*.lua`).

**Interfaces:**
- Produces:
  - `ns.Date(fmt, t)`, which callers keep using.
    - It replaces each `%b` in `fmt` with `ns.L(<month>)`, where the months are `"Jan" … "Dec"`, before calling the game's `date`. The month name has its `%` escaped.
    - `%%` stays as it is.
    - AM and PM become `ns.L("AM")` and `ns.L("PM")`.
  - Callers' layouts become lines, for example `ns.Date(ns.L("%b %d %H:%M"), t)`. Tasks 3 and 4 convert the callers in their files.
  - `ns.Format.CoinLetters()` returns three strings: gold, silver and copper.
    - Each is the client's `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL` or `COPPER_AMOUNT_SYMBOL` when that is a non-empty string, else `"g"`, `"s"` or `"c"`.
    - It is read at call time.
  - The Auction House sender is the client's `BUTTON_LAG_AUCTIONHOUSE` (read through `E.api`) when that is a non-empty string, plus the English `"Auction House"` always.

- [ ] **Step 1: Write the failing tests.**
  - `date: English month names match %b for all twelve months`. For each month 1-12, `ns.Date("%b", t)` equals the game's `date("%b", t)`, through the fake or os.date.
  - `date: %b comes from the file`. With a row `add("Dec", "Dez.", …)` and `Use("deDE")`, `ns.Date("%d %b", <Dec 19>)` equals `"19 Dez."`.
  - `date: AM/PM from the file`. With the 12-hour clock on, a row `add("PM", …)` and `Use("deDE")`, the result ends with the German value.
  - `date: a saved start label is no longer written`, in test_query: after `StampSession`, `db.sessions[id].startLabel == nil` and `start` is set.
  - `date: an old session with only startLabel still shows it`, already in test_clock: unchanged.
  - `coins: the client's own letters, g s c when absent`:
    - with no globals, `Money(1234567)` reads as today;
    - with `GOLD_AMOUNT_SYMBOL = "G"` and the others set, it uses G, S and C;
    - with `GOLD_AMOUNT_SYMBOL = ""`, it uses g.
  - `AH mail: the client's own name for the Auction House`:
    - world api `BUTTON_LAG_AUCTIONHOUSE = "Auktionshaus"`;
    - a mail from "Auktionshaus" with no invoice and an unrecognised subject is taken as an Auction House return, the same outcome the existing English-sender test asserts.
  - `AH mail: English sender still recognised` when `BUTTON_LAG_AUCTIONHOUSE` is set to another language.
  - `AH mail: a numbered-blank subject`. `AUCTION_EXPIRED_MAIL_SUBJECT = "Auktion abgelaufen: %1$s"` recognises "Auktion abgelaufen: Leinenstoff".
- [ ] **Step 2: Run them to see them fail.** Run `lua tests/run.lua test_clock` (and the others). They should fail on the new assertions.
- [ ] **Step 3: Implement** the interfaces above. Remove the `startLabel` line from `StampSession`. `ns.StartText` and UI.lua's fallbacks stay.
- [ ] **Step 4: Run both suites.** All should pass.
- [ ] **Step 5: Add the CHANGELOG lines.**
  - "Auction House mail is recognised on game languages other than English"
  - "Dates and coin letters follow the game's language"
- [ ] **Step 6: Commit.** Commit by path with: `"Dates, coin letters and the Auction House sender follow the game's language"`.

### Task 3: The window (UI.lua) and the Earned hover

**Files:**
- Modify: `Coffer/UI.lua`, `Coffer/Drops.lua` (`TipLines`)
- Modify: `tests/frame_stub.lua`. Give frames `GetTextWidth`, which returns the bytes of `self.text`, colour codes aside, times 6, the same rule as `GetStringWidth`.
- Test: `tests/test_ui.lua`, `tests/test_frame.lua`, and a new `tests/test_marked.lua` (add `"test_marked"` to FILES, last).

**Interfaces:**
- Consumes: Task 1's `ns.L`, `ns.Ln` and `tests/marked.lua`; Task 2's `ns.Date` and `CoinLetters`.
- Produces:
  - `Labels.Origin(key, est)`, `Labels.Spent(key)`, `Labels.Channel(key)` and the transfer labels look up when called. The tables keep English keys only, as data.
  - `UI.FitWidth(button, minWidth)`: `button:SetWidth(math.max(minWidth, (button:GetTextWidth() or 0) + 24))`. It is used for:
    - Save name (104), Back (72), Report a problem (110);
    - the range buttons (78);
    - any other fixed-width button in UI.lua.
  - The window's minimum width counts those widths.

- [ ] **Step 1: Write the failing tests** in test_marked.lua.
  - `marked: the window, every tab and range`. Use test_frame's `openWindow` pattern with `marked.on(ns)`.
    - Data: earned rows of several origins (including an estimated one), spent rows, unsold items with and without prices, a crafted sale, and a mob drop with two mobs and more than three in total.
    - Draw the Earned, Spent and History tabs, on every range, and an open session.
    - Then `marked.check(stub.texts lines, allow)`, where allow holds the world's names, items, zones and areas.
  - `marked: hovers on the Earned tab`. Using `marked.tooltip()`, hover:
    - an item row (Drops lines, sale lines);
    - a crafted row;
    - the minimap button.

    Then check the tooltip's lines.
  - `marked: labels are looked up when shown`. Load UI.lua with the mark off, turn it on, then `Labels.Origin("mob")` should be `"«Mob drops»"`.
  - `width: a long label widens its button and the window's minimum`.
    - Use a test row `add("Save name", <a 40-letter German line>, …)` with `Use("deDE")`.
    - The Save name button's width is greater than 104.
    - The window's minimum width is greater than its English value. Expose the local `minWidth` as `UI.MinWidth(frame)` for this test.
- [ ] **Step 2: Run them to see them fail.** Run `lua tests/run.lua test_marked`. It should FAIL, listing English words left.
- [ ] **Step 3: Move every piece of UI.lua's and Drops.TipLines' text behind `L`/`Ln`.**
  - Whole sentences with blanks, following the Global Constraints. For example:
    - `"each: sold {sold} · cost {cost} · profit {profit}"`;
    - `"Still listed: {n} at {low}"` and `"Still listed: {n} at {low} to {high}"` as two lines.
  - The date layouts in UI.lua become lines (Task 2).
  - The capital headers are lines written in capitals.
  - Duration letters become `L("{n}m", { n = m })` and similar.
  - Apply `UI.FitWidth`.
- [ ] **Step 4: Run both suites.** All should pass, and every existing English assertion in test_ui and test_frame should be unchanged.
- [ ] **Step 5: Commit.** Commit by path with: `"Window text through the lookup; buttons fit their text"`.

### Task 4: The other tabs (Log, AH Sales, Wealth, Records, Board)

**Files:**
- Modify:
  - `Coffer/LogTab.lua`, `Coffer/Log.lua`;
  - `Coffer/SalesTab.lua`, `Coffer/Sales.lua`;
  - `Coffer/WealthTab.lua`, `Coffer/Wealth.lua` (including `DAY_FORMAT`);
  - `Coffer/RecordsTab.lua`, `Coffer/Records.lua`;
  - `Coffer/BoardTab.lua`, `Coffer/Board.lua` ("alt of", "(echo)", "1 day ago").
- Test: `tests/test_marked.lua`. Existing tests stay unchanged.

**Interfaces:**
- Consumes: Task 3's Labels functions and `UI.FitWidth`, and Task 2's `ns.Date`.
- Produces: no new names.

- [ ] **Step 1: Write the failing tests:** one marked run per tab, each with tooltip hovers.
  - **Log:**
    - a pickup with a mob (", from …");
    - a guessed sale;
    - a spent row with a channel;
    - looted coin;
    - each filter button.
  - **AH Sales:**
    - several sales, including more than one page;
    - an open item's lines.
  - **Wealth:**
    - day and hour bars;
    - a bar's hover;
    - the warband line.
  - **Records:**
    - best days and sessions;
    - a named session.
  - **Board:**
    - a peer with a named character and an alt;
    - an echo row;
    - a "last heard" hover.

  Use test_frame's `loadLog`, `salesWorld` and `wealthWorld` helpers, and test_board's setup.
- [ ] **Step 2: Run them to see them fail.**
- [ ] **Step 3: Move the text behind `L`/`Ln`.**
  - The Board's names stay as data. Its display adds `L("alt of {name}", …)` and `L("{name} (echo)", …)`.
  - "1 day ago" / "{n} days ago" become `Ln`.
  - The Wealth and Log date layouts become lines.
  - Fixed-width buttons get `UI.FitWidth`.
- [ ] **Step 4: Run both suites.** All should pass.
- [ ] **Step 5: Commit.** Commit by path with: `"Log, AH Sales, Wealth, Records and Board text through the lookup"`.

### Task 5: The settings page

**Files:**
- Modify: `Coffer/Options.lua`
- Test: `tests/test_marked.lua`

**Interfaces:**
- Consumes: Task 2's `ns.Format.CoinLetters()` for the separator examples. "Comma (12,345g)" becomes `L("Comma ({example})", { example = … })` with the client's gold letter.

- [ ] **Step 1: Write the failing test.** `marked: the settings page`, using test_options' `pageWorld`.
  - Every checkbox, the separator dropdown and its entries, and the clock radios.
  - The share lines and the hidden-characters label.
  - The reset popup's text, via `popupWorld`.
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Move Options.lua's text behind `L`.**
- [ ] **Step 4: Run both suites.** All should pass.
- [ ] **Step 5: Commit.** Commit by path with: `"Settings page text through the lookup"`.

### Task 6: Chat messages and the help text

**Files:**
- Modify the chat lines from `say(`, `E.Say(` and `print(` in:
  - `Coffer/Events.lua`: help, alt, reset, minimap, the Snag message and the probe's on/off line. The probe lines themselves stay English.
  - `Coffer/Comm.lua`: the sharing messages. The board test commands and `CLIENT_NAMES` stay English.
  - `Coffer/Hooks.lua`: `E.SaleNote`, the text added to the auction-sold line.
  - `Coffer/Alts.lua` and `Coffer/Chars.lua`, if they print anything.
- Modify: `CONTRIBUTING.md`. Add a short "Text" section:
  - every visible line goes through `ns.L` with a literal English key and named blanks;
  - what stays English.
- Test: `tests/test_marked.lua`.

**Interfaces:**
- Consumes: Task 1's `ns.L`/`ns.Ln` and `marked`.
- Produces:
  - Help lines put each command in a blank, for example `L("{cmd}: adds a character to your alts", { cmd = "/coffer alt add <Name[-Realm]>" })`.
  - `E.HELP` and `E.BOARD_HELP` become functions or are built when shown, never at load.

- [ ] **Step 1: Write the failing test.** `marked: chat`, using test_ui's `slashWorld` pattern. Run each of these and capture what is said:
  - `/coffer help`;
  - `/coffer alt add` and `/coffer alt remove`, valid and invalid;
  - `/coffer reset ui`, `/coffer minimap`, `/coffer bug` (with Snag absent);
  - the sharing commands' replies;
  - an auction-sold line through `E.SystemFilter`.

  Then check the captured lines.
- [ ] **Step 2: Run it to see it fail.**
- [ ] **Step 3: Move the chat text behind `L`.**
- [ ] **Step 4: Run both suites.** All should pass.
  - `grep -n "goto\|//\|table.unpack" Coffer/*.lua` finds nothing new.
  - `grep -c $'\r'` is 0 on the changed files.
- [ ] **Step 5: Commit.** Commit by path with: `"Chat and help text through the lookup; CONTRIBUTING notes on text"`.

## After this plan

The PR body lists:
- what changed for English players: nothing, except the Auction House fix and the dates/coin letters on other languages;
- an in-game check on Forever: open every tab and the settings page, and use `/coffer help`. Everything reads exactly as before.

The translations plan (PR 2: rows for nine languages, the one-time note, `/coffer lang`, toc Notes lines and README) is written once this PR is merged, from the same spec.
