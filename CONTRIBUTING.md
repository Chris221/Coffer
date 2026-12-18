# Working on Coffer

`Coffer/` is the addon. Everything else in the repo is tooling, tests and docs.

## Install (dev)

Junction `Coffer/` into WoW Forever's AddOns folder, so edits in the repo are live after `/reload`:

    cmd /c mklink /J "<WoW>\_forever_\Interface\AddOns\Coffer" "<repo>\Coffer"

The junction points at this checkout, so whichever branch is checked out is what the game loads.

`/coffer probe` prints what Coffer sees for each loot and money event, and keeps the latest lines in `CofferDB.probe` (`/coffer probe dump` prints them). Use it to work out why gold landed under the wrong activity.

## Tests

    lua tests/run.lua
    lua tests/run.lua test_money   # one file

The game runs Lua 5.1. `.github/workflows/tests.yml` runs the suite on Lua 5.4 and 5.1 for every push to `main` and every pull request, so both addon code and tests must stay valid Lua 5.1 (no `//`, `<<`, `&`, `goto`, `table.unpack` or `read("a")`).

## Release

1. On a `release/<version>` branch, bump `## Version:` in `Coffer/Coffer.toc` and in `package.json`, and add a `### Changes in <version>` section to `CHANGELOG.md`. Open a pull request and merge it to `main`.
2. Tag the merge commit with an annotated tag and push it:

       git tag -a v0.1.0 -m "Coffer 0.1.0"
       git push origin v0.1.0

The tag starts `.github/workflows/release.yml`. It runs the tests, then the [BigWigs packager](https://github.com/BigWigsMods/packager) zips `Coffer/` (rules in `.pkgmeta`), creates the GitHub release with `Coffer-v0.1.0.zip` and `release.json`, and uploads the zip to CurseForge and Wago with this version's section of `CHANGELOG.md` as its changelog. `tools/release-notes.sh` pulls that section out first, and stops the release if the tag doesn't match `## Version:` or `CHANGELOG.md` has no `### Changes in <version>` section. A tag containing `beta` or `alpha` goes out as that release type. Each upload needs its repository secret, or that site is skipped: `CF_API_TOKEN` (from curseforge.com/account/api-tokens) and `WAGO_API_TOKEN` (from your Wago account). The project IDs are the TOC's `X-Curse-Project-ID` and `X-Wago-ID`.

Coffer is not on WoWInterface: WoWInterface has no WoW Forever game version, and Forever is the only client Coffer supports.

The packager uploads files only: it never changes the project description on CurseForge or Wago. When the README changes in a way players should see, paste it into each site's description by hand.

Every pull request runs the packager as a dry run (the `package` job in `tests.yml`): the log lists the zip's contents and the zip is kept as a build artifact.

`npm run build` still builds the zip in `build/` locally, for testing a build by hand.

A daily GitHub Action (`.github/workflows/update-interface.yml`) opens a pull request when WoW Forever's live version, from Blizzard's patch server, moves past the `## Interface:` line. Test in-game before merging it into a release.
