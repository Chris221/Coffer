# Coffer on Retail, Mists Classic and Classic Era: design

Date: 2026-12-18. Status: for Chris's approval.

## Intent

Coffer runs only on WoW Forever today. Chris wants it on every client he plays or that Coffer's
look-alike competitor (Coffers) covers: **Retail (Midnight), Mists of Pandaria Classic, Classic
Era and Burning Crusade Anniversary**, alongside Forever. (TBC Anniversary was added on
2026-12-18 after Chris installed it; Classic Era's client also runs Hardcore and Season of
Discovery, which come along for free.) The point is for Coffer to be as accurate on each client as it is on
Forever, not merely to load there: a player on any client should be able to trust "herbing paid
X per hour". That includes the money each client has that Forever doesn't (or that Coffer doesn't
know yet): Chris chose to include those in this work rather than let them fall into "Other".

This ships in the next release together with the other planned work (settings panel, resizable
window, transaction log, AH Sales tab, wealth graph, records, leaderboard, translations). This
document covers only the multi-client part.

## Goals

- One Coffer download that loads and tracks correctly on Retail 12.x, Mists Classic 5.5.x,
  Classic Era 1.15.x, TBC Anniversary 2.5.x and Forever 1.60.x.
- Every money flow Coffer already understands on Forever is recognised the same way on each
  client: loot (mob, gathering, fishing, containers), vendor, repairs, mail (including Open All
  and auction invoices), auction posting/deposits/sales/purchases/refunds, trade, flights,
  training, quests, alt transfers, group coin shares.
- Each client's own money flows land in the right place (table below) instead of "Other".
- Gathering is recognised on every client and in every game language.
- Items keep their origin and session through the warband bank, as they already do through bags,
  the character bank and mail to alts (Chris's decision).
- Releases tag all five clients on CurseForge, Wago and WoWInterface, and the daily Interface
  bump covers all five.

## Non-goals

- Other flavors (Cataclysm Classic, Titan). Nobody tests there.
- Merging data across clients. Each client has its own WTF folder and so its own `CofferDB`;
  that stays as it is.
- Item upgrades, void storage, guild charters/tabards and similar one-off costs: they stay in
  "Other" spending.
- Item origins through the guild bank (Chris's decision). Other players take from it, so items
  deposited there leave Coffer's tracking; a guild-bank item later sold is an item-type estimate,
  as today.

## Anti-goals (would make this a failure even if it works)

- Any change to how Forever is tracked outside the money-flow table below. Forever is the client
  Chris plays daily. (My call, for Chris to check:) where Forever has one of the table's flows
  (warband bank, guild bank, crafting orders, barber, and transmog or the Black Market if
  present), it gets the same treatment as every other client, because the point is accuracy
  everywhere. That changes some Forever figures on purpose: a guild-bank withdrawal, today Other
  income and part of Cash in, becomes a transfer. Tests that pinned the old behavior (e.g. the
  coin-share test with the guild banker open, test_events.lua) change to the new rule; every
  other existing test keeps its meaning.
- Shipping a client that hasn't been checked in game. Chris tests each client before release;
  Classic Era needs reinstalling first.
- A Lua error on any client. Coffer must look things up before using them (feature detection),
  never assume.
- Breaking existing saved data (`CofferDB`).

## Constraints

- The game runs Lua 5.1; code and tests stay 5.1-valid (see CONTRIBUTING.md).
- Current Interface numbers: Retail 120107 (PTR 120200), Mists 50504, Classic Era 11509,
  TBC Anniversary 20506 (as in Snag_TBC.toc, kept current by Snag's daily bump), Forever 16001.
- Retail (Midnight) can hand addons "secret" values in some situations. Coffer already wraps
  loot reads in `plain()` (Events.lua); every new read of game data on Retail goes through the
  same guard.
- Releases use the BigWigs packager. It supports all four clients on CurseForge, Wago and
  WoWInterface (WoWInterface has 12.1.7, 5.5.4, 1.15.9 and 1.60.1; it lacks the 12.2.0 PTR,
  which it skips with a warning, as for Drink).

## What differs between the clients (checked against Blizzard's UI source, Gethe/wow-ui-source branches `live`, `classic`, `classic_era`, `classic_anniversary`, `forever`)

TBC Anniversary is not a column below: it behaves like Classic Era (its branch loads the legacy
Blizzard_AuctionUI, game type classic; no addon compartment, no `SellAllJunkItems`, no warband
bank, no crafting orders), plus a guild bank. Wherever the table says "Era", read "Era and TBC
Anniversary".

| Area | Forever | Retail | Mists | Era | Consequence |
|---|---|---|---|---|---|
| Auction house | modern (`C_AuctionHouse`) | modern | modern (Blizzard_AuctionHouseUI, game types cata/mists) | **legacy** (Blizzard_AuctionUI: `PostAuction(start, buyout, duration, stackSize, numStacks)`, `GetAuctionDeposit`) | Era needs its own posting path |
| Addon compartment | yes | yes | no | no | Minimap button is the way in on Mists/Era (already exists) |
| `C_MerchantFrame.SellAllJunkItems` | yes | yes | no | no | Hook already guarded |
| Warband bank gold (`C_Bank.DepositMoney/WithdrawMoney`, `ACCOUNT_MONEY`) | yes | yes | no | no | New transfer kind |
| Crafting orders (`C_CraftingOrders`) | yes | yes | no | no | New spent category and Crafted income |
| Reforging (`FORGE_MASTER_OPENED/CLOSED`, `C_Reforge`) | no | no | yes | (code present, not in game) | New spent category |
| Transmog, barber, Black Market, WoW Token, guild bank windows | present in all branches | | | | Feature-detect: use whatever the client has |
| `MenuUtil`, `Blizzard_Settings_Shared` | yes | yes | yes | yes | UI menus and the future settings panel work everywhere |

Gathering spells: Origin.lua knows only the classic-rank spell IDs (2366, 2575, 8613, 7620 …)
plus English spell names as a fallback. Retail and Mists use other gathering spell IDs, and the
English names fail on every non-English client. An unrecognised gathering spell falls back to
the loot source: herbs and ore from a node file under "Chests & containers" (GameObject GUID),
skins under "Mob drops" (Creature GUID). The probe can't help find the missing IDs yet: it
prints only the kind of a spell Coffer already recognised (`state.lastSpell.kind`), and
`UNIT_SPELLCAST_SUCCEEDED` never writes a probe line.

## Approaches considered

1. **One TOC for all four clients, with feature detection (chosen).** The TOC's `## Interface:`
   line lists all four numbers, as Drink does. Coffer checks what each client has at run time.
   Era's legacy auction house is just another set of hooks that only exist there. Coffer's
   `build.js` already reads several Interface numbers from one TOC and maps 11509 → classic,
   5050x → mists, 120xxx → mainline, 16001 → forever.
2. **One TOC per client** (`Coffer_Vanilla.toc`, `Coffer_Mists.toc`, …), as Snag does. Only worth
   it when clients need different file lists; Coffer's files are the same everywhere, so it would
   be four copies of one list to keep in step.
3. **Separate builds per client** (packager `@version-…@` blocks). Hides client differences in
   build-time text substitution that the tests can't see. Rejected.

## Design

### TOC, build and release

- `Coffer.toc`: `## Interface: 11509, 16001, 20506, 50504, 120107, 120200`. Nothing else in the TOC
  changes; `AddonCompartmentFunc` is simply ignored by clients without a compartment.
- `.github/workflows/update-interface.yml`: switch to the p3lim updater for all five flavors on
  the one TOC (as Drink does for forever, mists and retail), adding Classic Era and TBC
  Anniversary. The builder
  confirms the updater's flavor name for Era (Snag's workflow handles its `_Vanilla` TOC and is
  the reference) and that the Forever lookup still works.
- README "Version Support" lists the five clients. CurseForge/Wago/WoWInterface pick the game
  versions from the TOC; Chris adds the matching store categories by hand.

### Shared tracking on each client

Everything in the table's first rows is feature detection around code that exists today:

- **Era auction house.** Hook `PostAuction` when it exists. It does what `PostItem`/
  `PostCommodity` do on the modern AH today (Hooks.lua `postItem`/`postCommodity`): mark the
  next money drop at the auction house as a deposit, and move the posted stack(s) of the item in
  the sell slot into the listed tally so a later sale finds its origin. Quantity = stackSize ×
  numStacks. Era bids and buyouts (`PlaceAuctionBid`) are AH purchases, as now. Sale invoices,
  "A buyer has been found" lines, expired/cancelled mails and outbid refunds come by mail exactly
  as on Forever, so that code is shared.
- **Gathering everywhere.** First, make the probe able to collect them: with the probe on,
  every player `UNIT_SPELLCAST_SUCCEEDED` writes a probe line with the spell ID and name, and
  the loot line shows the most recent spell's ID and name even when Coffer doesn't recognise
  it. Then add each client's gathering spell IDs to Origin.lua's table from Chris's probe
  lines. Replace the English
  name table with names looked up at load time from the known IDs (`C_Spell.GetSpellName`, or
  `GetSpellInfo` where that is what the client has), so the name fallback works in every
  language. The GameObject-GUID check that already helps stays.
- **Secrets on Retail.** Any new value read from the game on Retail passes through `plain()`; a
  secret value is treated as unknown, never compared or stored.

### Client money flows

| Flow | Clients | Recognised by | Lands in |
|---|---|---|---|
| Warband bank gold deposit / withdrawal | Retail, Forever | hooks on `C_Bank.DepositMoney` / `C_Bank.WithdrawMoney` (account bank type), with the account banker window open | **Transfer** (like alts): out on deposit, in on withdrawal; not Earned, not Spent, not in gold/hour. Today a deposit shows as spending; this fixes Forever too |
| Guild bank gold deposit / withdrawal | Retail, Mists, TBC Anniversary, Forever if present | `GUILDBANKFRAME_OPENED/CLOSED` window plus hooks on the guild bank money functions | **Transfer**, labelled "Guild bank" |
| WoW Token bought with gold | Retail, Mists (where present) | TOKEN_BUY_CONFIRM_REQUIRED stores the guaranteed price; the first loss of exactly that price within 60 s (or before the AH closes) at the AH or with no window open (5 s rule when the price is unknown) | **Spent: WoW Token** |
| WoW Token sold for gold | Retail, Mists | the gold arrives (`TOKEN_AUCTION_SOLD`, mail) | **Other income**, labelled "WoW Token" (not an activity; out of gold/hour) |
| Crafting order placed (customer) | Retail, Forever | hook on `C_CraftingOrders.PlaceNewOrder`: commission plus fee | **Spent: Crafting orders** |
| Crafting order commission (crafter) | Retail, Forever | the commission payment for a fulfilled order | **Earned: Crafted** (an activity, counts toward gold/hour) |
| Transmog | Retail, Mists, Forever if present | money spent while `TRANSMOGRIFY_OPEN` | **Spent: Transmog** |
| Barber shop | all | money spent while the barber shop is open | **Spent: Barber** |
| Reforging | Mists | money spent while `FORGE_MASTER_OPENED` | **Spent: Reforging** |
| Black Market AH | Retail, Mists, Forever if present | money spent while the Black Market window is open; outbid refunds by mail | **Spent: AH purchases** / refunds back as AH refunds, as for the normal AH |

### Items through the warband bank (Retail, Forever)

Today `Bags.BankIDs` (Bags.lua) counts the bags and the character bank tabs but not the warband
bank tabs (`Enum.BagIndex.AccountBankTab_*`). An item a gatherer deposits there is dropped from
their tally at the next reconcile, and the character who later takes it out and sells it gets an
item-type guess with no session: "(est.)", credited to the selling session.

Instead, the warband bank becomes an account-level holding place, like the transit Coffer already
uses for items mailed to an alt: an item moved from a character's bags or bank into a warband tab
keeps its origin and session in an account-wide pool; when any of Chris's characters moves it
from the warband bank into their bags, it takes its origin and session from that pool. A sale
then credits the original gathering session, on whichever character sells it. The pool is
reconciled against the warband tabs' contents the way the bags are reconciled today, so items
that leave the warband bank some other way (another account's character, a sale from the bank
UI) are dropped from it rather than kept forever. Tests cover deposit, then withdraw on another
character, then a sale that credits the gatherer's session; and a reconcile that drops items no
longer there.

New spent categories get a label and an icon in UI.lua like the existing ones. New transfer
kinds show in the transfers line under the cards with their label.

### Tests

- `tests/fake_wow.lua` gains a client profile per client (era, tbc, mists, retail, forever =
  today's fake). A profile decides which APIs and events exist: e.g. era has `PostAuction` and no
  `C_AuctionHouse` posting, no `C_Bank`, no compartment, no `SellAllJunkItems`; retail has
  `C_Bank`, crafting orders and an `issecretvalue` that can mark values secret.
- Existing tests keep running on the Forever profile. New tests cover, per client where it
  applies: Era posting → deposit and listed stock → later mail sale finds the origin; gathering
  by each client's spell IDs and by a non-English spell name; each row of the money-flow table;
  a secret value on Retail is ignored, not stored; loading on every profile raises no error.
- CI stays one Lua 5.4 job and one Lua 5.1 job running the whole suite.

### In-game rounds (Chris, per client, with `/coffer probe` on)

(My call, for Chris to check.) Two rounds on each client. **Round 1, early**, as soon as the
first build loads on every client (probe changes, TOC, feature detection): log in, gather a few
herbs, ore, skins and fish, and send the probe lines. That collects the gathering spell IDs and
smoke-tests loading on each client (Classic Era and TBC Anniversary are installed as of 2026-12-18). **Round 2,
before release**, with everything built: the full check below.

#### Round 2 checklist

Loot a mob; gather herbs, ore, skins and fish (each lands under its gathering activity);
sell, buy and repair at a vendor; send and collect mail, including Open All with auction sales;
post, cancel and buy on the auction house; take a flight; train a skill; trade with an alt; each
client's own flows where the client has them; open the window and minimap tooltip; no Lua
errors (Snag). Added after the final review: buy a WoW Token taking more than 5 s to Accept;
visit the barber, then take a flight; move items into a warband tab 6 or higher if one is bought;
on Classic Era and TBC Anniversary, put an item in the first bank bag, leave, come back and sell
it; post on Classic Era or TBC with Auctionator; get outbid at the Black Market (Retail); collect
a crafting-order commission (Retail). With the probe on, the "bank opened" line on TBC and Mists
should show slot counts on the containers matching the bank bags bought.

Added after round 1 (no gathering happened outside Forever, and two bugs were found):
- The round-1 characters are new and have no professions, so the gathering spells came from
  GatherMate2's source instead (Retail's expansion mining spells were missing). Optional: if a
  new character learns a gathering profession at a trainer, gather once with the probe on. On
  Retail this matters most for Skinning, whose spell nothing has confirmed.
- On Mists and Retail, turn the probe on, then take a portal or hearth (a loading screen), and
  look at the bags afterwards. The probe saves a "leaving world" line, an "entering world ... |
  items N" line, and a "bags: settling" line for each bag read in the 10 s after, with how many
  items read fewer and whether the read was held or taken. That shows which way the bags read
  while the world loads. A "taken as real" line later means a read lost bags or every item
  outside that window.
- On Retail, deposit a looted or bought stack in the warband bank, then take it out on another
  character. It should keep its origin (not "unknown").

## Left to the builder

- The exact gathering spell IDs per client (from Chris's probe lines) and the exact names of
  the guild bank, token purchase and Black Market functions in each client's UI source.
- How the crafting-order commission reaches the crafter (direct payment or mail); recognise it
  wherever it arrives.
- Category keys, labels and icons for the new categories, following UI.lua's existing ones.
