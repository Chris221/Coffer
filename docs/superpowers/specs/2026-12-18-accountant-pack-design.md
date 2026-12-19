# Coffer accountant pack: design

Date: 2026-12-18. Status: approved by Chris on 2026-12-18.

## Intent

Coffer shows where gold came from, by activity. The accountant pack lets a player check what Coffer
recorded, fix what it got wrong, see how the auction house is doing, and watch their wealth grow:

- a **Log** of every gold change, where an entry Coffer filed under the wrong activity can be moved;
- an **AH Sales** tab: what sold, for how much, and when;
- a **Wealth** graph over time that counts warband bank gold;
- **Records** and streaks.

It is the next item on the pre-release roadmap (then the leaderboard, translations and store
screenshots). Nothing is released until the whole roadmap is built, so there is no version bump and
no release prep; user-visible changes go under `### Unreleased` in `CHANGELOG.md`.

Idea sources, ideas only and never code (both are GPL and someone else's work): GoldCoffer and the
Coffers addon. Coffers has a log with a hand-fix marker, an AH Sales tab of per-item rows, a graph
and a records tab with streaks; this design borrows those ideas, not their look or code.

## What Chris decided (2026-12-18)

- **Log reach: about a month.** The log keeps 30 days of gold changes, with runs of looted coin
  folded into one line.
- **Fixing an entry moves that entry and the rest of its batch** (option 2 of 3): the same item from
  the same pickup, whether still held or already sold in other logged entries. No per-item rule for
  future guesses. For items with no known pickup, the batch is every untraced unit of that item on
  the same character, and that character's logged sales of them (option 1 of 3).
- **Tabs along the bottom edge**, like the character and auction house windows ("A I guess": mild,
  so anything awkward about it in game is worth raising).
- **AH Sales: one line per item, click to see its sales** (option 2 of 3). No sell-through or
  expired counts.
- **Wealth: the warband bank sits on top in every view.** On This character a point is that
  character's gold plus the warband bank; on All characters, everyone's gold plus the warband bank.
- **Weeks: reset weeks for records only.** Best week and the weekly streak run reset to reset; the
  window's Week button keeps meaning today plus the six previous dates.
- **Streaks count profitable days; days off don't count either way.** Plus a weekly streak of
  profitable reset weeks.
- **How it's built: worked out from what Coffer already keeps** (approach 1 below).

## Goals

- Four new tabs on all five clients (Retail, Mists Classic, Classic Era, TBC Anniversary, Forever),
  each following the window's character picker, and all but Records following the range buttons.
- Fixing an entry corrects every total that shows it: Earned, History, AH Sales, Wealth, Records.
- History from the player's first day wherever Coffer's daily totals allow it (AH totals, wealth,
  records), not only from the day this lands.

## Non-goals

- CSV or any other export (Chris's standing rule).
- A rule that changes how Coffer guesses an item's activity in future (option 3, not picked).
- Sell-through rates, expired or cancelled auction counts, deposits lost (AH option 3, not picked).
- Changing the Week button to reset weeks.
- Changing what the Earned, Spent and History tabs show.
- The leaderboard, translations and screenshots (later roadmap items). The tab bar leaves room for
  a leaderboard tab, nothing more.

## Anti-goals (a failure even if it works)

- A Lua error on any client. Every game API is looked up before use (feature detection), as
  everywhere else in Coffer.
- A fix that changes totals by anything other than the amount moved, or that can't be undone
  exactly by picking the original activity again.
- Totals that disagree between tabs: the AH Sales totals, the wealth line and the records must come
  from the same daily totals the Earned and Spent tabs use.
- A deleted character's data surviving in any new store (sales list, saved records).
- Losing any recorded total. Only the log's individual entries age out; daily totals never do.
- A noticeably slow window. Tabs that compute on open must stay quick with a year of data.
- Copying GoldCoffer's or Coffers' code.

## Constraints

- Lua 5.1: no `//`, `goto` or `table.unpack`. Tests pass on Lua 5.4 (`lua tests/run.lua`) and on
  Lua 5.1 in WSL.
- Everything stays in `CofferDB`. No new saved variable. New fields and tables only, so no schema
  version bump; `ns.InitDB` creates what is missing.
- The window is built on first open, never at load.
- No `pcall` around Coffer's own code: errors reach the game's error handler, and through it Snag.
- All five clients load the main checkout through junctions. Work happens in the
  `Coffer-accountant` worktree; the main checkout is never switched, edited or committed.
- Commit and push without asking; never merge or tag. Single-line commit messages, no AI
  attribution.

## What Coffer keeps today (what this builds on)

- **Sessions** (`db.sessions`): per login, `cash[dir][cat][ch][item] = {copper, n}` and
  `activity[key][ch][item] = {copper, n, k?, p?}`, split by local date (`extraDays`). A sale's
  activity credit goes to the bucket of the session and date the item was **picked up**
  (`activityTarget` in `Sessions.lua`); its cash goes to the session and date it **sold**.
- **Daily totals** (`db.days`): sessions older than 90 days fold into one bucket per date and
  character (`"day:char"`), with the same shape. `db.sessionDay[id]` points at them. These are kept
  forever.
- **The event log** (`db.events`): a copy of every record with `sid`, capped at 2,000 entries. On
  Chris's Forever data that is Dec 15 to 18 (about 500 entries a day, 1,299 of 2,000 looted coin),
  247 KB of a 349 KB saved file, about 123 bytes an entry. `Report.lua` sends the last 20 to Snag.
- **Item tallies**: each held item's origin (`o`, `est`, `s` pickup session, `day`, `c` picker) in
  `char.tally.bags[item]`, `char.tally.listed[item].entries` (on the AH), `db.transit[char][item]`
  (mail between own characters) and `db.warband[item]` (warband bank). AH purchase lots
  (`char.lots`) carry a cost.
- **Each character's gold**: `char.lastMoney`, updated on every money change. Every change of the
  wallet is recorded, including the difference found at login (`cat = "other"`), so a character's
  daily cash sums exactly to its change in gold.
- **Warband and guild bank gold moves**: `cat = "transfer"`, `ch = "warband"` or `"guild"`. Coffer
  never reads the warband bank's balance.

## Approaches

1. **Work everything out from what Coffer already keeps (picked).** Records, the wealth line and AH
   totals are computed when their tab is shown, from the sessions and daily totals. Three things
   are new in saved data: the log kept by age with coin folded, a permanent list of AH sales, and
   the warband bank's balance read once a day.
   - Good: a fix corrects the daily totals, so every tab follows it with no extra work. History
     reaches back to the first session. Nothing can drift out of step.
   - Cost: tabs compute when shown. That is small work (Chris's Forever data: 53 sessions), but
     the builder must keep it out of the per-second refresh path.
2. **Keep running tallies.** Save a wealth snapshot each day, a records table updated on every gold
   change, and per-item AH stats.
   - Good: tabs open slightly faster.
   - Cost: history starts the day it lands; every fix must patch three more stores; the stores can
     drift from the daily totals.
3. **A separate saved variable** for the log or the sales: ruled out, everything stays in CofferDB.

Chris accepted approach 1 (he left the how to Claude; Claude proposed 1).

## Delivery: four PRs, in this order

Each PR is planned, built (subagent-driven), reviewed and opened in turn. Later PRs stack on the
earlier branches, because Claude can't merge: each PR's base is the previous PR's branch, so its
diff shows only its own work, and GitHub retargets it to `main` when the one before merges. Chris
merges them in order.

1. **Log** (`feat/accountant-log`): the bottom tab bar, the 30-day log with folded coin, the Log tab,
   fixing entries. First, because log entries older than the event cap are lost every day it waits.
2. **AH Sales** (`feat/accountant-sales`): the permanent sales list (seeded from the log) and the tab.
3. **Wealth** (`feat/accountant-wealth`): the warband balance reading and the graph.
4. **Records** (`feat/accountant-records`): records, streaks and reset weeks. Last, because it reads
   everything the others add.

Each PR has its own plan in `docs/superpowers/plans/`, its own CHANGELOG lines and README section,
and its own in-game checklist for the five clients. This document covers all four.

## Design

### Part 0: the window's tab bar (PR 1)

Tabs move from the row inside the window to the window's bottom edge, hanging below it like the
character and auction house windows:

```
[Session][Today][Week][All time]            [This character v]
 EARNED       SPENT       CASH NET       PER HOUR
 sub line
 ...list...
                                      [Report a problem] ◢
 Earned | Spent | History | Log | AH Sales | Wealth | Records
```

- PR 1 has four tabs: Earned, Spent, History, Log. Each later PR adds its own. There must be room
  for an eighth (the leaderboard) at the window's smallest width.
- **Templates, feature-detected:** `PanelTabButtonTemplate` where it exists (Retail), else
  `CharacterFrameTabButtonTemplate`, else `UIPanelButtonTemplate`. Use `PanelTemplates_SetNumTabs`,
  `PanelTemplates_SetTab` and `PanelTemplates_TabResize` where they exist; otherwise Coffer
  highlights the current tab itself (`LockHighlight`, as the range buttons do).
- **Smallest width:** stays 520 if eight short tabs fit; otherwise the builder raises it just enough
  and says so in the PR.
- **Staying on screen:** the clamp rectangle includes the tabs (`SetClampRectInsets`), so the
  window can't be dragged so low that they hang off the screen.
- **Inside the window,** the old tab row goes and the list moves up into its space.
- **Going back from a past session:** today the History tab turns into "< History" while a session
  is open. Instead, a "< Back" button takes the range buttons' place at the top (they are hidden
  while a session is open, as now), next to the run name box. The bottom tabs stay as they are.
- The current tab is saved in `CofferDB.ui.tab` as now; an unknown saved tab falls back to Earned.

### Part 1: the log (PR 1)

#### Keeping 30 days

- `db.events` stays the log. At each initial login (where `Sessions.Compact` runs), entries more
  than 30 days old (by time `t`) are dropped.
- The count cap rises from 2,000 to 20,000, as a safety net only, still enforced on every record.
- Expected size on Chris's Forever play (about 195 entries a day once coin is folded): about 5,900
  entries, roughly 0.7 MB of log, a saved file near 0.8 MB.

#### Folding looted coin

- A new looted-coin record (`cat = "loot"`, `ch = "coin"`) folds into the newest coin entry in the
  log when all of these hold:
  - same session (`sid`);
  - same activity (`o`, and the same guess mark `est`);
  - no more than 5 minutes after that entry's last coin;
  - the same hour of the same local date as that entry's first coin. A run always ends at the top
    of the hour, so a folded entry never spans two dates (the session's totals split by date, and
    a fix moves the whole entry from one date's bucket) and hourly wealth points stay right.
    *(Claude's call, from the builder check.)*
- Other entries in between don't stop a run. The search goes back only to the newest coin entry.
- A folded entry keeps its first time `t`, and gains the count of coins folded and the time of the
  last one (field names are the builder's).
- Totals are unaffected: the session's cash and activity roll-up still happens per coin, exactly
  as now. Only the log copy folds.
- On Chris's data this turns 1,299 coin entries into 37.
- `/coffer bug` reports show a folded entry as one line, with its count.

#### The Log tab

- Every logged gold change in the window's range and for the picked character(s), newest first.
  - Range by the local date of `t`. On this tab All time means the 30 days kept.
  - Character from the entry's session (`sid` → `db.sessions[sid].char`, or the `sessionDay` key
    once folded).
- **A line:** time, amount, what it was, and the character on All characters.
  - Time "19:40" on Session and Today, "Dec 18 19:40" otherwise.
  - Amount green for money in, red for money out; transfers grey.
  - What it was, from the entry's category, activity, item and label. For example:
    - "Looted coin ×37 · Mob drops";
    - "AH sale · Swiftthistle ×20 · Herbing (est.)";
    - "Vendor sale · Linen Cloth ×5 · Mob drops";
    - "Repairs"; "Flight · Ironforge"; "Training · Mining"; "Postage · Swiss";
    - "Transfer · Warband bank"; "Other".
  - Items show their icon and name, like the Earned tab's item lines.
- **Long lists:** the newest 200 lines, then a "Show 200 more" line.
- **Hover** a line for its details:
  - the full date and time;
  - for a folded coin entry, the count and the first and last time;
  - for a sale, where the items were picked up (session name or date, character), whether the
    activity was a guess, and the cost and profit when known;
  - for a fixed entry, what Coffer had filed it under.
- **Click** a line that can be fixed to open the fix chooser.

#### Fixing an entry

**What can be fixed, and where it can go:**

The activities a fix can pick are: Herbing, Mining, Skinning, Fishing, Mob drops, Chests &
containers, Quests, Crafted, Trades, Mail, Already owned.

| Entry | Can move to |
|---|---|
| A sale (vendor or AH) under an activity Coffer had no cost for, including any guess `(est.)` and Crafted with no known cost | another activity |
| Looted coin, quest rewards | another activity, or Other income |
| Other income (mail from players, trades, refunds, other) | an activity, or Transfer |
| Spending, any category | any other spending category, or Transfer |
| A transfer in by mail or trade | an activity, or Other income |
| A transfer out by mail or trade | any spending category |

- **Not fixable:**
  - Sales whose activity came from a cost Coffer saw: Flipping (bought), Crafted with a known
    material cost, and Gear resold. Coffer saw the purchase or the craft, so they aren't guesses,
    and their credit is a profit that only means something under that activity.
  - Warband and guild bank gold moves. Coffer saw the bank call, so they aren't guesses, and the
    wealth graph rebuilds the warband bank from exactly these. *(Claude's call, from the builder
    check.)*
- **Sales stay sales** *(Claude's call, from the builder check)*. A sale can only move to another
  activity, never to Other income or Transfer. The units still held from its batch take that
  activity, and a later sale of them is an ordinary sale under it. Transfer and Other income are
  not activities an item can carry. This also keeps the AH Sales list and the daily totals' AH cash
  in step.
- **The chooser:** a small Coffer-drawn list anchored at the clicked line, with the current choice
  marked. It closes on a pick, Escape, or a click elsewhere. It works on every client and lets the
  player pick any target directly; stepping through choices one click at a time, like the
  character picker's last fallback, is not acceptable here. The builder may use
  `MenuUtil.CreateContextMenu` where it exists, as long as the fallback meets this.

**The batch.** A sale's batch is:
- every logged sale entry and every still-held item entry with the same item, pickup session
  (`s`), pickup date (`day`) and picker (`c`), under the same activity and guess mark;
- held entries wherever they are: every character's bags and bank, AH listings, `db.transit`, and
  `db.warband`.

**Items Coffer never saw picked up** (Chris's decision, option 1 of 3): units with no pickup
session, such as "Already owned" and anything that turned up without Coffer seeing it arrive. Their
entries carry no `s`, `day` or `c`, only the activity and the guess mark. For those, the batch is
everything of that item Coffer couldn't trace **on the same character**, under the same activity and
guess mark:
- the untraced units in that character's bags, bank and AH listings;
- that character's logged sales of untraced units of it. Each of those sales was credited to its
  own selling session's bucket, so each moves there.

Untraced units on other characters, in mail between characters and in the warband bank stay as they
are, because their history is likely different.

Coin, quest rewards, other income, spending and transfers have no batch: only the entry moves.

**What a fix changes:**
- **Activity credit** (income): the copper the entry credited (`profit` or `d`), its units, and
  its cost and price detail (`k`, `p`) move from the old activity cell to the new one, in the bucket
  that holds that credit:
  - for a sale, the pickup session's bucket, found the way `activityTarget` finds it (expose it
    for reuse); that may be a folded daily total;
  - for other income, the bucket of the entry's own session and date.
  - A hand fix is not a guess: the new cell has no `*`. Empty cells left behind are removed.
  - A unit price missing from `p` (it holds at most 12) is simply skipped.
- **Cash** changes only when Transfer is involved:
  - To Transfer: the entry's cash cell moves under `transfer`, with channel `"-"`, and its
    activity credit is removed.
  - From Transfer to income: the cash moves under `other` and the activity credit is added.
  - Spending moved between categories moves its `cash.out` cell (keeping channel and item).
- **Held items** in the batch take the new activity, lose the guess mark, and carry what Coffer had
  filed them under. Their later sales are recorded under the new activity, with the fix marker.
- **The log entries** in the batch take the new activity and carry what Coffer had filed them under
  (activity and guess mark, or category), so the marker and tooltip can say so.

**Undo:** picking the original activity again moves everything back, including the guess mark, and
removes the marker. After a fix and its undo, the saved data is as it was (empty tables aside).

**Invariant** (tested): a fix moves exactly the entry's (and batch's) amount between rows. Earned
changes only by what enters or leaves Transfer or Other income; cash net (money in minus money out,
transfers included) never changes.

**Limits:**
- Entries older than 30 days can't be fixed: they have left the log.
- A held item's batch only includes what Coffer still tracks.

### Part 2: AH Sales (PR 2)

#### The sales list

- `db.sales`: one entry per AH sale, kept forever. An AH sale is one AH sale mail, even when Coffer
  splits it across several pickups.
- Fields: time, item ID (or the item name from the mail when Coffer couldn't match an item),
  units, net copper (after the AH cut), seller (character key), and total cost and an estimated
  flag when known.
- About 1 MB a year at Chris's pace (about 30 sales a day).
- **Recording:** the AH sale path (`Money.lua` `ahSale`) keeps `inv.name` on unmatched sales from
  now on. The sale's records are summed into one list entry when Coffer records them.
- **Seeding:** the first time Coffer loads with this, the AH sale entries already in the log are
  copied in, once. The log keeps no mail id, so entries with the same time and item count as one
  sale; two mails of the same item taken in the same second merge into one. That affects only the
  seeded month, and is accepted. *(Claude's call, from the builder check.)*
- **Deleting a character** removes its sales.

#### The AH Sales tab

```
Swiftthistle      sold 140   avg 1g 08s (95s-1g 20s)            151g 20s
  Dec 18 19:40  ×20  1g 10s each                                22g 00s
  Dec 17 22:05  ×40  1g 02s each                                40g 80s
  + 80 earlier units sold, no dates
Bolt of Silk      sold 25    avg 4g 05s · profit +1g 10s each    101g 25s
```

- **Which sales:** sold in the window's range (by the local date of the sale), by the picked
  character(s).
- **One line per item,** sorted by net total, highest first.
  - Icon and name, like the Earned tab's item lines.
  - Units sold, the average price each, and the net total.
  - **Totals and averages** come from the daily totals' AH cash (`cash.in.ah.ah[item]`), so they
    reach back to the first day.
  - **The low-high range** comes from the dated sales in range, and shows only when there are any.
  - **Profit each** shows when the dated sales in range carry a cost. It is marked `~` when any of
    those costs was estimated.
  - Sales Coffer couldn't match to an item gather on one "Unknown item" line; its dated sales show
    the name from the mail.
- **Click an item** to see its dated sales in range, newest first: date and time, units, price
  each, net. If the daily totals count more units than the dated sales cover, a last line says
  "+ N earlier units sold, no dates". The count never goes below zero.
- **Empty:** "No auction sales yet."

### Part 3: Wealth (PR 3)

#### Characters' gold per day

- Worked out backward from each character's last known gold (`char.lastMoney`).
- Its gold at the end of date D is `lastMoney` minus the cash of every later date: all records,
  money in and out, transfers included, from its sessions and daily totals.
- It starts at the character's first session. A character with no `lastMoney` is left out.
- Older daily totals that pool several characters count toward All characters only.
- **Hourly points** (Session and Today) come from the log's entries the same way.

#### The warband bank

- **Reading:** read the balance where the client can, with
  `C_Bank.FetchDepositedMoney(Enum.BankType.Account)`, all feature-detected. Other addons call it on
  Retail and Forever; Mists is unknown; Era and TBC have no warband bank.
  - Read it at login, on `ACCOUNT_MONEY`, and when a bank opens.
  - A nil or failed read is ignored.
- **Saved:** `db.warbandGold[day] = copper`, the last reading of each date (one number a day).
- **A day with a reading** uses it.
- **Other days** are worked out from the nearest reading and the warband deposits and withdrawals
  Coffer recorded (`transfer` cells with channel `"warband"`):
  - Before a reading R: `W(D) = W(R) + (sum of those cells' d after D, up to R)`.
  - After the last reading: `W(D) = W(R) − (sum after R, up to D)`.
- **No reading ever** (Era, TBC, or no warband bank yet): no warband layer.

#### The Wealth tab

```
 9,820g ┤          ▓▓   ▓▓▓▓      ▓ warband bank
        │ ▓▓  ▓▓▓▓ ▓▓   ▓▓▓▓      █ characters
 9,500g ┤ ██  ████ ██   ████
        └ Dec 12 ─────── Dec 18
 Now 9,820g · warband 2,000g · +320g this period
```

- **Stacked bars,** one per point: the characters' gold, with the warband bank on top in its own
  colour.
  - This character: its gold plus the warband bank.
  - All characters: everyone's gold plus the warband bank.
  - Another character: its gold plus the warband bank.
- **Bars, not a line** (Claude's call, changing what Claude first described to Chris). Stacked
  layers read best as bars, and textures draw on every client, so there's no `CreateLine`
  dependency.
- **Scale:** the axis runs from a little below the period's lowest total to its highest, so small
  changes show. The characters' part is cut at the bottom; that is expected.
- **Points:**

  | Range | Points |
  |---|---|
  | Session | one per hour of the session |
  | Today | one per hour, to now |
  | Week | one per date (7) |
  | All time | one per date; one per 7 days (ending today) when there are more than 60 dates |

- **Days with no login** keep the previous day's gold.
- **Labels:** the high and low values on the left, the first and last dates under the bars.
- **Hover a bar:** date (or hour), total, warband bank, and on All characters each character's
  gold.
- **The sub line:** current total, the warband bank, and the change over the period.
- **Empty:** "No gold history yet."
- **Limits** (in the README):
  - Gold mailed to one of your characters is missing until that character takes it.
  - Gold put in the guild bank counts as a drop.
  - Gold from before Coffer was installed isn't known.

### Part 4: Records and streaks (PR 4)

#### Reset weeks

- **The reset weekday** comes from `C_DateAndTime.GetSecondsUntilWeeklyReset`, where the client has
  it: the weekday of the next reset's local date.
- **Otherwise, by region** (`GetCurrentRegion`): Americas and Oceania Tuesday, Europe Wednesday,
  Korea, Taiwan and China Thursday, unknown Tuesday. The builder checks these.
- **A reset week** runs over whole local dates, from reset day to the day before the next, because
  Coffer's totals are by date. The hours before the reset on reset day count in the new week.

#### The Records tab

```
All time · This character
RECORDS
Best session     412g 30s    Dec 16 · Jennifer · "Silk run"
Best day         520g 10s    Dec 16
Best week        1,840g      Dec 16-22 (reset week)
Best gold/hour   236g/h      Dec 17 · 45 min
Most gold        9,820g      Dec 18
Biggest AH sale  88g         Bolt of Silk ×20 · Dec 17
STREAKS
Profitable days  current 4 · longest 9 (Dec 2-10)
Profitable weeks current 2 · longest 3 (Nov 18-Dec 8)
```

- **Scope:** records follow the character picker and ignore the range buttons. The first line says
  so. The cards and range buttons stay as they are, still showing the chosen range.
- **"Earned"** in records is the activities' total without Other income and Gear resold, the figure
  gold per hour uses. It is credited by pickup date, as the Today view does.
- **Best session:** the highest earned session.
  - It includes a saved best for sessions already folded into daily totals.
  - When a session folds (`Sessions.Compact`), if it beats its character's saved best session or
    best gold/hour, it is saved in `db.records[char]`. Only that, and only then.
  - A saved best doesn't grow when its items sell later. Its live credit lives in the daily totals.
- **Best day:** the highest earned on one date. On All characters, all characters' earnings that
  date are added together.
- **Best week:** the highest earned in one reset week.
- **Best gold/hour:** the session with the highest gold per hour among those with at least 30
  minutes of active time.
- **Most gold:** the highest end-of-date total from the wealth rebuild, warband bank included.
  Today counts with its current gold.
- **Biggest AH sale:** the largest single sale in the sales list.
- **Clicking the best session** opens it, as History does. Other lines show their detail on hover.
- **Empty:** a record with no data shows "-".

#### Streaks

- **Days you played** for the picked character(s) are dates with a session or daily total.
- **A profitable day** is a played day whose cash net is above zero: money in minus spending,
  transfers left out.
- **Counting:**
  - A streak counts profitable played days in a row.
  - Days not played are skipped: they neither count nor break it.
  - A played day that isn't profitable breaks it.
- **Current streak:**
  - The run ending at the last played date.
  - Today counts once it is profitable.
  - While today isn't profitable yet, the current streak shows the run through the last played day
    before it, still alive.
- **Longest streak:** the longest run, with its first and last date.
- **The weekly streak:** the same rules over reset weeks: a week with play is profitable when its
  cash net is above zero, and weeks without play are skipped.

### Deleting a character

`Chars.Delete` also removes that character's entries from `db.sales` and its `db.records` entry.
The log already loses its events (by `sid`). `db.warbandGold` belongs to the account and stays.
The settings design's rules otherwise stand: nothing stored under another character changes.

## Testing

All new tests pass on Lua 5.4 and Lua 5.1. The pure parts (pruning, folding, fixing, the sales list,
the wealth rebuild, records, streaks, reset weeks) live in data modules and are tested directly. The
tabs get smoke tests in `test_frame.lua`'s style, with `tests/frame_stub.lua`.

**PR 1:**
- The log keeps 30 days: older entries drop at initial login, not on a reload; the 20,000 cap holds.
- Coin folding:
  - same session and activity within 5 minutes folds;
  - a different activity or session, or a 6-minute gap, starts a new entry;
  - an entry in between doesn't stop a run;
  - session totals equal the unfolded sum.
- Fixing:
  - a guessed sale moves its credit, and the batch's other logged sale and held items follow
    (bags, listed, transit, warband);
  - a later sale of a fixed held item lands under the new activity with the marker;
  - an untraced sale (no pickup) moves that character's untraced units and logged sales of the item,
    each sale in its own bucket, and leaves other characters', transit and warband units alone;
  - a sale credited to a folded daily total is fixed there;
  - other income to an activity and to Transfer and back; coin to Other income; spending between categories and to
    Transfer;
  - not-fixable entries refuse (cost-backed sales, warband and guild bank moves), and a sale is
    never offered Other income or Transfer;
  - fix then undo restores the saved data exactly;
  - the invariant: cash net unchanged, earned changes only as described.
- Tab bar on each client branch: `PanelTabButtonTemplate`; only `CharacterFrameTabButtonTemplate`;
  neither. The saved tab, an unknown saved tab, and "< Back" from a session.
- Log tab: lines and their wording for each kind of entry, range and character filters,
  "Show 200 more", the chooser offers the right targets and applies a pick.
- `/coffer bug` context with a folded entry.

**PR 2:**
- Sales list: one entry per sale mail across split pickups; an unmatched sale keeps its name; the
  log seeding happens once and groups the same way.
- Tab: per-item totals from daily totals including folded days; low-high and profit from dated
  sales; "+ N earlier sales"; Unknown item; range and character filters.
- Deleting a character drops its sales.

**PR 3:**
- The rebuild: a character's end-of-day gold over several dates including folded days and transfers
  between characters; All characters sums; pooled legacy days count only on All characters.
- The warband layer from readings and transfer cells, before and after readings; no layer without a
  reading; the reading code with and without `C_Bank`.
- Points per range, including weekly points past 60 dates and carried days with no login; the
  scale; the tab draws and its hover text.

**PR 4:**
- Reset weekday from the countdown, from each region, and the unknown fallback; week grouping.
- Each record, including a best session saved at folding and gold/hour's 30-minute floor.
- Streaks: skipped days, a losing day breaking it, today not yet profitable, the weekly streak.
- Deleting a character drops its saved records.

**In the game** (Chris, on each of the five clients, from each PR's checklist): tabs look right on
both window templates; the log reads well and a fix shows on Earned; AH Sales matches the auction
mails; the warband layer on Retail and Forever, and no layer on Era and TBC; records and streaks
look plausible.

## Docs

- README: a section per tab (Log and fixing entries, AH Sales, Wealth with its limits, Records and
  streaks with reset weeks), each added by its PR; "The window" section describes the bottom tabs.
- CHANGELOG under Unreleased, a line or two per PR, in the existing style.

## Calls Claude made, for Chris to check

- Coin folds within 5 minutes, same session and activity, and never across the top of an hour (37
  lines instead of 31 on Chris's data); the log shows 200 lines at a time; a 20,000-entry safety cap.
- What can be fixed and where it can go (the table above). Flipping, Crafted with a known cost,
  Gear resold, and warband and guild bank gold moves can't be fixed.
- A sale can only move to another activity, never to Other income or Transfer.
- A fixed batch also moves its other logged sales, not only the held units.
- Other income fixed to Transfer leaves Earned; a transfer fixed to income is filed as "other"
  cash.
- Seeding the sales list from the log may merge two mails of one item taken in the same second.
- "< Back" at the top replaces "< History".
- AH Sales shows net after the AH cut, sorted by total; "Biggest AH sale" in records.
- The wealth graph uses stacked bars instead of a line; weekly points past 60 days; hourly points
  for Session and Today.
- Records use earned (not net) for "best"; best gold/hour needs 30 minutes; records ignore the range.
- The current streak survives a today that isn't profitable yet.

## Left to the builder

- File layout: new data modules and new tab files (for example `Log.lua`, `Sales.lua`, `Wealth.lua`,
  `Records.lua` and their UI parts), added to the TOC in load order. `UI.lua` hosts the frame and tab
  bar and should not grow much.
- Saved field names for folded coin, the fix marker and the sales list, kept short (the log is the
  largest part of the saved file).
- Exact pixel positions, colours, fonts, the fix marker's look, and wording that keeps the meanings
  above.
- How each tab avoids recomputing on every refresh tick.
