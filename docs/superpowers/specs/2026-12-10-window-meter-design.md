# Coffer window: meter style with summary cards

## Why
The window reads like raw data: three plain text lists. The point of Coffer is "what pays best, so I
do more of it", and that should be visible at a glance, before reading numbers.

## Approaches
- **A. Meter (Details-style):** one coloured bar per activity, sized by its share, icon + name +
  money + percent. Answers "what pays best" instantly.
- **B. Dashboard cards:** large headline tiles (earned, spent, net, per hour) above plain lists.
  Tidy, but the lists still have to be read.
- **Chosen: A with B's cards on top** (user's pick, 2026-12-10).

## Design
- **Header:** title "Coffer", range buttons (Session / Today / Week / All time) and the character
  picker stay where they are.
- **Cards row:** four tiles: Earned (gold), Spent (red), Net (green when positive, red when
  negative), Per hour (gold). Under the cards, one dim line: active time, cash in, and transfers
  when there are any.
- **Tabs:** Earned | Spent | History, below the cards. One list is shown at a time, full width.
- **Earned tab:** one bar per activity, longest = the top activity, others scaled to it. Each bar:
  activity icon, name (with "(est.)" / "(some est.)" as now), money on the right, percent of
  earned. Activity colour per origin. Click still expands items under it (item icon, name, count,
  money, no bar). The channel split ("AH 8g, vendor 2g") and unsold count move into the tooltip.
- **Spent tab:** same bars for spending categories, in one muted red.
- **History tab:** past sessions as alternating-shade rows: date, character (when showing all),
  duration, net, per hour.
- **Empty states:** a single dim line in the list ("Nothing earned yet" etc.), cards show 0.
- **Size:** about 560 x 440 (one column instead of two).

## Left to the builder
- Exact icon texture per activity (stock Blizzard icons, e.g. herb, ore, fish, quest, coin) and the
  colour per activity.
- Bar texture (a stock status-bar texture) and card backdrop.

## Tested (pure, no frames)
- Percent and bar fraction per line (sum ~100, top line fraction 1, zero total safe).
- Every origin and spent category has a label, icon and colour.
- Card values (earned, spent, net, per hour) from a view, including no per hour.

## Not changing
Tracking, saved data, the range/character controls, the close behaviour.
