# Crafting profit and detailed spending: design

Date: 2026-12-18. Status: built 2026-12-18 (plan 2026-12-18-craft-profit.md), not yet checked in game; approved by Chris in chat (the design as proposed, with his rule for
materials he did not buy). Builds on `feat/multi-client` (f07180a), the code running in game; its
pull request targets `feat/multi-client`, so it carries only this work.

## Intent

On 2026-12-17/18 Chris bought tailoring materials on the AH on Swiss Miss, crafted Red Woolen
Boots (and Bolts of Silk Cloth), sold most of the boots, wore one and still has about three
listed. Coffer's window showed the boot sales as "Crafted 1g 10s 05c" and the materials as "AH
purchases 3g 19s 91c", with nothing tying the two together. He thinks he lost money and cannot
tell. He wants:

1. Crafted items followed from the materials to the sale: what each sold for (the prices), what one
   craft cost, and the profit per craft.
2. A far more detailed Spent tab: what was bought, from where, at what price.

Coffer's purpose is deciding which activity is worth repeating, so a craft's profit has to be
honest: the sale minus what went into it.

## What the saved data shows (Swiss Miss, CofferDB as of 2026-12-18 17:35)

- None of the 16 AH purchases recorded which item they were for (`ahbuy` records carry no
  `item`), and no tally entry on Swiss carries a cost. The reagents' tally entries were dropped
  by `Tally.Reconcile` when the bags shrank during crafting. Last night's crafts cannot be
  costed after the fact; this works from the next craft on.
- Relisting misfiles deposits: posts of two auctions at once charge two 83c deposits, and the
  second is filed as an AH purchase (`ahdeposit -83` then `ahbuy -83` a second later, four times
  on 12-18).
- Relisting loses the crafted origin: two boot sales were credited to "Already owned"
  (estimated), the bags tally holds a boot guessed `unknown`, and the listed tally holds 7 boots
  where about 3 are up. Cause not yet seen in game (the probe was off). The likeliest: on Forever a
  cancelled auction comes back straight to the bags with the AH open, where Coffer has no rule
  for it, so it is guessed, while the listed tally keeps a phantom.

## Goals

- A crafted item carries the cost of what went into it, through chains (Wool Cloth -> Bolt of
  Woolen Cloth -> Red Woolen Boots).
- Selling a crafted item credits Crafted with the profit (sale minus material cost), as Flipping
  already credits profit. Earned and gold per hour use that profit; it can be negative.
- The Crafted and Flipping item lines show, per item: units sold, average sale price, cost each,
  profit each; the tooltip lists every sale price, what one craft used and what each part cost,
  total profit, and the listing prices of what is still up.
- Every Spent category expands into detail lines (table below).
- AH purchases record their item at the purchase, which gives crafts their costs and lets a loss
  at the AH be told apart from a deposit.
- Relisting no longer misfiles deposits or loses an item's origin and cost.

## Non-goals

- Costing last night's crafts. The data is gone; the reply to Chris gives the rough numbers.
- Splitting a crafted item's sale back to its materials' activities (herbing credit for herbs
  that went into potions). Free materials just cost nothing (Chris's rule, below).
- A separate Crafting tab. The detail lives in the existing Earned and Spent lists.
- Reconciling the listed tally against the AH's owned-auctions list. Kept as a follow-up if the
  probe shows the fixes below are not enough.
- Recipe APIs (C_TradeSkillUI schematics, GetTradeSkillReagentInfo). See Approaches.

## Anti-goals

- A craft cost that silently omits materials. Anything estimated or unpriced is marked.
- Breaking what works: vendor/AH sale attribution, Flipping, Gear resold, alt transit, origin
  credit to the pickup session. Existing saved data keeps loading and displaying.
- Names of other players (mail recipients, trade partners) leaving the player's own
  SavedVariables. They are stored only as spending detail and never put into bug reports.

## Chris's rule for what materials cost

| Material's tally entry | Cost per unit |
|---|---|
| Bought at the AH or a vendor (`cost`) | what was paid |
| Crafted earlier (`mc`, below) | its own material cost, carried through |
| A known free origin, not guessed: mob drop, herbing, mining, skinning, fishing, chest/container, quest | 0 ("a drop is free") |
| Anything picked up from a loot window, even when its activity was guessed (`loot = true`, new field set by `Bags.Pickup`'s loot step) | 0 (it was a drop) |
| Anything Coffer cannot place: `unknown`, a guessed (`est`) origin, `mail` from a non-alt, `trade`, a crafted entry with no `mc` (made before this change) | market price from `ns.Prices` (GoldCap, Auctionator, TSM, Auctioneer) at craft time, marked estimated; no price: 0 and marked unpriced |

The last row is my call for mail and trade (Chris said "only if we don't know where we got it"):
an item from another player may have been paid for, so Coffer does not know its cost. A guessed
origin from a loot window is still a drop, so it is free; a guess made by a reconcile or an
unexplained pickup is not, so it is priced. `loot` tells them apart (part of `Tally.Add`'s merge
test); entries saved before this change lack it and are priced.

## Approaches considered

**How a craft's materials are found.**

1. **Bag decrease at the craft (chosen).** What left the bags within the craft window of the
   player's own tradeskill cast is what the craft used. No recipe API, so it works on every
   client; uses the tally Coffer already keeps.
2. Recipe API (`C_TradeSkillUI.GetRecipeSchematic`, `GetTradeSkillReagentInfo`): an exact list,
   but a different API per client, and the cast-spell-to-recipe mapping is unverified on Forever.
   A recipe also does not say which stack (bought or looted) a reagent came out of.
3. Market price of the recipe only, like the crafting addon Chris already has ("To Craft",
   "Profit"): no tracking at all, so it cannot answer "did I make money".

**Where the numbers show.**

1. **A detail line under each crafted or flipped item in Earned, the rest in its tooltip
   (chosen).** Fits the window Chris already reads.
2. A separate Crafting tab: more UI, and duplicates the Earned list.

## Design

### Crafting: costing a craft

- `state.craftAt` is already set at the player's own tradeskill cast (Events.lua,
  `UNIT_SPELLCAST_SUCCEEDED`). Add a craft pool, `state.craft = { at, cost, est, unpriced, mats }`,
  started at that cast.
- `Bags.Update`, outside the bank and the settling window, within `CAST_WINDOW` of `craftAt`,
  **before** the pickup loop and before `Reconcile`: every item that went down since the bags as
  last seen is taken from the tally with `Tally.Take(char, "bags", id, n)` (oldest first, as
  Reconcile would) and valued by the rule table into the pool. `mats[id]` collects the units and
  copper per material for the breakdown.
- A crafted pickup (`Bags.Pickup` step 2) takes the pool: the entry gets
  `mc = floor(pool.cost / n)` (material cost per unit), `mest = true` when any part was
  estimated, `mun = true` when some material had no price. The pool is emptied. The breakdown
  (`mats`, units made) is kept as `db.crafts[productID]`, replacing the previous one: the last
  craft of that item, for the tooltip.
- Reverse order (the product shows in one `BAG_UPDATE_DELAYED`, its materials in the next, both
  within the window): the product is tallied at once with `mc = 0` and `mp = true` (cost
  pending); materials taken later in the window are added to the `mp` entries of the last
  product and `mp` cleared. `Tally.Add` never merges into or from an entry with `mp`.
- An enchant or anything with no product: the pool expires with the window, as today.
- Added 2026-12-22: disenchanting, prospecting and milling. Their products come from a loot window whose
  source is the item itself, and the client can take that item only after the window closes. The cast
  starts a craft (`state.broke`) that lasts from that window until `LOOT_WINDOW` after it closes
  (`Bags.Breaking`); only the window's own item is a material, only what the window held is a product.
- Crafted entries never carry `cost`: `cost` means "bought" to `Money.fromEntries` and to
  `Bags.MarkWorn`. `Tally.Add`'s merge test compares `mc`, `mest` and `mun` too.
- Transit to alts, bank moves, listing and unlisting already copy whole entries, so `mc` travels
  with the item.
- A product whose materials never showed in the bags (all taken from the bank or warband bank,
  which Retail allows and Forever may) ends with no cost once the window passes: credited whole
  at sale, never at a cost of 0. Known limits, written down rather than built (my call): a craft
  that takes some materials from the bags and some from the bank counts only the bags' part; a
  craft made with the bank window open is not recorded as Crafted (`Bags.AtBank` picks nothing up,
  as today); a crafting order's commission counts in full, its materials not charged. The probe's
  craft line lists what each craft used, so the in-game check shows whether Forever takes bank
  materials.
- Crafted gear you wear is handled like bought gear (my call, following Chris's earlier choice
  for bought gear): `Bags.MarkWorn` also marks entries with `mc`, and selling a worn one later is
  Gear resold at the full price, not a crafting loss. Its materials stay in Spent; per-craft
  figures count sold units only.

### Crafting: selling

- `Money.fromEntries`: an entry with `mc` and `o == "crafted"` gives `r.o = "crafted"`,
  `r.cost = mc * n`, `r.profit = share - r.cost`, `r.costEst` when `mest` or `mun`. Bought
  entries get `r.cost = cost * n` the same way (Flipping). The listed price `p` is copied too.
- `Sessions.Record` credits `rec.profit or rec.d` (unchanged). The activity cell `{ copper, n }`
  gains two optional fields, merged by `Sessions.Compact` and summed by `Query`:
  - `k = { n, c, g, e }`: units sold with a known cost, their cost total, their sale total, and
    whether any cost was estimated;
  - `p = { [unitPrice] = units }`: what each unit sold for, after the AH cut, for AH and vendor
    sales of any item, up to 12 distinct prices per cell (beyond that only the totals count).

### Crafting: display

- Earned item lines stay as they are (`[Red Woolen Boots] 5 sold · 3 listed`, money = credited).
- Under an item with costed sales, a dim detail line:
  `each: sold 22s 01c · cost ~17s 36c · profit +4s 65c` (`~` when estimated; "cost unknown for
  N" when some units sold before costs were tracked).
- The item's tooltip, after the game's item tooltip:
  - Sold for: `23s 75c ×2, 21s 80c ×3, 20s 90c ×2` (after the AH cut)
  - One craft used (from `db.crafts`): each material, units, cost each, and how it was valued
    (AH, vendor, crafted, free, ~market, unpriced)
  - Cost per craft, profit each, profit total
  - Still listed: N at the listing price (`Tally.ListedPrice`)
- The Crafted row's money is the credited total (profit where known), so it can be negative: a
  negative row has no bar and shows the minus.

### AH purchases: recorded when bought

- Modern AH (Forever, Retail, Mists): hooks on `C_AuctionHouse.StartCommoditiesPurchase(itemID,
  quantity)`, `ConfirmCommoditiesPurchase(itemID, quantity)` and `PlaceBid(auctionID, bidAmount)`
  (item from `GetAuctionInfoByID(auctionID).itemKey.itemID`); event `COMMODITY_PRICE_UPDATED
  (unitPrice, totalPrice)` gives a commodity's total. Each makes `state.ahBuy = { id, n, total,
  at }`.
- Legacy AH (Era, TBC Anniversary): hook `PlaceAuctionBid("list", index, bid)` with
  `GetAuctionItemInfo("list", index)` for name, count and item ID (return order checked against
  the classic_era UI source when building).
- A loss with the AH open: a pending `ahBuy` (within 10 s) whose total matches, or any pending
  buy when no deposit is owed, is the purchase: an `ahbuy` record with `item` and `n`. Otherwise
  a deposit if one is owed (today's rule), else an `ahbuy` with no item.
- Each purchase also leaves a lot `char.lots[itemID] = { { n, cost, t } }` (oldest first). An
  arriving item of that ID, at the AH (bags) or from the mailbox when the mail carries no buyer
  invoice price, takes its cost from the lot. Lots older than 7 days are dropped at login.
  Bought-in-bags at the AH keeps today's `lastSpend` rule as the fallback.

### Spent detail

Spending records gain `item` and `n`, or `ch` = a label; `cash.out[cat][ch][item]` already has
those levels.

| Category | Detail line | Source |
|---|---|---|
| AH purchases | item ×n, each | `state.ahBuy` |
| AH deposits | item posted ×auctions | the pending post the deposit is charged to |
| Vendor purchases | item ×n, each | `captureBuy` (Hooks.lua), last buy at the merchant |
| Training | skill name and rank | hook `BuyTrainerService(index)`, `GetTrainerServiceInfo(index)` |
| Flights | destination | hook `TakeTaxiNode(index)`, `TaxiNodeName(index)` |
| Postage, Mail, COD | recipient (COD: sender) | `state.recipient`, the mail's sender |
| Trades | partner | `state.tradePartner` |
| Repairs, WoW Token, Barber, Transmog, Reforging, Crafting orders, Other | none | |

- `Query.View`'s `spent` rows gain `details = { { item, ch, copper, n } }`, biggest first.
- The Spent tab: a category row with details toggles open on click, like an Earned row; detail
  lines are an item link or the label, `×n · each X` when n > 0, and the copper. Older spending
  with no detail shows as one "(no detail)" line.

### Relisting

- `PostItem(item, duration, quantity, …)` puts up `quantity` auctions, each charged a deposit, so
  the pending post owes `quantity` deposits (`PostCommodity` owes one). Listing stays as it is
  (all units at the first `AUCTION_HOUSE_AUCTION_CREATED`).
- Hook `C_AuctionHouse.CancelAuction(ownedAuctionID)`: the owned auction's item and quantity
  (`GetOwnedAuctionInfo` scanned for that ID) become `state.cancels[itemID] = { n, at }`. A bag
  increase of that item with the AH open within 10 s is the cancelled auction coming back: unlist
  it (restore the listed entries, origin and cost kept) instead of guessing. The mail return path
  stays as it is.
- Probe lines: each post (item, quantity, price, deposits owed), each auction created (pending
  left), each deposit charged, each cancel, each cancelled return and each AH purchase, so the
  next in-game run shows where listings drift if they still do.

## Constraints

- Lua 5.1, no new libraries; every game call through `E.ask` (secret values read as nil).
- Hooks run through `E.RunHook` (xpcall); hooks on functions a client lacks are skipped.
- Pure logic stays testable in `tests/` with the fake client; new behaviour gets tests on the
  Forever profile, and the legacy AH buy on the era profile.
- Saved data: new fields only, all optional; no migration.

## Left to the builder

- Function and field names beyond those above; where helpers live.
- How the 12-price cap drops prices; exact detail-line wording and colours.
- Whether the craft pool is per character (it is per session state; one character crafts at a
  time).

## Known limits found in the 2026-12-19 review

A review of all changes since 1.0.0 found these. Each one is left as is, for the reason given.
Fixed in the same pass: a craft that makes several kinds of item now shares its cost among them
(`Craft.Split`: by auction value when every product has a price, else by count, marked
estimated), including products that showed before their materials.

- **A craft within 10 s of a loading screen gets no material cost.** Inside the settle window
  (`Bags.Settle`), `Bags.Update` returns before `Bags.CraftUse`, so the product is credited whole
  at sale. Left as is: the window stops loading screens from doubling bag items, which matters
  more. Narrow edge: a cast within 1 s before the window's forced read could take items already
  sold or posted during the window as materials.
- **A sale or post whose money comes before its bag update could count as a material.** This
  happens only with a merchant or the AH open during a craft. `Bags.Busy` protects a sale only
  until its money arrives, and a post until `AUCTION_HOUSE_AUCTION_CREATED`. The event order
  seen so far is bag update first (tested). Check it with the probe before changing anything.
- **Reagents taken straight from the bank are not costed,** and a craft made with the bank open
  is not recorded as Crafted (see Crafting: costing a craft). On Retail many crafts will do
  this, so it is the most likely of these to come up. The README says the cost stays unknown.
- **Enchanting on Classic Era and TBC is not a tradeskill context.** It uses the Craft frame
  (`CRAFT_SHOW` / `CRAFT_CLOSE`), not `TRADE_SKILL_SHOW`, so wands, rods and oils are guessed.
  It is the same as 1.0.0 on Forever. Adding it means registering the Craft frame's events where
  they exist.
- **A product mailed or moved to the warband bank before its materials showed keeps "cost
  pending" there.** `CraftUse` and `CraftSettle` only touch the crafter's bags. The gap is under a
  second.
- **Upgrading players see the game's thousands separator** (on enUS Retail, 12345g becomes
  12,345g) until they pick another. Intended; the CHANGELOG says the game's own is the default.

## In-game checks (after merge, with `/coffer probe` on)

1. Buy a commodity reagent: an "AH buy" probe line, the Spent detail line, and a bought cost on
   its tally entry.
2. Craft from bought reagents, including a chained intermediate: the probe's craft line with
   the materials and cost, then the item's cost line once it sells.
3. Post two of an item at once: two deposits, both under AH deposits.
4. Cancel an auction: the probe says where it came back, and relisting keeps Crafted.
5. Train a skill, take a flight, send mail: each Spent detail line.
6. A craft that makes two or more kinds of item (Retail mass milling or prospecting, a transmute
   with a bonus): the probe's craft lines, each product with a share of the cost marked ~, and
   the tooltip's "along with N other items".
7. Create All: products before materials still get their cost.
