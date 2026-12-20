# Translations: design

2026-12-20. Chris approved the approach and this design ("Yes, like Drink"). Calls marked **(Claude's call)** are ones he handed over; he can overturn them.

## Why

Coffer is English only. Before the next release (roadmap order: translations, then the store gallery, then release prep), players on other game languages should read Coffer in their own language. Translation also has to keep Coffer working on those clients.

## What Chris approved

- **Drink's way.** One file holds each English line beside its translations. English shows wherever a translation is missing. In Drink this is `Locale.lua`, with `add(english, de, fr, es, pt, it, ru, ko, zhCN, zhTW)` and a lookup `ns.L(english)`.
- **Nine languages, the same as Drink:**
  - German (deDE), French (frFR), Spanish (esES; esMX uses the same column), Portuguese (ptBR), Italian (itIT), Russian (ruRU), Korean (koKR), Simplified Chinese (zhCN) and Traditional Chinese (zhTW).
  - enUS and enGB read English.
  - Claude writes the translations.
- **Translated:** everything a player sees, including the window, its tabs and hovers, the settings page, chat messages, the minimap button's tooltip and the `/coffer` help text.
- **Stays English:**
  - the bug report and the probe lines, which come to Chris;
  - the slash commands and their words (`/coffer alt add`);
  - the store pages.
- **Two pull requests:**
  1. **Translatable text.** Every sentence built from pieces becomes one whole sentence with blanks, and all of Coffer's text goes through the translation file, which only has English so far. Nothing changes for English players; the existing tests prove it.
  2. **Translations.** Adds the nine languages, plus a one-time note asking non-English players to report wording that reads wrong, with `/coffer bug`.

## Found while looking (in scope)

These break or look wrong on other game languages today, whatever Coffer's own text says. PR 1 fixes them.

- **Auction House mail.** `Hooks.lua` recognises the auction house as a mail sender by the English words "Auction House", in `fromAH` and in the last line of `isAHReturn`.
  - On another language, an auction mail that the subject checks miss is misread: a return or a refund counts as ordinary mail.
  - Fix: compare with the client's own name for the auction house, the game string `BUTTON_LAG_AUCTIONHOUSE`, which a long-lived auction addon compares mail senders with. Keep the English words as a fallback.
  - Not verified in game on another language.
- **Dates.**
  - Every date layout with `%b` writes the month as an English abbreviation: `%b` comes from the game's `date()`.
  - They are in UI.lua, Core.lua, BoardTab.lua, Wealth.lua (`DAY_FORMAT`) and the layouts LogTab and SalesTab pass to `ns.Date`.
  - Core.lua saves a finished `startLabel` on each session.
  - Fix (Claude's call):
    - Each date layout is a line in the file, so German can put the day first.
    - `ns.Date` always replaces `%b` itself with a month name from the file. The English month names are exactly what `%b` gives today, so English output does not change.
    - The 12-hour clock's AM and PM are lines in the file too.
  - The start label:
    - `StampSession` stops saving `startLabel`. It is never shown when a session has `start`, which stamping always sets. test_query's check that the label is saved changes to check that it isn't.
    - A very old session with only a saved `startLabel` and no `start` still shows that label as it was saved: it can't be rebuilt. test_clock and test_options keep passing unchanged.
- **Coin letters.**
  - Query.lua writes coins with the letters g, s and c.
  - Fix: use the client's own coin letters (`GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL`) when the client has them as non-empty strings, else g, s and c.
  - This covers the settings page's separator examples ("Comma (12,345g)") too.
  - On an English client the output must not change.
  - The thousands separator is already a setting, "Game's own" by default (`LARGE_NUMBER_SEPARATOR`), so it needs nothing.

Checked and fine:
- The mail-subject and "player not found" patterns (`subjectPattern`, `notFoundPattern`) already accept numbered blanks such as `%1$s`. PR 1 adds a test with a numbered-blank subject.
- Gathering spells are known by spell ID, and their names are learnt from the client.
- Sharing sends codes, not words.

## Rules

1. **Lookup.** `ns.L(english)` returns the client's translation or the English text.
   - It is one stable function that reads the chosen column, so the file keeps every column, unlike Drink, which keeps only one.
   - The column is set from `GetLocale()` when the file loads.
   - In PR 2 the preview may change it at ADDON_LOADED. That is why no text is looked up while the files load: labels made at load today, such as `Labels.origins` in UI.lua, become lookups when the text is shown.
   - Keys are always literal strings in the code, so a scan can find them (Claude's call).
2. **Blanks.** Blanks are named, in braces, for example `"Picked up in {zone}"`, and Coffer's own helper fills them.
   - Not `string.format`: the test Lua (5.1 and 5.4) has no numbered blanks, and translations need to move blanks around.
   - Text never contains a literal brace.
3. **Whole sentences.** Any sentence or phrase built from pieces (`"made " .. n`, `"Cost each " .. … .. " · profit "`) becomes one line with blanks.
   - Separators that join a list (`", "`, `" · "`) are lines in the file too, so Chinese can use its own.
4. **Counts (Claude's call).** Prefer wording that doesn't change with the count, such as "Held: 2" or "corpses: 13", because Russian has three plural forms.
   - Where English must change ("1 day ago" / "2 days ago"), keep a one/other pair.
   - A translation may give the same text for both. Russian's other forms are folded into these two, on purpose.
5. **Game words stay the game's.** Zone, area, item, mob and player names come from the game, as now.
   - "Coffer" is never translated.
   - The addon's name is never written in the plural, in any language.
6. **No cut text.** Buttons, tabs and column headers size to their text, never smaller than today, and the window's minimum width grows to fit.
   - Today some buttons have fixed widths: Save name 104, Back 72, Report a problem 110, the range buttons 78.
   - It is a code rule: width = the larger of today's width and the text's width plus padding (Claude's call).
   - A test gives the stub a long label and checks the button grew. The real check is the in-game preview.
7. **Letters, not bytes.** Translated text is never cut, padded or re-cased by bytes (`:sub`, `#`, `:upper`, `:lower`).
   - The capital card headers (EARNED, SPENT, CASH NET, PER HOUR) are written in capitals in each line.
8. **Nothing in a language is saved or sent.** Saved data and messages between players keep codes; text is made when shown.
   - Records, Board and Log appear to save only codes; the builder confirms it.
   - Board.lua's "alt of" and "(echo)" are added to display rows, not saved.
   - Session names a player types stay as typed.
9. **Also stay English (Claude's call):** the `/coffer board check | echo | fake` test commands and their output, which exist for testing with Chris.

## PR 2 only

- English clients (enUS, enGB) get no column and no note.

- **Preview (Claude's call).**
  - `/coffer lang <code>` (for example `deDE`) shows Coffer's own text in that language after a `/reload`. `/coffer lang` alone goes back to the game's language.
  - It is saved for the account and changes nothing in the game's own text.
  - It is a testing aid: it is not in the help text, and CONTRIBUTING.md describes it for translators.
- **One-time note.**
  - Like Drink's `Feedback.lua`, it is shown once per account at login on a non-English client, never in combat, in the player's language.
  - It says Coffer was written in English and its translations are new, and asks the player to report any wording that reads wrong with `/coffer bug` or the window's Report a problem.
  - Unlike Drink's note, it points to `/coffer bug`, not a website.
- **The game's addon list.** Coffer.toc gets `## Notes-deDE:` and similar lines for the nine languages.
- **README.** A line names the nine languages. The store pages follow the README at release prep.

## Tests

PR 1:
- The existing English tests pass unchanged, except the one `startLabel` check above. That proves English players see no change.
- **A marked-language run.**
  - It loads Coffer with a fake language that marks every line (for example `«…»`).
  - It draws the window (every tab, every range, an open session), the hovers, the settings page, and the chat messages and help text.
  - It fails on any visible English word outside a mark.
  - Names, numbers and money from the test data are allowed.
  - This proves no text was missed.
  - How it decides (Claude's call):
    - Visible text is all of these:
      - every text set on a stub frame: font strings, buttons, edit boxes, the dropdown, the minimap tooltip;
      - every tooltip line;
      - every chat line Coffer prints, except the probe, the bug report and the board test commands.
    - After removing marked spans, colour codes, and the names from the fake world (items, zones, areas, mobs, characters, realms), no run of two or more letters may remain.
    - The fake world's own game strings (coin letters, the AH sender) are given non-English values in this run, so anything from the game is visible too.
- Tests for the blank-filling helper, the auction sender (client's name, English fallback), coin letters and separator (client's own, and English fallback), and dates (layout and month names from the file; no saved label).

PR 2:
- Every `L(...)` line used in the code has a row in the file, found by scanning the source.
- Every row has exactly nine non-empty values.
  - A short row would quietly show English.
  - A missing value in the middle would shift the later languages into the wrong columns.
- Every translation has exactly the same blanks as its English line.
- esMX reads the esES column.
- Every language has a `## Notes-xxXX:` line in Coffer.toc.
- The one-time note shows once, only on non-English clients and never in combat.
- The preview command picks the column after a reload and goes back with no code.

In game (PR 2, Forever):
1. Run `/coffer lang deDE`, then `/reload`, for long words. Look at every tab, the settings page and some hovers.
2. Run `/coffer lang zhCN`, then `/reload`, for Chinese letters.
3. Run `/coffer lang` to go back.

## Non-goals

- No language picker on the settings page. The preview is only a testing aid.
- No community translation site and no translation library: the file lives in the repo, like Drink's.
- The README, store pages, bug report and probe are not translated.

## Anti-goals

- English players see any change in PR 1.
- A translation puts a blank in the wrong place, drops one, or breaks a line.
- Text is cut off or overlaps in German or Russian.
- Anything saved or sent in one language breaks sharing between players on different languages.

## Approaches considered

- **Drink's one file, with English as the key (chosen by Chris).** Each English line sits beside its nine translations, so a missing one is easy to see. This is the same as an addon Chris already ships.
- **One file per language.** Easier for outside translators, but nine files to keep in step, and a missing line is hard to see.
- **A translation library plus a community translation site.** Players could add translations, but it adds a library and a release step, and Chris didn't ask for outside translators.

## Left to the builder

- How to find every piece of text, file by file.
- The helper names, and the order of work inside each PR.
- Wording that avoids counts.
- The exact mark used in the marked-language run.
