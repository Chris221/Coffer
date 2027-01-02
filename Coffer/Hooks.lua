local _, ns = ...

-- Trade handlers and the hooks on client functions (merchant, mail, auction house). Split from
-- Events.lua for size; uses its helpers. Last file in the toc: it wires everything up in game.
local E = ns.Events
local L = ns.L
local handlers, hooks, state = E.handlers, E.hooks, E.state
local ask, plain, now, db, charData, isAlt = E.ask, E.plain, E.now, E.db, E.charData, E.isAlt
local fullInfo, probe = E.fullInfo, E.probe

-- Trade: the partner at TRADE_SHOW; money read once both accepted (before close). Items traded
-- to an alt do not go into transit: a trade partner is online at the same time, so on another
-- account, whose CofferDB never reads this one's transit.
-- The second part UnitName gives is the partner's realm, or on WoW: Forever, which has no realm name,
-- the surname.
local function partnerName()
  local name, realm = ask(E.api.UnitName, "NPC")
  if type(name) ~= "string" then return nil end
  if type(realm) == "string" and realm ~= "" then return name .. (E.HasRealm() and "-" or " ") .. realm end
  return name
end

function handlers.TRADE_SHOW()
  state.tradePartner, state.tradeSnap = partnerName(), nil
end

-- Both accepted: snapshot. Anything else (a change un-accepts both) drops the snapshot, so a trade
-- cancelled after that is not taken as done.
function handlers.TRADE_ACCEPT_UPDATE(player, target)
  if player ~= 1 or target ~= 1 then
    state.tradeSnap = nil
    return
  end
  local api = E.api
  local snap = { partner = state.tradePartner or partnerName(),
    give = tonumber(ask(api.GetPlayerTradeMoney)) or 0, get = tonumber(ask(api.GetTargetTradeMoney)) or 0 }
  state.tradeSnap = snap
  probe(string.format("trade accepted with %s: give %d, get %d", tostring(snap.partner), snap.give, snap.get))
end

-- Closed after both accepted: taken as done.
function handlers.TRADE_CLOSED()
  local snap = state.tradeSnap
  state.tradeSnap = nil
  if not snap then return end
  state.tradeDoneAt = now()
  state.tradePartner = snap.partner
end

-- Hooks (hooksecurefunc: they run right after the client function, before the server answers).

function hooks.UseContainerItem(bag, slot)
  local c = E.api.C_Container
  local info = c and ask(c.GetContainerItemInfo, bag, slot)
  if type(info) ~= "table" then return end
  local id, n = plain(info.itemID), plain(info.stackCount)
  if type(id) ~= "number" then return end
  if state.context.merchant then
    local sell = select(11, fullInfo(id))
    if sell == 0 then return end -- known unsellable: no sale happens
    n = tonumber(n) or 1
    state.sold[#state.sold + 1] = { id, n, (tonumber(sell) or 0) * n }
  elseif plain(info.hasLoot) then
    state.openedAt, state.openedID, state.openedNoted, state.openedSeen = now(), id, nil, nil
  end
end

-- The merchant's Sell Junk button (C_MerchantFrame.SellAllJunkItems, if this client has it)
-- sells without UseContainerItem: queue every grey stack in the bags that has a sell price.
function hooks.SellAllJunkItems()
  local c = E.api.C_Container
  if not (c and state.context.merchant) then return end
  for _, bag in ipairs(ns.Bags.BagIDs(E.api)) do
    for slot = 1, tonumber(ask(c.GetContainerNumSlots, bag)) or 0 do
      local info = ask(c.GetContainerItemInfo, bag, slot)
      if type(info) == "table" and plain(info.quality) == 0 then
        local id, n = plain(info.itemID), tonumber(plain(info.stackCount)) or 1
        local sell = type(id) == "number" and tonumber((select(11, fullInfo(id)))) or 0
        if sell > 0 then state.sold[#state.sold + 1] = { id, n, sell * n } end
      end
    end
  end
end

-- A purchase at the open merchant: its per-unit cost, for the items' bag increase, and what this
-- click should charge. BuyMerchantItem(i, q) buys q units (the stack split counts units); a click
-- or a pickup buys one stack at the listed price. A click with no gold price takes no money.
-- The listed price is what one stack costs after any reputation discount, rounded up; a bulk buy
-- is rounded once, so it costs at most the listed price per stack and under a copper per stack
-- less (Simple Wood at Honored: 35c listed, 10 for 342c).
local function captureBuy(index, quantity)
  local api = E.api
  local id = ask(api.GetMerchantItemID, index)
  local price, stack
  local mf = api.C_MerchantFrame
  local info = mf and ask(mf.GetItemInfo, index)
  if type(info) == "table" then price, stack = plain(info.price), plain(info.stackCount) end
  if type(price) ~= "number" then
    local _, _, p, s = ask(api.GetMerchantItemInfo, index)
    price, stack = p, s
  end
  if type(id) == "number" and type(price) == "number" then
    stack = math.max(tonumber(stack) or 1, 1)
    local q = tonumber(quantity)
    local n = (q and q >= 1) and math.floor(q) or stack
    local hi = math.ceil(price * n / stack)
    local lo = math.max(0, math.floor((price - 1) * n / stack))
    -- The unit cost is kept exact (23c for 5 is 4.6c each): a sale or craft rounds its total once.
    state.buys[id] = { cost = price / stack }
    if hi > 0 then
      E.queue(state.vendorBuys, { id = id, n = n, lo = lo, hi = hi, cost = price / stack })
      probe(string.format("vendor buy queued: item %d x%d for %d", id, n, hi))
    end
  end
end

hooks.BuyMerchantItem = captureBuy

-- A plain left click on a merchant row picks the item up and buys it when dropped in a bag.
-- Index 0 is the drop-to-sell call; with the merchant closed it is not a purchase.
function hooks.PickupMerchantItem(index)
  index = tonumber(index)
  if not (state.context.merchant and index and index >= 1) then return end
  captureBuy(index)
end

-- Buying back something sold: the charge undoes that sale (Events.lua: boughtBack), and the item is
-- no new pickup (Bags.Pickup). A click the game refuses takes no money, so it changes nothing.
function hooks.BuybackItem(index)
  local api = E.api
  if not state.context.merchant then return end
  local _, _, price, n = ask(api.GetBuybackItemInfo, index)
  local link = ask(api.GetBuybackItemLink, index)
  local id = tonumber(ask(api.C_MerchantFrame and api.C_MerchantFrame.GetBuybackItemID, index))
    or type(link) == "string" and tonumber(link:match("item:(%d+)"))
  price, n = tonumber(price), math.max(tonumber(n) or 1, 1)
  if not id or not price then
    probe("buyback: the item can't be read")
    return
  end
  local lot = E.lotFor(id, n, price)
  probe(string.format("buyback queued: item %d x%d for %d, %s", id, n, price, lot and "sale known" or "sale not seen"))
  local back = { id = id, n = n, lot = lot }
  E.queue(state.backs, back)
  if price > 0 then
    E.queue(state.vendorBuys, { id = id, n = n, lo = price, hi = price, cost = price / n, back = back })
  end
end

-- Taking a flight: the map closes before the money moves, so open a short taxi window.
function hooks.TakeTaxiNode(index)
  state.taxiAt = now()
  local name = ask(E.api.TaxiNodeName, index)
  state.taxiTo = type(name) == "string" and name ~= "" and name or nil
end

-- The Complete Quest click: the reward's money can land before QUEST_TURNED_IN, so the quest window
-- (QUEST_WINDOW) opens here and starts again at the event. The quest's name and price are read while its
-- dialog is up: some take money (Gnomeregan's Sparklematic 5200 asks 3 silver a wash).
function hooks.GetQuestReward()
  state.questAt = now()
  local title = ask(E.api.GetTitleText)
  state.questTitle = type(title) == "string" and title ~= "" and title or nil
  state.questCost = tonumber(ask(E.api.GetQuestMoneyToGet))
  E.TurnIn(false, tonumber(ask(E.api.GetRewardMoney)))
  E.probe(string.format("quest reward asked for: %s, takes %s", state.questTitle or "?", tostring(state.questCost or "?")))
end

-- The Accept click: an item the quest hands over can land before QUEST_ACCEPTED.
function hooks.AcceptQuest() state.acceptAt = now() end

-- A skill bought at a trainer: its name (and rank) and cost, for the money it takes (Events.lua:
-- trainerPaid). Train clicked again before the list catches up reads the same skill, which the
-- server refuses: a skill waiting for its money, or paid for moments ago, is not queued twice. A
-- free skill takes no money and is not queued.
function hooks.BuyTrainerService(index)
  local name, _, _, _, sub = ask(E.api.GetTrainerServiceInfo, index)
  if type(name) ~= "string" or name == "" then return end
  if type(sub) == "string" and sub ~= "" then name = name .. " (" .. sub .. ")" end
  if E.trainerPending(name) then return end
  local cost = tonumber(plain(ask(E.api.GetTrainerServiceCost, index)))
  if cost == 0 then return end
  E.queue(state.trainerBuys, { name = name, cost = cost })
  probe(string.format("trainer buy queued: %s for %s", name, tostring(cost)))
end

-- Gold to or from the warband bank or guild bank: a transfer, if money of the expected sign moves
-- right after (sign -1: a deposit takes gold, 1: a withdrawal brings it).
local function bankMoney(ch, sign) state.bankMoney = { at = now(), ch = ch, sign = sign } end
local function isWarband(bankType)
  local kinds = E.api.Enum and E.api.Enum.BankType
  return kinds ~= nil and kinds.Account ~= nil and bankType == kinds.Account
end
function hooks.DepositMoney(bankType) if isWarband(bankType) then bankMoney("warband", -1) end end
function hooks.WithdrawMoney(bankType) if isWarband(bankType) then bankMoney("warband", 1) end end
function hooks.DepositGuildBankMoney() bankMoney("guild", -1) end
function hooks.WithdrawGuildBankMoney() bankMoney("guild", 1) end

-- AH purchases: what is being bought, for the money it takes (Events.lua: buildCtx) and the cost
-- of the items when they arrive (lots, Bags.lua). total: the copper it costs, when known.
local function buying(id, n, total)
  id = tonumber(plain(id))
  if not id then return end
  total = tonumber(plain(total))
  state.ahBuy = { id = id, n = tonumber(plain(n)), total = total and total > 0 and total or nil, at = now() }
  probe(string.format("AH buy: item %d x%s for %s", id, tostring(state.ahBuy.n), tostring(state.ahBuy.total)))
end
-- Modern AH commodities: Start asks the price (COMMODITY_PRICE_UPDATED), Confirm buys at it.
function hooks.StartCommoditiesPurchase(itemID, quantity) buying(itemID, quantity, nil) end
function handlers.COMMODITY_PRICE_UPDATED(_, totalPrice)
  local b, total = state.ahBuy, tonumber(plain(totalPrice))
  if b and total and total > 0 then b.total = total end
end
function hooks.ConfirmCommoditiesPurchase(itemID, quantity)
  local b = state.ahBuy
  buying(itemID, quantity, b and b.id == tonumber(plain(itemID)) and b.total or nil)
end
-- Modern AH items: a bid or buyout on one auction; how many units it holds is not given.
function hooks.PlaceBid(auctionID, bidAmount)
  local ah = E.api.C_AuctionHouse
  local info = ah and ask(ah.GetAuctionInfoByID, auctionID)
  local key = type(info) == "table" and info.itemKey
  buying(type(key) == "table" and plain(key.itemID) or nil, nil, bidAmount)
end
-- Legacy AH (Era, TBC Anniversary): GetAuctionItemInfo gives the count 3rd and the item ID 17th.
function hooks.PlaceAuctionBid(listType, index, bid)
  local info = { ask(E.api.GetAuctionItemInfo, listType, index) }
  buying(info[17], info[3], bid)
end

-- Cancelling one of the player's auctions: its item and quantity, from the owned list the cancel was
-- made from, wait for the item to come back (Bags.Pickup), so it is unlisted, not guessed.
function hooks.CancelAuction(ownedAuctionID)
  local ah = E.api.C_AuctionHouse
  ownedAuctionID = plain(ownedAuctionID)
  if not (ah and ownedAuctionID) then return end
  for i = 1, tonumber(ask(ah.GetNumOwnedAuctions)) or 0 do
    local a = ask(ah.GetOwnedAuctionInfo, i)
    if type(a) == "table" and plain(a.auctionID) == ownedAuctionID then
      local id = type(a.itemKey) == "table" and tonumber(plain(a.itemKey.itemID))
      local n = tonumber(plain(a.quantity)) or 1
      if id then
        local c = state.cancels[id]
        state.cancels[id] = { n = (c and c.n or 0) + n, at = now() }
        probe(string.format("cancel: item %d x%d", id, n))
      end
      return
    end
  end
end

-- A crafting order placed as the customer: the fee is taken right after.
function hooks.PlaceNewOrder()
  state.orderAt = now()
end

-- A guild-paid repair moves no money of ours. The bill is read here, before the server answers, or as
-- the merchant opened when the client already reads 0: its charge can come in one money change with
-- sales (Events.lua: takeSold).
function hooks.RepairAllItems(guildBank)
  if guildBank then return end
  local bill = E.repairBill() or state.repairBill
  state.repair = { bill = bill }
  probe("repair asked for: " .. tostring(bill or "cost unknown"))
end

-- Auction mail without an invoice that brings a lot back (expired / cancelled), by the client's
-- own subject formats; the English sender as a last resort.
-- capture: return the %s part as a capture.
local function subjectPattern(fmt, capture)
  if type(fmt) ~= "string" then return nil end
  local head, tail = fmt:match("^(.-)%%%d*%$?s(.*)$")
  if not head or #head + #tail < 3 then return nil end
  local function esc(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
  return "^" .. esc(head) .. (capture and "(.+)" or ".+") .. esc(tail) .. "$"
end

local function subjectIs(subject, keys)
  if type(subject) ~= "string" then return false end
  for _, k in ipairs(keys) do
    local p = subjectPattern(E.api[k])
    if p and subject:find(p) then return true end
  end
  return false
end

-- The sender: the client's own name for the Auction House, and the English one.
local function fromAH(sender)
  if type(sender) ~= "string" then return false end
  local own = E.api.BUTTON_LAG_AUCTIONHOUSE
  if type(own) == "string" and own ~= "" and sender:find(own, 1, true) then return true end
  return sender:find("Auction House", 1, true) ~= nil
end

local function isAHReturn(subject, invoiceType, sender)
  if invoiceType then return false end
  if subjectIs(subject, { "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT" }) then return true end
  local own = E.api.BUTTON_LAG_AUCTIONHOUSE
  return sender == "Auction House" or (type(own) == "string" and own ~= "" and sender == own)
end

-- Money from the auction house that is not a sale (no seller invoice): an outbid refund.
local function isAHRefund(m)
  if m.itype == "seller" then return false end
  return m.itype ~= nil or subjectIs(m.subject, { "AUCTION_OUTBID_MAIL_SUBJECT" }) or fromAH(m.sender)
end

local function readMail(index)
  local api = E.api
  local _, _, sender, subject, money, cod = ask(api.GetInboxHeaderInfo, index)
  local itype, name, _, bid, _, deposit, cut, _, _, _, count = ask(api.GetInboxInvoiceInfo, index)
  local mailApi = api.C_Mail
  local order = mailApi and ask(mailApi.GetCraftingOrderMailInfo, index)
  local reason = type(order) == "table" and tonumber(plain(order.reason)) or nil
  return { sender = sender, subject = subject, money = tonumber(money) or 0, cod = tonumber(cod) or 0,
    reason = reason, itype = itype, name = name, bid = tonumber(bid) or 0, deposit = tonumber(deposit) or 0,
    cut = tonumber(cut) or 0, count = tonumber(count) or 1 }
end

-- How a crafting-order mail's money is filed: "commission" (the crafter's pay), "refund" (an order
-- that expired or was cancelled or rejected), nil for anything else.
local function craftKind(reason)
  if reason == nil then return nil end
  local kinds = E.api.Enum and E.api.Enum.RcoCloseReason or {}
  if reason == (kinds.CrafterFulfill or 5) then return "commission" end
  if reason == (kinds.Expire or 1) or reason == (kinds.Cancel or 2) or reason == (kinds.Reject or 3)
    or reason == (kinds.GmCancel or 4) then
    return "refund"
  end
  return nil
end

-- A seller invoice for the WoW Token: its gold is not an item sale.
local function isTokenSale(m)
  if m.itype ~= "seller" or type(m.name) ~= "string" then return false end
  return E.tokenName() == m.name
end

-- Money taken from a mail: queued for the PLAYER_MONEY it causes. Never gated on having seen
-- the invoice before: two identical sales are two sales.
function hooks.TakeInboxMoney(index)
  local m = readMail(index)
  if isTokenSale(m) then
    state.mailQueue[#state.mailQueue + 1] = { money = m.money, token = true }
  elseif m.itype == "seller" then
    state.mailQueue[#state.mailQueue + 1] = { money = m.money, invoice = { name = m.name, count = m.count,
      gross = m.bid, cut = m.cut, deposit = m.deposit } }
  else
    state.mailQueue[#state.mailQueue + 1] = { money = m.money, sender = m.sender, ahRefund = isAHRefund(m) or nil,
      craft = craftKind(m.reason) }
  end
end

-- What one attachment of a mail is, waiting to land (Bags.FromMail). Several can wait at once.
local function takeItem(index, attachment, m)
  local _, id, _, n = ask(E.api.GetInboxItem, index, attachment)
  ns.Bags.AddTake({
    id = tonumber(plain(id)), n = tonumber(plain(n)), key = index .. ":" .. attachment,
    at = now(), ahReturn = isAHReturn(m.subject, m.itype, m.sender),
    buyCost = m.itype == "buyer" and m.count > 0 and m.bid / m.count or nil,
    alt = isAlt(m.sender),
  })
end

-- Items taken from a mail: what the next increases of those items are.
function hooks.TakeInboxItem(index, attachment)
  local m = readMail(index)
  takeItem(index, tonumber(attachment) or 1, m)
  state.cod = m.cod > 0 or nil
  state.codFrom = m.cod > 0 and m.sender or nil
end

function hooks.AutoLootMailItem(index)
  if readMail(index).money > 0 then hooks.TakeInboxMoney(index) end
  hooks.TakeInboxItem(index, 1)
  -- The rest of the mail's items (the first is above, readable or not).
  local m
  for a = 2, tonumber(E.api.ATTACHMENTS_MAX_RECEIVE) or 16 do
    if ask(E.api.GetInboxItem, index, a) then
      m = m or readMail(index)
      takeItem(index, a, m)
    end
  end
end

-- AH posts wait for the auction house's answer: AUCTION_HOUSE_AUCTION_CREATED lists the oldest
-- pending one; a refusal (AUCTION_HOUSE_SHOW_ERROR / AUCTION_HOUSE_POST_ERROR) or a confirmation
-- warning drops it. Neither event names the post, so they are matched oldest first.
-- price: the copper asked for one item. owed: the deposits the post is charged, one per auction.
local function post(itemLocation, quantity, price, owed)
  local api = E.api
  local ci = api.C_Item
  local id = ci and ask(ci.GetItemID, itemLocation)
  quantity = tonumber(quantity)
  price = tonumber(plain(price))
  local p = { n = quantity, price = price and price > 0 and price or nil, owed = owed or 1, charged = 0 }
  if type(id) == "number" and quantity and quantity > 0 then
    p.id = id
    p.name = (ci and ask(ci.GetItemName, itemLocation)) or fullInfo(id)
  end
  state.pendingPosts[#state.pendingPosts + 1] = p
  probe(string.format("post: item %s x%s at %s, owes %d deposits", tostring(p.id), tostring(quantity),
    tostring(p.price), p.owed))
end
-- PostItem puts up quantity auctions of one item each, at the buyout (or, with none, the bid),
-- and each auction is charged its own deposit.
local function postItem(itemLocation, _, quantity, bid, buyout)
  local b = tonumber(plain(buyout))
  local n = tonumber(quantity)
  post(itemLocation, quantity, (b and b > 0) and b or bid, (n and n >= 1) and math.floor(n) or 1)
end
-- PostCommodity puts up one auction of quantity units: one deposit.
local function postCommodity(itemLocation, _, quantity, unitPrice)
  post(itemLocation, quantity, unitPrice, 1)
end
hooks.PostItem = postItem
hooks.PostCommodity = postCommodity

function handlers.AUCTION_HOUSE_AUCTION_CREATED()
  local p = table.remove(state.pendingPosts, 1)
  if not p then return end
  local char = charData()
  if p.id and char then ns.Tally.List(char, p.id, p.name, p.n, p.price) end
  for _ = 1, (p.owed or 1) - (p.charged or 0) do
    state.posts = state.posts + 1
    state.postIDs[#state.postIDs + 1] = p.id or false
  end
  probe(string.format("auction created: %d posts pending, %d deposits owed", #state.pendingPosts, state.posts))
end

-- Classic Era and TBC Anniversary have the old auction house: PostAuction(start, buyout, runTime,
-- stackSize, numStacks[, confirmed]) and no AUCTION_HOUSE_AUCTION_CREATED. The call can be refused
-- for a confirmation popup (the UI re-sends it with confirmed = true, or sends nothing when the
-- player cancels), so a call only makes a pending post: state.legacyPost. A stack is listed on
-- evidence that it went up: its deposit charge (the legacy branch of E.chargeDeposit, Events.lua) or
-- AUCTION_MULTISELL_UPDATE(created, total). One rule: stacks listed = the most charges or
-- creations seen so far, each stack listed when first seen. A post with no evidence is dropped
-- by the next PostAuction, AUCTION_HOUSE_POST_ERROR or when the window closes, with nothing listed.
-- A post owes a deposit only within LEGACY_POST_WINDOW of its call or latest evidence (post.at), so
-- a purchase after a cancelled confirmation is never taken for a deposit. A confirm re-send simply
-- replaces the pending post with the same values; a deposit charge still lagging from an earlier
-- post can count against the post that replaced it.
-- The hook runs after PostAuction, when the sell slot may be empty: NEW_AUCTION_UPDATE keeps the
-- item that was in it (GetAuctionSellItemInfo: name 1st, itemID 10th). The slot as it is now wins;
-- the kept item is only for an empty slot.
local function sellSlot()
  local info = { ask(E.api.GetAuctionSellItemInfo) }
  if type(info[10]) == "number" then
    return { id = info[10], name = type(info[1]) == "string" and info[1] or nil }
  end
end
function handlers.NEW_AUCTION_UPDATE()
  state.sellItem = sellSlot() or state.sellItem
end

function hooks.PostAuction(startPrice, buyoutPrice, _, stackSize, numStacks)
  stackSize, numStacks = tonumber(plain(stackSize)), tonumber(plain(numStacks)) or 1
  if not stackSize or stackSize < 1 or numStacks < 1 then return end
  local item = sellSlot() or state.sellItem
  local buyout, start = tonumber(plain(buyoutPrice)), tonumber(plain(startPrice))
  local per = (buyout and buyout > 0) and buyout or start
  per = per and per > 0 and math.floor(per / stackSize) or nil
  state.legacyPost = { id = item and item.id, name = item and (item.name or fullInfo(item.id)),
    stackSize = stackSize, total = numStacks, price = per, listed = 0, charged = 0, created = 0, at = now() }
end

function handlers.AUCTION_MULTISELL_UPDATE(created, total)
  local lp = state.legacyPost
  created = tonumber(created)
  if not (lp and created) then return end
  lp.created = created
  lp.at = now()
  E.legacyList(lp, created)
end

-- Stacks that never went up come back. The post keeps owing the deposits of the stacks that did
-- (total = went), as one can be charged just after the failure.
function handlers.AUCTION_MULTISELL_FAILURE()
  local lp = state.legacyPost
  if not lp then return end
  local went = math.max(lp.created, lp.charged)
  local char = charData()
  if lp.id and char and lp.listed > went then
    ns.Tally.Unlist(char, lp.id, (lp.listed - went) * lp.stackSize)
    lp.listed = went
  end
  lp.total, lp.at = went, now()
end

local function refused()
  table.remove(state.pendingPosts, 1)
end
handlers.AUCTION_HOUSE_SHOW_ERROR = refused
function handlers.AUCTION_HOUSE_POST_ERROR()
  refused()
  local lp = state.legacyPost
  if lp and lp.listed == 0 then state.legacyPost = nil end
end

-- The client stopped the post to ask for confirmation: it has not gone up. Only a post stopped
-- this way is sent again by its Confirm, so a Post + Confirm pair is one post.
function handlers.AUCTION_HOUSE_POST_WARNING()
  table.remove(state.pendingPosts)
  state.warnedPost = true
end

local function confirmed(fn)
  return function(...)
    if not state.warnedPost then return end
    state.warnedPost = nil
    fn(...)
  end
end
hooks.ConfirmPostItem = confirmed(postItem)
hooks.ConfirmPostCommodity = confirmed(postCommodity)

-- "A buyer has been found for your auction of X." (ERR_AUCTION_SOLD_S): the price X was listed
-- at, added to the end of the line. The line names only the item, so with several listings of
-- it at different prices this gives the range. Returns nil to leave the line alone.
function E.SaleNote(msg)
  msg = plain(msg)
  local pattern = type(msg) == "string" and subjectPattern(E.api.ERR_AUCTION_SOLD_S, true)
  local name = pattern and msg:match(pattern)
  local char = name and charData()
  local id = char and ns.Tally.FindListed(char, name)
  if not id then return nil end
  local lo, hi, many = ns.Tally.ListedPrice(char, id)
  if not lo then return nil end
  local money = ns.Format.Money
  local price = lo == hi and money(lo) or L("{low} to {high}", { low = money(lo), high = money(hi) })
  return msg .. " " .. (many and L("(listed at {price} each)", { price = price })
    or L("(listed at {price})", { price = price }))
end

-- Retain the compose amount before SendMail clears the form. Addons using the mail API
-- directly go through the same setter as the default send button.
function hooks.SetSendMailMoney(copper)
  state.draftMoney = tonumber(plain(copper))
end

-- Mail to an alt: the attachments' tally entries travel with them, once the mail went
-- (MAIL_SEND_SUCCESS). A failed or unanswered send (Forever refuses some recipients with no
-- event at all) drops the stage on MAIL_FAILED, MAIL_CLOSED or the next SendMail.
function hooks.SendMail(recipient)
  state.recipient = recipient
  state.sendMoney = state.draftMoney or tonumber(ask(E.api.GetSendMailMoney)) or 0
  state.draftMoney = nil
  probe(string.format("send mail to %s: money %d", tostring(recipient), state.sendMoney))
  state.mailStage = nil
  local d, char = db(), charData()
  if not (d and char and isAlt(recipient)) then return end
  local api = E.api
  local stage = { key = ns.Alts.Find(d, recipient, state.realm), items = {} }
  for i = 1, (tonumber(api.ATTACHMENTS_MAX_SEND) or 12) do
    local _, id, _, count = ask(api.GetSendMailItem, i)
    if type(id) == "number" then stage.items[#stage.items + 1] = { id, tonumber(count) or 1 } end
  end
  if #stage.items > 0 then state.mailStage = stage end
end

function handlers.MAIL_SEND_SUCCESS()
  local stage, d, char = state.mailStage, db(), charData()
  state.mailStage = nil
  if not (stage and d and char) then return end
  for _, it in ipairs(stage.items) do ns.Bags.ToTransit(d, char, stage.key, it[1], it[2]) end
end

function handlers.MAIL_FAILED()
  state.mailStage, state.recipient, state.sendMoney = nil, nil, nil
end

if E.api.CreateFrame then E.Wire() end
