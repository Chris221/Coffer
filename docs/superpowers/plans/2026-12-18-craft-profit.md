# Crafting profit and detailed spending Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Crafted items carry their material cost from the materials to the sale (profit per craft in Earned), every Spent category expands into what was bought, and relisting stops misfiling deposits and losing origins.

**Architecture:** A craft's materials are what left the bags within the craft window; a new pure module (`Craft.lua`) values them by Chris's rule and the product's tally entry carries `mc` (material cost per unit). Sales put cost and price detail into the activity cells; spending records gain `item`/`n`/`ch`, which the existing `cash.out[cat][ch][item]` levels already hold. AH purchases are captured at the buy call.

**Tech Stack:** Lua 5.1 (WoW addon), tests with `lua tests/run.lua` against `tests/fake_wow.lua`.

**Spec:** `docs/superpowers/specs/2026-12-18-craft-profit-design.md`

## Global Constraints

- Lua 5.1; no new libraries. Every game call through `E.ask` (missing API or secret value reads as nil).
- Hooks go in `E.HOOK_TARGETS` (owner + name) and `hooks[name]`; a client without the function is skipped.
- Copper is always an integer (`math.floor`); records from one money change sum to it (`Money.Attribute`).
- New saved fields are optional; old data loads and shows unchanged. No migration.
- Crafted entries never carry `cost` (that means "bought" to `Money.fromEntries` and `Bags.MarkWorn`).
- Free: origins `mob`, `herbing`, `mining`, `skinning`, `fishing`, `container`, `quest` when not `est`, and any entry with `loot = true` (picked up from a loot window, even with a guessed origin). Everything else Coffer cannot cost is market price (`ns.Prices.Value`), marked estimated; no price: 0, marked unpriced.
- The pull request targets `feat/multi-client`, not `main`.
- Windows: craft `Bags.CAST_WINDOW` (1 s, existing), AH buy 10 s, cancelled return 10 s, lots kept 7 days, 12 sale prices per cell.
- Other players' names live only in `ch` of spending cells; the bug report (feat/coffer-bug) prints only `d` and `cat`.
- Run all tests with `lua tests/run.lua` from the worktree root; expected tail `N passed, 0 failed`.

## Review Focus

- A craft whose product and materials land in separate bag updates (Create All): the product still ends with the right `mc`. Test in Task 6.
- A material Coffer guessed (`est`) but whose guess is a free origin (herbs guessed `herbing*`): valued at market, not free. Test in Task 5.
- Selling a crafted item made before this change (no `mc`): credited at full price, no cost line, nothing breaks. Test in Task 7.
- A purchase and a deposit in the same AH visit, the deposit charged while a buy is pending: the amounts decide, neither is misfiled. Test in Task 2.
- A Spent category whose cells are all old (`ch = "-"`, `item = 0`): one "(no detail)" line, and the row is not clickable. Test in Task 4.

---

### Task 1: Posts owe one deposit per auction, with probe lines

**Files:**
- Modify: `Coffer/Hooks.lua` (`post`, `postItem`, `postCommodity`, `AUCTION_HOUSE_AUCTION_CREATED`)
- Modify: `Coffer/Events.lua` (`unchargedPending`, `E.depositOwed`, `E.chargeDeposit`, `AUCTION_HOUSE_CLOSED`, state comment)
- Test: `tests/test_events.lua`

**Interfaces:**
- Produces: pending post `p = { id, name, n, price, owed, charged }` (`owed` = deposits it owes, `charged` = a count); `state.postIDs` = item IDs of created posts' deposits still owed, FIFO, in step with `state.posts`; `E.nextDepositItem() -> itemID|nil` (the item the next charged deposit belongs to, without charging it).

- [ ] **Step 1: Write the failing tests**

```lua
test("events: a two-auction PostItem charges two deposits, both deposits", function()
  -- Swiss Miss on 12-18: ahdeposit -83 then ahbuy -83 a second later.
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w:add(2318, 2)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 2318 }, 1, 2, nil, 500)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 2)
  w:pay(-83)
  w:pay(-83)
  eq(#w:events("ahdeposit"), 2)
  eq(#w:events("ahbuy"), 0)
  eq(listedCount(w, 2318), 2)
end)

test("events: a commodity post owes one deposit", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w:add(765, 20)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 20, 7)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:pay(-30)
  w:pay(-200)
  eq(#w:events("ahdeposit"), 1)
  eq(w:events("ahbuy")[1].d, -200)
end)
```

Also change "events: burst of AH posts charges every deposit as a deposit" to post the herbs with `PostCommodity({ id = 765 }, 1, 10, 3)` (herbs are commodities; a 10-quantity `PostItem` now owes 10 deposits). Its assertions stay.

- [ ] **Step 2: Run them to verify the first fails**

Run: `lua tests/run.lua test_events`
Expected: FAIL "a two-auction PostItem…": expected 2, got 1.

- [ ] **Step 3: Implement**

`postItem` makes the post with `owed = quantity`, `postCommodity` with `owed = 1`; `charged` starts at 0. `unchargedPending` returns the first post with `charged < owed`; `E.chargeDeposit` adds 1 to its `charged`. `AUCTION_HOUSE_AUCTION_CREATED` adds `owed - charged` to `state.posts` and that many copies of `p.id` to `state.postIDs`; charging from `state.posts` removes `state.postIDs[1]`. `AUCTION_HOUSE_CLOSED` resets `postIDs` with `posts`. `E.nextDepositItem` reads `postIDs[1]`, else the uncharged pending post's `id`, else `legacyPost.id` when `legacyOwed()`.
Probe lines (only `probe(...)`): `post: item %s x%d at %s, owes %d deposits` (in `post`), `auction created: %d posts pending, %d deposits owed` (in CREATED), and in `onMoney` when a deposit is charged `deposit charged for item %s`.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Hooks.lua Coffer/Events.lua tests/test_events.lua
git commit -m "AH: a PostItem of several auctions owes a deposit for each; probe lines for posts and deposits"
```

---

### Task 2: AH purchases recorded at the buy, with lots for their cost

**Files:**
- Modify: `Coffer/Hooks.lua` (new hooks `StartCommoditiesPurchase`, `ConfirmCommoditiesPurchase`, `PlaceBid`, `PlaceAuctionBid`; handler `COMMODITY_PRICE_UPDATED`)
- Modify: `Coffer/Events.lua` (`HOOK_TARGETS`, `buildCtx`, `onMoney`, state `ahBuy`, lot pruning at the initial login)
- Modify: `Coffer/Money.lua` (`negativeCat` → records carry `item`, `n`)
- Modify: `Coffer/Bags.lua` (lots: `Bags.AddLot`, `Bags.TakeLot`, `Bags.PruneLots`; `Bags.Pickup` auction and mail steps)
- Modify: `tests/fake_wow.lua` (modern AH buy functions, `GetAuctionInfoByID`, legacy `GetAuctionItemInfo`, `PlaceAuctionBid`)
- Test: `tests/test_events.lua`, `tests/test_money.lua`

**Interfaces:**
- Consumes: `E.depositOwed()`, `E.nextDepositItem()` (Task 1).
- Produces:
  - `state.ahBuy = { id, n|nil, total|nil, at }`; `E.BUY_WINDOW = 10`.
  - ctx for an AH loss: `ctx.ahAction = "buy" | "post" | nil`, `ctx.buy = { id, n }`, `ctx.depositItem = itemID`.
  - `Money.Attribute` spending records may carry `item`, `n`, `ch` (Task 3 fills more of them).
  - `char.lots[itemID] = { { n|nil, total, t } }` oldest first; `Bags.AddLot(char, itemID, n, total, t)`, `Bags.TakeLot(char, itemID, n) -> costPerUnit|nil`, `Bags.PruneLots(char, now)` (drops lots with `t < now - 7*86400`, and empty lists).

- [ ] **Step 1: Write the failing tests**

```lua
test("events: a commodity purchase records its item and the reagents carry its cost", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.StartCommoditiesPurchase(2318, 20)
  w:fire("COMMODITY_PRICE_UPDATED", 30, 600)
  w.hooks.ConfirmCommoditiesPurchase(2318, 20)
  w:pay(-600)
  w:add(2318, 20)
  local buy = w:events("ahbuy")[1]
  eq({ buy.d, buy.item, buy.n }, { -600, 2318, 20 })
  eq(w:char().tally.bags[2318][1].cost, 30)
end)

test("events: an item bought by bid arrives by mail and still carries its cost", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w.auctions = { [77] = { id = 13057 } }
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PlaceBid(77, 5000)
  w:pay(-5000)
  w:fire("AUCTION_HOUSE_CLOSED")
  eq(w:events("ahbuy")[1].item, 13057)
  w.inbox[1] = { sender = "Auction House", subject = "Auction won", items = { { id = 13057, n = 1 } } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w:add(13057, 1)
  eq(w:char().tally.bags[13057][1].o, "bought")
  eq(w:char().tally.bags[13057][1].cost, 5000)
end)

test("events: a deposit charged while a buy is pending is still a deposit", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w:add(765, 10)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 5)
  w.hooks.StartCommoditiesPurchase(2318, 5)
  w:fire("COMMODITY_PRICE_UPDATED", 30, 150)
  w.hooks.ConfirmCommoditiesPurchase(2318, 5)
  w:pay(-12)                                    -- the deposit
  w:pay(-150)                                   -- the purchase
  eq(w:events("ahdeposit")[1].item, 765)
  eq(w:events("ahbuy")[1].item, 2318)
end)

test("events: legacy AH buyout records the item from the browse list", function()
  local w = new_world({ money = 10000, client = "era" })
  w:login()
  w.browse = { [3] = { id = 2318, count = 5 } }
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PlaceAuctionBid("list", 3, 250)
  w:pay(-250)
  eq({ w:events("ahbuy")[1].item, w:events("ahbuy")[1].n }, { 2318, 5 })
end)

test("events: lots older than 7 days are dropped at login", function()
  -- AddLot with t = now - 8 days and one with t = now - 1 day; a fresh login keeps only the second.
end)
```

(Fill the last test with `Bags.AddLot` on `w:char()` and a second `new_world` sharing `w:db()` via `opts.db`, logging in again.)

Fake additions: `C_AuctionHouse.GetAuctionInfoByID(id)` → `{ itemKey = { itemID = w.auctions[id].id } }`; `GetAuctionItemInfo(list, i)` returns 17 values with `w.browse[i].count` 3rd and `.id` 17th; `StartCommoditiesPurchase`, `ConfirmCommoditiesPurchase`, `PlaceBid` in the forever/retail/mists profile, `PlaceAuctionBid` in era/tbc.

- [ ] **Step 2: Run them to verify they fail**

Run: `lua tests/run.lua test_events`
Expected: FAIL on the new tests (no item on `ahbuy`).

- [ ] **Step 3: Implement**

The four hooks set `state.ahBuy` (Confirm keeps `total` from the matching Start's `COMMODITY_PRICE_UPDATED`; `PlaceBid` reads the item from `GetAuctionInfoByID(auctionID).itemKey.itemID`, `n` nil, `total = bidAmount`; legacy reads name/count/itemID from `GetAuctionItemInfo(listType, index)`, `total = bid`). `buildCtx`, for `kind == "auction"` and a loss: a fresh `ahBuy` (within `BUY_WINDOW`) is the purchase when `ahBuy.total == -delta`, or when it has no total and no deposit is owed; otherwise a deposit when owed (`ctx.depositItem = E.nextDepositItem()`); otherwise a purchase with no item. `negativeCat` becomes `negative(ctx, alts, delta)` returning the record (cat plus `item`/`n`). In `onMoney`, a "buy" clears `state.ahBuy`, calls `Bags.AddLot(char, id, n, -delta, epoch())` and sets `state.lastSpend` as today. `Bags.Pickup`: at the AH, `TakeLot` before the `lastSpend` rule; at the mailbox, when the take has no `buyCost` and is not from an alt, `TakeLot` for what is left after `unlist` (an "Auction won" mail with no invoice reads as an AH return by its sender today, so the lot must come after the unlist, before the guess). Probe line `AH buy: item %s x%s for %d` at each hook.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Coffer tests
git commit -m "AH purchases record their item at the buy; lots give bought items their cost in bags or by mail"
```

---

### Task 3: Cancelled auctions come back with their origin

**Files:**
- Modify: `Coffer/Hooks.lua` (hook `CancelAuction`, owner `C_AuctionHouse`)
- Modify: `Coffer/Events.lua` (`HOOK_TARGETS`, state `cancels`, cleared at `AUCTION_HOUSE_CLOSED`)
- Modify: `Coffer/Bags.lua` (`Bags.Pickup` auction step)
- Modify: `tests/fake_wow.lua` (`GetNumOwnedAuctions`, `GetOwnedAuctionInfo` from `w.owned`)
- Test: `tests/test_events.lua`

**Interfaces:**
- Produces: `state.cancels[itemID] = { n, at }`; `E.CANCEL_WINDOW = 10`.

- [ ] **Step 1: Write the failing test**

```lua
test("events: a cancelled auction back in the bags keeps its crafted origin", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w:fire("TRADE_SKILL_SHOW")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2963)
  w:add(4470, 1)
  w:fire("TRADE_SKILL_CLOSE")
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 4470 }, 1, 1, nil, 500)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 9)
  w:remove(4470, 1)
  w.owned = { { auctionID = 9, itemKey = { itemID = 4470 }, quantity = 1, status = 0 } }
  w:wait(30)
  w.hooks.CancelAuction(9)
  w:add(4470, 1)
  eq(listedCount(w, 4470), 0)
  eq(w:char().tally.bags[4470][1].o, "crafted")
  eq(w:char().tally.bags[4470][1].est, nil)
end)
```

- [ ] **Step 2: Run it to verify it fails**

Run: `lua tests/run.lua test_events`
Expected: FAIL: origin `unknown`.

- [ ] **Step 3: Implement**

The hook scans `GetOwnedAuctionInfo(i)` for `i = 1..GetNumOwnedAuctions()` for the auction ID and adds its item and quantity to `state.cancels`. In `Bags.Pickup` at the AH, first: a cancel of this item within `CANCEL_WINDOW` takes up to its `n` units through the existing local `unlist(char, itemID, n)`; the rest of the increase goes on through the usual rules. Probe lines: `cancel: item %s x%d` and `cancelled auction back: item %s x%d, %d from listed`.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Coffer tests
git commit -m "A cancelled auction that comes back to the bags is unlisted, keeping origin and cost"
```

---

### Task 4: Spending detail: recorded, queried and shown

**Files:**
- Modify: `Coffer/Hooks.lua` (`captureBuy` queues `{ id, cost }`; hooks `BuyTrainerService`, `TakeTaxiNode` reads the destination; `TakeInboxItem` keeps the COD sender)
- Modify: `Coffer/Events.lua` (`HOOK_TARGETS` + `BuyTrainerService`; state `vendorBuys`, `trainerBuys` (FIFO), `taxiTo`, `codFrom`; `buildCtx` passes them; window-close clears)
- Modify: `Coffer/Money.lua` (`negative` fills `item`/`n`/`ch` per the spec's table)
- Modify: `Coffer/Query.lua` (`cashTotals` keeps details; `View.spent[i].details`)
- Modify: `Coffer/UI.lua` (`UI.SpentLines(view, expanded)`, `UI.Bars`, list rows, click and tooltip, `UI.Refresh`)
- Modify: `tests/fake_wow.lua` (`GetTrainerServiceInfo`, `TaxiNodeName`, `BuyTrainerService`)
- Test: `tests/test_money.lua`, `tests/test_events.lua`, `tests/test_query.lua`, `tests/test_ui.lua`

**Interfaces:**
- Consumes: `ctx.buy`, `ctx.depositItem` (Task 2).
- Produces:
  - ctx fields `vendorBuy = { id, cost }`, `trainerBuy = "Tailoring (Journeyman)"`, `taxiTo`, `codFrom`.
  - `Query.View(...).spent[i] = { cat, copper, details = { { item = id|nil, ch = label|nil, copper, n } } }` biggest copper first; `item` nil for `0`, `ch` nil for `"-"`.
  - `UI.SpentLines(view, expanded) -> lines`: `{ kind = "spent", cat, key = "spent:" .. cat, text, copper, hasItems, expanded }`, and when expanded `{ kind = "spentitem", itemID|nil, label|nil, n, copper, indent = 1 }`.
  - `UI.Bars` gives bars only to `origin` and `spent` lines.

- [ ] **Step 1: Write the failing tests**

```lua
-- test_money.lua
test("money: spending records carry their detail", function()
  eq(attr(-300, { kind = "merchant", vendorBuy = { id = 2320, cost = 100 }, now = 0 })[1],
     { t = 0, d = -300, cat = "vendorbuy", item = 2320, n = 3 })
  eq(attr(-1500, { kind = "trainer", trainerBuy = "Tailoring (Journeyman)", now = 0 })[1].ch, "Tailoring (Journeyman)")
  eq(attr(-50, { kind = "taxi", taxiTo = "Sentinel Hill, Westfall", now = 0 })[1].ch, "Sentinel Hill, Westfall")
  eq(attr(-30, { kind = "mail", recipient = "Bob", now = 0 })[1].ch, "Bob")
  eq(attr(-83, { kind = "auction", ahAction = "post", depositItem = 4313, now = 0 })[1].item, 4313)
  eq(attr(-10, { kind = "trade", tradePartner = "Stranger", now = 0 })[1].ch, "Stranger")
  eq(attr(-200, { kind = "merchant", repair = true, now = 0 })[1].item, nil)
end)

-- test_query.lua
test("query: spent rows carry details, old cells read as no detail", function()
  -- one session with cash.out.vendorbuy = { ["-"] = { [2320] = { -300, 3 } } }, cash.out.flight =
  -- { ["Sentinel Hill"] = { [0] = { -50, 0 } } }, cash.out.repair = { ["-"] = { [0] = { -200, 0 } } }
  -- expect spent vendorbuy details { { item = 2320, copper = 300, n = 3 } },
  -- flight { { ch = "Sentinel Hill", copper = 50, n = 0 } }, repair { { copper = 200, n = 0 } }
end)

-- test_ui.lua
test("ui: spent rows expand into their detail, old-only rows do not", function()
  -- view.spent = vendorbuy (details item 2320 x3, 300) and repair (details one with no item or ch)
  -- collapsed: 2 lines, vendorbuy hasItems true, repair hasItems false
  -- expanded { ["spent:vendorbuy"] = true }: 3 lines, line 2 = { kind = "spentitem", itemID = 2320, n = 3, copper = 300, indent = 1 }
  -- UI.Bars leaves line 2 without frac
end)

-- test_events.lua
test("events: training, flights and vendor buys keep what was bought", function()
  -- two BuyTrainerService calls then two -money changes in the trainer window: ch of each record
  -- in order; TakeTaxiNode(2) with TaxiNodeName(2) = "Sentinel Hill" then -50 after TAXIMAP_CLOSED;
  -- two merchant buys of different items, each record's item.
end)
```

Write the three outlined tests with real `eq` assertions on the values in their comments.

- [ ] **Step 2: Run them to verify they fail**

Run: `lua tests/run.lua`
Expected: the new tests FAIL (no `item`/`ch`, no `details`).

- [ ] **Step 3: Implement**

Each spending source fills its ctx field as listed in Interfaces; the trainer and vendor queues are FIFO, one entry popped per loss in that window (trainer name with its rank: `name .. " (" .. subText .. ")"` when the subtext is not empty). `Money` puts them on the record: vendorbuy `item`, `n = floor(-delta / cost + 0.5)`; training/flight `ch`; postage, mail and transfer-free `mail` `ch = recipient`; cod `ch = codFrom`; trade (not alt) `ch = tradePartner`; ahbuy/ahdeposit `item`/`n` from Task 2. `cashTotals` adds a per-category map keyed `ch .. "\0" .. item` and returns it as the seventh value. The UI toggles `cur.expanded["spent:" .. cat]` on click when `hasItems`; a `spentitem` row shows the item link and icon (or the label), then `×n · each X` when it has an item and `n > 0`, and its copper; with no item and no label the text is `(no detail)`. Its tooltip is the item's.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Coffer tests
git commit -m "Spent: every category expands into what was bought, trained, flown to or mailed"
```

---

### Task 5: Craft valuation (pure)

**Files:**
- Create: `Coffer/Craft.lua`
- Modify: `Coffer/Coffer.toc` (after `Tally.lua`), `tests/fake_wow.lua` (`FILES`), `tests/run.lua` (`test_craft`)
- Test: `tests/test_craft.lua`

**Interfaces:**
- Produces:
  - `Craft.FREE` (set of free origins, Global Constraints).
  - `Craft.Value(entry, itemID, price) -> copper, how` for the entry's `n` units; `how` is `"bought" | "crafted" | "free" | "market" | "unpriced"`; `price(itemID) -> copper|nil` may be nil.
  - `Craft.New(at) -> pool` = `{ at, cost = 0, est = false, unpriced = false, mats = {} }`.
  - `Craft.Use(pool, itemID, entries, price)`.
  - `Craft.Fill(pool, n) -> extra, breakdown`: `extra = { mc, mest = true|nil, mun = true|nil }`, `breakdown = { n, cost, est, unpriced, mats = { { id, n, copper, how } } }` (biggest copper first; `how = "mixed"` when one material came several ways); empties the pool. `Craft.Empty(pool) -> bool`.

- [ ] **Step 1: Write the failing tests**

```lua
local ns = load_addon({}, "Coffer/Craft.lua")
local C = ns.Craft
local price = function(id) return ({ [2592] = 40 })[id] end

test("craft: bought, crafted, free, market and unpriced materials", function()
  eq({ C.Value({ o = "bought", n = 3, cost = 30 }, 2592, price) }, { 90, "bought" })
  eq({ C.Value({ o = "crafted", n = 2, mc = 120 }, 2996, price) }, { 240, "crafted" })
  eq({ C.Value({ o = "mob", n = 5 }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "herbing", n = 5, est = true, loot = true }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "unknown", n = 2, loot = true }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "herbing", n = 5, est = true }, 2592, price) }, { 200, "market" })
  eq({ C.Value({ o = "unknown", n = 1, est = true }, 2592, price) }, { 40, "market" })
  eq({ C.Value({ o = "mail", n = 1 }, 2592, price) }, { 40, "market" })
  eq({ C.Value({ o = "crafted", n = 1 }, 2592, price) }, { 40, "market" })  -- made before costs were kept
  eq({ C.Value({ o = "unknown", n = 2, est = true }, 9999, price) }, { 0, "unpriced" })
  eq({ C.Value({ o = "unknown", n = 2, est = true }, 2592, nil) }, { 0, "unpriced" })
end)

test("craft: a pool fills the product per unit and carries the flags", function()
  local p = C.New(10)
  C.Use(p, 2996, { { o = "crafted", n = 4, mc = 180 } }, price)
  C.Use(p, 2318, { { o = "bought", n = 1, cost = 50 }, { o = "unknown", n = 1, est = true } }, price)
  local extra, b = C.Fill(p, 1)
  eq(extra, { mc = 720 + 50 + 0, mun = true })
  eq(b.mats[1], { id = 2996, n = 4, copper = 720, how = "crafted" })
  eq(b.mats[2], { id = 2318, n = 2, copper = 50, how = "mixed" })
  truthy(C.Empty(p))
end)

test("craft: an estimated crafted material makes the product estimated", function()
  local p = C.New(10)
  C.Use(p, 2996, { { o = "crafted", n = 2, mc = 10, mest = true } }, price)
  eq((C.Fill(p, 2)), { mc = 10, mest = true })
end)
```

- [ ] **Step 2: Run them to verify they fail**

Run: `lua tests/run.lua test_craft`
Expected: FAIL (`Coffer/Craft.lua` missing).

- [ ] **Step 3: Implement `Coffer/Craft.lua`**

Pure, no WoW calls; `mc = math.floor(pool.cost / n)`. An `est` entry is free only with `loot = true`, whatever its guessed origin.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass, `load: every file the toc lists exists` included.

- [ ] **Step 5: Commit**

```bash
git add Coffer/Craft.lua Coffer/Coffer.toc tests/test_craft.lua tests/fake_wow.lua tests/run.lua
git commit -m "Craft: value a craft's materials by what they cost, free drops, market price for the rest"
```

---

### Task 6: Crafts take their materials from the bags

**Files:**
- Modify: `Coffer/Events.lua` (`UNIT_SPELLCAST_SUCCEEDED` starts `state.craft`; `state.craftMade`)
- Modify: `Coffer/Bags.lua` (`Bags.Decreases`, `Bags.CraftUse`, `Bags.Update`, `Bags.Pickup` step 2)
- Modify: `Coffer/Tally.lua` (`Tally.Add` merge test)
- Modify: `Coffer/Core.lua` (`InitDB`: `crafts = {}`)
- Test: `tests/test_events.lua`, `tests/test_tally.lua`

**Interfaces:**
- Consumes: `Craft.New/Use/Fill/Empty` (Task 5), `ns.Prices and ns.Prices.Value` as `price`.
- Produces:
  - crafted tally entries with `mc`, `mest`, `mun`; `mp = true` while the cost is pending.
  - `db.crafts[productID] = breakdown` (Task 5's shape plus `t = epoch`), the last craft of that item.
  - `Bags.Decreases(prev, cur) -> { [id] = n }`.

- [ ] **Step 1: Write the failing tests**

```lua
test("events: a crafted item carries the cost of the bought materials it used", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  -- fake ITEMS gains 2320 Coarse Thread, 2592 Wool Cloth, 2997 Bolt of Woolen Cloth, 4313 Red Woolen Boots
  w.merchant[1] = { id = 2320, price = 100, stack = 1 }
  w:fire("MERCHANT_SHOW"); w:buy(1); w:fire("MERCHANT_CLOSED")
  w:add(2318, 2)                                           -- guessed: market price, none in the test
  w:fire("TRADE_SKILL_SHOW")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2963)
  w:remove(2320, 1, false); w:remove(2318, 2, false); w:add(4470, 1)   -- one bag update
  local e = w:char().tally.bags[4470][1]
  eq({ e.o, e.mc, e.mun, e.cost }, { "crafted", 100, true, nil })
  eq(w:db().crafts[4470].mats[1], { id = 2320, n = 1, copper = 100, how = "bought" })
  eq(w:char().tally.bags[2320], nil)
end)

test("events: materials shown after the product still cost the product (Create All)", function()
  -- as above, but w:add(4470, 1) first, then w:remove(2320, 1) in a second bag update 0.3 s later:
  -- the entry ends with mc = 100 and no mp; a third update after the window changes nothing.
end)

test("events: a chained craft carries the intermediate's cost", function()
  -- buy 3x 2592 Wool Cloth at 30 each (merchant), craft 2997 Bolt (mc 90), craft 4470 from the
  -- bolt + 2320 bought at 100: mc 190, db.crafts[4470].mats has { id = 2997, how = "crafted" }.
end)

test("events: a craft that never shows its materials keeps no cost", function()
  -- product added with mp, window passes, next craft cast: the first entry has mc nil and mp nil.
end)

test("events: items from a loot window are marked as drops", function()
  -- a loot window with an unreadable source (guid nil) holding 2318: the tally entry has loot = true
  -- (and est from the item-type guess); a bag increase with no context has no loot field.
end)

-- test_tally.lua
test("tally: crafted entries merge only with the same material cost, never while pending", function()
  -- Add two crafted entries mc 100 and mc 100 -> one entry n 2; a third mc 90 -> new entry;
  -- an entry with mp = true -> its own entry, and the next mc 100 entry does not merge into it;
  -- entries differing only in loot stay apart.
end)
```

Write the outlined tests with real `eq` assertions on the values in their comments.

- [ ] **Step 2: Run them to verify they fail**

Run: `lua tests/run.lua`
Expected: the new tests FAIL (`mc` nil).

- [ ] **Step 3: Implement**

`UNIT_SPELLCAST_SUCCEEDED`, where it sets `craftAt`: first finish a pending product from the last craft (its `mp` entries lose `mc` and `mp`), then `state.craft = Craft.New(now())`. `Bags.Update` (not at the bank; after `Bags.Settle` returned false): with `char.bagCounts` and `craftAt` within `CAST_WINDOW`, `Bags.CraftUse(char, Bags.Decreases(char.bagCounts, bags))` before the pickup loop. `CraftUse` takes each decrease with `Tally.Take(char, "bags", id, n)` into the pool, then, when `state.craftMade` is set and the pool has materials, fills the pending product: its `mp` entries in `char.tally.bags[id]` get `mc`/`mest`/`mun`, `db.crafts[id]` the breakdown. `Bags.Pickup` step 2: a pool with materials fills the product (extra merged into the added entry) and writes `db.crafts`; an empty pool adds the product with `mc = 0, mp = true` and sets `state.craftMade = { id, n }`. `Tally.Add` merges only when `mc`, `mest`, `mun`, `loot` are equal and neither entry has `mp`. `Bags.Pickup` step 1 (a loot window held the item) adds `loot = true`. Probe line at fill: `craft: item %s x%d cost %d%s from %d materials` (and `craft: item %s x%d, no materials seen` when a pending product loses its cost).

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass, including the existing "crafted item within 1s of an own tradeskill cast".

- [ ] **Step 5: Commit**

```bash
git add Coffer tests
git commit -m "Crafting: the materials a craft used are taken from the tally and priced into the product"
```

---

### Task 7: Sales of crafted and bought items carry cost and prices

**Files:**
- Modify: `Coffer/Money.lua` (`fromEntries`)
- Modify: `Coffer/Bags.lua` (`Bags.MarkWorn`)
- Modify: `Coffer/Sessions.lua` (`add` returns the cell; `Record` adds `k` and `p`; `Compact` merges them)
- Modify: `Coffer/Query.lua` (`earnedRows` items)
- Test: `tests/test_money.lua`, `tests/test_sessions.lua`, `tests/test_query.lua`, `tests/test_events.lua`

**Interfaces:**
- Consumes: entry fields `mc`, `mest`, `mun`, `mp`, `cost`, `p`.
- Produces:
  - sale record fields `cost` (copper for its `n`), `costEst`, `p` (listed price).
  - activity cell `{ copper, n, k = { n, c, g, e }, p = { [unitCopper] = units } }`; `Sessions.MergeCell(dst, src)`.
  - `Query.View(...).earned[i].items[j]` gains `costed`, `cost`, `costGross`, `costEst`, `prices` (map).

- [ ] **Step 1: Write the failing tests**

```lua
-- test_money.lua
test("money: a crafted sale credits the profit and carries its cost", function()
  local char = {}
  T.Add(char, 4313, { o = "crafted", n = 2, mc = 1736, mest = true, s = 1 })
  T.List(char, 4313, "Red Woolen Boots", 2, 2293)
  local r = attr(4360, { kind = "mail", invoice = { name = "Red Woolen Boots", count = 2, gross = 4586, cut = 226, deposit = 0 } }, char)
  eq({ r[1].o, r[1].cost, r[1].profit, r[1].costEst, r[1].p }, { "crafted", 3472, 4360 - 3472, true, 2293 })
end)

test("money: a crafted sale with no material cost is credited whole", function()
  -- entry { o = "crafted", n = 1 } sold at the vendor for 50: profit nil, cost nil, d 50.
end)

test("money: worn crafted gear sold later is Gear resold at the full price", function()
  -- entry { o = "crafted", n = 1, mc = 1736, worn = true } sold at the vendor for 300:
  -- o "gear", d 300, profit nil, cost nil.
end)

-- test_events.lua
test("events: crafted gear you wore is marked worn", function()
  -- a crafted 4313 entry with mc 1736 in the bags; w:equip(4313, 8) then w:unequip(8):
  -- the entry has worn = true. A crafted entry with no mc is not marked.
end)

-- test_sessions.lua
test("sessions: costed AH sales keep cost, gross and each price; compaction keeps them", function()
  -- Record two AH sale records of item 4313: { d = 2375, n = 1, o = "crafted", cost = 1736,
  -- profit = 639, ch = "ah" } and { d = 2180, n = 1, ... cost = 1736, profit = 444, costEst = true }:
  -- cell = { 1083, 2, k = { n = 2, c = 3472, g = 4555, e = true }, p = { [2375] = 1, [2180] = 1 } };
  -- after Sessions.Compact moves the session to db.days, the day's cell is the same.
  -- A 13th distinct price adds to copper and n but not to p.
end)

-- test_query.lua
test("query: earned items carry costed units, cost, gross and prices", function()
  -- one session with the cell above: earned[1].items[1] has costed 2, cost 3472, costGross 4555,
  -- costEst true, prices { [2375] = 1, [2180] = 1 }, copper 1083, n 2.
end)

-- test_events.lua
test("events: Swiss Miss's boots: bought materials, a craft, an AH sale, the profit in Crafted", function()
  -- end-to-end: AH commodity buy of 2318 (Task 2 flow), craft 4470 from it (Task 6 flow), post,
  -- AUCTION_HOUSE_AUCTION_CREATED, a seller invoice mail taken: the Crafted row's copper is the
  -- profit, its item has costed 1 and the sale price.
end)
```

Write the outlined tests with real `eq` assertions on the values in their comments.

- [ ] **Step 2: Run them to verify they fail**

Run: `lua tests/run.lua`
Expected: the new tests FAIL.

- [ ] **Step 3: Implement**

`Bags.MarkWorn` marks entries with `cost` or `mc`; `fromEntries` gives any worn entry with `cost` or `mc` the `gear` origin at the full price (today's bought-gear rule). Bought entries also get `r.cost = e.cost * e.n`; a crafted entry with `mc` and no `mp` gets `r.cost = e.mc * e.n`, `r.profit = share - r.cost`, `r.costEst = (e.mest or e.mun) or nil`; any entry's `p` is copied. `Sessions.Record`: after crediting, a record with `cost` adds to the cell's `k` (`n`, `c = cost`, `g = d`, `e` once any is estimated); an item sale with `n > 0` on channel `ah` or `vendor` adds `floor(d / n)` to `p` (only an existing key, or a new one while there are fewer than 12). `Compact`'s merge uses `MergeCell` for activity cells. `earnedRows` sums `k` into `costed`, `cost`, `costGross`, `costEst` and merges `p` into `prices`.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Coffer tests
git commit -m "Sales of crafted items credit the profit and keep cost, gross and every price"
```

---

### Task 8: The window shows cost and profit per craft

**Files:**
- Modify: `Coffer/UI.lua` (`mergeRows` merges the Task 7 item fields; `UI.Lines` adds detail lines; `UI.CostText(item)`; `UI.ItemTip(line, db, char, nameOf)`; list rows for `detail`; item tooltip)
- Test: `tests/test_ui.lua`

**Interfaces:**
- Consumes: earned item fields (Task 7), `db.crafts` (Task 6), `Tally.ListedPrice`.
- Produces:
  - `UI.CostText(item) -> string|nil` (nil when `costed` is 0).
  - `{ kind = "detail", text, indent = 2 }` lines after the item they describe.
  - `UI.ItemTip(line, db, char, nameOf) -> { { text, r, g, b } }`.

- [ ] **Step 1: Write the failing tests**

```lua
test("ui: a costed item reads sold, cost and profit each", function()
  local it = { itemID = 4313, n = 5, costed = 5, cost = 8680, costGross = 11005, costEst = true }
  eq(UI.CostText(it), "each: sold 22s 01c · cost ~17s 36c · profit +4s 65c")
  it.n = 7
  eq(UI.CostText(it), "each: sold 22s 01c · cost ~17s 36c · profit +4s 65c · cost unknown for 2")
  eq(UI.CostText({ itemID = 1, n = 3, costed = 0 }), nil)
end)

test("ui: an expanded Crafted row puts the cost line under its item", function()
  -- view with one crafted row, one costed item: lines = origin, item, detail (indent 2).
end)

test("ui: a loss reads as a minus profit and the row has no bar", function()
  -- UI.CostText with cost above gross -> "profit -1s 00c"; UI.Bars on a negative origin row: frac 0.
end)

test("ui: the item tooltip lists prices, the last craft and what is still listed", function()
  -- line { itemID = 4313, prices = { [2375] = 2, [2180] = 3 }, costed = 5, cost = 8680, costGross = 11005 },
  -- db.crafts[4313] = { n = 1, cost = 1736, mats = { { id = 2997, n = 4, copper = 720, how = "crafted" } } },
  -- char with 3 listed at 2293: texts in order "Sold for: 23s 75c ×2, 21s 80c ×3",
  -- "One craft used:", "4× Bolt 1s 80c each (crafted)", "Cost per craft ~17s 36c · profit +4s 65c each, +23s 25c total",
  -- "Still listed: 3 at 22s 93c". nameOf(2997) returns "Bolt".
end)
```

Write the outlined tests with real `eq` assertions on the values in their comments.

- [ ] **Step 2: Run them to verify they fail**

Run: `lua tests/run.lua test_ui`
Expected: FAIL.

- [ ] **Step 3: Implement**

Each = `floor(costGross / costed)` and `floor(cost / costed)`, profit their difference, signed with `UI.Signed`; `~` before the cost when `costEst`. Prices are listed highest first. The frame draws `detail` lines small and grey, without a bar, icon or money; the item tooltip appends `UI.ItemTip` after the game's lines, with `nameOf` from the frame's `itemText`. The how words: bought, vendor and AH both read "bought"; `market` reads `~market`; `unpriced`, `free`, `crafted`, `mixed` as they are.

- [ ] **Step 4: Run the tests**

Run: `lua tests/run.lua`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add Coffer/UI.lua tests/test_ui.lua
git commit -m "Window: sold, cost and profit per craft under each crafted or flipped item; prices and the last craft in its tooltip"
```

---

### Task 9: Changelog, README and the in-game check list

**Files:**
- Modify: `CHANGELOG.md`, `README.md`, `docs/superpowers/specs/2026-12-18-craft-profit-design.md` (status line)

- [ ] **Step 1:** Changelog entries under the unreleased heading: crafting profit, Spent detail, AH purchases by item, deposits per auction, cancelled auctions keep their origin. README: one line each under what Coffer shows (crafting profit per craft; Spent broken down).
- [ ] **Step 2:** Run `lua tests/run.lua` and `wsl -e lua5.1 tests/run.lua`; both end `0 failed`.
- [ ] **Step 3:** Commit `Changelog and README: crafting profit and Spent detail`.
- [ ] **Step 4:** Push the branch and open the pull request with base `feat/multi-client`; its body lists the in-game checks from the spec.
