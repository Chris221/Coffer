# Coffer

Where did my gold come from? **Coffer** shows what actually made your money: gold earned, grouped by what you were doing (herbing, mob drops, quests, selling to vendors or the auction house), and gold spent, grouped by category. Look at this session, today, this week or all time, for one character or all of them together.

It works on **WoW Forever** for now.

## The window

Type `/coffer` (or click Coffer in the addon compartment) to open it. Pick Session, Today, Week or All time along the top, and this character or all characters from the dropdown. Earned gold is grouped by activity; click a row to see the channels and items behind it. Spending is grouped by category, and a list of past sessions sits underneath.

Each session has two numbers:

- **Cash in** is the gold that actually arrived during that session, the same as your wallet.
- **Earned by this session's activity** is what the things you picked up in that session sold for, whenever and on whichever character they sold. It keeps growing after the session ends: herbs you gather today and sell on the auction house tomorrow count toward today's herbing. That's the number gold per hour uses, because it answers "what was worth doing?".

Some things can't be known exactly. When Coffer has to guess how a sale or an item's value should be split, the row says **(estimated)**.

Gold you move between your own characters (mail, trade) is a transfer, not income or spending. It shows on its own Transfers line, and the items keep the activity they came from. Characters are learned as you log in with them; use `/coffer alt add` for alts on another realm or account.

Time spent AFK, or with no money, loot or spellcasting for 5 minutes, is left out of a session's length so gold per hour isn't flattered or dragged down by it.

## Commands

| Command | What it does |
|---------|--------------|
| `/coffer` | Show or hide the window |
| `/coffer alt add <Name[-Realm]>` | Count gold moved to this character as a transfer |
| `/coffer alt remove <Name[-Realm]>` | Forget an alt |
| `/coffer alt list` | List the alts Coffer knows |
| `/coffer reset ui` | Put the window back in the middle of the screen |
| `/coffer help` | List the commands |
| `/coffer probe` | Turn debug output for loot and money events on or off |
| `/coffer probe dump` | Print the latest saved debug lines |

The probe commands are only for working out why something was filed under the wrong activity.

## Privacy

Everything stays on your computer, in the `CofferDB` saved variable. Nothing is sent anywhere.

## Errors

If something goes wrong, the error goes to the game's normal error handler. With the optional [Snag](https://github.com/Chris221/Snag) addon installed, it's collected there so it can be reported.

## Development

Tests run on Lua 5.4: `lua tests/run.lua`. The addon lives in `Coffer/`; `npm run build` zips it into `build/`.

License: GNU GPL v3.
