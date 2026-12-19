# Sales where sold, exact purchase cost, and a clock setting

Chris asked for these on 2026-12-19, after testing PR #15 in game, and said "Build PR 5" to the design below.

## Why

- **Where a sale counts.** Jennifer sold boots she had crafted three days earlier. Cash net showed the 16s 69c, but Earned showed nothing: the sale counted in the session where she made the boots. Chris: "Can they count in this session not the one they were crafted in - I sold them now, profit tracking should carry though".
- **Purchase cost.** She bought 5 Refreshing Spring Water for 23c and sold them back for 5c. Coffer showed a 15c loss; the real loss is 18c. A unit cost is the stack price divided by the stack, rounded down (23 / 5 = 4), so 3c went missing.
- **Clock.** Chris prefers a 12-hour clock, and wants the choice of local or realm time.

## What changes

1. **A sale counts in the session it is sold in.** It keeps its activity (Crafted, Flipping, Herbing...) and its profit after a known cost, on that session's Earned list and cards.
   - Sales recorded before this change, still in the log (30 days), move once at load to the session and date they were sold in, with their cost and price, and are marked like new sales. Chris asked for this after testing ("Move them"), so sales like Jennifer's boots count where they were sold. Older sales, and any whose credit isn't where Coffer put it (its pickup session deleted), stay where they were credited.
   - Unsold stock still shows where it was picked up, and the Log's tip still says where the item was picked up.
   - *Cost, which Chris accepted:* a farming session whose loot sells later shows less gold per hour. Today, Week and All time come out about the same.
2. **A bought item costs exactly what was paid.**
   - The unit cost is kept as a fraction: 23c for 5 is 4.6c each.
   - A sale's total cost, and a craft's material cost, are rounded to the copper once, so the water shows 23c of cost and an 18c loss.
   - This applies to vendor buys, AH buys (quoted, charged before or after the items land, or from the invoice), the "charge just before the item landed" fallback, and a crafted item's material cost per item.
   - Each sale rounds its own cost, so a stack sold in several goes can be off by under a copper per sale.
3. **A clock setting** on Coffer's settings page:
   - **Use a 12-hour clock.** Until you set it, it follows the game's own clock setting (24-hour mode); without one, 24-hour, as now.
   - **Show realm time.** Off by default, so local time as now.
   - Both apply everywhere Coffer shows a time of day: session starts (History, the window title, Records' tips), the Log, AH Sales' dated sales, and Wealth's hour bars.
   - Dates still split at your local midnight. Only the text follows the clock, so a sale at 11:30 PM local can read "12:30 AM" on the realm clock and still count for the local date.

## How

- **Sale records gain a flag, `h`.** `Sessions.Target` (and the Log's read-only twin) credits the current session when it is set. Old events lack it, so the Log's "file it elsewhere" still finds their cells in the pickup session. The pickup session (`s`) stays on the record for the Log's tip and for moving a batch.
- **Deleting a character** keeps the credit for sales your other characters made. Sales too old to have been moved, credited where the item was picked up, still go with the deleted character. The dialog says so.
- **The clock is `ns.Date(fmt, t)`, a drop-in for `date`.**
  - It turns `%H:%M` into `9:05 AM` on a 12-hour clock, and adds the realm offset when realm time is on.
  - The offset comes from `C_DateAndTime.GetCurrentCalendarTime` where the client has it, else `GetGameTime`. It is rounded to 15 minutes and refreshed at most once a minute.
  - The settings live in `CofferDB.settings.clock12` and `CofferDB.settings.realmTime`.
  - Session starts are formatted when shown, so the setting reaches old sessions too.

## Approaches considered

- **Count where sold (chosen) vs. show "sold here" lines in the selling session while the money counts where it was picked up.** Chris picked counting where sold.
- **Fractional unit cost (chosen) vs. fixing the cost after the charge arrives.** The item can land before or after its charge, so a later fix would have to find and edit tally entries. A fraction is exact whenever the charge equals the listed price, which is the case Chris hit.
- **Clock: Coffer's own settings (chosen) vs. always following the game's clock.** The game's default clock shows realm time, which would silently change every time Coffer shows. 12/24-hour follows the game only until set.
