# Coffer settings panel and resizable window: design

Date: 2026-12-18. Status: approved by Chris on 2026-12-18.

## Intent

Coffer's only options today are slash commands (`/coffer minimap`, `/coffer reset ui`), and its
window is fixed at 560x440. This change gives Coffer:

- a page of its own under **Options → AddOns → Coffer**, where players look for an addon's
  options;
- a window the player can **resize** by dragging its corner.

This is the next item on the pre-release roadmap. It ships in the same release as multi-client
support, `/coffer bug` and the rest of the roadmap: accountant pack, leaderboard, translations and
gallery screenshots.

The panel holds what Chris chose, from his own request and from ideas seen in GoldCoffer:

- **Show minimap button** (Chris's own ask), ticked by default.
- **Thousands separator** for gold amounts.
- **Delete a character's data**, for characters that were renamed or deleted.
- **Reset window size and position**, which Claude added and Chris did not object to.

Chris dropped GoldCoffer's "how much history to keep" idea. Coffer can only keep less than it
does today, space is not a problem (Forever's saved data is 342 KB after 49 sessions), and the
records, streaks and wealth graph planned next need old days.

## Goals

- A Coffer page in the game's AddOns options on all five clients: Retail, Mists Classic, Classic
  Era, TBC Anniversary and Forever.
- Three more ways to open that page:
  - `/coffer settings`;
  - a gear button on the window's title bar;
  - right-click on the minimap button, and on the addon compartment entry on clients that have one.
- Each control takes effect at once, with no reload.
- The window can be resized between a minimum size and the screen's size. The cards, the list and
  "Report a problem" reflow as it changes. The size is remembered, and reset puts back 560x440 in
  the middle of the screen.

## Non-goals

- A "history to keep" setting (Chris dropped it; see Intent).
- Merging a renamed character's data into the new name. Claude noted it as an option; Chris did
  not take it up. Delete only.
- Managing the alt list in the panel. `/coffer alt` stays as it is.
- Window scale or font size. Resizing gives room; text stays the same size.
- Any other option not listed here.

## Anti-goals (a failure even if it works)

- A Lua error on any client. Coffer looks up every API before using it (feature detection),
  never assumes it, as it does everywhere else.
- Losing data the player didn't ask to delete. Delete touches only the chosen character, always
  asks first, and can't be used on the character you are logged in on.
- Settings that `/coffer reset ui` wipes. Only the window's own state (position, size, and the
  range, character and tab picked in it) is reset.
- Changing how Coffer tracks money. Nothing here touches tracking, except removing a deleted
  character's records.
- Copying GoldCoffer's code. Its ideas only (GoldCoffer is GPL-3 and someone else's work).

## Constraints

- Lua 5.1: no `//`, `goto` or `table.unpack`. Tests run on Lua 5.4 (`lua tests/run.lua`) and on
  Lua 5.1 via WSL.
- The window is built on first open, never at load. The panel follows the same rule: the page is
  registered at load, and its contents are built the first time it is shown.
- No `pcall` around Coffer's own code. Errors reach the game's error handler, and through it Snag.
- Everything stays in `CofferDB`. No new saved variable.
- All five clients load the main checkout through junctions. The work happens in the
  `Coffer-settings` worktree on `feat/settings-panel`.

## Approaches

Three ways to build the panel were considered. All three put it under Options → AddOns → Coffer.

1. **Coffer's own page (picked).** Coffer draws the checkbox, the separator dropdown and the
   character list itself, on a frame it registers with
   `Settings.RegisterCanvasLayoutCategory`. GoldCoffer does it this way on all five clients.
   - Good: everything is on one page and behaves the same everywhere. A deleted character's row
     disappears at once, and the logged-in character is marked.
   - Cost: more code, it looks close to the game's own options but not identical, and there is no
     built-in Defaults button.
2. **The game's ready-made layout** (`Settings.RegisterVerticalLayoutCategory`,
   `RegisterAddOnSetting`, `CreateCheckbox`, `CreateDropdown`). The installed BugSack uses it on
   Classic Era and TBC Anniversary, and Toasty uses it on Forever.
   - Good: controls look exactly like the game's own options, with a Defaults button.
   - Cost: it is built for a fixed set of options. Each character would be a button set up at
     login, so a deleted character's row would stay until a reload.
3. **Both mixed.** The game's layout for the checkbox and the separator, plus a
   "Coffer → Characters" sub-page that Coffer draws.
   - Cost: two mechanisms to keep working on five clients, for one small panel.

**Chris picked 1**: it is the only one where the character list behaves properly, and GoldCoffer
already shows it working on all five clients.

Putting the settings only inside Coffer's own window was ruled out: they would not be in
Options → AddOns, where players look.

For resizing there is only one sensible way, the game's own frame resizing with a drag corner,
feature-detected the same way on all five clients.

## Design

### The panel

From top to bottom:

```
Coffer  1.0.0
──────────────────────────────────────────────
[x] Show minimap button
Thousands separator   [ Game's own (12,345g) ▾ ]
[ Reset window size and position ]

Characters
Delete a character's Coffer data, for characters you renamed or deleted.
  Jennifer-6923                          [Delete]
  Safycha-6923                           [Delete]
  Swiss-6923                          (logged in)
```

- **Title.** "Coffer" and the version, read from the TOC. The version is shown only when the
  client can read it. *(Claude's call.)*
- **Show minimap button.** A checkbox that reads and writes `CofferDB.minimap.hide`, the same
  field LibDBIcon and `/coffer minimap` use, so the three can't disagree. It is ticked by default,
  as today. It re-reads the field every time the page is shown, because `/coffer minimap` may
  have changed it. Ticking shows the button and unticking hides it, both at once. If the minimap
  libraries are missing, the box is disabled and greyed.
- **Thousands separator.** A dropdown with these entries:

  | Entry          | Example  |
  |----------------|----------|
  | Game's own     | 12,345g  |
  | None           | 12345g   |
  | Comma          | 12,345g  |
  | Period         | 12.345g  |
  | Space          | 12 345g  |
  | Apostrophe     | 12'345g  |

  - The first entry, **Game's own**, is the default. It uses the game's separator for its
    language (`LARGE_NUMBER_SEPARATOR`: a comma in English, a period in German), so Coffer
    matches the game's own money display, and it stays right once translations come. Its
    example shows that separator.
  - A client with no such string gets no separator.
  - The current choice is shown on the dropdown. Picking one refreshes the open window at once;
    the tooltip and chat lines use it from their next showing.

  *(Claude's call, from Chris's go-ahead to "start on the game's own separator".)*
- **Reset window size and position.** Does exactly what `/coffer reset ui` does.
- **Characters.** One row for every character in `CofferDB.chars`, sorted by name. Each row
  shows the character's full name and realm and a Delete button. The character you are logged in
  on shows "(logged in)" instead of the button.
  - The list scrolls when it is longer than the page.
  - Delete asks first, in a confirmation box: "Delete all of Coffer's data for Jennifer-6923?
    Its sessions and totals leave All characters too, including what it gathered for your other
    characters to sell. This can't be undone." The buttons are Delete and Cancel, and Escape
    cancels.
  - On Delete, the row goes away and the open window refreshes.

Wording on the page is the builder's to polish, keeping these meanings.

### Opening the panel

- **Options → AddOns → Coffer**: Coffer registers the page when it loads.
- **`/coffer settings`**, with `options` and `config` as aliases. `/coffer help` gets a line for
  it.
- **The gear button** on the window's title bar, just left of the close button, with a
  "Settings" tooltip.
- **Right-click on the minimap button**, and on the addon compartment entry where the client has
  one. Left-click keeps toggling the window. The button's tooltip ends "Click to open or close
  the window. Right-click for settings."
- **In combat** the panel does not open, and chat says "Coffer: settings can't open in combat."
  Opening the game's options from addon code during combat risks blocked-action errors blamed on
  Coffer. *(Claude's call.)*

How the page is registered, in order:

1. If the client has `Settings.RegisterCanvasLayoutCategory` (all five do), register the page
   with it, then add it with `Settings.RegisterAddOnCategory`. Open it with
   `Settings.OpenToCategory(category:GetID())`.
2. Otherwise, if it has `InterfaceOptions_AddCategory`, register with that (`panel.name =
   "Coffer"`). Open with `InterfaceOptionsFrame_OpenToCategory(panel)`, called twice, because
   the old frame's first call can land on the wrong page.
3. Otherwise there is no page. `/coffer settings` says "Coffer: settings aren't available on this
   client.", the gear is hidden, and right-click does what left-click does.

### Widgets on the page

Each one is feature-detected, with a fallback:

- **Checkbox:** `UICheckButtonTemplate`, which every client has. Its label is the template's own
  font string (`Text` or `text`, depending on the client), or one Coffer creates if neither
  exists.
- **Dropdown:**
  - If the client has `WowStyle1DropdownTemplate` with `SetupMenu`, use it, with radio entries.
  - Otherwise, use a plain button that opens `MenuUtil.CreateContextMenu` with radio entries.
  - Otherwise, a click on that button steps to the next choice, the same fallback the window's
    character picker uses.
- **Confirmation:** a `StaticPopupDialogs` entry, which every client has.
- **Character list:** a scroll frame with reused rows, like the window's list.

### Where settings are saved

- `CofferDB.settings`: a new table, which `ns.InitDB` creates when it is missing. It holds
  `separator`: nil means Game's own, otherwise one of `""`, `","`, `"."`, `" "` or `"'"`. It is
  not under `CofferDB.ui`, because `/coffer reset ui` sets `CofferDB.ui = nil`.
- `CofferDB.minimap.hide`: as today.
- The window size goes in `CofferDB.ui.w` and `CofferDB.ui.h`, next to the position, so reset
  clears it with the position.
- No schema version bump: these are only new tables and fields.

### Thousands separator in the money text

- `Format.Money` groups the gold digits in threes with the chosen separator:
  - 12345678 copper gives "1,234g 56s 78c";
  - 1234567890 copper gives "123,456g 78s 90c";
  - under 1000 gold, nothing changes.
- Silver and copper keep their two digits, and a negative amount keeps its leading "-".
- `Format` stays free of saved-data reads. The settings code hands it the separator when Coffer
  loads and on every change, for example through `Format.SetSeparator(sep)`. *(Claude's call.)*
- Every place that uses `Format.Money` follows the setting: the window and its cards (through
  `UI.Coin`), the minimap tooltip, the "buyer has been found … (listed at …)" chat note, and
  chat lines. `UI.Coin`'s colouring still matches, because each letter follows a digit.

### Deleting a character

A pure function in the data layer does the deleting. Its exact home is the builder's choice, for
example `ns.Chars.Delete(db, key, currentKey)` in a new `Chars.lua`. It returns false and changes
nothing when `key` is the logged-in character or unknown.

It removes:

- `chars[key]`, `alts[key]` and `open[key]`.
  - Removing the alt entry is safe: logging in on the character learns it again. For a renamed
    or deleted character, the old name stops counting as your own.
- Every session with `char == key`.
- Event-log entries belonging to those sessions (by `sid`), including sessions already folded
  into daily totals: their ids are the `sessionDay` keys that point at the character's own
  `day:key` totals. Not entries whose `c` is `key`: on a
  sale record, `c` is the character who picked the item up, so such an entry can be another
  character's sale of an item that went through the warband bank.
- That character's own daily totals: `days` entries whose `chars` set holds only `key`. Also
  the `sessionDay` entries that point at them.
- `transit[key]` and `transitAt[key]`.

`recentPickups` (the last 20 pickups, for bug reports) records no character, so it stays as it
is and rolls over on its own.

It keeps:

- Older daily totals that combine several characters. They can't be split, so they stay in
  All characters, untouched. That includes their `chars` set: taking the deleted character out of
  it would make a two-character day look like the other character's own.
- Everything stored under other characters, unchanged. The delete never edits another
  character's records.

#### Gold that crossed between characters (Chris's decision)

When one character sells an item another picked up, the seller's session gets the gold (cash),
and the picker's session gets the earned credit under the item's activity, for example Herbing.
That is deliberate (`activityTarget` in `Sessions.lua`). Chris often mails gathered materials to
an auction character, so this matters for him.

Chris chose that **the credit goes with the deleted character**. Delete removes exactly what is
stored under it, and nothing moves to other characters:

- **Items the deleted character picked up that others already sold.** The earned credit was in
  its sessions and goes with them. The sellers keep their cash. In All characters, Earned ends up
  lower than Cash in by that amount.
- **Items it picked up that another character still holds** (bags, auctions, mail on the way,
  warband bank). They drop out of the unsold figures. When they sell, the credit goes to the
  seller's own session, through the fallback Coffer already uses when a source session is
  missing.
- **Items of other characters that it sold.** Its cash from those sales goes with it. The
  characters that picked them up keep the earned credit.

The confirmation box says so in one line, so the player knows before agreeing. The alternative,
moving the credit to the sellers, was ruled out: Coffer stores earnings summed up, without who
sold each item, so a move could only be a best effort from the last 2,000 logged gold changes.

After a delete:

- The panel's list and the open window refresh.
- If the window was showing the deleted character, it goes back to "This character".
- If it was inspecting one of their sessions, it leaves that session.

### Resizable window

- **Corner grip.** A small grip in the bottom-right corner. It is Coffer's own button using the
  chat frame's size-grabber textures (`UI-ChatIM-SizeGrabber-Up`, `-Down`, `-Highlight`), which
  every client has. Dragging it resizes the window. "Report a problem" moves left of the grip so
  the two don't overlap.
- **Resize API.** `SetResizable(true)`. Bounds use `SetResizeBounds(minW, minH, maxW, maxH)` where
  it exists, otherwise `SetMinResize` and `SetMaxResize`.
- **Smallest: 520x360.** The range buttons and the character picker along the top need 520;
  360 still shows about eight rows. **Largest:** the screen (`UIParent`'s size at build time).
- **Reflow.** The window's `OnSizeChanged` handles it:
  - **Cards:** each card is `floor((width - 24 - 18) / 4)` wide (18 is the three 6-pixel gaps),
    and they are placed again.
  - **List:** anchored top-left and bottom-right inside the body, so it fills the room left.
    Its scroll child's width follows the scroll frame, so rows stretch.
  - **Scroll bar:** the list redraws its current lines, so the bar is shown or hidden for the
    new height. That check reads `scroll:GetHeight()`.
  - **"Report a problem":** stays anchored to the bottom-right corner, as now.
- **Saving.** When the drag ends: stop sizing, then save the width and height in
  `CofferDB.ui.w/h`. Also save the position, because sizing can change the frame's anchor.
- **Opening.** The window opens at the saved size, or 560x440, kept within the bounds (a smaller
  screen than last time shrinks it).
- **Reset.** `/coffer reset ui` and the panel's button clear `CofferDB.ui`. `UI.Reset` puts the
  size back to 560x440 and centres the window. The chat line becomes "Coffer: window size and
  position reset."

## Testing

New and changed tests, all passing on Lua 5.4 and Lua 5.1:

- **Format.**
  - The separator in gold amounts: each choice, Game's own with and without
    `LARGE_NUMBER_SEPARATOR`, negatives, and amounts under 1000 gold.
  - Existing tests keep their output (none uses 1000 gold or more).
- **Delete.** A world with two characters:
  - sessions, compacted daily totals, an older daily total pooling both characters, events,
    transit, alts and open sessions;
  - asserts what goes and what stays, and that the logged-in character is refused;
  - an item the deleted character picked up and the other character sold: its credit is gone and
    the seller's cash stays;
  - an item the deleted character picked up that the other still holds: it leaves the unsold
    figures, and its later sale counts for the seller.
- **Panel smoke test,** in `test_frame.lua`'s style:
  - the page builds on first show;
  - the checkbox flips `minimap.hide` and shows or hides the button;
  - it reads a `/coffer minimap` change on the next show;
  - the dropdown sets the separator and refreshes the window;
  - the logged-in character has no Delete;
  - Delete, then accepting the confirmation, removes the data and the row.
- **Client branches,** in `test_clients.lua`'s style. The frame stub turns any unknown method into
  a no-op, so a missing API would never fail on its own. Each feature-detected branch therefore
  gets its own with-and-without test:
  - the Settings API present; only `InterfaceOptions_AddCategory`; neither;
  - the dropdown template present; only `MenuUtil`; neither;
  - `SetResizeBounds` versus `SetMinResize`/`SetMaxResize`.
- **Window.**
  - A size change reflows the card widths.
  - The grip saves the width and height.
  - Reset restores 560x440.
  - A saved size larger than the screen is shrunk to fit.
- **Commands and clicks.**
  - `/coffer settings`, `options` and `config`, and the help line.
  - Right-click on the minimap button opens settings; left-click still toggles the window.
  - In combat the panel doesn't open, and the chat line appears.

**In the game** (Chris, on each of the five clients, before release):

- the page is in the AddOns list;
- each control works;
- resizing feels right at the minimum and at full screen;
- the gear sits well beside the close button on both window templates (Retail and Mists use
  `ButtonFrameTemplate`; Era-based clients use `BasicFrameTemplateWithInset`);
- right-click works on the minimap button and the compartment;
- the confirmation box reads well.

## Docs

- README: a short "Settings" section, plus the new slash command.
- CHANGELOG, under Unreleased:
  - "A settings page under Options → AddOns → Coffer: minimap button, thousands separator,
    delete a character's data, reset the window."
  - "The window can be resized from its bottom-right corner."

## Coordination

Another branch, `claude/gifted-wescoff-0b22ec` (crafting profit and Spent detail), is in
progress and may also change `UI.lua` and `tests/fake_wow.lua`. Whichever lands second rebases.
The PR notes this.

## Calls Claude made, for Chris to check

- The "Game's own" separator entry as the default, which shows commas in English.
- The page's order and wording, and showing the version in its title.
- The gear button's place (left of the close X) and right-click on the minimap button and the
  compartment.
- Refusing to open the panel in combat.
- The confirmation box's extra line about gold the deleted character gathered for others to sell.
- Delete also removes the character from the alt list. Logging in on the character learns it
  again.
- Older daily totals that combine several characters stay as they are.
- A minimum size of 520x360. "Report a problem" moves left to make room for the grip.
- Settings saved in a new `CofferDB.settings`, out of reach of `/coffer reset ui`.

## Left to the builder

- Exact pixel positions, spacing and fonts on the page and in the window.
- Where the delete function lives, and how the settings code reaches `Format`.
- Whether the panel's code goes in a new `Settings.lua` (added to the TOC after `UI.lua`) or in
  `UI.lua`.
- The gear's texture, from one every client has (checked in game).
- Final wording, keeping the meanings above.
