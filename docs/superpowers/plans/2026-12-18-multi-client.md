# Coffer on every client: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One Coffer that loads and tracks gold correctly on Retail, Mists Classic, Classic Era, TBC Anniversary and WoW Forever, including each client's own money flows and items moved through the warband bank.

**Architecture:** One TOC lists every client's Interface number; Coffer detects at run time what each client has (it already reads every game function through `E.api` and `ask()`). New money flows follow Coffer's two existing patterns: an open NPC window sets a context (`OPEN` table in Events.lua), and a hook on a client function opens a short time window (like `TakeTaxiNode` → `state.taxiAt`). The tests gain a fake profile per client.

**Tech Stack:** Lua 5.1 (game) / 5.4 (local tests), `lua tests/run.lua`, GitHub Actions, BigWigs packager.

**Spec:** `docs/superpowers/specs/2026-12-18-multi-client-design.md`

## Global Constraints

- Code and tests stay Lua 5.1-valid: no `//`, `<<`, `&`, `goto`, `table.unpack`, `read("a")`.
- Every game read goes through `E.api` and `ask()`/`plain()` (Events.lua); a secret value is nil. Coffer's own logic is never wrapped in pcall; hooks run through `E.RunHook`.
- Interface line: `## Interface: 11509, 16001, 20506, 50504, 120107, 120200`.
- Forever tracking changes only where a money-flow-table flow exists on Forever (warband bank, guild bank, crafting orders, barber, transmog, Black Market). Every other existing test keeps its meaning.
- Guild bank: gold is a transfer; items are not followed.
- Work on branch `feat/multi-client`; one PR to `main` at the end (the ruleset requires PRs). Commit messages are one line (`git commit -m "..."`): a hook blocks heredocs and multi-line messages.
- Run both suites before every commit: `lua tests/run.lua` and `MSYS_NO_PATHCONV=1 wsl -d Ubuntu -- bash -c "cd /mnt/c/Users/Chris/Documents/GitHub/Coffer && lua5.1 tests/run.lua"`. Expected last line of each: `N passed, 0 failed`.
- Each task adds its player-facing change as one line under `### Unreleased` in CHANGELOG.md.

## Review Focus

1. A client lacks something Coffer hooks or reads (no `C_AuctionHouse` posting on Era/TBC, no `C_Bank` on Mists, no compartment): Coffer must load and wire with no Lua error and simply skip it. Test: Task 1 "clients: wiring hooks only what each client has".
2. Retail hands back a secret spell ID or loot link: it is treated as unknown, never stored or compared. Test: Task 1 "clients: retail secret values are ignored".
3. A bank-gold hook is followed by an unrelated money change after its window (e.g. a repair a few seconds later): only the change inside the window is a transfer. Test: Task 6 "bank gold: a change after the window is not a transfer".
4. An Era/TBC multi-stack post stops part-way (`AUCTION_MULTISELL_FAILURE`): only the stacks actually created stay listed. Test: Task 5 "legacy AH: a failed multi-stack post lists only what went up".
5. The warband bank can't be read (bank closed, or the client returns nothing): the warband pool is left alone, not wiped. Test: Task 9 "warband items: an unreadable warband bank leaves the pool alone".

---

### Task 1: Client profiles and wiring from `E.api`

**Files:**
- Modify: `tests/fake_wow.lua`, `Coffer/Events.lua` (`E.Wire`), `Coffer/Hooks.lua` (last line)
- Create: `tests/test_clients.lua`; add `"test_clients"` to `FILES` in `tests/run.lua`

**Interfaces:**
- Produces: `client_api(name)` (global in fake_wow.lua) → table of game globals that client has, as inert stubs: `name` ∈ `"forever"`, `"retail"`, `"mists"`, `"era"`, `"tbc"`.
  - all: `CreateFrame`, `hooksecurefunc`, `C_Container.UseContainerItem`, `BuyMerchantItem`, `PickupMerchantItem`, `RepairAllItems`, `TakeInboxMoney`, `TakeInboxItem`, `AutoLootMailItem`, `SetSendMailMoney`, `SendMail`, `TakeTaxiNode`, `ChatFrame_AddMessageEventFilter`
  - forever, retail: `C_AuctionHouse.{PostItem,PostCommodity,ConfirmPostItem,ConfirmPostCommodity}`, `C_MerchantFrame.SellAllJunkItems`, `C_Bank.{DepositMoney,WithdrawMoney}`, `C_CraftingOrders.{PlaceNewOrder,FulfillOrder}`, `Enum.BankType = { Character = 0, Guild = 1, Account = 2 }`, `Enum.BagIndex.AccountBankTab_1 = 12` … `_5 = 16`, `DepositGuildBankMoney`, `WithdrawGuildBankMoney`
  - retail only: `issecretvalue`
  - mists: `C_AuctionHouse.*` (as above), `DepositGuildBankMoney`, `WithdrawGuildBankMoney`
  - era: `PostAuction`, `GetAuctionSellItemInfo`
  - tbc: era's set plus `DepositGuildBankMoney`, `WithdrawGuildBankMoney`
- Produces: `new_world({ client = name })` merges `client_api(name)` into the fake's `api` for keys the fake does not already define. With no `client` the fake is exactly today's (existing tests unchanged).
- Produces: `E.Wire()` reads `CreateFrame`, `hooksecurefunc`, `C_Container`, `C_MerchantFrame`, `C_AuctionHouse`, `ChatFrame_AddMessageEventFilter` from `E.api` (the game's `_G` in game). Hooks.lua's last line becomes `if E.api.CreateFrame then E.Wire() end`.
- Produces: `E.HOOK_TARGETS` in Events.lua, the list Wire hooks: entries `{ owner = "C_Bank", name = "DepositMoney" }`, with `owner` omitted for a global function (`{ name = "SendMail" }`). The hook handler is `hooks[name]`. Later tasks append to it.

- [ ] **Step 1: Write the failing tests** in `tests/test_clients.lua`:

```lua
require("fake_wow")
local CLIENTS = { "forever", "retail", "mists", "era", "tbc" }

-- Wire against a client's globals; returns the set of "owner.name" it hooked.
local function wired(client)
  local w = new_world({ client = client })
  local hooked = {}
  w.api.hooksecurefunc = function(tbl, name)
    for k, v in pairs(w.api) do if v == tbl then hooked[k .. "." .. name] = true end end
    if tbl == w.api then hooked[name] = true end
  end
  w.api.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
  w.ns.Events.Wire()
  return hooked
end

test("clients: wiring hooks only what each client has", function()
  for _, c in ipairs(CLIENTS) do wired(c) end -- no error anywhere
  local era, retail, mists = wired("era"), wired("retail"), wired("mists")
  truthy(era.PostAuction and not era["C_AuctionHouse.PostItem"], "era: legacy posting")
  truthy(retail["C_AuctionHouse.PostItem"] and not retail.PostAuction, "retail: modern posting")
  truthy(not mists["C_Bank.DepositMoney"], "mists has no warband bank")
end)

test("clients: a vendor sale records on every client", function()
  for _, c in ipairs(CLIENTS) do
    local w = new_world({ client = c, money = 0 })
    w:login(); w:add(2589, 5)
    w:fire("MERCHANT_SHOW"); w:sell(2589); w:fire("MERCHANT_CLOSED")
    eq(w:events("vendor")[1].d, 65, c)
  end
end)

test("clients: retail secret values are ignored", function()
  local w = new_world({ client = "retail", money = 0 })
  local SECRET = {}
  w.api.issecretvalue = function(v) return v == SECRET end
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, SECRET)
  w.loot = { { id = 765, n = 2, guid = SECRET } }
  w:fire("LOOT_READY", false); w:add(765, 2); w:fire("LOOT_CLOSED")
  eq(w:char().tally.bags[765][1].est, true, "unreadable source: a guess, no error")
end)
```

- [ ] **Step 2: Run** `lua tests/run.lua test_clients`. Expected: FAIL (`client_api` / `client` unknown; Wire reads `_G`).
- [ ] **Step 3: Implement** `client_api(name)` and `opts.client` in fake_wow.lua; `E.HOOK_TARGETS` and `E.api` reads in `E.Wire`; Hooks.lua's last line. Wire iterates `E.HOOK_TARGETS` with its existing `hook(tbl, name)` helper; keep the single `UseContainerItem` special case.
- [ ] **Step 4: Run** both suites. Expected: all pass.
- [ ] **Step 5: Commit** `git commit -m "Client profiles in the test fake; Wire reads the game through E.api"`

### Task 2: TOC, interface bump, docs

**Files:**
- Modify: `Coffer/Coffer.toc`, `tests/test_load.lua`, `.github/workflows/update-interface.yml`, `README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`

- [ ] **Step 1: Test.** In test_load.lua "load: toc has Snag and 16001" (rename to "load: toc lists every client"): `eq(meta["Interface"], "11509, 16001, 20506, 50504, 120107, 120200")`.
- [ ] **Step 2: Run** `lua tests/run.lua test_load`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - TOC `## Interface:` line as in Global Constraints.
  - update-interface.yml: replace the Forever-only step with `p3lim/toc-interface-updater@v4` (`flavor:` forever, mists, retail, classic-era flavor, tbc-anniversary flavor; `ptr: true`), as Drink's workflow does. Take the Era and TBC flavor names from the updater's README (Snag's `update-interface.yml` is the working reference). Keep the `peter-evans/create-pull-request@v8` step and add Drink's "Run tests on the PR" step and its `actions: write` permission. Update the file's top comment.
  - README "Version Support": Retail (Midnight), Mists of Pandaria Classic, Classic Era (also Hardcore and Season of Discovery), Burning Crusade Anniversary and World of Warcraft: Forever. Install section: any client's `Interface\AddOns`. Remove "the addon compartment" as the only alternative way in: the compartment exists on Retail and Forever.
  - CONTRIBUTING: dev install via a junction into each client's AddOns folder (`_retail_`, `_classic_`, `_classic_era_`, `_anniversary_`, `_forever_`); the daily bump covers all five.
  - CHANGELOG: `- Works on Retail, Mists of Pandaria Classic, Classic Era (with Hardcore and Season of Discovery) and Burning Crusade Anniversary, as well as WoW Forever`
- [ ] **Step 4: Run** both suites; also `node build.js` and check `build/release.json` lists flavors classic, bcc, forever, mists and mainline. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "One TOC for Retail, Mists, Classic Era, TBC Anniversary and Forever"`

### Task 3: Probe shows every spell cast

**Files:**
- Modify: `Coffer/Events.lua` (`handlers.UNIT_SPELLCAST_SUCCEEDED`, `handleLoot`, `state`)
- Test: `tests/test_events.lua`

**Interfaces:**
- Produces: `state.lastCast = { id = number, name = string|nil, at = number }`, set on every player cast (recognised or not). `state.lastSpell` keeps its meaning.

- [ ] **Step 1: Write the failing test** "events: probe names every cast and the loot line shows the last one":

```lua
local w = new_world({ money = 0 })
w.api.C_Spell = { GetSpellName = function(id) return id == 366252 and "Herbalism" or nil end }
w:login(); w.ns.state.probe = true
w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 366252)
w.loot = { { id = 765, n = 1, guid = "GameObject-0-1" } }
w:fire("LOOT_READY", false)
local p = w:db().probe
truthy(p[#p - 1]:find("cast 366252 Herbalism", 1, true), "cast line")
truthy(p[#p]:find("cast=366252 Herbalism", 1, true), "loot line names the last cast")
```

- [ ] **Step 2: Run** `lua tests/run.lua test_events`. Expected: FAIL.
- [ ] **Step 3: Implement.** In UNIT_SPELLCAST_SUCCEEDED, after the secret check: set `state.lastCast` and `probe(string.format("cast %d %s -> %s", id, name or "?", kind or "-"))`. In handleLoot's probe line append `cast=<id> <name>` when `state.lastCast` is set (`cast=none` otherwise).
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Probe prints every spell cast, so gathering spells can be collected on each client"`

### Task 4: Gathering names in every language

**Files:**
- Modify: `Coffer/Origin.lua`, `Coffer/Events.lua` (UNIT_SPELLCAST_SUCCEEDED)
- Test: `tests/test_origin.lua`, `tests/test_events.lua`

**Interfaces:**
- Produces: `Origin.LearnNames(nameOf)` where `nameOf(spellID) -> string|nil`: adds `nameOf(id) → kind` for every ID in `SPELL_IDS` to the name table (English names stay). Idempotent.
- Consumes: Events' `spellName(spellID)`.

- [ ] **Step 1: Write the failing tests.**
  - test_origin.lua "origin: names learned from known spell IDs": `Origin.LearnNames(function(id) return id == 2366 and "Kräutersammeln" or nil end)`; `eq(Origin.SpellKind(999001, "Kräutersammeln"), "herb")`; `eq(Origin.SpellKind(999001, "Herb Gathering"), "herb")`.
  - test_events.lua "events: a gathering spell Coffer has no ID for is known by its translated name": fake `C_Spell.GetSpellName` returns "Bergbau" for 2575 and for 999002; login; cast 999002; loot ore (2770 is not in ITEMS: use 765 with `guid = "GameObject-0-1"`); `eq(w:char().tally.bags[765][1].o, "mining")`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** `Origin.LearnNames`; Events calls it once, lazily, on the first UNIT_SPELLCAST_SUCCEEDED (`spellName` needs the client's spell data).
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Recognise gathering spells by their name in the client's language"`

### Checkpoint A: in-game round 1 (Chris)

Merge nothing yet. Push the branch and ask Chris to junction it (or copy it) into all five clients and, on each, with `/coffer probe` on: log in, gather a few herbs, ore, skins and fish (where the character can), then `/reload` and send `CofferDB.probe` (or say "check Coffer" so it can be read from each client's SavedVariables). Tasks 5–9 don't depend on this; continue with them meanwhile. Task 10 waits for the lines.

### Task 5: Legacy auction house (Classic Era, TBC Anniversary)

**Files:**
- Modify: `Coffer/Hooks.lua`, `Coffer/Events.lua` (`E.HOOK_TARGETS`, `AUCTION_HOUSE_CLOSED`)
- Test: `tests/test_events.lua`

**Interfaces:**
- Produces: `hooks.PostAuction(startPrice, buyoutPrice, runTime, stackSize, numStacks)`; handlers `AUCTION_MULTISELL_UPDATE(created, total)`, `AUCTION_MULTISELL_FAILURE()`; `state.legacyPost = { id, stackSize, total, created }` while a multi-stack post runs.
- Consumes: `GetAuctionSellItemInfo()` → name (1st) … itemID (10th) (Blizzard_AuctionUI/Classic on `classic_era`); `ns.Tally.List`, `ns.Tally.Unlist`.

- [ ] **Step 1: Write the failing tests** (era profile; fake `GetAuctionSellItemInfo` returns `"Linen Cloth", nil, 5, …, 2589` for 10 returns):
  - "legacy AH: a post lists the stacks and its deposit is AH deposits": 10 Linen in bags; AUCTION_HOUSE_SHOW; `hooks.PostAuction(100, 200, 1, 5, 2)`; `eq(w:char().tally.listed[2589].entries[1].n, 10)`; listed price `p == 40` (buyout ÷ stackSize); `w:pay(-30)` → `eq(w:events("ahdeposit")[1].d, -30)`; a later seller-invoice mail for "Linen Cloth", count 5 → its `ah` record has `o` from the tally (not "unknown").
  - "legacy AH: a failed multi-stack post lists only what went up": PostAuction(…, 5, 2); `AUCTION_MULTISELL_UPDATE(1, 2)`; `AUCTION_MULTISELL_FAILURE()` → listed n == 5, the other 5 back in `tally.bags`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** PostAuction lists `stackSize × numStacks` at once (no AUCTION_HOUSE_AUCTION_CREATED on these clients) at price `floor(buyout / stackSize)` (or the start price when there is no buyout) and adds `numStacks` to `state.posts` (each stack is charged as it is created — confirm in Blizzard_AuctionUI.lua's multisell code and keep the test matching it). FAILURE unlists `(total − created) × stackSize` and takes the same number of uncharged posts back. Clear `state.legacyPost` on AUCTION_HOUSE_CLOSED. Add `{ name = "PostAuction" }` to `E.HOOK_TARGETS`.
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Classic Era and TBC Anniversary: auction posts, deposits and listings"`

### Task 6: Warband and guild bank gold are transfers

**Files:**
- Modify: `Coffer/Hooks.lua`, `Coffer/Events.lua` (`contextKind`, `buildCtx`, `E.HOOK_TARGETS`, `state`), `Coffer/Money.lua`, `Coffer/Query.lua` (`cashTotals`, `View`), `Coffer/UI.lua` (`UI.Footer`, `Labels`)
- Test: `tests/test_events.lua`, `tests/test_money.lua`, `tests/test_query.lua`, `tests/test_ui.lua`

**Interfaces:**
- Produces: hooks `DepositMoney(bankType, amount)` / `WithdrawMoney(bankType, amount)` on `C_Bank` (only `bankType == Enum.BankType.Account`) and globals `DepositGuildBankMoney(copper)` / `WithdrawGuildBankMoney(copper)` → `state.bankMoney = { at, ch }` with `ch` `"warband"` or `"guild"`. `BANK_MONEY_WINDOW = 3` s. `contextKind()` returns `"bankmoney"` inside the window (checked before the window flags); `ctx.bankCh = ch`; the money change clears `state.bankMoney`.
- Produces: `Money.Attribute` for `ctx.kind == "bankmoney"`: one record `{ cat = "transfer", ch = ctx.bankCh }` with the whole delta, either sign.
- Produces: `Query.View(...).transfersBy = { [ch] = { inC, outC } }` for every transfer channel; `Labels.transfers = { warband = "Warband bank", guild = "Guild bank" }`; `UI.Footer` transfers line: `"Transfers: in X / out Y"` followed, for each labelled channel present (warband then guild), by `" · Warband bank in A / out B"`.

- [ ] **Step 1: Write the failing tests.**
  - events "bank gold: warband deposit and withdrawal are transfers" (retail profile): `hooks.DepositMoney(2, 500)`; `w:pay(-500)` → one `transfer` record, `ch = "warband"`, d = -500; same for `WithdrawMoney` → +; `hooks.DepositMoney(0, 10)` (character bank type) then `w:pay(-10)` → `other`.
  - events "bank gold: guild bank withdrawal is a transfer, also in a group" (tbc profile, `IsInGroup` true): `hooks.WithdrawGuildBankMoney(700)`; `w:pay(700)` → transfer `ch = "guild"`, no mob coin.
  - events "bank gold: a change after the window is not a transfer": deposit hook; `w:wait(4)`; `w:pay(-20)` → `other`.
  - ui "footer: bank transfers are named": view with `transfersIn = 700, transfersOut = 500, transfersBy = { warband = { 0, 500 }, guild = { 700, 0 } }` → transfers line ends with `" · Warband bank in " .. Money(0) .. " / out " .. Money(500) .. " · Guild bank in " .. Money(700) .. " / out " .. Money(0)` (UI's own `Money` format).
  - The existing "a party member's coin share…" test stays as it is: guild-bank money with no hook is still Other.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** the hooks (add their targets to `E.HOOK_TARGETS`), the window, Money's branch, `transfersBy` in `cashTotals`/`View`, `Labels.transfers` and the Footer line.
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Warband and guild bank gold count as transfers"`. CHANGELOG: `- Gold moved to or from the warband bank or guild bank is a transfer, not spending or income`

### Task 7: Transmog, barber, reforging and the Black Market

**Files:**
- Modify: `Coffer/Events.lua` (`OPEN`, `CONTEXT_ORDER`, `NPC_CLOSE`), `Coffer/Money.lua` (`negativeCat`), `Coffer/UI.lua` (`Labels.spent`, `Labels.icons`)
- Test: `tests/test_events.lua`, `tests/test_money.lua`

**Interfaces:**
- Produces: contexts `transmog` (TRANSMOGRIFY_OPEN/CLOSE), `barber` (BARBER_SHOP_OPEN/CLOSE), `reforge` (FORGE_MASTER_OPENED/CLOSED), `blackmarket` (BLACK_MARKET_OPEN/CLOSE), appended to `CONTEXT_ORDER` after `"loot"` and to `NPC_CLOSE` (barber excepted: it is not an NPC window).
- Produces: spent categories `transmog`, `barber`, `reforge`; Black Market spending is `ahbuy`. Labels: "Transmog", "Barber", "Reforging". Icons: existing game icons present on every client (e.g. `INV_Chest_Cloth_17`, `INV_Misc_Comb_02`, `INV_Misc_Gem_01`); a missing icon falls back to the question mark already.

- [ ] **Step 1: Write the failing tests.** test_money: `negativeCat` via `Money.Attribute(-50, { kind = "transmog" })` → cat `transmog`; same for barber, reforge; `blackmarket` → `ahbuy`. test_events "spending at transmog, barber, reforge and Black Market windows": open each window, `w:pay(-n)`, close; assert each category once. Positive money at the Black Market (a mailed outbid refund is already `ahbuy` through the mail path) is not changed by this task.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** the OPEN entries, order, NPC_CLOSE, `negativeCat` branches and labels/icons.
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Transmog, barber, reforging and Black Market spending"`. CHANGELOG: `- Transmog, barber, reforging and Black Market spending get their own lines under Spent`

### Task 8: WoW Token and crafting orders

**Files:**
- Modify: `Coffer/Events.lua`, `Coffer/Hooks.lua`, `Coffer/Money.lua`, `Coffer/UI.lua` (`Labels.spent`, `Labels.channels`, icons)
- Test: `tests/test_events.lua`, `tests/test_money.lua`

**Interfaces:**
- Produces: `state.tokenAt` set by TOKEN_BUY_CONFIRM_REQUIRED and TOKEN_BUY_RESULT; `TOKEN_WINDOW = 5` s; a negative change inside it → spent `token` ("WoW Token").
- Produces: a mailed WoW Token sale (subject matches the client's token-sold mail subject global string, through `subjectIs`) → queued mail with `token = true` → `{ cat = "token" }` positive: Other income, channel label "WoW Token". Find the global string's name in the `live` branch's GlobalStrings.lua (`grep -i "token" | grep -i "sold"`) and use that exact name in code and test.
- Produces: hook `C_CraftingOrders.PlaceNewOrder` → `state.orderAt`; `ORDER_WINDOW = 5` s; negative change inside it → spent `craftorder` ("Crafting orders"). Hook `C_CraftingOrders.FulfillOrder` and CRAFTINGORDERS_FULFILL_ORDER_RESPONSE → `state.fulfillAt`; a positive change inside `ORDER_WINDOW` → `{ cat = "craftorder", ch = "commission", o = "crafted" }` (Earned: Crafted, counts toward gold per hour; channel label "crafting orders"). A commission that arrives by mail instead is matched by the crafting-order mail subject global string the same way (find its name in GlobalStrings.lua). A refunded order commission (mail) → `{ cat = "craftorder" }` positive (Other income, channel "crafting order refunds").

- [ ] **Step 1: Write the failing tests** (retail profile): token buy (CONFIRM_REQUIRED, `w:pay(-2500000)`) → `token`; token-sold mail taken → +, cat `token`, in the session's `activity.income.token`; PlaceNewOrder hook + `w:pay(-12000)` → `craftorder`; FulfillOrder hook + `w:pay(9000)` → record `o = "crafted"`, `ch = "commission"`, and `w:session().activity.crafted.commission` holds 9000; mists profile has none of these and a money change there is still `other`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**; add `{ owner = "C_CraftingOrders", name = "PlaceNewOrder" }` and `{ owner = "C_CraftingOrders", name = "FulfillOrder" }` to `E.HOOK_TARGETS`.
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "WoW Token and crafting orders"`. CHANGELOG: `- WoW Token purchases and sales, crafting-order fees and crafting-order commissions (under Crafted)`

### Task 9: Items keep their origin through the warband bank

**Files:**
- Modify: `Coffer/Bags.lua`, `Coffer/Events.lua` (`bankChanged`), `tests/fake_wow.lua` (warband containers)
- Test: `tests/test_events.lua`

**Interfaces:**
- Produces: `Bags.AccountIDs(api) -> { bagID… }` from `Enum.BagIndex.AccountBankTab_1` … `_5` (empty when absent).
- Produces: `db.warband` = `{ [itemID] = entries }` (tally-shaped, like `db.transit[key]`) and `db.warbandCounts` = last seen warband contents.
- Produces: `Bags.AtBank(char)`: the whole bank-open update, called from `Bags.Update` (replacing its `st.context.bank` block) and from `bankChanged`. It counts own = bags + character bank and warband = `Bags.Count(Bags.AccountIDs(api))`; for each item, `min(own decrease, warband increase)` moves char → pool and `min(warband decrease, own increase)` moves pool → char (`ns.Tally.Give`); then stores `char.bagCounts`, `char.bankCounts`, `db.warbandCounts` and reconciles the pool against the warband counts (`ns.Tally.Reconcile` on `{ tally = { bags = db.warband, listed = {} } }` with `ns.Events.guess`). When the warband count is nil, nothing touches the pool.
- Fake: `w.warband = opts.warband or {}` (slot → `{ id, n }`, shared between worlds when passed in) served by `C_Container` for bag 12 when `opts.client` is retail or forever; `w:deposit(id, n)` / `w:withdraw(id, n)` move between `w.bag` and `w.warband` and fire `BAG_UPDATE_DELAYED`.

- [ ] **Step 1: Write the failing tests** (retail profile):
  - "warband items: herbs deposited by one character keep their origin for another": character A loots 5 Silverleaf from a herb node (gathering cast 2366), BANKFRAME_OPENED, `w:deposit(765, 5)`, BANKFRAME_CLOSED; switch to character B in the same db (`new_world({ client = "retail", db = w:db(), name = "Banky", warband = w.warband })`), BANKFRAME_OPENED, `w:withdraw(765, 5)`, BANKFRAME_CLOSED; sell at a merchant → vendor record `o = "herbing"`, `s` = A's session id, no `est`.
  - "warband items: a reconcile drops pool items no longer there": pool holds 5; the warband shows 2 at the next bank visit → pool holds 2.
  - "warband items: an unreadable warband bank leaves the pool alone": `C_Container.GetContainerNumSlots` returns nil for bag 12 → pool unchanged.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** `Bags.AccountIDs`, `Bags.AtBank`, the pool, and the fake's warband.
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Items keep their origin through the warband bank"`. CHANGELOG: `- Items moved through the warband bank keep the activity and session they came from`

### Task 10: Gathering spell IDs from round 1 (after Checkpoint A)

**Files:**
- Modify: `Coffer/Origin.lua` (the `add(...)` lists), `tests/test_origin.lua`

- [ ] **Step 1: Test.** For each client's new IDs from Chris's probe lines (`cast <id> <name> -> -` printed just before a gathering loot): `eq(Origin.SpellKind(<id>), "<kind>")`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement:** append the IDs to the matching `add("herb"|"mine"|"skin"|"fish"|"open", {...})` call, one comment per client naming where they came from.
- [ ] **Step 4: Run** both suites. Expected: pass.
- [ ] **Step 5: Commit** `git commit -m "Gathering spell IDs for Retail, Mists, Classic Era and TBC Anniversary"`

### Checkpoint B: in-game round 2 (Chris) and the PR

Open the PR `feat/multi-client` → `main`. Ask Chris to run the spec's "Round 2 checklist" on all five clients with the branch installed, then "check Coffer" on each so the saved data can be read. Fix what it finds in this branch (each fix: failing test first). Merge only when Chris says so.
