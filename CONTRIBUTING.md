# Working on Coffer

`Coffer/` is the addon. Everything else in the repo is tooling, tests and docs.

## Install (dev)

Junction `Coffer/` into each client's AddOns folder (`_retail_`, `_classic_`, `_classic_era_`, `_anniversary_`, `_forever_`), so edits in the repo are live after `/reload`:

    cmd /c mklink /J "<WoW>\<client folder>\Interface\AddOns\Coffer" "<repo>\Coffer"

The junction points at this checkout, so whichever branch is checked out is what the game loads.

`/coffer probe` prints what Coffer sees for each loot and money event, and keeps the latest lines in `CofferDB.probe` (`/coffer probe dump` prints them). `/coffer probe quiet` keeps saving the lines without printing them; said again, they are printed again. Use it to work out why gold landed under the wrong activity.

## Tests

    lua tests/run.lua
    lua tests/run.lua test_money   # one file

The game runs Lua 5.1. `.github/workflows/tests.yml` runs the suite on Lua 5.4 and 5.1 for every push to `main` and every pull request, so both addon code and tests must stay valid Lua 5.1 (no `//`, `<<`, `&`, `goto`, `table.unpack` or `read("a")`).

## What may be sent

`Coffer/share.json` lists the parts of `CofferDB` the Snag Companion app may send when a player turns that on. What it doesn't name stays on the PC. `test_share_list` looks at every save the other tests make, so a new saved field fails it until the field is in `share.json` or in that test's `LEFT_OUT`, with why. Anything the player typed, another player's name and text from chat or mail always belong in `LEFT_OUT`. A new table, a new place for the game's own text or a changed `about` line makes the app ask every sharing player again; a new number, flag or word doesn't.

`full-save.json` is for a player who sends the whole saved file: it says what goes, and in `people` and `lines` every place that can hold another player's name, for the app to replace. It is not in the addon's folder: the site keeps one for each version of Coffer, and the app asks for the one that fits the version it finds. A new place for a name belongs there; `test_full_save` checks that every spending category is either listed or known to name something else.

## Text

Every line a player sees goes through `ns.L` (`ns.Ln` for a count). The key is the English sentence, written out in full at the call, never a variable; anything that varies is a named blank in braces, filled by `L` itself: `L("{zone} is unknown", { zone = name })`. One sentence is one line, so a translator can reorder it. Never build a sentence from pieces, and never look text up while a file loads: build it when it is shown. `tests/test_marked.lua` runs each screen with every looked-up line wrapped in a mark and fails on any English left outside one.

These stay English, not through `L`: the probe's lines, the bug report's contents, `/coffer board check | echo | fake` and their output, slash command words, and anything saved or sent to another player.

A translation is one row in `Coffer/Locale.lua`: `add(english, de, fr, es, pt, it, ru, ko, zhCN, zhTW)`, nine values in the order of `Locale.COLUMNS`. Each keeps exactly the English line's `{blanks}`, `%` codes and `|` codes (it may move them). To see a language in game, type `/coffer lang <code>` (for example `deDE`) and then `/reload`; `/coffer lang` alone goes back to the game's own language. The command is left out of `/coffer help`.

## Release

1. On a `release/<version>` branch, bump `## Version:` in `Coffer/Coffer.toc` and in `package.json`, and add a `### Changes in <version>` section to `CHANGELOG.md`. Open a pull request and merge it to `main`.
2. Tag the merge commit with an annotated tag and push it:

       git tag -a v1.4.0 -m "Coffer 1.4.0"
       git push origin v1.4.0

The tag starts `.github/workflows/release.yml`. It runs the tests, then the [BigWigs packager](https://github.com/BigWigsMods/packager) zips `Coffer/` (rules in `.pkgmeta`), creates the GitHub release with `Coffer-v1.4.0.zip` and `release.json`, and uploads the zip to CurseForge, Wago and WoWInterface with this version's section of `CHANGELOG.md` as its changelog. `tools/release-notes.sh` pulls that section out first, and stops the release if the tag doesn't match `## Version:` or `CHANGELOG.md` has no `### Changes in <version>` section. A tag containing `beta` or `alpha` goes out as that release type. Each upload needs its repository secret, or that site is skipped: `CF_API_TOKEN` (from curseforge.com/account/api-tokens), `WAGO_API_TOKEN` (from your Wago account) and `WOWI_API_TOKEN` (from your WoWInterface account). The project IDs are the TOC's `X-Curse-Project-ID`, `X-Wago-ID` and `X-WoWI-ID`.

The packager uploads files only: it never changes the project description on CurseForge, Wago or WoWInterface. When the README changes in a way players should see, paste it into each site's description by hand.

Every pull request runs the packager as a dry run (the `package` job in `tests.yml`): the log lists the zip's contents and the zip is kept as a build artifact.

`npm run build` still builds the zip in `build/` locally, for testing a build by hand.

A daily GitHub Action (`.github/workflows/update-interface.yml`) opens a pull request when any of the five clients' live or PTR versions moves past the `## Interface:` line. Test in-game before merging it into a release.
