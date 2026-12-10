# Coffer: where did my gold come from? (design)

Date: 2026-12-10 · Status: draft for Chris's approval · Working name "Coffer" (Claude's call, easy to rename)

## Intent

Chris plays WoW Forever across several characters. In one session he made about 20g gathering herbs, picking up random drops (some sold on the AH, some vendored) and turning in gray quests, and he couldn't tell which of those actually made the money. He wants to look back at a session, a day, a week or all time and think "I made a lot doing *that*, I should do that more."

So the addon answers **"which activity earned this gold?"**: herbing, mining, skinning, fishing, mob drops, quests and so on. It does not stop at "how did the gold arrive" (AH, vendor). The arrival channel is shown one level down.

## Goals

- Record every change to the character's gold, with a reason. Income: looted coin, vendor sales, AH sales, quest rewards, trades, mail. Spending: vendor buys, repairs, training, flights, AH deposits and buyouts, mail postage/COD, everything else.
- Attribute sold items to the **activity they came from** (Chris's pick: approach B, "by origin"), with the sale channel underneath.
- Views: This session / Today / This week / All time, for this character or all characters on the account.
- Gold per hour for each session.
- Totals always match the real wallet. Anything that can't be explained shows as "Other", never as a silent gap.

## Non-goals (v1)

- Market prices, AH scanning, deal finding. GoldCap, Auctionator and GoldScout already do this.
- Valuing unsold inventory ("you're holding 5g of herbs").
- Gold per hour for each activity. Time spent per activity isn't tracked in v1; only the session has a duration.
- Other WoW flavors. Interface 16001 (Forever) only to start, but nothing Forever-specific in the design should stop a later retail/classic TOC.
- Syncing between accounts or computers.

## Anti-goals

- **Inflated earnings from moving gold between alts.** Mail or trade between your own characters is a transfer, never income.
- **Counting AH sales twice** ("Sale Pending" invoice, then the paid mail).
- Totals that silently disagree with the wallet.
- A noticeable logout pause, or SavedVariables that grow forever.
- Required dependencies. It must work on its own.

## Constraints and facts found

- **Forever (flavor wowf, Interface 16001)** has Midnight-style addon restrictions: no combat log for addons, and many values are secret in combat ([CoachProbe findings]). Gold changes (`PLAYER_MONEY`, `GetMoney()`) aren't combat data and are expected to be readable. Target GUIDs were secret inside dungeons, so loot-source GUIDs may be too.
- **GoldCap on Forever** (`GoldCap/Core/ForeverLoot.lua`) already reads `GetLootSourceInfo(slot)` (Creature / GameObject GUIDs: herb, vein, chest) and pairs the player's own `UNIT_SPELLCAST_SUCCEEDED` with the loot window within 0.5s, and registers both `LOOT_READY` and `LOOT_OPENED`. That is strong evidence both paths work on Forever, but it's worth confirming in our own probe (Plan step 1).
- **Forever uses the modern auction house** (`C_AuctionHouse.PostItem` / `PostCommodity`, per GoldCap's Sell/Post.lua). AH sale invoices arrive by mail. `GetInboxInvoiceInfo` gives an item **name**, not an ID.
- **GoldCap's ledger lessons** (`GoldCap/Core/Ledger.lua`): don't key an invoice on its delay/ETA fields; a "Sale Pending" invoice matures into a paid one on the same mail.
- **Existing addons as dependencies: none required.**
  - GoldCap keeps its ledger inside the addon's private namespace for its companion app. It isn't a public API, so we don't depend on it.
  - ForeverIRS reads Blizzard's lifetime statistics (gold looted, quest rewards, vendor sales, AH income). Coffer can read the same statistics API itself as an "all time before Coffer" baseline (optional, see Left to the builder). Note for Chris: both `ForeverIRS` and `ForeverIRS - Reloaded` are installed and share `ForeverIRSDB`; keep one.
  - DataStore / Syndicator / TitanGold know only current balances.
  - **Snag** catches Coffer's errors, same as Drink (Chris's decision): every Coffer TOC carries `## OptionalDeps: Snag` and `## X-Snag: 1`. Coffer still works without Snag. Chris adds Coffer to the allowed list at bugs.chrissiena.com (My addons) before the first in-game test; on CurseForge, Snag is marked Required.
- **Repo layout follows Drink/Snag:** `C:\Users\Chris\Documents\GitHub\Coffer\` with the addon in `Coffer/`, `tests/` with a fake WoW env and a Lua runner, `.github/workflows/tests.yml` + `release.yml`, `.pkgmeta`, CHANGELOG, README, GPL v3 like Chris's other addons.
- **Install for testing:** a directory junction `_forever_\Interface\AddOns\Coffer` → `GitHub\Coffer\Coffer`. Created in the first build step, not before.

## Approaches considered

**What to show (decided by Chris):**
- A: group by how the gold arrived (AH, vendor, quest), with item types underneath. Exact, but answers "which activity?" only indirectly.
- **B (picked):** group by where the item came from (herbing, mob drops, quests), with the channel underneath. Answers the actual question. It needs items tagged at pickup and the tag carried to the sale. Chris chose B for v1.

**How items keep their origin (decided by Chris):**
1. **Per-item, per-character tally (picked).** Counts by origin for each item; sales use oldest first.
2. Following exact stacks/slots. Dropped: stacking, splitting and bag moves break it constantly.
3. **Item-type guess (picked as fallback only)** for items with no tally (from before install, or drift). Labeled "(estimated)".

## Design

### Activities (origins)

`herbing`, `mining`, `skinning`, `fishing`, `mob` (creature loot), `container` (chests, lockboxes, clams, other GameObjects and opened items), `quest` (quest reward items), `bought` (vendor or AH purchase; shown as "Flipping" when resold, as profit), `crafted`, `trade` (from another player), `mail` (from a non-alt player), `unknown`. Plus, for coin, not items: `quest` (reward money), `mob`/`container` (looted coin).

**Fallback guess** for items with no tally (shown as e.g. "Herbing (estimated)"): Herb → herbing; Metal & Stone → mining; Leather → skinning; raw fish → fishing; gray (poor quality) → mob; else `unknown`.

### Detecting origin at pickup

On each loot window:
1. If the player's own gathering cast (`UNIT_SPELLCAST_SUCCEEDED`, `player`) happened within ~0.5s before it: Herb Gathering → herbing, Mining → mining, Skinning → skinning (a skinned creature corpse is skinning, not mob), Fishing (or `IsFishingLoot()`) → fishing, Opening/Pick Lock → container.
2. Else use `GetLootSourceInfo(slot)`: Creature → mob, GameObject → container (or herbing/mining if a gathering spell was seen).
3. If both are unreadable (e.g. secret in dungeons), fall back to the item-type guess, still recorded with the item.

Other ways items arrive, from bag changes during a known context: quest turn-in → quest; merchant buy → bought; AH purchase → bought; trade → trade (or the sender's origin if the other side is your alt); mail attachment → mail (or the alt's origin); craft → crafted. Items opened from containers in bags (clams, lockboxes) → container.

### The tally

For each character, each itemID holds an ordered list of entries (oldest first): `{origin, count, session, char, cost}`. `session` and `char` are where the item was picked up (so later sales credit that session, even on another character). `cost` is copper paid per unit for `bought` items (nil otherwise), so resales count as profit, not gross. Places: `bags` (bags + bank together) and `listed` (on the AH, kept per itemID with the name, because invoices only carry names).

- Pickup adds to the end. Sale/consume removes from the front (oldest first).
- Posting on the AH moves counts from `bags` to `listed`. An expired/cancelled auction coming back by mail moves them back. A sale invoice takes them from `listed`.
- Mailing or trading to one of your own characters moves the tally entries to that character (applied when they take the mail or trade completes).
- **Reconcile to truth:** whenever bag/bank contents are snapshotted (login, `BAG_UPDATE_DELAYED` after a context closes, bank open), compare the real count to the tally. Real lower → drop the oldest entries (covers using, destroying, crafting away). Real higher → add the difference with the fallback-guess origin. This makes drift fix itself instead of building up.

### Money events and categories

Every `PLAYER_MONEY` records the delta from the last known `GetMoney()`. The reason comes from the open context at that moment:

| Context | Positive | Negative |
|---|---|---|
| Loot window (coin) | Looted coin (mob/container origin; group split counts the same) | – |
| Merchant | Vendor sale (items attributed via tally) | Vendor buy; Repair (hook repair calls) |
| Quest turn-in | Quest reward | – |
| Mail | AH sale (invoice: gross, AH cut, deposit refund kept separately); AH refund/outbid; mail from alt = transfer; mail from player = mail income; COD paid by others | Postage; COD paid; send to alt = transfer |
| Auction house open | – | Deposit; Buyout/bid |
| Trade | From alt = transfer; from player = trade income | To alt = transfer; to player = trade spend |
| Taxi | – | Flight |
| Trainer | – | Training |
| Other (guild bank, barber, etc.) | Other | Other |

AH money is counted **when the gold arrives** (`TakeInboxMoney` followed by the money change), never when an invoice is read. The invoice only gives the item, count and gross/cut split. An AH sale's items are attributed through the `listed` tally to their origins.

A vendor sale of several items in one visit is split by each item's sell price (`GetItemInfo` sell price × count) and attributed per item through the tally.

**Resold `bought` items** (Chris's decision): the sale counts as profit (sale − tally cost), shown under "Flipping". A loss shows as negative.

**Alts** (Chris's decision): every character that logs in with Coffer is added automatically. `/coffer alt add Name[-Realm]` / `alt remove` covers alts on other realms or accounts, or ones not yet logged in. Mail/trade with an alt is a transfer, and the tally entries (origin, session, cost) move with the items.

### Sessions

A session is one character's login: it starts at `PLAYER_ENTERING_WORLD` with `isInitialLogin` and ends at logout. `/reload` continues it.

**Two kinds of earnings per session** (Chris's decision):
- **Cash in:** gold that actually arrived during the session (matches the wallet).
- **Earned by this session's activity:** sales of items *picked up* in this session, credited back to it whenever and on whichever character they sell. Shown as "Herbing: 8g sold so far · 40 still unsold/listed". This keeps growing after the session ends. Gold per hour uses this figure (with cash in shown beside it), because "I made a lot doing that" is the point.

So when a sale happens, it is recorded in the selling session's cash-in **and** in the origin session's activity earnings. Today/Week/All time summed by activity use the origin session's time.

**Gold per hour, AFK** (Chris's decision): time is left out of the duration while flagged AFK (`PLAYER_FLAGS_CHANGED` / `UnitIsAFK("player")`) and after 5 minutes with no money change, loot, or own spellcast, until the next one of those. Sessions store active seconds.

### Storage

Account-wide SavedVariables `CofferDB`:
- `chars[Name-Realm]`: class, faction, last gold, tally.
- `sessions[id]`: start, end, active seconds, char, and two roll-ups: `cash[direction][category][channel][itemID]` and `activity[origin][channel][itemID]` (each `{copper, count}`). The activity roll-up of an old session keeps being updated as its items sell, so session IDs must stay stable and compaction must keep a session's activity roll-up addressable (compact into per-day buckets that tally entries can still point to).
- `events[]`: a capped raw log (proposed 2,000 entries, oldest dropped) for the detail view and debugging.
- All-time / today / week figures are summed from session roll-ups. Sessions older than ~90 days are compacted into per-day roll-ups so the file stays small.

### UI

One movable window, opened with `/coffer` and a minimap/addon-compartment button. Tabs: Session · Today · Week · All time. Dropdown: this character / all characters. Earned column grouped by activity, expanding to channel and items. Spent column grouped by category. Footer: net and gold/hour. A past-sessions list under it. Styled with standard Blizzard frame art like Drink (no custom framework).

```
│  EARNED  +24g 60s                    SPENT  −4g 46s
│  ▸ Herbing      10g 25s  (AH 8g 10s, vendor 2g 15s)   ▸ Repairs  1g 80s
│  ▸ Mob drops     6g 50s                               ▸ AH deposits 90s
│  ▸ Quests        5g 85s                               ...
│  ▸ Looted coin   2g 00s
│  Session 1h 52m · Net +20g 14s · ≈ 10g 45s / hour
```

## Plan shape (for the builder)

1. **Probe first:** a debug mode (`/coffer probe`) that prints, per loot window, the source GUID kind, the matched gathering spell and the resolved origin, and per money change, the context and delta. Chris loots a herb, a mob, a skinned corpse and a quest reward and sells something on the AH and to a vendor. Adjust if Forever disagrees.
2. Then tally, money attribution, sessions, storage, UI, each with tests in the fake env.

## Left to the builder

- Exact event set for each context (open/close events, hooks on `RepairAllItems`, `BuyMerchantItem`, `TakeInboxMoney`, `C_AuctionHouse` post calls).
- Spell IDs for gathering spells on Forever (look them up via the probe; match by name as a fallback).
- Raw log cap and compaction age (2,000 / 90 days proposed).
- Optional: on first run, read Blizzard's lifetime statistics (as IRS does) to show "before Coffer" totals in All time, clearly labeled.

## Decided after the builder check (2026-12-10)

Chris accepted all five proposals: sales credited back to the session where items were picked up (plus cash-in per session); cross-character credit follows the items; resold purchases count as profit; AFK and 5-minute idle are excluded from gold/hour; alts are auto-learned plus `/coffer alt add`.

## Claude's calls (check while reading)

- Name "Coffer"; GPL v3; Interface 16001 only to start; no required dependencies, Snag optional.
- Origin list and the item-type fallback mapping above.
- Vendor sales split by each item's sell price; AH money counted when taken from mail.
- Bags and bank are one place in the tally; reconcile-to-truth drops oldest / adds estimated.
- Raw log cap 2,000; sessions compacted after ~90 days.
- Standard Blizzard frame art, `/coffer` plus minimap/compartment button.
