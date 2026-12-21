# Translations (PR 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Coffer reads in German, French, Spanish, Portuguese, Italian, Russian, Korean and both Chinese scripts. It adds:
- a one-time note asking players to report wording with `/coffer bug`;
- a `/coffer lang` preview for testing;
- the game's addon-list notes in each language.

**Architecture:**
- PR 1 (merged as a208ea9) routes every visible line through `ns.L` / `ns.Ln` in `Coffer/Locale.lua`, with the English line as the key.
- This plan adds checks that keep the rows honest, the preview and the note, and then the rows themselves. Rows are written one `add(...)` per line in Locale.lua, grouped by the source file that first uses the key.
- The column is chosen first thing in ADDON_LOADED, from the saved preview or the game's language.

**Tech Stack:** Lua 5.1 (the game), and Lua 5.4 + 5.1 test runs (`tests/run.lua`) on the fake client `tests/fake_wow.lua`.

**Spec:** `docs/superpowers/specs/2026-12-20-translations-design.md` ("PR 2 only", "Tests: PR 2" and Rules 1-8 bind this plan). PR 1's review notes for PR 2 are in Chris221/Coffer#20 ("Notes for PR 2").

## Global Constraints

- **Code:**
  - Lua 5.1 only: no `//`, no `goto`, no `table.unpack`.
  - Files are UTF-8 with LF line endings.
- **Nine languages:** deDE, frFR, esES (esMX uses the same column), ptBR, itIT, ruRU, koKR, zhCN, zhTW.
  - enUS and enGB read English and get no column and no note.
- **Row format:** `add(english, de, fr, es, pt, it, ru, ko, zhCN, zhTW)`. That is exactly nine non-empty translations, in the order of `Locale.COLUMNS`.
- **Keys:**
  - Keys are literal strings at every `L(...)` and `Ln(...)` call.
  - No text is looked up while files load.
- **Blanks:**
  - Blanks are named, in braces, and filled by `ns.L`.
  - A translation keeps exactly the English line's blanks, `%` codes (date layouts and the popup's `%s`) and `|` codes (colours). It may move them.
- **Game words:**
  - Game words stay the game's.
  - "Coffer" is never translated, and the addon's name is never written in the plural in any language.
  - For game concepts (Auction House, vendor, quest, mail, profession and gathering names, gold/silver/copper), use the game's own established term in that language.
- **Counts:**
  - Prefer wording that doesn't change with the count.
  - Where a one/other pair exists, Russian's other forms fold into these two on purpose.
- **Capitals:** the card headers (EARNED, SPENT, CASH NET, PER HOUR) are written in capitals in each language that has capitals.
- **Register (Claude's call, matching Drink):**
  - German "du", French "vous", Spanish "tú", Portuguese "você", Italian "tu", Russian "вы".
  - Korean polite endings (-요 or -습니다), Chinese "你".
  - Reuse the wording of rows already written for the same term.
- **Saving and sending:**
  - Nothing in a language is saved or sent.
  - The preview saves a code (`CofferDB.settings.lang`), and the note saves a flag (`CofferDB.settings.langNote`).
- **Stays English:**
  - the bug report and the probe lines;
  - slash commands and their words;
  - the `/coffer board check | echo | fake` test commands;
  - the store pages;
  - the README, except the line naming the languages.
- **The preview:** `/coffer lang` is not in the help text. CONTRIBUTING.md describes it.
- **English output:** English must not change, and every existing English test passes unchanged.
- **Commits:**
  - Commit by path with a single-line `-m` (no heredoc in the same command as `git commit`).
  - No attribution lines.
  - Never name other addons in code, comments, docs or commits.

## Review Focus

- **German and Russian lines wider than today's buttons and tabs.**
  - A reasonable player expects no cut or overlapping text.
  - Task 5 pins it: with deDE and with ruRU active, every top button and tab is at least as wide as its text plus padding, and the window's minimum width covers them.
  - The in-game preview checks the rest.
- **A translation that drops or breaks a `%` code or a `|` escape.**
  - It would garble dates, the reset popup or colours.
  - Task 1's row check compares the codes in every translation with the English.
- **Chinese and Korean text broken by byte operations.**
  - Task 5 draws the window, every tab, the settings page and the help in every language. It asserts no error and that every shown string is valid UTF-8.
- **A saved preview code Coffer doesn't know** (hand-edited, or from another version).
  - It must read English, not error.
  - Task 2 tests `settings.lang = "xxXX"`.
- **Players on different languages sharing the board.**
  - Task 5 checks that the share payload built with deDE active is byte-identical to the English one.

## Files

- **`Coffer/Locale.lua`:**
  - `add` records each row's length and any repeated key.
  - New: `Locale.Rows()`, `Locale.Duplicates()` and `Locale.Code()`.
  - Then the rows: Tasks 3-5, one `add` per line under a `-- <File>.lua` comment.
- **`tests/keys.lua` (new):** scans Coffer's source for `L`/`Ln` keys.
- **`tests/test_rows.lua` (new):** the row checks and the covered-files check. It joins `tests/run.lua` FILES.
- **`Coffer/Events.lua`:**
  - The column is chosen in ADDON_LOADED.
  - New `commands.lang`.
  - The one-time note at PLAYER_ENTERING_WORLD and PLAYER_REGEN_ENABLED.
- **`Coffer/Core.lua`:** the 12-hour time becomes two layout lines.
- **`tests/fake_wow.lua`:** `api.GetLocale` (`opts.locale`, default `"enUS"`) and `api.InCombatLockdown` (the world's `inCombat` flag).
- **`Coffer/Coffer.toc`:** `## Notes-xxXX:` lines.
- **Docs:** `README.md`, `CHANGELOG.md` and `CONTRIBUTING.md`.

---

### Task 1: Row checks and the key scan

**Files:**
- Modify: `Coffer/Locale.lua`
- Create: `tests/keys.lua`, `tests/test_rows.lua`
- Modify: `tests/run.lua` (FILES gains `"test_rows"` after `"test_locale"`)

**Interfaces:**
- Produces:
  - `Locale.Rows()` returns the rows table: `english → { n = <values given>, [1..n] = translations }`.
  - `Locale.Duplicates()` returns a list of English keys passed to `add` more than once.
  - `Locale.Code()` returns the code passed to the last successful `Use` (for example `"esMX"`), or nil when English is in use.
  - `keys.scan(dir)` returns `found, bad`:
    - `found[english]` is a list of `{ file = "UI.lua", line = n }`, one per use;
    - `bad` is a list of `"File.lua:line"` for each call the scan can't read a literal key from.
  - `keys.scanText(text, file)` does the same for one source text.
  - `COVERED` in test_rows.lua is a set of file names whose keys must all have a row. It is empty here and grows in Tasks 3-5.

- [ ] **Step 1: Write the failing tests**

  - **`tests/test_locale.lua` gains:**
    - A row added with 8 values has `Rows()[key].n == 8`.
    - Adding the same key twice lists it once in `Duplicates()`.
    - `Use("esMX")` makes `Code()` return `"esMX"`.
    - `Use("enUS")` makes `Code()` return nil.
  - **`tests/test_rows.lua` gains:**
    - **`keys.scanText`:**
      - `L("a")` gives key `a`.
      - `ns.L('b "q"')` gives `b "q"`.
      - `Ln("one {n}", "{n} more", n)` gives both keys.
      - `L("x\ny")` gives a key holding a real line break.
      - `L("a\"b")` gives `a"b`.
    - **Calls the scan reports in `bad`:** `L("a" .. b)`, `L(x)` and `L"a"`.
    - **Ignored:** `FooL("z")`, `ns.Locale.add("z")`, and `L(x)` inside a `--` comment.
    - **`keys.scan("Coffer")` on the real source:**
      - `bad` is empty.
      - `found` holds `"Earned"`, `'"{name}"'` (RecordsTab's single-quoted key) and Options' delete-question key with its `\n`. About 320 keys today.
    - **Every row:**
      - has `n == 9` and nine non-empty strings;
      - `Duplicates()` is empty;
      - each translation's sorted list of `{name}`, `%x` and `|x` tokens equals the English line's;
      - every row's English is in `found` (no left-over rows);
      - every key used in a `COVERED` file has a row.
    - The scan reads every `Coffer/*.lua` except `Locale.lua`, whose `ns.Ln` body calls `ns.L` with a variable.

- [ ] **Step 2: Run and see them fail**

  Run: `lua tests/run.lua test_rows` and `lua tests/run.lua test_locale`.
  Expected: FAIL, because `tests/keys.lua`, `Locale.Rows`, `Locale.Duplicates` and `Locale.Code` don't exist yet.

- [ ] **Step 3: Implement**

  - **`Locale.add(english, ...)`:**
    - stores `{ n = select("#", ...), ... }`;
    - appends `english` to the duplicates list when the key already has a row.
  - **`Locale.Use`** remembers the code when a column is found, else nil.
  - **`tests/keys.lua`:**
    - A call is `L` or `Ln`, not preceded by a letter, digit or `_` (so `ns.L(` counts), followed by optional spaces and `(`.
    - Read one string literal for `L`, or two for `Ln`.
      - A literal is in `"` or `'`, with escapes `\n \t \\ \" \'`.
      - After each literal the next non-space character must be `,` or `)`. Otherwise the call is `bad`.
    - A call whose argument isn't a literal is `bad`, and so is `L` or `Ln` written without parentheses.
    - The line number is counted from the call's start.
    - Comments (`--` outside a string, to the end of the line) are skipped.

- [ ] **Step 4: Run and see them pass**

  Run: `lua tests/run.lua test_rows`, `lua tests/run.lua test_locale`, then both full suites: `lua tests/run.lua` and `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-lang && lua5.1 tests/run.lua"`.
  Expected: all pass. The row checks pass because no rows exist yet.

- [ ] **Step 5: Commit**

  `git add Coffer/Locale.lua tests/keys.lua tests/test_rows.lua tests/test_locale.lua tests/run.lua` then `git commit -m "Row checks and a key scan for translations" -- Coffer/Locale.lua tests/keys.lua tests/test_rows.lua tests/test_locale.lua tests/run.lua`

### Task 2: The preview, the one-time note and the 12-hour layout

**Files:**
- Modify: `Coffer/Events.lua`, `Coffer/Core.lua`, `tests/fake_wow.lua`, `CONTRIBUTING.md`
- Test: `tests/test_ui.lua` (slash commands, through `slashWorld`), `tests/test_clock.lua`, `tests/test_marked.lua` (`marked: chat`)

**Interfaces:**
- Consumes: `Locale.Use`, `Locale.Code` and `Locale.COLUMNS` from Task 1.
- Produces:
  - `commands.lang(rest)`.
  - `E.LangNote()`: says the note if it is due; true when said.
  - The new English lines, which are exact copy (Task 5 translates them):
    - `"Coffer: text language set to {code}. Type {cmd} to see it."` with `cmd = "/reload"`.
    - `"Coffer: text language back to the game's own. Type {cmd} to see it."` with `cmd = "/reload"`.
    - `"Coffer: unknown language code {code}. Codes: {codes}."`, where `codes` is `"deDE, enGB, enUS, esES, esMX, frFR, itIT, koKR, ptBR, ruRU, zhCN, zhTW"`.
    - `"{addon} was written in English, and its translations are new. If any wording reads wrong, please report it with the window's {button} button or {cmd}."` with:
      - `addon = "|cffffd100Coffer|r"`;
      - `button = L("Report a problem")`;
      - `cmd = "/coffer bug"`.
    - `"{hour} {ampm}"` and `"{hour}:%M {ampm}"`: the 12-hour time.
- Tests that set a language: an ADDON_LOADED now resets the column, so pass `opts.locale` to `new_world` or call `Use` after `login`.

- [ ] **Step 1: Write the failing tests**

  - **The preview:**
    - **`/coffer lang dede` (any case):**
      - saves `settings.lang = "deDE"`;
      - says the "set to deDE" line;
      - leaves `L` reading English until a reload.
      - A reload is a second world given the first one's `CofferDB` and `login(false)`. After it, a row added for `"Show minimap button"` reads its German, and the settings page's checkbox shows it. That proves the column is set before `Options.Setup`.
    - **`/coffer lang` alone** clears `settings.lang` and says the "back to the game's own" line. After a reload on a world with `opts.locale = "frFR"`, `Locale.Code()` is `"frFR"`.
    - **`/coffer lang xxXX`** saves nothing and says the "unknown language code" line with the codes list.
    - **A hand-saved `settings.lang = "xxXX"`** reads English after login, with no error.
    - **`/coffer lang enUS`** on a world with `opts.locale = "deDE"`: after a reload, `Code()` is nil.
    - **The help text** (`/coffer help`) does not mention `lang`.
  - **The note:**
    - **On `opts.locale = "deDE"`:** the first login says the note once and sets `settings.langNote`. A second login and a reload say nothing.
    - **On enUS:** never said, and the flag is not set.
    - **With the preview `settings.lang = "deDE"` on enUS:** said once (Claude's call: the note follows the language in use, so the preview shows it).
    - **In combat at login** (`w.inCombat = true`): not said. Firing `PLAYER_REGEN_ENABLED` says it once, and a second `PLAYER_REGEN_ENABLED` says nothing.
  - **The 12-hour time** (`tests/test_clock.lua`): with `clock12` on, a row for `"{hour}:%M {ampm}"` whose zhCN value is `"{ampm} {hour}:%M"`, and rows for `"AM"`/`"PM"` (上午/下午), `ns.Date("%H:%M", <a 21:05 time>)` reads `"下午 9:05"` under `Use("zhCN")`. The existing English clock tests pass unchanged.
  - **`marked: chat`:** the three `/coffer lang` replies and the note are captured and checked.

- [ ] **Step 2: Run and see them fail**

  Run: `lua tests/run.lua test_ui`, `lua tests/run.lua test_clock`, `lua tests/run.lua test_marked`.
  Expected: FAIL. There is no `lang` command and no note yet, and the 12-hour layout is fixed.

- [ ] **Step 3: Implement**

  - **ADDON_LOADED:**
    - right after `InitDB`, `ns.Locale.Use(db.settings.lang or (api.GetLocale and api.GetLocale()))`;
    - this comes before the minimap setup and `Options.Setup`.
  - **`commands.lang`:**
    - matches `rest` case-insensitively against `Locale.COLUMNS` plus enUS and enGB;
    - saves the canonical code.
  - **`E.LangNote()`:**
    - returns early when `Locale.Code()` is nil, the flag is set, or `api.InCombatLockdown` says true;
    - otherwise sets the flag and says the line.
    - PLAYER_ENTERING_WORLD calls it, and the new `handlers.PLAYER_REGEN_ENABLED` calls it.
  - **`Core.lua`:** the 12-hour time uses the two lines, with `hour` and the escaped `ampm` as values, in place of the built-in `h12 .. ":%M " .. ampm` order.
  - **`tests/fake_wow.lua`:** gains `api.GetLocale` and `api.InCombatLockdown`.
  - **`CONTRIBUTING.md`** "Text" section gains:
    - how to add a row (column order, nine values, the same blanks and codes);
    - `/coffer lang <code>` then `/reload` to preview, and `/coffer lang` to go back.

- [ ] **Step 4: Run and see them pass**

  Run the three test files, then both full suites (commands as in Task 1).
  Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "Preview another language with /coffer lang; one-time note on translated clients; 12-hour time as a layout line" -- Coffer/Events.lua Coffer/Core.lua tests/fake_wow.lua tests/test_ui.lua tests/test_clock.lua tests/test_marked.lua CONTRIBUTING.md`

### Task 3: Translations for UI.lua

**Files:**
- Modify: `Coffer/Locale.lua` (rows under `-- UI.lua`) and `tests/test_rows.lua` (`COVERED` gains `"UI.lua"`)

**Interfaces:**
- Consumes: Task 1's checks. About 120 keys first appear in UI.lua.

- [ ] **Step 1: Add `"UI.lua"` to `COVERED`**

- [ ] **Step 2: Run and see it fail**

  Run: `lua tests/run.lua test_rows`.
  Expected: FAIL, listing UI.lua's keys without a row.

- [ ] **Step 3: Write the rows**

  - Write one `add(...)` per key, in the order the keys first appear in UI.lua, following the Global Constraints.
  - Read each key's call site before translating. Ask what is shown where: a tab label, a column header, a hover line or a button. Keep button and tab labels short.

- [ ] **Step 4: Run and see it pass**

  Run `test_rows`, then both full suites.
  Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "Translations for the window" -- Coffer/Locale.lua tests/test_rows.lua`

### Task 4: Translations for the tabs

**Files:**
- Modify: `Coffer/Locale.lua` (rows under one comment per file) and `tests/test_rows.lua`. `COVERED` gains `LogTab.lua`, `Log.lua`, `SalesTab.lua`, `WealthTab.lua`, `Wealth.lua`, `RecordsTab.lua`, `BoardTab.lua`, `Board.lua` and `Drops.lua`.

**Interfaces:**
- Consumes: Task 3's rows (reuse their wording). About 130 new keys.

- [ ] **Step 1: Add the nine files to `COVERED`**

- [ ] **Step 2: Run and see it fail**

  Run: `lua tests/run.lua test_rows`.
  Expected: FAIL, listing the missing keys.

- [ ] **Step 3: Write the rows**

  Write the rows only for keys that have none yet (the duplicates check fails otherwise). Keep the Log's "Picked up in …" pieces as they are: the `" on {character}"`, `", in {zone}"` and `", from {mob}"` lines add to a sentence that starts with its verb (ruling in Chris221/Coffer#20).

- [ ] **Step 4: Run and see it pass**

  Run `test_rows`, then both full suites.
  Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "Translations for the tabs" -- Coffer/Locale.lua tests/test_rows.lua`

### Task 5: The rest, the addon list, and every language drawn

**Files:**
- Modify: `Coffer/Locale.lua` (rows for Core.lua, Events.lua, Hooks.lua and Options.lua, including Task 2's lines)
- Modify: `tests/test_rows.lua` (`COVERED` becomes every scanned file)
- Modify: `Coffer/Coffer.toc`, `README.md`, `CHANGELOG.md`, `tests/test_marked.lua`

**Interfaces:**
- Consumes: every earlier task. About 70 new keys.

- [ ] **Step 1: Write the failing tests**

  - **`test_rows.lua`:**
    - `COVERED` is replaced by "every file the scan read".
    - Every code in `Locale.COLUMNS` (10, including esMX) has a non-empty `## Notes-<code>:` line in `Coffer/Coffer.toc`.
  - **`test_marked.lua`, "every language draws":** for each code in `Locale.COLUMNS`, a world with `opts.locale = code`:
    - draws every tab and range, the hovers, the settings page, the reset popup and `/coffer help`, using the file's existing helpers (`tabWorld`, `openMarked`, `settingsWorld`, `chatWorld`, `harvest`);
    - asserts no error;
    - asserts every harvested string is valid UTF-8, using a small validator in the test.
  - **Width, with `opts.locale = "deDE"` and again `"ruRU"`:**
    - each top button and tab is at least its text width plus its padding;
    - the window's minimum width is at least what `fitButtons` needs;
    - follow `widths(language)` in test_marked.lua.
  - **Sharing:** with deDE active, `Share.Encode(Share.Payload(db, now, key))` equals the same built with no column.

- [ ] **Step 2: Run and see them fail**

  Run: `lua tests/run.lua test_rows`.
  Expected: FAIL, listing the remaining keys and the missing Notes lines. The draw, width and sharing tests may already pass: they guard the finished rows.

- [ ] **Step 3: Write the rows, the toc lines and the docs**

  - **Rows** for the remaining keys, including:
    - Task 2's lines;
    - the help lines (the command stays in its `{cmd}` blank);
    - the reset popup (keep its `{name}` blank, and no `%` except the English's).
  - **Toc lines:** `## Notes-deDE:` … `## Notes-zhTW:` (and esMX) translate the English `## Notes:` line.
  - **README:** one line naming the nine languages.
  - **CHANGELOG:** Unreleased gains "Coffer now reads in German, French, Spanish, Portuguese, Italian, Russian, Korean and Chinese (Simplified and Traditional)" and "A one-time note asks players on those languages to report wording with `/coffer bug`".

- [ ] **Step 4: Run and see them pass**

  Run `test_rows` and `test_marked`, then both full suites. Also run `grep -n "goto\|//\|table.unpack" Coffer/*.lua` (nothing new) and `grep -c $'\r'` on changed files (0).
  Expected: all pass.

- [ ] **Step 5: Commit**

  `git commit -m "Translations for settings, chat and help; addon-list notes in each language" -- Coffer/Locale.lua Coffer/Coffer.toc tests/test_rows.lua tests/test_marked.lua README.md CHANGELOG.md`

## Not in this plan

- **Marking only a line's own text**, so values filled into blanks are checked too (PR 1 review). Not done, Claude's call. Every value passed into a blank is a code, a command, `%s`, the coloured addon name or another looked-up line, and this PR's new lines follow suit. If wrong: a later English value passed into a blank could slip past the marked run.
- **A language picker on the settings page, community translation, and translating the store pages:** these are non-goals in the spec.
- **In-game checks (PR body):** on Forever:
  1. `/coffer lang deDE`, then `/reload`: every tab, the settings page and some hovers, for long words; the note shows once.
  2. `/coffer lang zhCN`, then `/reload`: Chinese letters and the 12-hour time.
  3. `/coffer lang`, then `/reload`: back to English.
