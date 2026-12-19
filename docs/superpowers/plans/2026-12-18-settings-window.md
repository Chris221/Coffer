# Settings Panel and Resizable Window Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give Coffer a page under Options → AddOns → Coffer and a resizable window.
- **The page:** a minimap-button box, a thousands-separator choice, a reset-window button, and
  a character list with Delete.
- **The window:** resizes from a corner grip; the cards, the list and "Report a problem"
  reflow.

**Architecture:**
- **Separator:** `Format.Money` (in `Query.lua`) learns a separator that it is handed. It never
  reads saved data.
- **Delete:** a new pure `Chars.lua` removes one character's records.
- **Panel:** a new `Options.lua` owns the page. It registers at `ADDON_LOADED` through
  Blizzard's `Settings` canvas layout, falls back to `InterfaceOptions_AddCategory`, and builds
  its widgets on first show.
- **Window:** `UI.lua` gets the grip, the reflow, the gear button and right-click on the
  minimap and compartment.
- **Commands:** `Events.lua` keeps owning the slash commands and the chat output.

**Tech Stack:** Lua 5.1 (WoW), Blizzard FrameXML, LibDataBroker-1.1 and LibDBIcon-1.0 (already
embedded). The tests use the repo's own runner, `tests/run.lua`.

**Spec:** `docs/superpowers/specs/2026-12-18-settings-window-design.md`. Read it first; this plan
argues from it.

## Global Constraints

**Language and tests**
- Lua 5.1 only: no `//`, no `goto`, no `table.unpack` (use `unpack`), no integer-only
  `math` functions.
- Tests pass with `lua tests/run.lua` (Lua 5.4), and on Lua 5.1 with:
  `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-settings && lua5.1 tests/run.lua"`.

**Code rules**
- **Feature-detect every client API before using it.** That covers `Settings`,
  `InterfaceOptions_AddCategory`, `WowStyle1DropdownTemplate`, `MenuUtil`, `SetResizeBounds`,
  `SetMinResize`, `InCombatLockdown`, `StaticPopup_Show` and `LARGE_NUMBER_SEPARATOR`. A missing
  one never raises an error.
- No `pcall` around Coffer's own code.
- **Nothing is built at file load.**
  - `Options.lua` and `Chars.lua` must not call `CreateFrame` or touch `StaticPopupDialogs` when
    the file loads. `test_load` loads every TOC file without `CreateFrame`.
  - The panel frame is created and registered at `ADDON_LOADED`.
  - The panel's widgets are built on its first `OnShow`.
  - The window is still built on first open.
- UI code reads the game through `_G`, like `UI.lua`. `Events.lua` reads it through `E.api`, as
  today.

**Saved data**
- Settings are saved in `CofferDB.settings`. `separator` is nil for Game's own, otherwise one of
  `""`, `","`, `"."`, `" "` or `"'"`.
- The window size is saved in `CofferDB.ui.w` and `CofferDB.ui.h`.
- `CofferDB.minimap.hide` is unchanged.
- Window sizes: default 560x440, minimum 520x360, maximum `UIParent`'s width and height.

**Copy, exactly**

| Where | Text |
|---|---|
| Checkbox | "Show minimap button" |
| Dropdown label | "Thousands separator" |
| Dropdown entries | "Game's own", "None", "Comma", "Period", "Space", "Apostrophe" |
| Reset button | "Reset window size and position" |
| List heading | "Characters" |
| List help line | "Delete a character's Coffer data, for characters you renamed or deleted." |
| Row, logged-in character | "(logged in)" |
| Row button | "Delete" |
| Popup | "Delete all of Coffer's data for %s?\nIts sessions and totals leave All characters too, including what it gathered for your other characters to sell. This can't be undone." |
| Popup buttons | "Delete" and "Cancel" |
| Gear tooltip | "Settings" |

- **Dropdown entry examples:** each entry's label is followed by its example: "None (12345g)",
  "Comma (12,345g)", "Period (12.345g)", "Space (12 345g)", "Apostrophe (12'345g)". Game's own
  shows the game's separator, as in "Game's own (12,345g)".
- **Chat lines:**
  - "Coffer: settings can't open in combat."
  - "Coffer: settings aren't available on this client."
  - "Coffer: window size and position reset." (replaces "Coffer: window position reset.")
- **Minimap tooltip:** its last line becomes "Click to open or close the window. Right-click for
  settings."
- **Help line:** `"  /coffer settings - open Coffer's settings (also options, config)"`.

**Commits and line endings**
- One line, through `-m`. No heredocs, and no attribution lines.
- LF line endings, as in `.gitattributes`.

## Review Focus

These are the cases most likely to hurt a player that no test pins down unless a task adds one.
Each one names the task that owns it.

1. **A saved size larger than the screen,** after the player lowers their resolution: the
   window opens shrunk to fit, never off-screen or larger than `UIParent`. (Task 3)
2. **Deleting the character the window shows, or one whose session is open in the window:**
   the window goes back to "This character" and out of that session, with no nil error. (Task 5)
3. **Amounts of a million gold or more, negative amounts, and amounts with silver and copper**
   under every separator. `UI.Coin`'s colours must still land on the g, s and c letters. (Task 1)
4. **`/coffer minimap` used while the panel is closed:** the box shows the new state the next
   time the page is shown. (Task 5)
5. **Opening settings in combat, or on a client with neither Settings API:** a chat line and
   nothing else. No error, and no taint-prone call. (Task 4)

---

### Task 1: Thousands separator in money text

**Files:**
- Modify: `Coffer/Query.lua` (the `Format` table at the top)
- Test: `tests/test_query.lua`, `tests/test_ui.lua`

**Interfaces:**
- Produces:
  - `Format.SetSeparator(sep)`: `sep` is a string, or nil, which means `""`. It is stored
    file-locally, and every later `Format.Money` call uses it.
  - `Format.Money(copper)`: its signature is unchanged. It now groups the gold digits in threes
    with the separator.

- [ ] **Step 1: Write the failing tests**

In `tests/test_query.lua`, after "format: money":

```lua
test("format: thousands separator groups gold digits only", function()
  F.SetSeparator(",")
  local ok, err = pcall(function()
    eq(F.Money(12345678), "1,234g 56s 78c")
    eq(F.Money(1234567890), "123,456g 78s 90c")
    eq(F.Money(10000000000), "1,000,000g")
    eq(F.Money(-12345678), "-1,234g 56s 78c")
    eq(F.Money(9990000), "999g")
    eq(F.Money(1234567), "123g 45s 67c")
    eq(F.Money(10520), "1g 05s 20c")
    F.SetSeparator("."); eq(F.Money(12340000), "1.234g")
    F.SetSeparator(" "); eq(F.Money(12340000), "1 234g")
    F.SetSeparator("'"); eq(F.Money(12340000), "1'234g")
    F.SetSeparator(""); eq(F.Money(12340000), "1234g")
    F.SetSeparator(nil); eq(F.Money(12340000), "1234g")
  end)
  F.SetSeparator("")
  if not ok then error(err, 0) end
end)
```

In `tests/test_ui.lua`, after "ui: coin colours do not touch digits inside colour codes":

```lua
test("ui: coin colours land on the letters with a separator", function()
  ns.Format.SetSeparator(",")
  local ok, err = pcall(function()
    eq(UI.Coin(12345678), "1,234|cffffd700g|r 56|cffc7c7cfs|r 78|cffeda55fc|r")
  end)
  ns.Format.SetSeparator("")
  if not ok then error(err, 0) end
end)
```

- [ ] **Step 2: Run the tests and see them fail**

Run: `lua tests/run.lua test_query` and `lua tests/run.lua test_ui`
Expected: FAIL with `attempt to call a nil value (field 'SetSeparator')`.

- [ ] **Step 3: Implement `Format.SetSeparator(sep)`, and group the gold part in `Format.Money`**

Only the `g` part is grouped. Group from the right, so `"1234567"` becomes `"1,234,567"`. Keep the
sign handling as it is. Build the result with string slices (`sub`); a `gsub` replacement
containing the separator would break on `%`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `lua tests/run.lua`
Expected: every test passes, including all existing format and UI tests, whose output does not
change.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Query.lua tests/test_query.lua tests/test_ui.lua
git commit -m "Format: gold digits grouped with a thousands separator it is handed"
```

---

### Task 2: Saved settings table, and deleting a character's data

**Files:**
- Modify: `Coffer/Core.lua` (`ns.InitDB`)
- Create: `Coffer/Chars.lua`
- Modify: `Coffer/Coffer.toc` (add `Chars.lua` after `Alts.lua`)
- Modify: `tests/fake_wow.lua` (add `"Chars"` after `"Alts"` in `FILES`)
- Modify: `tests/run.lua` (add `"test_chars"` after `"test_alts"`)
- Test: `tests/test_load.lua`, create `tests/test_chars.lua`

**Interfaces:**
- Produces:
  - `ns.InitDB(saved)` also sets `saved.settings = {}` when it is nil.
  - `ns.Chars.List(db, currentKey)` returns `{ { key = "Name-Realm", current = boolean }, ... }`,
    one entry per key of `db.chars`, sorted by key.
  - `ns.Chars.Delete(db, key, currentKey)` returns a boolean. It returns false and changes
    nothing when `key == currentKey` or `db.chars[key] == nil`. Otherwise it removes, and returns
    true:
    - `chars[key]`, `alts[key]`, `open[key]`, `transit[key]` and `transitAt[key]`;
    - every session with `char == key`;
    - every `days` entry whose `chars` set holds exactly one key, `key`, and every `sessionDay`
      entry whose value is one of those days;
    - every event whose `sid` is one of the removed sessions, live or folded into days (the
      folded ones are the `sessionDay` keys just removed). The order of the remaining events
      is kept.
  - It never touches pooled `days` entries (two or more chars), their `chars` set, or anything of
    another character. It ignores `event.c`.

- [ ] **Step 1: Write the failing tests**

In `tests/test_load.lua`, add `eq(db.settings, {})` to "load: InitDB fills empty and keeps
existing".

Create `tests/test_chars.lua`. Its setup follows `tests/test_query.lua`: load `Core`, `Tally`,
`Sessions`, `Query` and `Chars` into one `ns`, with `S`, `Q` and `C = ns.Chars`, and the same
`DAY`, `NOW` and `DAYKEY = ns.DayKey(NOW)`. The tests:

```lua
test("chars: list sorts and marks the logged-in character", function()
  local db = ns.InitDB({ chars = { Zed = {}, Amy = {}, Bob = {} } })
  eq(C.List(db, "Bob"), { { key = "Amy", current = false }, { key = "Bob", current = true },
                          { key = "Zed", current = false } })
end)

test("chars: delete refuses the logged-in and unknown characters", function()
  local db = ns.InitDB({ chars = { Main = {}, Alt = {} }, alts = { Main = true } })
  eq(C.Delete(db, "Main", "Main"), false)
  eq(C.Delete(db, "Nobody", "Main"), false)
  eq(db.chars.Main ~= nil and db.alts.Main, true)
end)

test("chars: delete removes sessions, own days, events, alt, open and transit; keeps the rest", function()
  local db = ns.InitDB({})
  local old = S.Begin(db, "Main", NOW, true, false)
  S.Record(db, old, { { t = NOW, d = 100, o = "quest", cat = "quest" } })
  local altOld = S.Begin(db, "Alt", NOW, true, false)
  S.Record(db, altOld, { { t = NOW, d = 30, o = "quest", cat = "quest" } })
  local later = NOW + 100 * DAY
  local cur = S.Begin(db, "Main", later, true, false)
  S.Begin(db, "Alt", later, true, false)
  S.Record(db, cur, { { t = later, d = 7, o = "loot", cat = "loot" } })
  S.Compact(db, later)
  db.chars.Main, db.chars.Alt = {}, {}
  db.alts.Main, db.alts.Alt = true, true
  db.transit = { Main = { [765] = {} } }
  db.transitAt = { Main = { [765] = 1 } }
  db.days["20250101"] = { cash = {}, activity = {}, active = 0, day = "20250101",
                          chars = { Main = true, Alt = true } }
  local mainDay, altDay = db.sessionDay[old.id], db.sessionDay[altOld.id]
  eq(C.Delete(db, "Main", "Alt"), true)
  eq({ db.chars.Main, db.alts.Main, db.open.Main, db.sessions[cur.id] }, {})
  eq({ db.days[mainDay], db.sessionDay[old.id], db.transit.Main, db.transitAt.Main }, {})
  truthy(db.days[altDay] and db.chars.Alt and db.alts.Alt, "Alt kept")
  eq(db.sessionDay[altOld.id], altDay)
  eq(db.days["20250101"].chars, { Main = true, Alt = true })
  eq(#db.events, 1)
  eq(db.events[1].sid, altOld.id)
  eq(Q.View(db, {}).net, 30)
end)

test("chars: credit for its pickups another character sold goes with it; the seller keeps its cash", function()
  local db = ns.InitDB({})
  local main = S.Begin(db, "Main", NOW, true, false)
  local alt = S.Begin(db, "Alt", NOW + 10, true, false)
  db.chars.Main, db.chars.Alt = {}, {}
  S.Record(db, alt, { { t = NOW + 20, cat = "vendor", ch = "vendor", d = 5, item = 765, n = 1,
                        o = "herbing", s = main.id, c = "Main", day = DAYKEY } })
  ns.Tally.Add(db.chars.Alt, 765, { o = "herbing", n = 2, s = main.id, c = "Main", day = DAYKEY })
  eq(Q.View(db, {}).earned[1].unsold, 2)
  eq(C.Delete(db, "Main", "Alt"), true)
  local v = Q.View(db, {})
  eq({ v.net, #v.earned }, { 5, 0 })
  -- A later sale of a held item counts for the seller (Sessions' existing fallback).
  S.Record(db, alt, { { t = NOW + 30, cat = "vendor", ch = "vendor", d = 5, item = 765, n = 1,
                        o = "herbing", s = main.id, c = "Main", day = DAYKEY } })
  local a = Q.View(db, { char = "Alt" })
  eq({ a.earned[1].origin, a.earned[1].copper }, { "herbing", 5 })
end)
```

Each test builds its world through `S.Begin` and `S.Record`. If one of them turns out to need a
field `InitDB` doesn't make (for example `db.open`), add the setup the test needs without
weakening its assertions.

- [ ] **Step 2: Run the tests and see them fail**

Run: `lua tests/run.lua test_chars`
Expected: FAIL. `Coffer/Chars.lua` cannot be opened.

- [ ] **Step 3: Implement `ns.InitDB`'s `settings`, and `Chars.List` and `Chars.Delete`, in `Coffer/Chars.lua`**

Follow the module pattern of `Alts.lua`: `local _, ns = ...`, `local Chars = {}`,
`ns.Chars = Chars`. Add a one-line header comment, in the style of the other files, saying the
module removes one character's records for the settings page. Add `Chars.lua` to the TOC and to
`fake_wow.lua`'s `FILES`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `lua tests/run.lua`
Expected: every test passes, including "load: every file the toc lists exists" and "load: slash
commands registered".

- [ ] **Step 5: Commit**

```bash
git add Coffer/Core.lua Coffer/Chars.lua Coffer/Coffer.toc tests/fake_wow.lua tests/run.lua tests/test_load.lua tests/test_chars.lua
git commit -m "Chars: delete one character's sessions, own days, events and alt entry; CofferDB.settings"
```

---

### Task 3: Resizable window

**Files:**
- Modify: `Coffer/UI.lua` (`makeList`, `makeCard` placement, `build`, `UI.Reset`, new pure helpers)
- Create: `tests/frame_stub.lua`. Move the stub, `GLOBALS` and `withFrameApi` out of
  `tests/test_frame.lua` into it, so the Task 5 tests can share them.
- Modify: `tests/test_frame.lua` (`require("frame_stub")`, plus the new tests)
- Test: `tests/test_ui.lua` (pure helpers)

**Interfaces:**
- Produces:
  - `UI.SIZE = { w = 560, h = 440, minW = 520, minH = 360 }`.
  - `UI.FitSize(w, h, maxW, maxH)` returns `w, h`. A nil `w` or `h` becomes the default. The
    result is clamped to at least the minimum and at most `maxW`/`maxH`, when those are given.
    When the maximum is below the minimum, the maximum wins.
  - `UI.CardWidth(width)` returns `math.floor((width - 24 - 18) / 4)`.
  - In `build()`:
    - `f.grip` is the resize button.
    - `f:GetScript("OnSizeChanged")` reflows the cards and the list.
    - `list:Relayout()` re-runs `list:Show` with the last lines it was given, without querying
      again.
  - `UI.Reset()` also calls `UI.frame:SetSize(560, 440)`.
- `frame_stub.lua` provides:
  - globals `withFrameApi(fn, extra)`, where `extra` is a table of more globals to set for that
    call, `made`, `texts()` and `frameStub()`;
  - frame stubs that record `SetSize`/`SetWidth`/`SetHeight`, return them from `GetWidth` and
    `GetHeight` (default 560x440), and keep `SetResizeBounds`, `SetMinResize` and `SetMaxResize`
    calls in `f.calls[name] = { ... }`.

  A test removes a method with `CreateFrame` wrapping that sets `f.SetResizeBounds = false`. The
  stub's `__index` turns any missing method into a no-op, so `false` is the only way to make a
  method missing.

- [ ] **Step 1: Write the failing tests**

In `tests/test_ui.lua`:

```lua
test("ui: window size fits between the minimum and the screen", function()
  eq({ UI.FitSize(nil, nil) }, { 560, 440 })
  eq({ UI.FitSize(400, 300) }, { 520, 360 })
  eq({ UI.FitSize(1600, 1000, 1024, 700) }, { 1024, 700 })
  eq({ UI.FitSize(700, 500, 1920, 1080) }, { 700, 500 })
  eq(UI.CardWidth(560), 129)
  eq(UI.CardWidth(760), 179)
end)
```

In `tests/test_frame.lua`, using `withFrameApi` and a world like the existing smoke test:

- **"frame: resizable within bounds on clients with SetResizeBounds":** `UIParent` returns
  1920x1080. After `UI.Toggle()`, `f.calls.SetResizeBounds` is `{ 520, 360, 1920, 1080 }`.
- **"frame: older clients get SetMinResize and SetMaxResize":** `SetResizeBounds = false`.
  Expect `f.calls.SetMinResize == { 520, 360 }` and `f.calls.SetMaxResize == { 1920, 1080 }`.
- **"frame: a size change reflows the cards":** call `f:GetScript("OnSizeChanged")(f, 760, 500)`.
  Each card's last width is 179. The list's scroll child width equals the scroll frame's width.
- **"frame: the grip saves the size; reset restores 560x440":** run the grip's `OnMouseDown`,
  then `f:SetSize(700, 520)`, then the grip's `OnMouseUp`. Expect
  `db.ui.w == 700 and db.ui.h == 520`. Then `w.ns.Events.Slash("reset ui")`: the frame's last
  size is 560x440 and `db.ui` is nil.
- **"frame: a saved size bigger than the screen opens shrunk":** `db.ui = { w = 1600, h = 1000 }`
  and `UIParent` is 1024x700. The first `UI.Toggle()` sets size 1024x700.

- [ ] **Step 2: Run the tests and see them fail**

Run: `lua tests/run.lua test_ui` and `lua tests/run.lua test_frame`
Expected: FAIL. `UI.FitSize` is nil and `f.calls.SetResizeBounds` is nil.

- [ ] **Step 3: Implement the resizing in `Coffer/UI.lua`**

**List.**
- The list's scroll frame is anchored `TOPLEFT (12, -158)` and `BOTTOMRIGHT (-36, 32)` to
  `body`, in place of `SetSize`. That is today's geometry at 560x440.
- The scroll child's width follows `scroll:GetWidth()` on every reflow.
- `list:Show` keeps the lines it was given, for `list:Relayout`.

**Cards.**
- Each card is placed by a function `placeCards(f, width)` that `build()` calls once and
  `OnSizeChanged` calls again.

**Grip.**
- A 16x16 `Button` at `BOTTOMRIGHT (-4, 4)` of `f`, using these textures:
  - normal: `Interface\ChatFrame\UI-ChatIM-SizeGrabber-Up`
  - pushed: `Interface\ChatFrame\UI-ChatIM-SizeGrabber-Down`
  - highlight: `Interface\ChatFrame\UI-ChatIM-SizeGrabber-Highlight`
- `OnMouseDown` calls `f:StartSizing("BOTTOMRIGHT")`.
- `OnMouseUp` calls `f:StopMovingOrSizing()`, then saves `w`, `h` and the position, the same
  way `OnDragStop` does.

**Report button.** "Report a problem" moves to `BOTTOMRIGHT (-24, 12)`.

**Bounds.**
- Call `SetResizable(true)`.
- If `f.SetResizeBounds` exists, call `f:SetResizeBounds(520, 360, maxW, maxH)`. Otherwise call
  `SetMinResize`/`SetMaxResize`, each only if it exists.
- `maxW`/`maxH` come from `UIParent:GetWidth()`/`GetHeight()` when `UIParent` has them.
  Otherwise there is no maximum.

**Opening.** The window opens at `UI.FitSize(u.w, u.h, maxW, maxH)`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `lua tests/run.lua`
Expected: every test passes, including the existing frame smoke tests after the stub moves.

- [ ] **Step 5: Commit**

```bash
git add Coffer/UI.lua tests/frame_stub.lua tests/test_frame.lua tests/test_ui.lua
git commit -m "Window: resizable from a corner grip between 520x360 and the screen; cards and list reflow; reset restores 560x440"
```

---

### Task 4: The settings page's registration, opening, separator setting and slash command

**Files:**
- Create: `Coffer/Options.lua`, added to `Coffer/Coffer.toc` after `UI.lua`
- Modify: `Coffer/Events.lua`:
  - `handlers.ADDON_LOADED`;
  - `commands`, `HELP` and `commands.reset`;
  - export `E.Say = say`;
  - a new `E.ResetWindow()`.
- Modify: `tests/run.lua` (add `"test_options"` after `"test_ui"`)
- Test: create `tests/test_options.lua`, and modify `tests/test_ui.lua` (slash help)

**Interfaces:**
- Consumes: `Format.SetSeparator(sep)` from Task 1, and `frame_stub.lua` from Task 3.
- Produces:
  - **`Options.SEPARATORS`:** the dropdown's entries, in order:

    ```lua
    {
      { key = "game", label = "Game's own" },
      { key = "none", sep = "", label = "None" },
      { key = "comma", sep = ",", label = "Comma" },
      { key = "period", sep = ".", label = "Period" },
      { key = "space", sep = " ", label = "Space" },
      { key = "apostrophe", sep = "'", label = "Apostrophe" },
    }
    ```

  - **`Options.GameSeparator()`:** `_G.LARGE_NUMBER_SEPARATOR` when it is a string, else `""`.
  - **`Options.Separator(db)`:** returns a string. It is `db.settings.separator` when that isn't
    nil, else `Options.GameSeparator()`.
  - **`Options.EntryText(entry)`:** the label, then the example from Global Constraints. The
    Game's own example uses `Options.GameSeparator()`.
  - **`Options.SetSeparator(db, sep)`:** `sep` nil means Game's own. It saves
    `db.settings.separator = sep`, calls `ns.Format.SetSeparator(Options.Separator(db))`, then
    `ns.UI.Refresh()` when that exists.
  - **`Options.Setup(db)`:** at `ADDON_LOADED`, applies the separator to `Format` and calls
    `Options.Register()`.
  - **`Options.Register()`:** returns `"settings"`, `"legacy"` or nil, and runs only once.
    - It creates `Options.panel` with `CreateFrame("Frame", "CofferOptionsPanel")` and sets
      `panel.name = "Coffer"`.
    - With `Settings.RegisterCanvasLayoutCategory`, it registers the panel as "Coffer", calls
      `Settings.RegisterAddOnCategory(category)`, and keeps `Options.category`.
    - Otherwise, with `InterfaceOptions_AddCategory`, it registers the panel with that.
    - It keeps the result in `Options.mode`.
    - With no `CreateFrame` (as in `test_load`), it returns nil and creates nothing.
  - **`Options.Available()`:** returns `Options.mode ~= nil`.
  - **`Options.Open()`:** returns a boolean.
    - When `InCombatLockdown` exists and returns true, it calls
      `ns.Events.Say("Coffer: settings can't open in combat.")` and returns false.
    - With no mode, it says "Coffer: settings aren't available on this client." and returns
      false.
    - In `"settings"` mode it calls `Settings.OpenToCategory(Options.category:GetID())`.
    - In `"legacy"` mode it calls `InterfaceOptionsFrame_OpenToCategory(panel)` twice.
  - **`E.ResetWindow()`:** sets `db.ui = nil`, calls `ns.UI.Reset()` when it exists, and says
    "Coffer: window size and position reset." `commands.reset("ui")` calls it.
  - **`commands.settings`, `commands.options` and `commands.config`:** each calls
    `ns.Options.Open()`, or says the unavailable line when `ns.Options` is missing.

- [ ] **Step 1: Write the failing tests**

Create `tests/test_options.lua`, using `require("fake_wow")` and `require("frame_stub")`. Each
test loads `Query.lua`, `UI.lua` and `Options.lua` into `new_world().ns` **before** `w:login()`,
so `ADDON_LOADED` runs `Options.Setup`. Save and restore any `_G` keys a test sets, as
`withFrameApi` does.

**Separator:**
- **"options: separator follows the game's own, a saved choice, or none":**
  - With `LARGE_NUMBER_SEPARATOR = "."` and `settings = {}`, `Options.Separator(db)` is `"."`.
  - With `settings.separator = ""` it is `""`.
  - With `LARGE_NUMBER_SEPARATOR = nil` and `settings = {}` it is `""`.
  - `Options.EntryText(Options.SEPARATORS[3])` is `"Comma (12,345g)"`.
  - With `LARGE_NUMBER_SEPARATOR = ","`, `Options.EntryText(Options.SEPARATORS[1])` is
    `"Game's own (12,345g)"`.
- **"options: setup applies the saved separator; a change refreshes the window":** with a saved
  `separator = "'"`, after `w:login()`, `ns.Format.Money(12340000)` is `"1'234g"`.
  `Options.SetSeparator(db, ",")` makes it `"1,234g"`, sets `db.settings.separator` to `","`,
  and calls a stubbed `ns.UI.Refresh` once.

**Registration and opening:**
- **"options: registers on the Settings API and opens to its category":**
  - The `Settings` stub records `RegisterCanvasLayoutCategory(frame, name)` and returns
    `{ GetID = function() return 77 end }`. It also records `RegisterAddOnCategory` and
    `OpenToCategory`.
  - Expect the name `"Coffer"`, the frame `Options.panel`, and the mode `"settings"`.
  - `Options.Open()` returns true and opened `77`.
- **"options: falls back to InterfaceOptions on an older client":** with `Settings = nil` and the
  two `InterfaceOptions` functions stubbed, the mode is `"legacy"`, the added panel's `name` is
  `"Coffer"`, and `Open()` calls the open function twice.
- **"options: with neither, settings are unavailable and say so":** the mode is nil,
  `Options.Available()` is false, and `w.ns.Events.Slash("settings")` prints
  "Coffer: settings aren't available on this client." with no error.
- **"options: never opens in combat":** with `InCombatLockdown = function() return true end`,
  `Open()` returns false, `OpenToCategory` was not called, and the combat line was said.

**Slash commands:**
- **"slash: settings, options and config open the panel":** with a stubbed `ns.Options.Open`
  counting calls, three slash calls count 3.

In `tests/test_ui.lua`:
- **"slash: help and unknown print the command list":** add `"/coffer settings"` to the listed
  commands.
- **"slash: reset ui clears saved window state":** also assert the last line said is
  "Coffer: window size and position reset."

- [ ] **Step 2: Run the tests and see them fail**

Run: `lua tests/run.lua test_options`
Expected: FAIL. `Coffer/Options.lua` cannot be opened.

- [ ] **Step 3: Implement `Coffer/Options.lua`'s registration, opening and separator functions,
  and the `Events.lua` changes**

**`Coffer/Options.lua`:**
- Inside the file, `Settings` means Blizzard's global. Always write it `_G.Settings`; the module
  is `ns.Options`.
- Set the panel's `OnShow` script now, to a function that calls `Options.Build()` once and then
  `Options.RefreshPanel()`.
- Task 5 fills in both functions. In this task they are empty stubs defined in `Options.lua`.

**`Events.lua`, `ADDON_LOADED`:** after `ns.UI.SetupMinimap()`, call
`if ns.Options and ns.Options.Setup then ns.Options.Setup(E.api.CofferDB) end`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `lua tests/run.lua`
Expected: every test passes. "load: slash commands registered" still passes, which proves
`Options.lua` builds nothing at file load.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Options.lua Coffer/Coffer.toc Coffer/Events.lua tests/run.lua tests/test_options.lua tests/test_ui.lua
git commit -m "Options: a Coffer page in the game's AddOns settings (canvas, or InterfaceOptions), /coffer settings, the separator setting"
```

---

### Task 5: The page's controls (minimap box, separator dropdown, reset, character list with Delete)

**Files:**
- Modify: `Coffer/Options.lua` (`Options.Build`, `Options.RefreshPanel`, `Options.DeleteCharacter`, popup)
- Modify: `Coffer/UI.lua` (`UI.SetMinimapShown`, `UI.MinimapShown`, `UI.ForgetCharacter`; `UI.ToggleMinimapButton` uses `SetMinimapShown`)
- Test: `tests/test_options.lua`

**Interfaces:**
- Consumes:
  - `ns.Chars.List(db, currentKey)` and `ns.Chars.Delete(db, key, currentKey)` (Task 2);
  - `Options.SEPARATORS`, `Options.EntryText`, `Options.SetSeparator` and `Options.panel`
    (Task 4);
  - `E.ResetWindow()` (Task 4);
  - `frame_stub.lua` (Task 3).
- Produces:
  - **`UI.MinimapShown()`:** returns true when the button is shown, false when hidden, and nil
    when there is no button.
  - **`UI.SetMinimapShown(shown)`:** sets `db.minimap.hide = (not shown) or nil` and calls
    `Icon:Show`/`Icon:Hide`. It returns `UI.MinimapShown()`.
  - **`UI.ToggleMinimapButton()`:** keeps its behavior and its existing test.
  - **`UI.ForgetCharacter(key)`:**
    - If `cur.who == key`, it sets `cur.who = "me"`, and also the saved `db.ui.who` when present.
    - If `cur.sessionID` names a session that no longer exists, it clears it.
    - Then it calls `UI.Refresh()`.
  - **`Options.DeleteCharacter(key)`:** returns a boolean. It runs
    `ns.Chars.Delete(db, key, ns.state.charKey)`; when that returns true, it calls
    `ns.UI.ForgetCharacter(key)` (if present) and `Options.RefreshPanel()`.
  - **`Options.ConfirmDelete(key)`:** shows `StaticPopupDialogs.COFFER_DELETE_CHARACTER`, defined
    on first use, with the text and buttons from Global Constraints.
    - It is shown through `StaticPopup_Show("COFFER_DELETE_CHARACTER", key, nil, key)`.
    - `OnAccept = function(_, data) Options.DeleteCharacter(data) end`.
    - The popup sets `hideOnEscape = true`, `timeout = 0`, `whileDead = true` and
      `showAlert = true`.
    - With no `StaticPopup_Show`, it deletes nothing.
  - **The panel's widgets,** exposed for tests:
    - `Options.check`: the minimap box;
    - `Options.dropdown`;
    - `Options.resetButton`;
    - `Options.rows[i] = { key, label, delete }`: `delete` is the row's button, hidden for the
      logged-in character.

- [ ] **Step 1: Write the failing tests**

In `tests/test_options.lua`, using `withFrameApi` with the Settings stub from Task 4. Show the
panel by calling `Options.panel:Show()`; the stub runs `OnShow`. The stub `LibStub` comes from
the existing minimap test in `test_ui.lua`.

**Minimap box:**
- **"panel: builds on first show; the minimap box is ticked by default":** before the first
  show, `Options.check` is nil. After it, the box's last `SetChecked` value is true.
- **"panel: the minimap box shows and hides the button, and reads /coffer minimap on the next
  show":**
  - Clicking the box with `GetChecked` returning false gives `db.minimap.hide == true` and one
    `Icon:Hide("Coffer")`.
  - Then `w.ns.Events.Slash("minimap")` runs, and the panel is shown again. The box's last
    `SetChecked` value is false.

**Separator dropdown:**
- **"panel: the separator dropdown saves the choice and shows it":** the template branch.
  - Set `_G.C_XMLUtil = { GetTemplateInfo = function(n) if n == "WowStyle1DropdownTemplate"
    then return {} end end }`.
  - The test's `CreateFrame` records the template argument. The `DropdownButton` stub records
    `SetupMenu(fn)`; call `fn(dropdown, root)` with a root stub that records
    `CreateRadio(text, isSelected, onSelect)`.
  - The dropdown was made with `"DropdownButton"` and `"WowStyle1DropdownTemplate"`.
  - The radios are the six `EntryText` strings, in `SEPARATORS` order.
  - Calling the Comma radio's `onSelect` gives `db.settings.separator == ","`, and its
    `isSelected()` is then true.
- **"panel: the dropdown falls back to a MenuUtil menu, then to stepping":**
  - With `C_XMLUtil` nil and a `MenuUtil.CreateContextMenu(owner, generator)` stub, the dropdown
    is a `UIPanelButtonTemplate` button. Clicking it calls `CreateContextMenu`, whose generator
    makes the same six radios.
  - With `MenuUtil` nil too, each click steps to the next entry, wrapping from Apostrophe to
    Game's own, and saves it.

**Characters:**
- **"panel: the logged-in character has no Delete; Delete asks, then removes the row and the
  data":**
  - The world logs in as `Mainy-Realm`; `db.chars["Old-Realm"] = {}` and a session of `Old`
    exist.
  - The `Mainy-Realm` row's `delete` is hidden.
  - Clicking `Old-Realm`'s Delete calls the stubbed `StaticPopup_Show` with
    `"COFFER_DELETE_CHARACTER", "Old-Realm", nil, "Old-Realm"`.
  - Running the dialog's `OnAccept(nil, "Old-Realm")` gives `db.chars["Old-Realm"] == nil` and
    leaves no row for it.
- **"panel: deleting the character the window shows puts it back on This character":**
  - The window is open with `UI.state.who = "Old-Realm"` and `UI.state.sessionID` set to Old's
    session.
  - After `Options.DeleteCharacter("Old-Realm")`, `UI.state.who == "me"` and
    `UI.state.sessionID == nil`.

**Reset:**
- **"panel: the reset button resets the window":** with `db.ui = { w = 700 }`, clicking
  `Options.resetButton` gives `db.ui == nil`.

- [ ] **Step 2: Run the tests and see them fail**

Run: `lua tests/run.lua test_options`
Expected: FAIL. `Options.check` is nil after the panel is shown.

- [ ] **Step 3: Implement the page in `Options.Build`/`Options.RefreshPanel`, the popup, and the
  `UI.lua` helpers**

**Layout,** top to bottom, as in the spec's sketch:
- the title "Coffer" and the version;
- the box;
- the dropdown;
- the reset button;
- the heading and its help line;
- a `UIPanelScrollFrameTemplate` list of reused rows.

**Title.** The version comes from `C_AddOns.GetAddOnMetadata` or `GetAddOnMetadata`, whichever
exists. With neither, the title has no version.

**Checkbox.** `UICheckButtonTemplate`. Its label is `check.Text or check.text`. Only when both
are missing, create a font string.

**Dropdown.** Choose its kind once, at build, in this order:
1. **The template,** when `C_XMLUtil.GetTemplateInfo("WowStyle1DropdownTemplate")` returns a
   value: `CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")` with
   `SetupMenu`, and radio entries.
   - Templates aren't globals, so this is the feature check.
   - Never wrap `CreateFrame` in `pcall` to probe for it.
2. **A menu button:** otherwise a `UIPanelButtonTemplate` button that opens
   `MenuUtil.CreateContextMenu` with the same radios.
3. **A stepping button:** otherwise the same button steps through the entries on each click, the
   way the window's character picker does.

In all three, the text shown is `Options.EntryText` of the current entry.

**`RefreshPanel`.** It re-reads three things:
- `UI.MinimapShown()`: a nil result disables the box;
- the dropdown's text (`Options.EntryText` of the saved entry);
- `Chars.List`.

- [ ] **Step 4: Run the tests and see them pass**

Run: `lua tests/run.lua`
Expected: every test passes, including "minimap: registers one launcher with the saved position
table".

- [ ] **Step 5: Commit**

```bash
git add Coffer/Options.lua Coffer/UI.lua tests/test_options.lua
git commit -m "Options page: minimap box, separator dropdown, reset button, and a character list whose Delete asks first"
```

---

### Task 6: Ways in (gear button, right-click) and the docs

**Files:**
- Modify: `Coffer/UI.lua`:
  - the gear button in `build()`;
  - the LDB `OnClick`/`OnTooltipShow` in `UI.SetupMinimap`;
  - `_G.Coffer_OnCompartmentClick`.
- Modify: `README.md`, `CHANGELOG.md`
- Test: `tests/test_frame.lua`, `tests/test_ui.lua`

**Interfaces:**
- Consumes: `ns.Options.Open()` and `ns.Options.Available()` (Task 4).
- Produces:
  - **Gear button.** `f.gear` is a 20x20 `Button` on the title bar, anchored `RIGHT` to the close
    button's `LEFT` with a 2-pixel gap. Without a close button, it sits at `TOPRIGHT (-28, -4)`.
    - The texture is `Interface\Buttons\UI-OptionsButton` (to check in game; swap for another
      built-in texture if it doesn't show on a client).
    - Its tooltip is "Settings". `OnClick` calls `ns.Options.Open()`.
    - On every `UI.Refresh()` it is hidden when `ns.Options` is missing or
      `ns.Options.Available()` is false.
  - **Minimap button.** The LDB `OnClick(frame, button)` calls `ns.Options.Open()` when
    `button == "RightButton"` and settings are available. Otherwise it calls `UI.Toggle()`.
  - **Addon compartment.** `Coffer_OnCompartmentClick(addonName, button)` follows the same rule.
  - **Tooltip.** The minimap tooltip's last line is "Click to open or close the window.
    Right-click for settings." while settings are available. Otherwise it keeps today's line.

- [ ] **Step 1: Write the failing tests**

In `tests/test_frame.lua`:
- **"frame: the gear opens settings, and hides without them":**
  - With `ns.Options = { Available = function() return true end, Open = <counter> }`, the gear is
    shown and its `OnClick` counts 1.
  - With `Available` returning false, after `UI.Refresh()` the gear is hidden.

In `tests/test_ui.lua`, after the minimap registration test, with the same `LibStub` stub:
- **"minimap: right-click opens settings; left-click toggles the window":**
  - `made.Coffer.OnClick(nil, "RightButton")` counts one `Options.Open` call.
  - `made.Coffer.OnClick(nil, "LeftButton")` counts one call on a stubbed `UI.Toggle`.
  - `_G.Coffer_OnCompartmentClick("Coffer", "RightButton")` counts a second `Open`.
  - The tooltip stub's last line equals "Click to open or close the window. Right-click for
    settings."

- [ ] **Step 2: Run the tests and see them fail**

Run: `lua tests/run.lua test_frame` and `lua tests/run.lua test_ui`
Expected: FAIL. `f.gear` is nil, and the right-click goes to `UI.Toggle`.

- [ ] **Step 3: Implement the gear, the right-click and the tooltip line in `Coffer/UI.lua`; update the docs**

**README:**
- a "Settings" section: where the page is, its four controls, and that `/coffer reset ui` resets
  only the window;
- `/coffer settings` in the command list;
- a sentence on resizing.

**CHANGELOG, under "Unreleased":**
- "A settings page under Options → AddOns → Coffer (also `/coffer settings`, the gear on the
  window, or right-click the minimap button): show or hide the minimap button, a thousands
  separator for gold, delete a renamed or deleted character's data, reset the window"
- "The window can be resized from its bottom-right corner"


- [ ] **Step 4: Run the tests on Lua 5.4 and Lua 5.1, and see them pass**

Run: `lua tests/run.lua`, then
`MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer-settings && lua5.1 tests/run.lua"`
Expected: both end with `N passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
git add Coffer/UI.lua tests/test_frame.lua tests/test_ui.lua README.md CHANGELOG.md
git commit -m "Settings open from the window's gear and a right-click on the minimap button or compartment; README and changelog"
```
