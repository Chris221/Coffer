require("fake_wow")

local function intD(list)
  for _, e in ipairs(list) do
    truthy(math.type == nil or math.type(e.d) == "integer", "d must be integer copper")
  end
end

-- As Forever answers (2027-01-02, saved in game): a table for any spell, Claw too, and an output only for a recipe.
local function recipes(makes)
  return {
    GetRecipeInfo = function(id) return { recipeID = id, craftable = true, learned = false } end,
    GetRecipeSchematic = function(id) return { recipeID = id, recipeType = 1, outputItemID = makes[id], reagentSlotSchematics = {} } end,
  }
end

-- Loot window with the given slots, then close it.
local function loot(w, slots)
  w.loot = slots
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
end

-- Every PLAYER_ENTERING_WORLD, a login too, opens a settling window (Bags.Settle) in which the
-- bags as last seen are never lowered; its timer reads the bags again once it is over.
local function settle(w) w:wait(w.ns.Bags.SETTLE + 1) end

test("events: the log drops old entries at login, not on a reload", function()
  local w = new_world({ money = 1000 })
  w:login()
  local db = w:db()
  db.events[#db.events + 1] = { t = w.api.time() - 31 * 86400, d = 5, cat = "other" }
  local n = #db.events
  w:fire("PLAYER_ENTERING_WORLD", false, true)
  eq(#w:db().events, n)
  w:login()
  eq(#w:db().events, n - 1)
end)

test("events: vendor visit records sale and buy", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:add(2589, 5)
  w.merchant[1] = { id = 159, price = 25, stack = 5 }
  w:fire("MERCHANT_SHOW")
  w:sell(2589)
  w:buy(1)
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")
  eq(#sale, 1)
  eq(sale[1].d, 65)
  eq(sale[1].item, 2589)
  eq(sale[1].n, 5)
  local buy = w:events("vendorbuy")
  eq(#buy, 1)
  eq(buy[1].d, -25)
  eq(w:char().tally.bags[2589], nil)
  eq(w:char().tally.bags[159], { { o = "bought", n = 5, cost = 5, s = w:session().id, c = "Mainy-Realm" } })
  eq(w:recordedSum(), w.money - 1000)
end)

test("events: merchant burst of sales before money is credited per item", function()
  local w = new_world({ money = 0 })
  w:login()
  w:add(2589, 2)
  w:add(4470, 3)
  w:fire("MERCHANT_SHOW")
  -- A junk seller sells both stacks before the first PLAYER_MONEY arrives.
  w.hooks.UseContainerItem(0, w:slotOf(2589))
  w.hooks.UseContainerItem(0, w:slotOf(4470))
  w:remove(2589, 2); w:remove(4470, 3)
  w:pay(26)
  w:pay(15)
  local sales = w:events("vendor")
  eq(#sales, 2)
  eq({ sales[1].item, sales[1].d }, { 2589, 26 })
  eq({ sales[2].item, sales[2].d }, { 4470, 15 })
  eq(#w:events("other"), 0)
end)

test("events: repair at merchant is repair", function()
  local w = new_world({ money = 500 })
  w:login()
  w:fire("MERCHANT_SHOW")
  w.hooks.RepairAllItems()
  w:pay(-120)
  w:fire("MERCHANT_CLOSED")
  eq(w:events("repair")[1].d, -120)
end)

-- Post 10 Silverleaf at the AH; returns the world with the herbs listed.
local function postHerbs(w, qty, times)
  w:add(765, qty * (times or 1))
  w:fire("AUCTION_HOUSE_SHOW")
  for _ = 1, times or 1 do
    w.hooks.PostCommodity({ id = 765 }, 1, qty)
    w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
    w:remove(765, qty, false)
    w:pay(-30)
  end
  w:fire("BAG_UPDATE_DELAYED")
  w:fire("AUCTION_HOUSE_CLOSED")
end

local function saleMail(qty)
  return { sender = "Auction House", subject = "Auction successful: Silverleaf", money = 1000 - 50 + 30,
    invoice = { type = "seller", name = "Silverleaf", bid = 1000, deposit = 30, cut = 50, count = qty } }
end

test("events: mailbox AH sale recorded once on take", function()
  local w = new_world({ money = 1000 })
  w:login()
  postHerbs(w, 10)
  eq(#w:events("ahdeposit"), 1)
  truthy(w:char().tally.listed[765], "herbs listed")
  w.inbox[1] = saleMail(10)
  w:fire("MAIL_SHOW")
  w:fire("MAIL_INBOX_UPDATE")
  w:fire("MAIL_INBOX_UPDATE")
  eq(#w:events("ah"), 0, "reading the inbox records nothing")
  w.hooks.TakeInboxMoney(1)
  w:pay(980)
  table.remove(w.inbox, 1)
  w:fire("MAIL_INBOX_UPDATE")
  w:fire("MAIL_CLOSED")
  local ah = w:events("ah")
  eq(#ah, 1)
  eq(ah[1].d, 950)
  eq(ah[1].item, 765)
  eq(ah[1].n, 10)
  eq(#w:events("ahdeposit"), 2)
  eq(w:char().tally.listed[765], nil)
  eq(w:recordedSum(), w.money - 1000)
end)

test("events: an AH sale mail is one sale in the sales list", function()
  local w = new_world({ money = 1000 })
  w:login()
  postHerbs(w, 10)
  w.inbox[1] = saleMail(10)
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(980)
  w:fire("MAIL_CLOSED")
  eq(#w:db().sales, 1)
  local sale = w:db().sales[1]
  eq(sale.i, 765); eq(sale.n, 10); eq(sale.d, 950); eq(sale.c, w:key()); eq(sale.sid, w.ns.state.session.id)
end)

test("events: two identical AH sales both count", function()
  local w = new_world({ money = 0 })
  w:login()
  postHerbs(w, 5, 2)
  w.inbox[1] = saleMail(5)
  w.inbox[2] = saleMail(5)
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(980)
  w.hooks.TakeInboxMoney(2)
  w:pay(980)
  w:fire("MAIL_CLOSED")
  local ah = w:events("ah")
  eq(#ah, 2)
  eq(#w:db().sales, 2)
  eq(ah[1].d + ah[2].d, 1900)
  eq({ ah[1].n, ah[2].n }, { 5, 5 })
  eq(w:char().tally.listed[765], nil)
  eq(#w:events("other"), 0)
end)

test("events: money change at login vs stored is other", function()
  local w = new_world({ money = 1000 })
  w:login()
  eq(#w:events(), 0)
  local w2 = new_world({ money = 1500, db = w:db() })
  w2:login()
  local other = w2:events("other")
  eq(#other, 1)
  eq(other[1].d, 500)
  -- A reload with the same money adds nothing.
  w2:fire("PLAYER_ENTERING_WORLD", false, true)
  eq(#w2:events("other"), 1)
  eq(w2:char().lastMoney, 1500)
end)

test("events: money before entering the world is not lost", function()
  local w = new_world({ money = 100 })
  w:fire("ADDON_LOADED", "Coffer")
  w:pay(5)
  w:fire("PLAYER_ENTERING_WORLD", true, false)
  w:pay(7)
  eq(w:recordedSum(), 7, "no stored money: the first login seeds it")
end)

test("events: looted herb added to tally with herbing origin and session", function()
  local w = new_world()
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  w:wait(0.3)
  loot(w, { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } })
  w:wait(0.2)
  w:add(765, 3)
  w:fire("LOOT_CLOSED")
  eq(w:char().tally.bags[765], { { o = "herbing", n = 3, s = w:session().id, c = "Mainy-Realm", z = 1448 } })
end)

test("events: one stack gathered over midnight and sold counts on the day it is sold", function()
  local w = new_world()
  load_addon(w.ns, "Coffer/Query.lua")
  local start = os.time({ year = 2026, month = 12, day = 10, hour = 23, min = 59, sec = 30 })
  w.api.time = function() return start + w.clock - 1000 end
  w:login()
  local function gather(n)
    w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
    loot(w, { { id = 765, n = n, guid = "GameObject-0-1-2-3-4-5" } })
    w:add(765, n)
    w:fire("LOOT_CLOSED")
  end
  gather(2)
  w:wait(60)
  gather(3)
  local function view(range, now)
    return w.ns.Query.View(w:db(), { range = range, now = now, char = w:key() })
  end
  eq(view("today", start).earned[1].unsold, 2)
  eq(view("today", w.api.time()).earned[1].unsold, 3)
  w:fire("MERCHANT_SHOW")
  w:sell(765)
  local yesterday, today = view("today", start), view("today", w.api.time())
  eq({ yesterday.cashIn, #yesterday.earned, yesterday.active }, { 0, 0, 30 })
  eq({ today.cashIn, today.earned[1].copper, today.active }, { 25, 25, 30 })
  local run = view("session", w.api.time())
  eq({ run.cashIn, run.earned[1].copper, run.active }, { 25, 25, 60 })
end)

-- Gathered in one session, sold after logging in again: the sale counts in the new session, under
-- the activity it came from, and still names where it was picked up.
test("events: loading a save from before this version moves its logged sales to where they were sold", function()
  local w = new_world()
  w:login()
  local db, S = w:db(), w.ns.Sessions
  local old = S.Begin(db, "Old-R", 1000, true, false)
  local cur = S.Begin(db, "Old-R", 9000, true, false)
  S.Record(db, cur, { { t = 9001, d = 1669, cat = "vendor", ch = "vendor", o = "crafted", item = 4051, n = 1, s = old.id } })
  db.salesMoved = nil  -- as a save from before this version
  eq(old.activity.crafted.vendor[4051], { 1669, 1 })
  local w2 = new_world({ db = db })
  w2:login()
  eq({ old.activity.crafted, cur.activity.crafted.vendor[4051], db.salesMoved }, { nil, { 1669, 1 }, true })
end)

test("events: a sale after a relog counts in the session it is sold in", function()
  local w = new_world()
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 3)
  w:fire("LOOT_CLOSED")
  local first = w:session()
  w:wait(60)
  w:login()
  local second = w:session()
  truthy(second.id ~= first.id, "a new session")
  w:fire("MERCHANT_SHOW")
  w:sell(765)
  w:fire("MERCHANT_CLOSED")
  eq(second.activity.herbing.vendor[765], { 15, 3 })
  eq(first.activity.herbing, nil)
  local sale = w:events("vendor")[1]
  eq({ sale.s, sale.h, sale.sid }, { first.id, true, second.id })
end)

test("events: looted coins credit the loot origin", function()
  local w = new_world({ money = 10 })
  w:login()
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(37)
  w:fire("LOOT_CLOSED")
  local r = w:events("loot")
  eq(#r, 1)
  eq(r[1].o, "mob")
  eq(r[1].s, w:session().id)
end)

-- The unit cost is exact (10c for 3 is 3.33c each); the sale's cost and profit are whole copper.
test("events: bought item carries its exact unit cost and resale records profit", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.merchant[1] = { id = 4470, price = 10, stack = 3 }
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  local e = w:char().tally.bags[4470][1]
  eq(e.o, "bought")
  eq(e.cost, 10 / 3)
  w:sell(4470)
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")[1]
  eq(sale.d, 15)
  eq(sale.o, "bought")
  eq({ sale.cost, sale.profit }, { 10, 15 - 10 })
  truthy(math.type == nil or (math.type(sale.cost) == "integer" and math.type(sale.profit) == "integer"),
    "a sale's cost and profit are whole copper")
end)

-- 5 water for 23c sold back for 5c lost 18c, not 15c (23 / 5 rounded down to 4c each lost 3c).
test("events: a stack bought and sold back loses exactly what was paid less what came back", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.merchant[1] = { id = 159, price = 23, stack = 5 }
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  eq(w:events("vendorbuy")[1].d, -23)
  w:sell(159)
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")[1]
  eq({ sale.d, sale.n, sale.cost, sale.profit }, { 5, 5, 23, -18 })
end)

test("events: AH buy carries cost from the money spent", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w:pay(-301)
  w:add(2318, 2)
  w:fire("AUCTION_HOUSE_CLOSED")
  eq(w:events("ahbuy")[1].d, -301)
  eq(w:char().tally.bags[2318][1].o, "bought")
  eq(w:char().tally.bags[2318][1].cost, 301 / 2)
end)

test("events: AH buy collected from a buyer mail is bought", function()
  local w = new_world({ money = 0 })
  w:login()
  w.inbox[1] = { sender = "Auction House", subject = "Auction won: Light Leather", items = { { id = 2318, n = 4 } },
    invoice = { type = "buyer", name = "Light Leather", bid = 403, deposit = 0, cut = 0, count = 4 } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w:add(2318, 4)
  w:fire("MAIL_CLOSED")
  eq(w:char().tally.bags[2318][1].o, "bought")
  eq(w:char().tally.bags[2318][1].cost, 403 / 4)
end)

-- Purchases waiting in the mailbox: { item, count, copper paid }, one mail each.
local function wonWorld(won, client)
  local w = new_world({ money = 100000, client = client or "forever" })
  w:login()
  settle(w)
  w:fire("AUCTION_HOUSE_SHOW")
  for i, b in ipairs(won) do
    w.hooks.StartCommoditiesPurchase(b[1], b[2])
    w:fire("COMMODITY_PRICE_UPDATED", b[3] / b[2], b[3])
    w.hooks.ConfirmCommoditiesPurchase(b[1], b[2])
    w:pay(-b[3])
    w.inbox[i] = { sender = "Auction House", subject = "Auction won", items = { { id = b[1], n = b[2] } },
      invoice = { type = "buyer", name = "x", bid = b[3], deposit = 0, cut = 0, count = b[2] } }
  end
  w:fire("AUCTION_HOUSE_CLOSED")
  w:fire("MAIL_SHOW")
  return w
end
local function costs(w, id)
  local out = {}
  for _, e in ipairs(w:char().tally.bags[id] or {}) do out[#out + 1] = { e.o, e.n, e.cost } end
  return out
end

-- Chris's save, 2027-01-01: 47 stones bought at 239.8c were stored at 1587.7c, the crates' price.
test("events: purchases taken from the mail together each keep their own price", function()
  local w = wonWorld({ { 2318, 10, 15877 }, { 765, 47, 11271 } })
  w.hooks.TakeInboxItem(2, 1)
  w.hooks.TakeInboxItem(1, 1)
  w:add(765, 47, false)
  w:add(2318, 10)
  eq(costs(w, 765), { { "bought", 47, 11271 / 47 } })
  eq(costs(w, 2318), { { "bought", 10, 1587.7 } })
  eq(w:char().lots, {})
end)

test("events: two purchases of one item taken together are split at their own prices", function()
  local w = wonWorld({ { 765, 172, 1597 }, { 765, 199, 1328 } })
  w.hooks.TakeInboxItem(1, 1)
  w.hooks.TakeInboxItem(2, 1)
  w:add(765, 100)
  w:add(765, 271)
  eq(costs(w, 765), { { "bought", 172, 1597 / 172 }, { "bought", 199, 1328 / 199 } })
end)

test("events: a purchase that lands long after it was taken still carries its cost", function()
  local w = wonWorld({ { 765, 37, 5180 } })
  w.hooks.TakeInboxItem(1, 1)
  w:wait(8)
  w:add(765, 37)
  w:fire("MAIL_CLOSED")
  eq(costs(w, 765), { { "bought", 37, 140 } })
  eq(w:char().lots, {})
end)

test("events: a purchase that lands after the mailbox closed still carries its cost", function()
  local w = wonWorld({ { 765, 37, 5180 } })
  w.hooks.TakeInboxItem(1, 1)
  w:fire("MAIL_CLOSED")
  w:wait(2)
  w:add(765, 37)
  eq(costs(w, 765), { { "bought", 37, 140 } })
end)

test("events: a purchase that lands at the mailbox with no take seen gets its recorded price", function()
  local w = wonWorld({ { 765, 37, 5180 } })
  w:add(765, 37)
  w:fire("MAIL_CLOSED")
  eq(costs(w, 765), { { "bought", 37, 140 } })
end)

test("events: detaching a mail item leaves a waiting purchase of it alone", function()
  local w = new_world({ money = 100000, client = "forever" })
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 5, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 5)
  w:fire("LOOT_CLOSED")
  settle(w)
  w.ns.Bags.AddLot(w:char(), 765, 37, 5180, w.api.time())
  w:fire("MAIL_SHOW")
  w:remove(765, 5) -- attached
  w:add(765, 5)    -- and taken back off
  eq(w:char().tally.bags[765][1].o, "herbing")
  eq(w:char().lots[765][1].n, 37)
end)

test("events: an alt's mail taken with a purchase keeps each item's own story", function()
  local w = wonWorld({ { 765, 10, 500 } })
  w.inbox[2] = { sender = "Guildie", subject = "For you", items = { { id = 2318, n = 4 } } }
  w.hooks.TakeInboxItem(2, 1)
  w.hooks.TakeInboxItem(1, 1)
  w:add(2318, 4, false)
  w:add(765, 10)
  eq(costs(w, 2318), { { "mail", 4 } })
  eq(costs(w, 765), { { "bought", 10, 50 } })
end)

test("events: opening a whole mail at once places every item in it", function()
  local w = wonWorld({ { 765, 10, 500 } })
  w.inbox[2] = { sender = "Guildie", subject = "For you", items = { { id = 2318, n = 4 }, { id = 2592, n = 2 } } }
  w.hooks.AutoLootMailItem(2)
  w.hooks.AutoLootMailItem(1)
  w:add(2318, 4, false)
  w:add(2592, 2, false)
  w:add(765, 10)
  eq(costs(w, 2318), { { "mail", 4 } })
  eq(costs(w, 2592), { { "mail", 2 } })
  eq(costs(w, 765), { { "bought", 10, 50 } })
end)

test("events: a second click on the same mail item is not a second take", function()
  local w = wonWorld({ { 765, 10, 500 }, { 765, 10, 900 } })
  w.hooks.TakeInboxItem(1, 1)
  w.hooks.TakeInboxItem(1, 1)
  w.hooks.TakeInboxItem(2, 1)
  w:add(765, 10)
  w:add(765, 10)
  eq(costs(w, 765), { { "bought", 10, 50 }, { "bought", 10, 90 } })
end)

-- Open All takes each from the first place once the mail before it is gone, which can be before its item lands.
test("events: two identical mails taken from the same place are two takes", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  settle(w)
  w.inbox[1] = { sender = "Guildie", subject = "For you", items = { { id = 765, n = 20 } } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w.hooks.TakeInboxItem(1, 1)
  w:add(765, 20)
  w:add(765, 20)
  eq(costs(w, 765), { { "mail", 40 } })
end)

test("events: with no item readable in the mail, the last take still explains what lands", function()
  local w = wonWorld({ { 765, 10, 500 } })
  w.api.GetInboxItem = nil
  w.hooks.TakeInboxItem(1, 1)
  w:add(765, 10)
  eq(costs(w, 765), { { "bought", 10, 50 } })
end)

test("events: expired auction mail puts items back from listed", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 5, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 5)
  w:fire("LOOT_CLOSED")
  -- Past the login's settling window. Inside it, items that leave the bags and come back are not
  -- picked up again (bags still loading after a loading screen look the same), so this return
  -- would go unseen; a post and its returned mail both inside it do not happen in play.
  w:wait(11)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 765 }, 1, 5)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:remove(765, 5)
  w:fire("AUCTION_HOUSE_CLOSED")
  w.api.AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
  w.inbox[1] = { sender = "Auction House", subject = "Auction expired: Silverleaf", items = { { id = 765, n = 5 } } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w:add(765, 5)
  w:fire("MAIL_CLOSED")
  eq(w:char().tally.listed[765], nil)
  eq(w:char().tally.bags[765][1].o, "herbing")
  eq(w:char().tally.bags[765][1].n, 5)
end)

test("events: items mailed to alt keep origin", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 3)
  w:fire("LOOT_CLOSED")
  local mainSession = w:session().id
  w:wait(10)
  w:fire("MAIL_SHOW")
  w.send[1] = { id = 765, n = 3 }
  w:remove(765, 3)                     -- attaching takes it out of the bag
  w.hooks.SendMail("Alty", "herbs", "")
  w:fire("MAIL_SEND_SUCCESS")
  w.send = {}
  w:pay(-30)
  w:fire("MAIL_CLOSED")
  eq(#w:events("transfer"), 0)
  eq(w:events("postage")[1].d, -30, "mailing only items still costs postage")
  eq(w:char().tally.bags[765], nil)

  local alt = new_world({ name = "Alty", money = 50, db = w:db() })
  alt:login()
  alt.inbox[1] = { sender = "Mainy", subject = "herbs", items = { { id = 765, n = 3 } } }
  alt:fire("MAIL_SHOW")
  alt.hooks.TakeInboxItem(1, 1)
  alt:add(765, 3)
  alt:fire("MAIL_CLOSED")
  eq(alt:char().tally.bags[765], { { o = "herbing", n = 3, s = mainSession, c = "Mainy-Realm", z = 1448 } })
  eq(w:db().transit["Alty-Realm"] and w:db().transit["Alty-Realm"][765], nil)
end)

test("events: attaching and detaching mail items is not a pickup", function()
  local w = new_world()
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 3)
  w:fire("LOOT_CLOSED")
  w:wait(10)
  w:fire("MAIL_SHOW")
  w:remove(765, 3)
  w:add(765, 3)
  w:fire("MAIL_CLOSED")
  w:fire("BAG_UPDATE_DELAYED")
  eq(w:char().tally.bags[765], { { o = "herbing", n = 3, s = w:session().id, c = "Mainy-Realm", z = 1448 } })
end)

-- Chris's probe, 2027-01-02: cast 22027 Remove Insignia, then a window of coin with guid=Corpse.
test("events: what Remove Insignia takes off a player counts under Battlegrounds", function()
  local w = new_world({ money = 0, client = "forever" })
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 22027)
  loot(w, { { n = 0, guid = "Corpse-0-1-2-3-4-5" }, { id = 2589, n = 2, guid = "Corpse-0-1-2-3-4-5" } })
  w:pay(40)
  w:add(2589, 2)
  w:fire("LOOT_CLOSED")
  local coin = w:events("loot")[1]
  eq({ coin.d, coin.o, coin.est, coin.z }, { 40, "battleground" })
  eq(w:session().activity.battleground.coin[0], { 40, 0 })
  local e = w:char().tally.bags[2589][1]
  eq({ e.o, e.n, e.est, e.loot }, { "battleground", 2 })
  eq(next(w:db().farm or {}), nil, "no time on the farming clock")
  eq(next(w:db().mobs), nil, "and no mob's drop")
end)

test("events: quest reward item is quest", function()
  local w = new_world({ money = 0 })
  w:login()
  w:fire("QUEST_COMPLETE")
  w:wait(5)
  w:pay(3)
  eq(w:events("other")[1].d, 3, "QUEST_COMPLETE alone is not a quest context")
  w:fire("QUEST_TURNED_IN", 1, 100, 250)
  w:pay(250)
  w:add(2318, 1)
  eq(w:events("quest")[1].d, 250)
  eq(w:char().tally.bags[2318][1].o, "quest")
end)

test("events: crafted item within 1s of an own tradeskill cast", function()
  local w = new_world()
  w:login()
  w:fire("TRADE_SKILL_SHOW")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2963)
  w:wait(0.5)
  w:add(4470, 1)
  w:fire("TRADE_SKILL_CLOSE")
  eq(w:char().tally.bags[4470][1].o, "crafted")
end)

-- A craft the client knows as a recipe (Forever), its materials bought at 35c: cast now, the rest is up
-- to the test. Chris's save, 2027-01-02: one campfire kit in twelve landed too late and was "unknown".
local KIT, MAT, RECIPE = 13057, 4470, 1229737
local function craftWorld()
  local w = new_world({ money = 1000, client = "forever" })
  w.api.C_TradeSkillUI = recipes({ [RECIPE] = KIT })
  w:login()
  settle(w)
  w.merchant[1] = { id = MAT, price = 70, stack = 2 }
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  w:fire("MERCHANT_CLOSED")
  w:wait(20)
  return w
end
local function cast(w, id) w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", id) end

test("events: a crafted item that lands late is still crafted, at what its materials cost", function()
  local w = craftWorld()
  cast(w, RECIPE)
  w:wait(1.6)
  w:remove(MAT, 1, false)
  w:add(KIT, 1)
  local e = w:char().tally.bags[KIT][1]
  eq({ e.o, e.mc, e.est, e.mp }, { "crafted", 35 })
  eq(w:char().tally.bags[MAT][1].n, 1)
end)

test("events: a crafted item that lands late with the auction house open is still crafted", function()
  local w = craftWorld()
  w:fire("AUCTION_HOUSE_SHOW")
  cast(w, RECIPE)
  w:wait(1.6)
  w:remove(MAT, 1, false)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "crafted")
  eq(w:char().tally.bags[KIT][1].mc, 35)
end)

test("events: an item that lands long after a craft is not its product", function()
  local w = craftWorld()
  cast(w, RECIPE)
  w:wait(6)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "unknown")
end)

test("events: once a craft gave its item, a later arrival is not its product", function()
  local w = craftWorld()
  cast(w, RECIPE)
  w:wait(0.4)
  w:remove(MAT, 1, false)
  w:add(KIT, 1)
  w:wait(1.5)
  w:add(4313, 1)
  eq(w:char().tally.bags[KIT][1].o, "crafted")
  eq(w:char().tally.bags[4313][1].o, "unknown")
end)

test("events: a spell that is no recipe makes no late product", function()
  local w = craftWorld()
  w:fire("TRADE_SKILL_SHOW")
  cast(w, 774)
  w:wait(1.6)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "unknown")
end)

-- An Arathi Basin mark that came with a Feral Charge was saved as crafted.
test("events: an item that comes with an ordinary spell is not crafted", function()
  local w = craftWorld()
  w.api.C_TradeSkillUI = recipes({ [RECIPE] = KIT, [414924] = 0 }) -- no item, however the client says it
  cast(w, 5201)
  cast(w, 414924)
  w:wait(0.3)
  w:add(KIT, 1)
  local e = w:char().tally.bags[KIT][1]
  eq({ e.o, e.est, e.mp, e.mc }, { "unknown", true })
end)

test("events: a fight right after a craft doesn't lose its late item", function()
  local w = craftWorld()
  cast(w, RECIPE)
  w:wait(0.8)
  cast(w, 5201)
  w:wait(0.8)
  w:remove(MAT, 1, false)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "crafted")
  eq(w:char().tally.bags[KIT][1].mc, 35)
end)

test("events: another item that lands late after a craft is not its product", function()
  local w = craftWorld()
  cast(w, RECIPE)
  w:wait(1.6)
  w:add(4313, 1)
  eq(w:char().tally.bags[4313][1].o, "unknown")
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "crafted", "and the product still counts")
end)

test("events: without a way to ask what a recipe makes, the open tradeskill window says it is a craft", function()
  local w = craftWorld()
  w.api.C_TradeSkillUI = { GetRecipeInfo = function(id) return { recipeID = id } end }
  cast(w, RECIPE)
  w:wait(0.3)
  w:add(4313, 1)
  eq(w:char().tally.bags[4313][1].o, "unknown", "window closed")
  w:fire("TRADE_SKILL_SHOW")
  cast(w, RECIPE)
  w:wait(1.6)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "crafted", "window open, landed late")
end)

test("events: something bought just after a craft is bought, not its late product", function()
  local w = craftWorld()
  w:fire("AUCTION_HOUSE_SHOW")
  cast(w, RECIPE)
  w:wait(1.2)
  w.hooks.ConfirmCommoditiesPurchase(KIT, 1)
  w:pay(-500)
  w:wait(0.3)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "bought")
  eq(w:char().tally.bags[KIT][1].cost, 500)
end)

test("events: an item taken off a mail just after a craft is not its late product", function()
  local w = craftWorld()
  w:fire("MAIL_SHOW")
  cast(w, RECIPE)
  w:wait(1.6)
  w.inbox[1] = { sender = "Guildie", subject = "For you", items = { { id = KIT, n = 1 } } }
  w.hooks.TakeInboxItem(1, 1)
  w:add(KIT, 1)
  eq(w:char().tally.bags[KIT][1].o, "mail")
end)

test("events: trade with a stranger", function()
  local w = new_world({ money = 0 })
  w:login()
  w.tradePartner = "Stranger"
  w:fire("TRADE_SHOW")
  w.tradeIn[1] = { id = 2318, n = 2 }
  w.tradeMoneyIn = 500
  w:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  w:fire("TRADE_CLOSED")
  w:pay(500)
  w:add(2318, 2)
  eq(w:events("trade")[1].d, 500)
  eq(w:char().tally.bags[2318][1].o, "trade")
end)

test("events: wallet invariant over a scripted session", function()
  local w = new_world({ money = 5000 })
  local start = w.money
  w:login()                                                          -- 1
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" }, { id = 2589, n = 4, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(37)                                                          -- 2
  w:add(2589, 4)                                                     -- 3
  w:fire("LOOT_CLOSED")
  w:wait(5)
  w.merchant[1] = { id = 159, price = 25, stack = 5 }
  w:fire("MERCHANT_SHOW")                                            -- 4
  w:sell(2589)                                                       -- 5
  w:buy(1)                                                           -- 6
  w.hooks.RepairAllItems(); w:pay(-120)                              -- 7
  w:fire("MERCHANT_CLOSED")                                          -- 8
  w:fire("QUEST_TURNED_IN", 1, 100, 250); w:pay(250)                 -- 9
  w:wait(5)
  w:fire("TAXIMAP_OPENED"); w:pay(-45); w:fire("TAXIMAP_CLOSED")     -- 10
  w:fire("TRAINER_SHOW"); w:pay(-100); w:fire("TRAINER_CLOSED")      -- 11
  postHerbs(w, 10)                                                   -- 12
  w:fire("AUCTION_HOUSE_SHOW"); w:pay(-300); w:add(2318, 2)          -- 13
  w:fire("AUCTION_HOUSE_CLOSED")                                     -- 14
  w.inbox[1] = saleMail(10)
  w.inbox[2] = { sender = "Friend", subject = "gift", money = 77 }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1); w:pay(980)                              -- 15
  w.hooks.TakeInboxMoney(2); w:pay(77)                               -- 16
  w.hooks.SendMail("Stranger", "hi", ""); w:pay(-30)                 -- 17
  w.hooks.SetSendMailMoney(1000) -- the send form may already be clear when SendMail returns
  w.hooks.SendMail("Alty", "gold", ""); w:pay(-1030)                 -- 18
  w:fire("MAIL_CLOSED")
  w.tradePartner = "Stranger"
  w:fire("TRADE_SHOW"); w.tradeMoneyIn = 500
  w:fire("TRADE_ACCEPT_UPDATE", 1, 1); w:fire("TRADE_CLOSED")
  w:pay(500)                                                         -- 19
  w:wait(10)
  w:pay(3)                                                           -- 20
  local all = w:events()
  truthy(#all >= 15, "a record per money change, got " .. #all)
  intD(all)
  eq(w:recordedSum(), w.money - start)
  eq(w:events("transfer")[1].d, -1000)
  eq(w:events("postage")[2].d, -30)
  eq(w:events("mail")[1].d, 77)
  eq(w:events("postage")[1].d, -30)
  eq(w:events("flight")[1].d, -45)
  eq(w:events("training")[1].d, -100)
end)

test("events: handler errors are not swallowed", function()
  local w = new_world()
  w.ns.Events.handlers.COFFER_TEST_EVENT = function() error("boom") end
  local ok, err = pcall(w.fire, w, "COFFER_TEST_EVENT")
  eq(ok, false)
  truthy(tostring(err):find("boom"), "error reaches the caller")
end)

test("events: missing APIs do not error", function()
  local w = new_world({ money = 10 })
  w:login()
  for k in pairs(w.api) do
    if k ~= "CofferDB" then w.api[k] = nil end
  end
  for _, e in ipairs({ "PLAYER_MONEY", "BAG_UPDATE_DELAYED", "LOOT_OPENED", "MERCHANT_SHOW",
      "MAIL_SHOW", "TRADE_ACCEPT_UPDATE", "TRADE_CLOSED", "PLAYER_ENTERING_WORLD", "BANKFRAME_OPENED" }) do
    w:fire(e)
  end
  w.hooks.UseContainerItem(0, 1)
  w.hooks.TakeInboxMoney(1)
  w.hooks.PostItem({ id = 765 }, 1, 1)
  w.hooks.SendMail("Alty")
  w.hooks.BuyMerchantItem(1, 1)
end)

local function listedCount(w, id)
  local l = w:char().tally.listed[id]
  local n = 0
  for _, e in ipairs(l and l.entries or {}) do n = n + e.n end
  return n
end

test("events: AH post and confirm list once", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:add(765, 30)
  w:fire("AUCTION_HOUSE_SHOW")
  -- Post then Confirm with no warning between them.
  w.hooks.PostItem({ id = 765 }, 1, 10)
  w.hooks.ConfirmPostItem({ id = 765 }, 1, 10)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  eq(listedCount(w, 765), 10)
  -- Post, warning, Confirm.
  w.hooks.PostCommodity({ id = 765 }, 1, 10)
  w:fire("AUCTION_HOUSE_POST_WARNING")
  eq(listedCount(w, 765), 10)
  w.hooks.ConfirmPostCommodity({ id = 765 }, 1, 10)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  eq(listedCount(w, 765), 20)
  -- Post, warning, then the window closes.
  w.hooks.PostItem({ id = 765 }, 1, 10)
  w:fire("AUCTION_HOUSE_POST_WARNING")
  w:fire("AUCTION_HOUSE_CLOSED")
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.ConfirmPostItem({ id = 765 }, 1, 10)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  eq(listedCount(w, 765), 20)
end)

test("events: burst of AH posts charges every deposit as a deposit", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:add(765, 20)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 3)
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 3)
  w:pay(-30)                                  -- a deposit can be charged before the auction exists
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 2)
  w:pay(-30)
  w:pay(-200)
  eq(listedCount(w, 765), 20)
  eq(#w:events("ahdeposit"), 2)
  eq(w:events("ahbuy")[1].d, -200)
end)

test("events: a two-auction PostItem charges two deposits, both deposits", function()
  -- Swiss Miss on 12-18: ahdeposit -83 then ahbuy -83 a second later, for one post of two boots.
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
  eq(w:char().tally.bags[2318][1].o, "bought")
  eq(w:char().tally.bags[2318][1].cost, 30)
  eq(w:char().lots, {}, "the lot is used up")
end)

test("events: a commodity charge that doesn't divide evenly carries its exact cost; selling all loses no copper", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.StartCommoditiesPurchase(2318, 20)
  w:fire("COMMODITY_PRICE_UPDATED", 30, 601)
  w.hooks.ConfirmCommoditiesPurchase(2318, 20)
  w:pay(-601)
  w:add(2318, 20)
  eq(w:char().tally.bags[2318][1].cost, 601 / 20)
  w:fire("AUCTION_HOUSE_CLOSED")
  w:fire("MERCHANT_SHOW")
  w:sell(2318)  -- 20 at 15c: 300c back for 601c paid
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")[1]
  eq({ sale.d, sale.cost, sale.profit }, { 300, 601, -301 })
end)

test("events: an item bought by bid arrives by mail and still carries its cost", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w.auctions[77] = { id = 13057 }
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
  eq(#w:events("ahbuy"), 1)
end)

test("events: legacy AH buyout records the item from the browse list", function()
  local w = new_world({ money = 10000, client = "era" })
  w:login()
  w.browse[3] = { id = 2318, count = 5 }
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PlaceAuctionBid("list", 3, 250)
  w:pay(-250)
  eq({ w:events("ahbuy")[1].item, w:events("ahbuy")[1].n }, { 2318, 5 })
end)

test("events: lots older than 7 days are dropped at login", function()
  local w = new_world({ money = 0, client = "forever" })
  w:login()
  local now = w.api.time()
  w.ns.Bags.AddLot(w:char(), 2318, 5, 100, now - 8 * 86400)
  w.ns.Bags.AddLot(w:char(), 2318, 2, 60, now - 86400)
  w.ns.Bags.AddLot(w:char(), 765, 1, 10, now - 9 * 86400)
  local again = new_world({ money = 0, client = "forever", db = w:db() })
  again.clock = w.clock
  again:login()
  eq(again:char().lots, { [2318] = { { n = 2, total = 60, t = now - 86400 } } })
end)

test("events: a cancelled auction back in the bags keeps its crafted origin", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w:wait(11)
  w:fire("TRADE_SKILL_SHOW")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2963)
  w:add(4470, 1)
  w:fire("TRADE_SKILL_CLOSE")
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 4470 }, 1, 1, nil, 500)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 9)
  w:remove(4470, 1)
  w.owned[1] = { auctionID = 9, itemKey = { itemID = 4470 }, quantity = 1, status = 0 }
  w:wait(30)
  w.hooks.CancelAuction(9)
  w:add(4470, 1)
  eq(listedCount(w, 4470), 0)
  eq(w:char().tally.bags[4470][1].o, "crafted")
  eq(w:char().tally.bags[4470][1].est, nil)
end)

test("events: an item bought at the AH long after a cancel is not taken for the cancel", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w:wait(11)
  w:fire("AUCTION_HOUSE_SHOW")
  w.owned[1] = { auctionID = 9, itemKey = { itemID = 4470 }, quantity = 1, status = 0 }
  w.hooks.CancelAuction(9)
  w:wait(11)
  w:pay(-40)
  w:add(4470, 1)
  eq(w:char().tally.bags[4470][1].o, "bought")
end)

test("events: training, flights and vendor buys keep what was bought", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w.trainer[1] = { name = "Tailoring", sub = "Journeyman" }
  w.trainer[2] = { name = "Red Woolen Boots", sub = "" }
  w:fire("TRAINER_SHOW")
  w.hooks.BuyTrainerService(1)
  w.hooks.BuyTrainerService(2)
  w:pay(-500)
  w:pay(-200)
  w:fire("TRAINER_CLOSED")
  local tr = w:events("training")
  eq({ tr[1].ch, tr[2].ch }, { "Tailoring (Journeyman)", "Red Woolen Boots" })
  w.taxiNames[2] = "Sentinel Hill, Westfall"
  w:fire("TAXIMAP_OPENED")
  w.hooks.TakeTaxiNode(2)
  w:fire("TAXIMAP_CLOSED")
  w:pay(-50)
  eq(w:events("flight")[1].ch, "Sentinel Hill, Westfall")
  w.merchant[1] = { id = 2318, price = 30, stack = 1 }
  w.merchant[2] = { id = 159, price = 25, stack = 5 }
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  w:buy(2)
  w:fire("MERCHANT_CLOSED")
  local vb = w:events("vendorbuy")
  eq({ vb[1].item, vb[1].n, vb[2].item, vb[2].n }, { 2318, 1, 159, 5 })
end)

-- The training records as "name=copper", in order.
local function trainingNames(w)
  local out = {}
  for _, e in ipairs(w:events("training")) do out[#out + 1] = tostring(e.ch) .. "=" .. -e.d end
  return out
end
-- A world at an open trainer whose rows are { name, rank, cost }.
local function trainerWorld(rows)
  local w = new_world({ money = 100000, client = "forever" })
  w:login()
  for i, r in ipairs(rows) do w.trainer[i] = { name = r[1], sub = r[2] or "", cost = r[3] } end
  w:fire("TRAINER_SHOW")
  return w
end

test("events: two skills charged as one money change get a record each", function()
  local w = trainerWorld({ { "Hammer of Justice", "Rank 2", 4320 }, { "Redemption", "Rank 2", 4320 },
    { "Seal of Fury", "Rank 3", 5490 } })
  w.hooks.BuyTrainerService(1)
  w.hooks.BuyTrainerService(2)
  w.hooks.BuyTrainerService(3)
  w:pay(-8640)
  w:pay(-5490)
  eq(trainingNames(w), { "Hammer of Justice (Rank 2)=4320", "Redemption (Rank 2)=4320", "Seal of Fury (Rank 3)=5490" })
  eq(w:recordedSum(), -8640 - 5490)
end)

test("events: three skills in one money change", function()
  local w = trainerWorld({ { "Concentration Aura", "", 3060 }, { "Holy Light", "Rank 4", 3060 },
    { "Seal of the Crusader", "Rank 2", 3060 } })
  for i = 1, 3 do w.hooks.BuyTrainerService(i) end
  w:pay(-9180)
  eq(trainingNames(w), { "Concentration Aura=3060", "Holy Light (Rank 4)=3060", "Seal of the Crusader (Rank 2)=3060" })
end)

test("events: Train clicked twice on one skill charges and names it once", function()
  local w = trainerWorld({ { "Blessing of Wisdom", "Rank 2", 4320 }, { "Hammer of Justice", "Rank 2", 4320 } })
  w.hooks.BuyTrainerService(1)
  w.hooks.BuyTrainerService(1) -- the list hadn't caught up; the server refuses this one
  w:pay(-4320)
  w.hooks.BuyTrainerService(1) -- again, after its money came
  w.hooks.BuyTrainerService(2)
  w:pay(-4320)
  eq(trainingNames(w), { "Blessing of Wisdom (Rank 2)=4320", "Hammer of Justice (Rank 2)=4320" })
end)

test("events: a refused skill before the paid ones is dropped", function()
  local w = trainerWorld({ { "Divine Intervention", "", 8100 }, { "Exorcism", "Rank 2", 7200 } })
  w.hooks.BuyTrainerService(1) -- too low a level: no money moves
  w.hooks.BuyTrainerService(2)
  w:pay(-7200)
  eq(trainingNames(w), { "Exorcism (Rank 2)=7200" })
end)

test("events: with no cost from the client, training names go oldest first", function()
  local w = trainerWorld({ { "Tailoring", "Journeyman" }, { "Red Woolen Boots" } })
  w.hooks.BuyTrainerService(1)
  w.hooks.BuyTrainerService(2)
  w:pay(-500)
  w:pay(-200)
  eq(trainingNames(w), { "Tailoring (Journeyman)=500", "Red Woolen Boots=200" })
end)

-- A world past its login's settling window, with a merchant row per { id, price, stack } bought once.
local function crafter(buys)
  local w = new_world({ money = 100000, client = "forever" })
  w:login()
  settle(w)
  w:fire("MERCHANT_SHOW")
  for i, b in ipairs(buys or {}) do
    w.merchant[i] = { id = b[1], price = b[2], stack = b[3] or 1 }
    w:buy(i)
  end
  w:fire("MERCHANT_CLOSED")
  return w
end
local function cast(w) w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2963) end

test("events: a crafted item carries the cost of the bought materials it used", function()
  local w = crafter({ { 2320, 100 } })
  w:add(2318, 2)                                           -- guessed: market price, none in the test
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:remove(2320, 1, false); w:remove(2318, 2, false); w:add(4470, 1)   -- one bag update
  local e = w:char().tally.bags[4470][1]
  eq({ e.o, e.mc, e.mun, e.mest, e.cost, e.mp }, { "crafted", 100, true, nil, nil, nil })
  eq(w:db().crafts[4470].mats[1], { id = 2320, n = 1, copper = 100, how = "bought" })
  eq(w:db().crafts[4470].mats[2], { id = 2318, n = 2, copper = 0, how = "unpriced" })
  eq(w:db().crafts[4470].n, 1)
  eq(w:char().tally.bags[2320], nil)
  eq(w:char().tally.bags[2318], nil)
end)

test("events: materials shown after the product still cost the product (Create All)", function()
  local w = crafter({ { 2320, 100 } })
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:add(4470, 1)                                           -- the product first
  eq(w:char().tally.bags[4470][1].mp, true)
  w:wait(0.3)
  w:remove(2320, 1)                                        -- its materials in the next update
  local e = w:char().tally.bags[4470][1]
  eq({ e.mc, e.mp }, { 100, nil })
  w:wait(2)
  w:fire("BAG_UPDATE_DELAYED")
  eq(w:char().tally.bags[4470][1].mc, 100)
  eq(w:db().crafts[4470].mats[1].id, 2320)
end)

test("events: a chained craft carries the intermediate's cost", function()
  local w = crafter({ { 2592, 90, 3 }, { 2320, 100 } })
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:remove(2592, 3, false); w:add(2997, 1)                 -- Bolt of Woolen Cloth from 3 Wool Cloth
  eq(w:char().tally.bags[2997][1].mc, 90)
  w:wait(2)
  cast(w)
  w:remove(2997, 1, false); w:remove(2320, 1, false); w:add(4470, 1)
  eq(w:char().tally.bags[4470][1].mc, 190)
  eq(w:db().crafts[4470].mats[2], { id = 2997, n = 1, copper = 90, how = "crafted" })
end)

test("events: a craft that never shows its materials keeps no cost", function()
  local w = crafter()
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:add(4470, 1)
  w:wait(2)
  cast(w)                                                  -- the next craft settles the last one
  local e = w:char().tally.bags[4470][1]
  eq({ e.o, e.mc, e.mp }, { "crafted", nil, nil })
end)

test("events: one craft making two kinds of item splits its cost between them", function()
  local w = crafter({ { 765, 500, 5 } })                   -- 5 herbs for 500c
  w.ns.Prices = { Value = function(id) return ({ [2589] = 10, [4470] = 60 })[id] end }
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:remove(765, 5, false); w:add(2589, 3, false); w:add(4470, 2)   -- one bag update
  local a, b = w:char().tally.bags[2589][1], w:char().tally.bags[4470][1]
  eq({ a.o, a.mc, a.mest, a.mp }, { "crafted", 100 / 3, true, nil }) -- 100c of 500 for 3
  eq({ b.o, b.mc, b.mest, b.mp }, { "crafted", 200, true, nil })    -- 400c for 2
  eq({ w:db().crafts[2589].cost, w:db().crafts[2589].others }, { 100, 1 })
  eq(w:db().crafts[4470].mats[1].n, 5)
end)

test("events: two kinds of item shown before their materials both get a share of the cost", function()
  local w = crafter({ { 765, 500, 5 } })
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:add(2589, 3, false); w:add(4470, 2)                    -- the products first, no prices
  eq({ w:char().tally.bags[2589][1].mp, w:char().tally.bags[4470][1].mp }, { true, true })
  w:wait(0.3)
  w:remove(765, 5)                                         -- by count: 300c for 3, 200c for 2
  local a, b = w:char().tally.bags[2589][1], w:char().tally.bags[4470][1]
  eq({ a.mc, a.mp, b.mc, b.mp }, { 100, nil, 100, nil })
end)

test("events: a product shown first, then the materials with a second product: both get a share", function()
  local w = crafter({ { 765, 500, 5 } })
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:add(2589, 3)                                           -- the first product alone
  w:wait(0.3)
  w:remove(765, 5, false); w:add(4470, 2)                  -- then the materials and the second product
  local a, b = w:char().tally.bags[2589][1], w:char().tally.bags[4470][1]
  eq({ a.mc, a.mp, b.mc, b.mp }, { 100, nil, 100, nil })   -- by count: 300c for 3, 200c for 2
  eq({ w:db().crafts[2589].others, w:db().crafts[4470].others }, { 1, 1 })
end)

test("events: one item shown before and after its materials shares the cost per unit and has no others", function()
  local w = crafter({ { 765, 500, 5 } })
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:add(2589, 3)                                           -- 3 shown first
  w:wait(0.3)
  w:remove(765, 5, false); w:add(2589, 2)                  -- then the materials with 2 more
  for _, e in ipairs(w:char().tally.bags[2589]) do eq({ e.mc, e.mp, e.mest }, { 100, nil, nil }) end
  eq(w:db().crafts[2589].others, 0)
end)

test("events: a craft that made two kinds of item and never showed its materials leaves neither pending", function()
  local w = crafter()
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:add(2589, 3, false); w:add(4470, 2)
  w:wait(2)
  cast(w)                                                  -- the next craft settles both
  for _, id in ipairs({ 2589, 4470 }) do
    local e = w:char().tally.bags[id][1]
    eq({ e.o, e.mc, e.mp }, { "crafted", nil, nil }, "item " .. id)
  end
end)

test("events: items from a loot window are marked as drops", function()
  local w = new_world({ money = 0, client = "forever" })
  w:login()
  settle(w)
  loot(w, { { id = 2318, n = 2 } })                        -- the source could not be read
  w:add(2318, 2)
  w:fire("LOOT_CLOSED")
  local e = w:char().tally.bags[2318][1]
  eq({ e.loot, e.est }, { true, true })
  w:wait(5)
  w:add(2589, 1)                                           -- nothing explains this one
  eq(w:char().tally.bags[2589][1].loot, nil)
end)

test("events: crafted gear you wore is marked worn", function()
  local w = crafter({ { 2320, 100 } })
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:remove(2320, 1, false); w:add(4313, 1)
  w:fire("TRADE_SKILL_CLOSE")
  w:equip(4313, 8)
  w:unequip(8)
  eq(w:char().tally.bags[4313][1].worn, true)
end)

test("events: Swiss Miss's boots: bought materials, a craft, an AH sale, the profit in Crafted", function()
  local w = new_world({ money = 100000, client = "forever" })
  w:login()
  settle(w)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.StartCommoditiesPurchase(2318, 2)
  w:fire("COMMODITY_PRICE_UPDATED", 300, 600)
  w.hooks.ConfirmCommoditiesPurchase(2318, 2)
  w:pay(-600)
  w:add(2318, 2)
  w:fire("AUCTION_HOUSE_CLOSED")
  w:fire("TRADE_SKILL_SHOW")
  cast(w)
  w:remove(2318, 2, false); w:add(4313, 1)
  w:fire("TRADE_SKILL_CLOSE")
  eq(w:char().tally.bags[4313][1].mc, 600)
  w:wait(5)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 4313 }, 1, 1, nil, 2293)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:remove(4313, 1, false)
  w:pay(-83)
  w:fire("AUCTION_HOUSE_CLOSED")
  w.inbox[1] = { sender = "Auction House", subject = "Auction successful: Red Woolen Boots", money = 2178 + 83,
    invoice = { type = "seller", name = "Red Woolen Boots", bid = 2293, deposit = 83, cut = 115, count = 1 } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(2178 + 83)
  local sale = w:events("ah")[1]
  eq({ sale.o, sale.d, sale.cost, sale.profit, sale.p }, { "crafted", 2178, 600, 1578, 2293 })
  local cell = w:session().activity.crafted.ah[4313]
  eq({ cell[1], cell[2], cell.k.n, cell.k.c, cell.k.g }, { 1578, 1, 1, 600, 2178 })
end)

test("events: wearing one of three crafted boots marks only that one; the others sell as Crafted", function()
  local w = crafter({ { 2320, 300, 3 } })
  w:fire("TRADE_SKILL_SHOW")
  for _ = 1, 3 do
    cast(w)
    w:remove(2320, 1, false); w:add(4313, 1)
    w:wait(2)
  end
  w:fire("TRADE_SKILL_CLOSE")
  w:equip(4313, 8)
  w:wait(1)
  w:add(4313, 0)                                           -- another bag read while it is worn
  w:fire("MERCHANT_SHOW")
  local slot = w:slotOf(4313)
  w.hooks.UseContainerItem(0, slot)
  w:remove(4313, 2, false)
  w:pay(440)
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")[1]
  eq({ sale.o, sale.n, sale.cost, sale.profit }, { "crafted", 2, 200, 240 })
end)

test("events: a purchase charged a little under its quote, with a deposit owed, is still the purchase", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w:add(765, 10)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 5)
  w.hooks.StartCommoditiesPurchase(2318, 5)
  w:fire("COMMODITY_PRICE_UPDATED", 30, 150)
  w.hooks.ConfirmCommoditiesPurchase(2318, 5)
  w:pay(-145)
  w:pay(-12)
  eq(w:events("ahbuy")[1].item, 2318)
  eq(w:events("ahdeposit")[1].item, 765)
  eq(w:char().lots[2318][1].total, 145)
end)

test("events: a won auction's invoice uses up its lot, so a later gift is not bought", function()
  local w = new_world({ money = 10000, client = "era" })
  w:login()
  settle(w)
  w.browse[3] = { id = 2318, count = 5 }
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PlaceAuctionBid("list", 3, 250)
  w:pay(-250)
  w:fire("AUCTION_HOUSE_CLOSED")
  w.inbox[1] = { sender = "Auction House", subject = "Auction won: Light Leather", items = { { id = 2318, n = 5 } },
    invoice = { type = "buyer", name = "Light Leather", bid = 250, deposit = 0, cut = 0, count = 5 } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w:add(2318, 5)
  w:fire("MAIL_CLOSED")
  eq(w:char().tally.bags[2318][1].cost, 50)
  eq(w:char().lots and w:char().lots[2318], nil)
  w:wait(60)
  w.inbox[1] = { sender = "Guildie", subject = "For you", items = { { id = 2318, n = 5 } } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w:add(2318, 5)
  w:fire("MAIL_CLOSED")
  eq(w:char().tally.bags[2318][2].o, "mail")
end)

test("events: an outbid refund drops the bid's lot", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  w.auctions[77] = { id = 13057 }
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PlaceBid(77, 5000)
  w:pay(-5000)
  w:fire("AUCTION_HOUSE_CLOSED")
  truthy(w:char().lots[13057], "the bid left a lot")
  w.inbox[1] = { sender = "Auction House", subject = "Outbid on Bloodpike", money = 5000 }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(5000)
  eq(w:char().lots[13057], nil)
end)

test("events: commodities that land before their money are bought at the quote and leave no lot", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  settle(w)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.StartCommoditiesPurchase(2318, 5)
  w:fire("COMMODITY_PRICE_UPDATED", 30, 150)
  w.hooks.ConfirmCommoditiesPurchase(2318, 5)
  w:add(2318, 5)
  w:pay(-150)
  eq({ w:char().tally.bags[2318][1].o, w:char().tally.bags[2318][1].cost }, { "bought", 30 })
  eq(w:events("ahbuy")[1].item, 2318)
  eq(w:char().lots and w:char().lots[2318], nil)
end)

test("events: a vendor sale or an AH post during a craft is not taken as a material", function()
  local w = crafter({ { 2320, 200, 2 } })
  loot(w, { { id = 2589, n = 3, guid = "Creature-0-1-2-3-4-5" } })
  w:add(2589, 3)
  w:fire("LOOT_CLOSED")
  w:wait(5)
  w:fire("TRADE_SKILL_SHOW")
  w:fire("MERCHANT_SHOW")
  cast(w)
  w.hooks.UseContainerItem(0, w:slotOf(2589))
  w:remove(2589, 3)                                        -- the sale's bag update comes before its money
  w:pay(39)
  w:remove(2320, 1, false); w:add(4313, 1)
  w:fire("MERCHANT_CLOSED")
  eq(w:events("vendor")[1].o, "mob")
  eq(#w:db().crafts[4313].mats, 1)
  eq(w:char().tally.bags[4313][1].mc, 100)
  w:wait(2)
  w:fire("AUCTION_HOUSE_SHOW")
  cast(w)
  w.hooks.PostItem({ id = 4313 }, 1, 1, nil, 2293)
  w:remove(4313, 1)                                        -- the post's bag update comes before CREATED
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:remove(2320, 1, false); w:add(4313, 1)
  local listed = w:char().tally.listed[4313].entries[1]
  eq({ listed.o, listed.mc }, { "crafted", 100 })
  eq(w:char().tally.bags[4313][1].mc, 100)
end)

test("events: guild-paid repair does not mark the next buy", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.merchant[1] = { id = 159, price = 25, stack = 5 }
  w:fire("MERCHANT_SHOW")
  w.hooks.RepairAllItems(true)
  w:buy(1)
  eq(#w:events("repair"), 0)
  eq(w:events("vendorbuy")[1].d, -25)
end)

test("events: traded items landing before TRADE_CLOSED are trade", function()
  local w = new_world({ money = 0 })
  w:login()
  w.tradePartner = "Stranger"
  w:fire("TRADE_SHOW")
  w:add(2318, 1)                      -- an item lands while the window is still open, not accepted
  w.tradeIn[1] = { id = 2318, n = 2 }
  w:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  w:add(2318, 2)
  w:fire("TRADE_CLOSED")
  local bags = w:char().tally.bags[2318]
  eq(#bags, 1)
  eq(bags[1].o, "trade")
  eq(bags[1].n, 2)
end)

test("events: Sell Junk button sales are credited per item", function()
  local w = new_world({ money = 0 })
  w:login()
  loot(w, { { id = 4865, n = 2, guid = "Creature-0-1-2-3-4-5" } })
  w:add(4865, 2)
  w:fire("LOOT_CLOSED")
  w:add(2318, 1)
  w:wait(5)
  w:fire("MERCHANT_SHOW")
  w.hooks.SellAllJunkItems()
  w:remove(4865, 2)
  w:pay(6)
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")
  eq(#sale, 1)
  eq({ sale[1].item, sale[1].n, sale[1].d, sale[1].o }, { 4865, 2, 6, "mob" })
  eq(w:char().tally.bags[2318][1].n, 1)
end)

test("events: refused AH post leaves tally and counter unchanged", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 10, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 10)
  w:fire("LOOT_CLOSED")
  w:wait(5)
  local before = deepcopy(w:char().tally.bags[765])
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 765 }, 1, 10)
  w:fire("AUCTION_HOUSE_SHOW_ERROR", 1)     -- e.g. no gold for the deposit
  eq(w:char().tally.listed[765], nil)
  eq(w:char().tally.bags[765], before)
  w:pay(-301)
  w:add(2318, 2)
  w:fire("AUCTION_HOUSE_CLOSED")
  w:fire("BAG_UPDATE_DELAYED")
  eq(w:events("ahbuy")[1].d, -301)
  eq(#w:events("ahdeposit"), 0)
  eq(w:char().tally.bags[2318][1].cost, 301 / 2)
  eq(w:char().tally.bags[765], before, "reconcile adds no guess")
end)

test("events: failed send then successful retry moves exactly n into transit", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 3)
  w:fire("LOOT_CLOSED")
  local sid = w:session().id
  w:wait(10)
  w:fire("MAIL_SHOW")
  w.send[1] = { id = 765, n = 3 }
  w:remove(765, 3)
  w.hooks.SendMail("Alty", "herbs", "")
  w:fire("MAIL_FAILED")
  eq(w:db().transit and w:db().transit["Alty-Realm"], nil, "nothing in transit after a failed send")
  eq(w:char().tally.bags[765], { { o = "herbing", n = 3, s = sid, c = "Mainy-Realm", z = 1448 } })
  w.hooks.SendMail("Alty", "herbs", "")
  w:fire("MAIL_SEND_SUCCESS")
  eq(w:db().transit["Alty-Realm"][765], { { o = "herbing", n = 3, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:char().tally.bags[765], nil)
end)

test("events: send refused without an answer stages nothing past MAIL_CLOSED", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  w:add(765, 3)
  w:fire("MAIL_SHOW")
  w.send[1] = { id = 765, n = 3 }
  w.hooks.SendMail("Alty", "herbs", "")
  w:fire("MAIL_CLOSED")
  w:fire("MAIL_SEND_SUCCESS")
  eq(w:db().transit and w:db().transit["Alty-Realm"], nil)
  eq(w:char().tally.bags[765][1].n, 3)
end)

test("events: hook errors go to the error handler, not the caller", function()
  local w = new_world()
  local E = w.ns.Events
  local first, second = {}, {}
  w.api.geterrorhandler = function() return function(e) first[#first + 1] = tostring(e) end end
  E.hooks.CofferTestHook = function(a, b, c) error("hook boom " .. tostring(a) .. tostring(b) .. tostring(c)) end
  local ok = pcall(E.RunHook, "CofferTestHook", 1, nil, 3)
  eq(ok, true, "the client function's caller is not interrupted")
  eq(#first, 1)
  truthy(first[1]:find("hook boom 1nil3"), "error reaches the handler with all arguments")
  -- The handler is looked up at call time (Snag may replace it after load).
  w.api.geterrorhandler = function() return function(e) second[#second + 1] = tostring(e) end end
  E.RunHook("CofferTestHook", 1, 2, 3)
  eq(#first, 1)
  eq(#second, 1)
  -- A hook that works still runs with its arguments.
  local got
  E.hooks.CofferTestHook = function(...) got = { ... } end
  E.RunHook("CofferTestHook", "a", "b")
  eq(got, { "a", "b" })
end)

test("events: outbid refund mail is an AH refund, not mail income", function()
  local w = new_world({ money = 0 })
  w:login()
  w.api.AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s"
  w.inbox[1] = { sender = "Auction House", subject = "Outbid on Silverleaf", money = 500 }
  w.inbox[2] = { sender = "Stormwind Auction House", subject = "Something", money = 40 }
  w.inbox[3] = { sender = "Friend", subject = "gift", money = 9 }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1); w:pay(500)
  w.hooks.TakeInboxMoney(2); w:pay(40)
  w.hooks.TakeInboxMoney(3); w:pay(9)
  w:fire("MAIL_CLOSED")
  local refunds = w:events("ahbuy")
  eq(#refunds, 2)
  eq(refunds[1].d + refunds[2].d, 540)
  eq(#w:events("mail"), 1)
  eq(w:events("mail")[1].d, 9)
end)

test("events: looted coin and quest money are filed under coin and reward", function()
  local w = new_world({ money = 0 })
  w:login()
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(37)
  w:fire("LOOT_CLOSED")
  w:wait(5)
  w:fire("QUEST_TURNED_IN", 1, 100, 250); w:pay(250)
  local s = w:session()
  eq(s.activity.mob.coin[0], { 37, 0 })
  eq(s.activity.quest.reward[0], { 250, 0 })
  eq(s.activity.mob["-"], nil)
end)

test("events: the ticker alone stops counting after 5 idle minutes", function()
  local w = new_world({ money = 100 })
  w:login()
  local s = w:session()
  for _ = 1, 20 do w:wait(30); w.ns.Events.Tick() end
  eq(s.active, 300, "10 minutes of ticks with no activity")
  local w2 = new_world({ money = 100 })
  w2:login()
  local s2 = w2:session()
  for i = 1, 20 do
    w2:wait(30)
    if i % 2 == 0 then w2:pay(1) else w2.ns.Events.Tick() end
  end
  eq(s2.active, 600, "money every minute keeps it all")
  -- Own casts and loot windows are activity too.
  for i = 1, 20 do
    w2:wait(30)
    if i % 4 == 0 then w2:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
    elseif i % 4 == 2 then loot(w2, {}); w2:fire("LOOT_CLOSED")
    else w2.ns.Events.Tick() end
  end
  eq(s2.active, 1200)
end)

test("events: a stale mail money take does not take the next mail's money", function()
  -- An alt's mail queued but its money never came; the AH sale that pays is still a sale.
  local w = new_world({ money = 0 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  postHerbs(w, 10)
  w.inbox[1] = { sender = "Alty", subject = "gold", money = 500 }
  w.inbox[2] = saleMail(10)
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w.hooks.TakeInboxMoney(2); w:pay(980)
  eq(#w:events("transfer"), 0)
  eq(w:events("ah")[1].d, 950)
  w:fire("MAIL_CLOSED")
  -- The other way round: a stale AH sale ahead of the alt's money.
  local w2 = new_world({ money = 0 })
  w2:login()
  w2.ns.Alts.Add(w2:db(), "Alty", "Realm")
  postHerbs(w2, 10)
  w2.inbox[1] = saleMail(10)
  w2.inbox[2] = { sender = "Alty", subject = "gold", money = 500 }
  w2:fire("MAIL_SHOW")
  w2.hooks.TakeInboxMoney(1)
  w2.hooks.TakeInboxMoney(2); w2:pay(500)
  eq(w2:events("transfer")[1].d, 500)
  eq(#w2:events("ah"), 0)
  eq(w2:char().tally.listed[765] ~= nil, true, "the unsold herbs stay listed")
end)

test("events: flight paid just after the taxi map closes is a flight", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:fire("TAXIMAP_OPENED")
  w.hooks.TakeTaxiNode(3)
  w:fire("TAXIMAP_CLOSED")
  w:wait(1)
  w:pay(-45)
  eq(w:events("flight")[1].d, -45)
  w:wait(10)
  w:pay(-5)
  eq(#w:events("flight"), 1, "the taxi window is short")
  eq(w:events("other")[1].d, -5)
end)

test("events: an un-accepted trade moves nothing", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  w:add(765, 3)
  w.tradePartner = "Alty"
  w:fire("TRADE_SHOW")
  w.tradeOut[1] = { id = 765, n = 3 }
  w:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  w:fire("TRADE_ACCEPT_UPDATE", 0, 0)    -- someone changed the trade
  w:fire("TRADE_CLOSED")                 -- then cancelled it
  eq(w.ns.state.tradeSnap, nil)
  eq(w.ns.state.tradeDoneAt, nil)
  w:pay(-200)
  eq(#w:events("transfer"), 0)
  eq(w:db().transit, nil)
end)

test("events: money sent with a mail is mail, not postage", function()
  local w = new_world({ money = 5000 })
  w:login()
  w:fire("MAIL_SHOW")
  w.sendMoney = 1000
  w.hooks.SendMail("Stranger", "gift", "")
  w:pay(-1030)
  w.sendMoney = 0
  w.hooks.SendMail("Stranger", "hi", "")
  w:pay(-30)
  w:fire("MAIL_CLOSED")
  eq(w:events("mail")[1].d, -1030)
  eq(w:events("postage")[1].d, -30)
  eq(#w:events("mail"), 1)
end)

test("events: left-click merchant purchase is bought with its cost", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.merchant[1] = { id = 159, price = 25, stack = 5 }
  w:fire("MERCHANT_SHOW")
  w.hooks.PickupMerchantItem(1)
  w:pay(-25)
  w:add(159, 5)
  w.hooks.PickupMerchantItem(0)          -- dropping an item on the merchant to sell it
  w:fire("MERCHANT_CLOSED")
  eq(w:char().tally.bags[159][1].o, "bought")
  eq(w:char().tally.bags[159][1].cost, 5)
  w.hooks.PickupMerchantItem(1)          -- merchant closed: nothing recorded, no error
end)

-- Swiss Miss at the trade supplies vendor, 2026-12-18: Blue Dye and Fine Thread bought fast.
local function supplies(w)
  w.merchant[1] = { id = 6260, price = 45, stack = 1 }
  w.merchant[2] = { id = 2321, price = 90, stack = 1 }
  w:fire("MERCHANT_SHOW")
end
-- Spent on each item from the vendor purchase records: { [item] = { d, n } }.
local function vendorTotals(w)
  local by = {}
  for _, e in ipairs(w:events("vendorbuy")) do
    local k = e.item or 0
    by[k] = by[k] or { d = 0, n = 0 }
    by[k].d, by[k].n = by[k].d + e.d, by[k].n + (e.n or 0)
  end
  return by
end

test("events: two vendor clicks paid in one money change are both counted", function()
  local w = new_world({ money = 10000 })
  w:login()
  supplies(w)
  for _ = 1, 2 do w.hooks.BuyMerchantItem(1); w:pay(-45); w:add(6260, 1) end
  w.hooks.BuyMerchantItem(1)
  w.hooks.BuyMerchantItem(1)
  w:pay(-90)                              -- the client read both charges at once
  w:add(6260, 2)
  for _ = 1, 4 do w.hooks.BuyMerchantItem(2); w:pay(-90); w:add(2321, 1) end
  eq(vendorTotals(w), { [6260] = { d = -180, n = 4 }, [2321] = { d = -360, n = 4 } })
  eq(w:recordedSum(), w.money - 10000)
end)

test("events: a merchant item picked up and put back is not a purchase", function()
  local w = new_world({ money = 10000 })
  w:login()
  supplies(w)
  for _ = 1, 2 do w.hooks.BuyMerchantItem(1); w:pay(-45); w:add(6260, 1) end
  w.hooks.PickupMerchantItem(1)           -- picked up, then put back: no money
  w.hooks.BuyMerchantItem(1, 2)           -- 2 dye from the stack split
  w:pay(-90)
  w:add(6260, 2)
  for _ = 1, 4 do w.hooks.BuyMerchantItem(2); w:pay(-90); w:add(2321, 1) end
  eq(vendorTotals(w), { [6260] = { d = -180, n = 4 }, [2321] = { d = -360, n = 4 } })
  eq(w:recordedSum(), w.money - 10000)
end)

test("events: one money change paying for two vendor items gives each its record", function()
  local w = new_world({ money = 10000 })
  w:login()
  supplies(w)
  w.hooks.BuyMerchantItem(1)
  w.hooks.BuyMerchantItem(2)
  w:pay(-135)
  w:add(6260, 1)
  w:add(2321, 1)
  eq(vendorTotals(w), { [6260] = { d = -45, n = 1 }, [2321] = { d = -90, n = 1 } })
  eq(w:recordedSum(), w.money - 10000)
end)

test("events: a vendor charge no click adds up to is the oldest click's", function()
  local w = new_world({ money = 10000 })
  w:login()
  w.merchant[1] = { id = 159, price = 25, stack = 5 }
  w:fire("MERCHANT_SHOW")
  w.hooks.BuyMerchantItem(1, 3)           -- 3 water: 15 copper expected, the charge says 16
  w:pay(-16)
  w:add(159, 3)
  local vb = w:events("vendorbuy")
  eq(#vb, 1)
  eq({ vb[1].item, vb[1].n, vb[1].d }, { 159, 3, -16 })
end)

-- Simple Wood at Honored: 38c less 10% is 34.2c. A single buy is charged (and listed) rounded up,
-- 35c; a bulk buy (at most a stack, 20) is rounded once, so 10 cost 3s 42c, not 3s 50c
-- (Swiss Miss, 2026-12-19). Row 3 is a 5c reagent that costs 4.5c at Honored.
local function woodshop(w)
  w.merchant[1] = { id = 4470, price = 35, stack = 1 }
  w.merchant[2] = { id = 2321, price = 90, stack = 1 }
  w.merchant[3] = { id = 2320, price = 5, stack = 1 }
  w:fire("MERCHANT_SHOW")
end

test("events: a discounted bulk vendor buy counts every unit", function()
  local w = new_world({ money = 10000 })
  w:login()
  woodshop(w)
  w.hooks.BuyMerchantItem(3, 20)          -- a stack of 20 at 4.5c: 90c, not 20 x 5c
  w:pay(-90)
  w:add(2320, 20)
  eq(vendorTotals(w), { [2320] = { d = -90, n = 20 } })
end)

test("events: a discounted bulk vendor buy is not the pickup put back before it", function()
  local w = new_world({ money = 10000 })
  w:login()
  woodshop(w)
  w.hooks.PickupMerchantItem(2)           -- thread picked up and put back
  w.hooks.BuyMerchantItem(1, 20)          -- a stack of wood: 6s 84c, not 7s
  w:pay(-684)
  w:add(4470, 20)
  eq(vendorTotals(w), { [4470] = { d = -684, n = 20 } })
end)

test("events: a discounted bulk buy sharing a money change keeps its discount", function()
  local w = new_world({ money = 10000 })
  w:login()
  woodshop(w)
  w.hooks.BuyMerchantItem(1, 10)          -- listed 3s 50c, charged 3s 42c
  w.hooks.BuyMerchantItem(2)
  w:pay(-432)
  w:add(4470, 10)
  w:add(2321, 1)
  eq(vendorTotals(w), { [4470] = { d = -342, n = 10 }, [2321] = { d = -90, n = 1 } })
  eq(w:recordedSum(), w.money - 10000)
end)

test("events: trades never write transit", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  w:add(765, 3)
  w.tradePartner = "Alty"
  w:fire("TRADE_SHOW")
  w.tradeOut[1] = { id = 765, n = 3 }
  w:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  w:remove(765, 3)
  w:fire("TRADE_CLOSED")
  eq(w:db().transit == nil or w:db().transit["Alty-Realm"] == nil, true)
end)

test("events: transit older than 30 days is pruned at login", function()
  local w = new_world({ money = 1000 })
  w:login()
  local db = w:db()
  local now = w.api.time()
  db.transit = {
    ["Alty-Realm"] = { [765] = { { o = "herbing", n = 3 } }, [2589] = { { o = "mob", n = 2 } } },
    ["Old-Realm"] = { [4470] = { { o = "crafted", n = 1 } } },
    ["Fresh-Realm"] = { [2318] = { { o = "skinning", n = 4 } } },
  }
  db.transitAt = { ["Alty-Realm"] = { [765] = now - 31 * 86400, [2589] = now - 29 * 86400 },
                   ["Old-Realm"] = { [4470] = now - 40 * 86400 } }
  w:login()                              -- a new login
  eq(db.transit["Alty-Realm"][765], nil)
  eq(db.transitAt["Alty-Realm"][765], nil)
  eq(db.transit["Alty-Realm"][2589][1].n, 2)
  eq(db.transit["Old-Realm"], nil)
  eq(db.transitAt["Old-Realm"], nil)
  eq(db.transit["Fresh-Realm"][2318][1].n, 4, "an entry with no date is kept")
  eq(db.transitAt["Fresh-Realm"][2318], now, "and dated from now")
end)

test("events: mailing to an alt dates the transit entry", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  w:add(765, 3)
  w:fire("MAIL_SHOW")
  w.send[1] = { id = 765, n = 3 }
  w.hooks.SendMail("Alty", "herbs", "")
  w:fire("MAIL_SEND_SUCCESS")
  eq(w:db().transitAt["Alty-Realm"][765], w.api.time())
end)

-- WoW Forever: GetRealmName() answers "" (GoldCap Core/ForeverScan.lua notes it), so the key falls
-- back to the server number in the player's GUID; without that too, to "Forever".
test("events: Forever empty realm still makes a character, session and records money", function()
  local w = new_world({ money = 1000 })
  w.realm = ""
  w.api.UnitGUID = function(unit) if unit == "player" then return "Player-4412-0A1B2C3D" end end
  w:login()
  truthy(w.api.CofferDB.chars["Mainy-4412"], "char keyed by GUID server")
  truthy(w:session(), "session begun")
  w.money = 2100
  w:fire("QUEST_TURNED_IN", 1, 0, 1100)
  w:fire("PLAYER_MONEY")
  local q = w:events("quest")
  eq(#q, 1)
  eq(q[1].d, 1100)
end)

test("events: no realm and no GUID falls back to Forever", function()
  local w = new_world({ money = 0 })
  w.realm = nil
  w:login()
  truthy(w.api.CofferDB.chars["Mainy-Forever"], "char keyed Forever")
  truthy(w:session(), "session begun")
end)

test("events: normalized realm name is preferred", function()
  local w = new_world({ money = 0 })
  w.realm = ""
  w.api.GetNormalizedRealmName = function() return "Area52" end
  w:login()
  truthy(w.api.CofferDB.chars["Mainy-Area52"], "char keyed by normalized realm")
end)

test("events: bought gear you wore and then sold is Gear resold, at the full price", function()
  local w = new_world({ money = 20000 })
  w:login()
  w:char().bankCounts = {}  -- bank seen: Reconcile may lower counts
  w.merchant[1] = { id = 13057, price = 11061, stack = 1 }
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  w:fire("MERCHANT_CLOSED")
  w:wait(60)
  w:equip(13057, 16)
  local list = w:char().tally.bags[13057]
  truthy(list and list[1], "kept while equipped")
  eq(list[1].o, "bought")
  eq(list[1].cost, 11061)
  eq(list[1].worn, true)
  w:wait(600)
  w:unequip(16)
  eq(w:char().tally.bags[13057][1].worn, true)
  w:fire("MERCHANT_SHOW")
  w:sell(13057)
  w:fire("MERCHANT_CLOSED")
  local sale = w:events("vendor")[1]
  eq(sale.o, "gear")
  eq(sale.d, 5382)
  eq(sale.profit, nil)
  eq(w:recordedSum(), w.money - 20000)
end)

test("events: gear you are wearing is not dropped from the tally", function()
  local w = new_world({ money = 0 })
  w:login()
  w:char().bankCounts = {}  -- bank seen: Reconcile may lower counts
  w:add(13057, 1)
  local before = w:char().tally.bags[13057][1].o
  w:equip(13057, 16)
  eq(w:char().tally.bags[13057][1].o, before)
  eq(w:char().tally.bags[13057][1].worn, nil, "only bought gear is marked worn")
end)

-- Forever: walking from the mailbox straight to another NPC can shut it with no MAIL_CLOSED.
test("events: opening another NPC window ends a mail visit that never said it closed", function()
  for _, case in ipairs({
    { "TRAINER_SHOW", "training" }, { "AUCTION_HOUSE_SHOW", "ahbuy" }, { "TAXIMAP_OPENED", "flight" },
  }) do
    local w = new_world({ money = 10000 })
    w:login()
    w:fire("MAIL_SHOW")
    w:fire(case[1])
    w:pay(-4050)
    eq(#w:events("postage"), 0, case[1])
    eq(#w:events(case[2]), 1, case[1])
  end
end)

test("events: an AH deposit after a mail visit that never closed is a deposit", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:fire("MAIL_SHOW")
  postHerbs(w, 10)
  eq(#w:events("postage"), 0)
  eq(#w:events("ahdeposit"), 1)
end)

test("events: mail context ends when the client says the mailbox is shut", function()
  local w = new_world({ money = 1000 })
  local open = true
  w.api.Enum = { PlayerInteractionType = { MailInfo = 17 } }
  w.api.C_PlayerInteractionManager = { IsInteractingWithNpcOfType = function(k) return k == 17 and open end }
  w:login()
  w:fire("MAIL_SHOW")
  w.hooks.SendMail("Stranger")
  w:pay(-30)
  eq(#w:events("postage"), 1, "a real send is still postage")
  open = false
  loot(w, { { n = 42, guid = "Creature-0-1-1-1-1-1" } })
  w:pay(42)
  eq(#w:events("mail"), 0)
  eq(w:events("loot")[1].o, "mob")
end)

-- Open All: the client can answer several mail takes with one PLAYER_MONEY.
local function oneLineSale(id, w, net)
  return { sender = "Auction House", subject = "Auction successful", money = net,
    invoice = { type = "seller", name = w.items[id].name, bid = net, deposit = 0, cut = 0, count = 2 } }
end

test("events: several mails paid in one money change are each credited", function()
  local w = new_world({ money = 0 })
  w:login()
  local ids, nets = { 765, 2589, 4470, 2318 }, { 218, 1189, 149, 60 }
  for i, id in ipairs(ids) do
    w:add(id, 2)
    w.ns.Tally.List(w:char(), id, w.items[id].name, 2)
    w.inbox[i] = oneLineSale(id, w, nets[i])
  end
  w.inbox[5] = { sender = "Friend", subject = "gift", money = 7 }
  w:fire("MAIL_SHOW")
  for i = 1, 5 do w.hooks.TakeInboxMoney(i) end
  w:pay(218 + 1189)
  w:pay(149 + 60 + 7)
  w:fire("MAIL_CLOSED")
  local got = {}
  for _, e in ipairs(w:events("ah")) do got[#got + 1] = { e.item, e.d } end
  eq(got, { { 765, 218 }, { 2589, 1189 }, { 4470, 149 }, { 2318, 60 } })
  eq(w:events("mail")[1].d, 7)
  eq(#w:events("other"), 0)
  eq(w:char().tally.listed, {}, "no sold lot stays listed")
  eq(w:recordedSum(), w.money)
end)

test("events: mail money that matches no mail does not use up a sale", function()
  local w = new_world({ money = 0 })
  w:login()
  w:add(765, 2)
  w.ns.Tally.List(w:char(), 765, w.items[765].name, 2)
  w.inbox[1] = oneLineSale(765, w, 1100)
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(712)
  w:pay(1100)
  eq(#w:events("other"), 0, "no made-up plus and minus")
  eq(w:events("mail")[1].d, 712)
  eq(w:events("ah")[1].d, 1100)
end)

test("events: a party member's coin share is mob coin, whatever window is open", function()
  local w = new_world({ money = 0 })
  w.api.IsInGroup = function() return true end
  w:login()
  w:pay(33)                                             -- nobody's window
  w:fire("MAIL_SHOW"); w:pay(64); w:fire("MAIL_CLOSED")  -- reading mail, nothing taken
  w:fire("TRAINER_SHOW"); w:pay(12); w:fire("TRAINER_CLOSED")
  eq(w:session().activity.mob.coin[0], { 109, 0 })
  eq(#w:events("other") + #w:events("mail"), 0)
  -- Spending, mail money and guild bank money are still what they are.
  w:pay(-5)
  eq(w:events("other")[1].d, -5)
  w.inbox[1] = { sender = "Friend", subject = "gift", money = 9 }
  w:fire("MAIL_SHOW"); w.hooks.TakeInboxMoney(1); w:pay(9); w:fire("MAIL_CLOSED")
  eq(w:events("mail")[1].d, 9)
  w.api.Enum = { PlayerInteractionType = { GuildBanker = 10 } }
  w.api.C_PlayerInteractionManager = { IsInteractingWithNpcOfType = function(k) return k == 10 end }
  w:pay(5000)
  eq(w:events("other")[2].d, 5000)
end)

test("events: unexplained coins while alone stay Other", function()
  local w = new_world({ money = 0 })
  w.api.IsInGroup = function() return false end
  w:login()
  w:pay(33)
  eq(w:events("other")[1].d, 33)
end)

test("events: a loot window not ready on LOOT_READY is read on LOOT_OPENED", function()
  local w = new_world({ money = 0 })
  w:login()
  w.loot = {}
  w:fire("LOOT_READY", true)
  w.loot = { { n = 0, guid = "Creature-0-1-2-3-4-5" }, { id = 765, n = 1, guid = "Creature-0-1-2-3-4-5" } }
  w:fire("LOOT_OPENED", true)
  w:pay(37); w:add(765, 1)
  w:fire("LOOT_CLOSED")
  eq(w:session().activity.mob.coin[0], { 37, 0 })
  eq(w:char().tally.bags[765][1].o, "mob")
end)

local SOLD = "A buyer has been found for your auction of %s."

test("events: sale line gets the price it was listed at", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.api.ERR_AUCTION_SOLD_S = SOLD
  w:add(765, 10)
  w:add(13057, 1)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 4200)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w.hooks.PostItem({ id = 13057 }, 1, 1, 50000, 123456)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 2)
  w:fire("AUCTION_HOUSE_CLOSED")
  local E = w.ns.Events
  eq(E.SaleNote(SOLD:format("Silverleaf")), SOLD:format("Silverleaf") .. " (listed at 42s each)")
  eq(E.SaleNote(SOLD:format("Bloodpike")), SOLD:format("Bloodpike") .. " (listed at 12g 34s 56c)")
  local ok, msg, extra = E.SystemFilter(nil, "CHAT_MSG_SYSTEM", SOLD:format("Bloodpike"), "x")
  eq({ ok, msg, extra }, { false, SOLD:format("Bloodpike") .. " (listed at 12g 34s 56c)", "x" })
  -- Not a sale line, or an item that is not listed: left alone.
  eq(E.SaleNote("You pet Orange Tabby."), nil)
  eq(E.SaleNote(SOLD:format("Linen Cloth")), nil)
  eq(select("#", E.SystemFilter(nil, "CHAT_MSG_SYSTEM", "You pet Orange Tabby.")), 1)
end)

test("events: sale line shows a range for listings at different prices", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.api.ERR_AUCTION_SOLD_S = SOLD
  w:add(765, 20)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 4200)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  -- Post, warning, Confirm: one post, at the price the Confirm gives.
  w.hooks.PostItem({ id = 765 }, 1, 1, nil, 3800)
  w:fire("AUCTION_HOUSE_POST_WARNING")
  w.hooks.ConfirmPostItem({ id = 765 }, 1, 1, nil, 3800)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  eq(w.ns.Events.SaleNote(SOLD:format("Silverleaf")), SOLD:format("Silverleaf") .. " (listed at 38s to 42s each)")
end)

test("events: a returned listing drops its price", function()
  local w = new_world({ money = 1000 })
  w:login()
  postHerbs(w, 5)
  local l = w:char().tally.listed[765]
  l.entries[1].p = 900
  w.ns.Tally.Unlist(w:char(), 765, 5)
  for _, e in ipairs(w:char().tally.bags[765]) do eq(e.p, nil) end
end)

test("events: listings posted without a price add nothing to the sale line", function()
  local w = new_world({ money = 1000 })
  w:login()
  w.api.ERR_AUCTION_SOLD_S = SOLD
  postHerbs(w, 10)
  eq(w.ns.Events.SaleNote(SOLD:format("Silverleaf")), nil)
end)

test("events: probe names a gathering cast and the loot line shows the last one", function()
  local w = new_world({ money = 0 })
  w.api.C_Spell = { GetSpellName = function(id) return id == 2366 and "Herbalism" or nil end }
  local printed = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
  w:login(); w.ns.state.probe = true
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 2366)
  for _, m in ipairs(printed) do truthy(not m:find("cast 2366", 1, true), "a cast is saved, not printed: " .. m) end
  w.loot = { { id = 765, n = 1, guid = "GameObject-0-1" } }
  w:fire("LOOT_READY", false)
  local p = w:db().probe
  truthy(p[#p - 1]:find("cast 2366 Herbalism", 1, true), "cast line")
  truthy(p[#p]:find("cast=2366 Herbalism", 1, true), "loot line names the last cast")
end)

test("events: probe leaves out casts that earn nothing, but the loot line still names one", function()
  local w = new_world({ money = 0, client = "forever" })
  w.api.C_TradeSkillUI = recipes({ [1229737] = 13057 })
  w:login(); w.ns.state.probe = true
  local function cast(id) w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, id) end
  local function casts()
    local out = {}
    for _, l in ipairs(w:db().probe or {}) do out[#out + 1] = l:match("cast (%d+) ") end
    return out
  end
  cast(5201); cast(768)       -- Claw, Cat Form
  eq(casts(), {})
  w.loot = { { id = 765, n = 1, guid = "GameObject-0-1" } }
  w:fire("LOOT_READY", false)
  local p = w:db().probe
  truthy(p[#p]:find("cast=768", 1, true), "an opening spell Coffer doesn't know still shows: " .. p[#p])
  cast(1229737); cast(921)    -- a recipe, Pick Pocket
  eq(casts(), { "1229737", "921" })
  w:fire("TRADE_SKILL_SHOW"); cast(2963)
  eq(casts(), { "1229737", "921", "2963" })
end)

test("events: a gathering spell Coffer has no ID for is known by its translated name", function()
  local w = new_world()
  w.api.C_Spell = { GetSpellName = function(id)
    if id == 2575 or id == 999002 then return "Bergbau" end
  end }
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 999002)
  w:wait(0.3)
  loot(w, { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } })
  w:wait(0.2)
  w:add(765, 3)
  w:fire("LOOT_CLOSED")
  eq(w:char().tally.bags[765][1].o, "mining")
end)

-- Classic Era / TBC Anniversary: the old auction house has no AUCTION_HOUSE_AUCTION_CREATED. A
-- PostAuction call is only pending: a stack is listed once it shows up, by its deposit charge or by
-- AUCTION_MULTISELL_UPDATE(created, total). AUCTION_MULTISELL_FAILURE keeps only what went up.
local function sellItem(w, n)
  w.api.GetAuctionSellItemInfo = function()
    return "Linen Cloth", nil, n, 1, true, 0, 0, n, 10, 2589
  end
end

local function herbedLinen(w)
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 2589, n = 10, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(2589, 10)
  w:fire("LOOT_CLOSED")
  w:wait(5)
end

test("legacy AH: a post lists the stacks and its deposit is AH deposits", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  herbedLinen(w)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.api.GetAuctionSellItemInfo = function() end   -- the slot is empty by the time the hook runs
  w.hooks.PostAuction(100, 200, 1, 5, 2)
  eq(listedCount(w, 2589), 0, "nothing is listed before the auction shows up")
  w:remove(2589, 10, false)
  w:pay(-30)
  eq(listedCount(w, 2589), 5, "a stack is listed on its deposit")
  eq(w:events("ahdeposit")[1].d, -30)
  w:pay(-30)
  eq(listedCount(w, 2589), 10)
  eq(w:char().tally.listed[2589].entries[1].p, 40)
  eq(#w:events("ahdeposit"), 2, "each stack is charged")
  w:fire("AUCTION_MULTISELL_UPDATE", 2, 2)
  eq(listedCount(w, 2589), 10, "an update for a stack already listed adds nothing")
  w:fire("AUCTION_HOUSE_CLOSED")
  w.inbox[1] = { sender = "Auction House", subject = "Auction successful: Linen Cloth", money = 100,
    invoice = { type = "seller", name = "Linen Cloth", bid = 100, deposit = 0, cut = 0, count = 5 } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(100)
  w:fire("MAIL_CLOSED")
  local ah = w:events("ah")
  eq(#ah, 1)
  eq(ah[1].item, 2589, "the sale found its listing")
  eq(ah[1].o, "herbing")
end)

test("legacy AH: a failed multi-stack post lists only what went up", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 10)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 2)
  w:pay(-30)
  w:fire("AUCTION_MULTISELL_UPDATE", 1, 2)
  w:fire("AUCTION_MULTISELL_FAILURE")
  eq(listedCount(w, 2589), 5)
  eq(w:char().tally.bags[2589][1].n, 5)
  w:pay(-30)
  eq(#w:events("ahdeposit"), 1, "the stack that never went up owes no deposit")
end)

test("legacy AH: a deposit charged just after the failure is still a deposit", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 10)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 2)
  w:fire("AUCTION_MULTISELL_UPDATE", 1, 2)
  w:fire("AUCTION_MULTISELL_FAILURE")
  w:pay(-30)
  eq(#w:events("ahdeposit"), 1)
  eq(listedCount(w, 2589), 5)
end)

test("legacy AH: an update before the charges leaves the listing alone", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 10)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 2)
  w:fire("AUCTION_MULTISELL_UPDATE", 2, 2)
  w:pay(-30)
  w:pay(-30)
  eq(#w:events("ahdeposit"), 2)
  eq(listedCount(w, 2589), 10)
end)

test("legacy AH: a buy after a refused post is a buy, not a deposit", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 5)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 1, false)   -- confirmation cancelled: nothing follows
  w:wait(10)
  w:pay(-50)
  eq(w:events("ahbuy")[1].d, -50)
  eq(#w:events("ahdeposit"), 0)
  eq(listedCount(w, 2589), 0)
  eq(w:char().tally.bags[2589][1].n, 5)
end)

test("legacy AH: a buy long after a multi-stack post's last stack is a buy", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 10)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 2)
  w:fire("AUCTION_MULTISELL_UPDATE", 1, 2)
  w:wait(10)
  w:pay(-50)
  eq(w:events("ahbuy")[1].d, -50)
  eq(#w:events("ahdeposit"), 0)
  eq(listedCount(w, 2589), 5)
end)

test("legacy AH: a post error drops a post that never went up", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 5)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 1)
  w:fire("AUCTION_HOUSE_POST_ERROR")
  w:pay(-50)
  eq(w:events("ahbuy")[1].d, -50)
  eq(listedCount(w, 2589), 0)
end)

test("legacy AH: a multi-stack post lists a stack per update", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 15)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 3)
  w:fire("AUCTION_MULTISELL_UPDATE", 1, 3)
  eq(listedCount(w, 2589), 5)
  w:fire("AUCTION_MULTISELL_UPDATE", 3, 3)
  eq(listedCount(w, 2589), 15)
end)

test("legacy AH: a post that needs confirmation and is confirmed lists once", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 5)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 1, false)   -- refused: the client asks first
  eq(listedCount(w, 2589), 0)
  w.hooks.PostAuction(100, 200, 1, 5, 1, true)    -- the confirmation sends it again
  w:pay(-30)
  eq(listedCount(w, 2589), 5)
  eq(w:events("ahdeposit")[1].d, -30)
end)

test("legacy AH: a post whose confirmation is cancelled lists nothing", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 5)
  sellItem(w, 5)
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.hooks.PostAuction(100, 200, 1, 5, 1, false)
  w:fire("AUCTION_HOUSE_CLOSED")
  eq(listedCount(w, 2589), 0)
  eq(w:char().tally.bags[2589][1].n, 5)
end)

test("legacy AH: a post reads the sell slot as it is, not an older capture", function()
  local w = new_world({ money = 1000, client = "era" })
  w:login()
  w:add(2589, 5); w:add(765, 5)
  sellItem(w, 5)                                   -- Linen Cloth, captured below
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("NEW_AUCTION_UPDATE")
  w.api.GetAuctionSellItemInfo = function()        -- now Silverleaf, with no update seen
    return "Silverleaf", nil, 5, 1, true, 0, 0, 5, 10, 765
  end
  w.hooks.PostAuction(100, 200, 1, 5, 1)
  w:pay(-30)
  eq(listedCount(w, 765), 5)
  eq(listedCount(w, 2589), 0)
end)

test("events: bank gold: warband deposit and withdrawal are transfers", function()
  local w = new_world({ client = "retail", money = 5000 })
  w:login()
  w.hooks.DepositMoney(2, 500)
  w:pay(-500)
  local t = w:events("transfer")
  eq(#t, 1)
  eq(t[1].ch, "warband")
  eq(t[1].d, -500)
  w.hooks.WithdrawMoney(2, 300)
  w:pay(300)
  t = w:events("transfer")
  eq(#t, 2)
  eq(t[2].ch, "warband")
  eq(t[2].d, 300)
  w.hooks.DepositMoney(0, 10)
  w:pay(-10)
  eq(#w:events("transfer"), 2, "the character bank type is not a transfer")
  eq(w:events("other")[1].d, -10)
end)

test("events: bank gold: guild bank withdrawal is a transfer, also in a group", function()
  local w = new_world({ client = "tbc", money = 0 })
  w.api.IsInGroup = function() return true end
  w:login()
  w.hooks.WithdrawGuildBankMoney(700)
  w:pay(700)
  local t = w:events("transfer")
  eq(#t, 1)
  eq(t[1].ch, "guild")
  eq(t[1].d, 700)
  eq(#w:events("loot"), 0)
  eq(w:session().activity.mob, nil)
end)

test("events: bank gold: a deposit claims only a loss and a withdrawal only a gain", function()
  local w = new_world({ client = "retail", money = 5000 })
  w:login()
  w.hooks.WithdrawMoney(2, 300)
  w:pay(-20)                        -- not the withdrawal
  eq(#w:events("transfer"), 0)
  eq(w:events("other")[1].d, -20)
  w:pay(300)                        -- the withdrawal itself, still inside its window
  eq(#w:events("transfer"), 1)
  eq(w:events("transfer")[1].d, 300)
  eq(w:events("transfer")[1].ch, "warband")
  w.hooks.DepositGuildBankMoney(100)
  w:pay(40)                         -- not the deposit
  eq(w:events("other")[2].d, 40)
  w:pay(-100)
  eq(#w:events("transfer"), 2)
  eq(w:events("transfer")[2].d, -100)
  eq(w:events("transfer")[2].ch, "guild")
end)

test("events: bank gold: a change after the window is not a transfer", function()
  local w = new_world({ client = "retail", money = 5000 })
  w:login()
  w.hooks.DepositMoney(2, 100)
  w:wait(4)
  w:pay(-20)
  eq(#w:events("transfer"), 0)
  eq(w:events("other")[1].d, -20)
end)

test("events: spending at transmog, barber, reforge and Black Market windows", function()
  local w = new_world({ client = "retail", money = 5000 })
  w:login()
  w:fire("TRANSMOGRIFY_OPEN"); w:pay(-110); w:fire("TRANSMOGRIFY_CLOSE")
  w:fire("BARBER_SHOP_OPEN"); w:pay(-25); w:fire("BARBER_SHOP_CLOSE")
  w:fire("FORGE_MASTER_OPENED"); w:pay(-340); w:fire("FORGE_MASTER_CLOSED")
  w:fire("BLACK_MARKET_OPEN"); w:pay(-9000); w:fire("BLACK_MARKET_CLOSE")
  eq(#w:events("transmog"), 1)
  eq(w:events("transmog")[1].d, -110)
  eq(#w:events("barber"), 1)
  eq(w:events("barber")[1].d, -25)
  eq(#w:events("reforge"), 1)
  eq(w:events("reforge")[1].d, -340)
  eq(#w:events("ahbuy"), 1)
  eq(w:events("ahbuy")[1].d, -9000)
  eq(#w:events("other"), 0)
end)

test("events: a barber visit whose close never came does not take a later flight", function()
  local w = new_world({ client = "retail", money = 1000 })
  w:login()
  w:fire("BARBER_SHOP_OPEN")   -- BARBER_SHOP_CLOSE is lost
  w:fire("TAXIMAP_OPENED")
  w.hooks.TakeTaxiNode(3)
  w:fire("TAXIMAP_CLOSED")
  w:wait(1)
  w:pay(-45)
  eq(#w:events("flight"), 1)
  eq(#w:events("barber"), 0)
end)

test("events: a loading screen ends transmog, barber, reforge and Black Market visits", function()
  for _, open in ipairs({ "TRANSMOGRIFY_OPEN", "BARBER_SHOP_OPEN", "FORGE_MASTER_OPENED", "BLACK_MARKET_OPEN" }) do
    local w = new_world({ client = "retail", money = 1000 })
    w:login()
    w:fire(open)                 -- its close is lost
    w:fire("PLAYER_ENTERING_WORLD", false, false)
    w:pay(-20)
    eq(#w:events("other"), 1, open)
    eq(w:events("other")[1].d, -20, open)
  end
end)

test("events: a party member's coin share at transmog, barber, reforge or Black Market is mob coin", function()
  for _, open in ipairs({ "TRANSMOGRIFY_OPEN", "BARBER_SHOP_OPEN", "FORGE_MASTER_OPENED", "BLACK_MARKET_OPEN" }) do
    local w = new_world({ client = "retail", money = 0 })
    w.api.IsInGroup = function() return true end
    w:login()
    w:fire(open)
    w:pay(30)
    eq(#w:events("other"), 0, open)
    eq(w:session().activity.mob.coin[0], { 30, 0 }, open)
  end
end)

-- WoW Token and crafting orders.
local function craftMail(w, reason, money, at)
  w.craftReasons = w.craftReasons or {}
  w.craftReasons[at or 1] = { reason = reason, commissionPaid = money }
  w.api.C_Mail = { GetCraftingOrderMailInfo = function(i) return w.craftReasons[i] end }
end
local function takeMail(w, mail, delta)
  w.inbox[1] = mail
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(delta)
end

test("events: token: a WoW Token bought with gold is spent on the token", function()
  local w = new_world({ client = "retail", money = 5000000 })
  w:login()
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:pay(-2500000)
  eq(#w:events("token"), 1)
  eq(w:events("token")[1].d, -2500000)
  eq(#w:events("other"), 0)
end)

test("events: token: with no price known, a change after the window is not the token", function()
  local w = new_world({ client = "retail", money = 5000000 })
  w:login()
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:wait(6)
  w:pay(-1000)
  eq(#w:events("token"), 0)
  eq(w:events("other")[1].d, -1000)
end)

-- The buy dialog shows C_WowTokenPublic.GetGuaranteedPrice() and gives the player time to Accept;
-- the gold moves only after that.
local TOKEN_PRICE = 2500000
local function tokenPrice(w, price)
  w.api.C_WowTokenPublic = { GetGuaranteedPrice = function() return price end }
end

test("events: token: a slow Accept still pays for the token at its guaranteed price", function()
  local w = new_world({ client = "retail", money = 5000000 })
  tokenPrice(w, TOKEN_PRICE)
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:wait(30)
  w:pay(-TOKEN_PRICE)
  eq(#w:events("token"), 1)
  eq(w:events("token")[1].d, -TOKEN_PRICE)
  eq(#w:events("ahbuy"), 0)
  w:pay(-TOKEN_PRICE)
  eq(#w:events("token"), 1, "claimed once")
end)

test("events: token: another AH purchase while the token waits is an AH purchase", function()
  local w = new_world({ client = "retail", money = 5000000 })
  tokenPrice(w, TOKEN_PRICE)
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:wait(2)
  w:pay(-9000)
  eq(#w:events("token"), 0)
  eq(w:events("ahbuy")[1].d, -9000)
  w:wait(10)
  w:pay(-TOKEN_PRICE)
  eq(#w:events("token"), 1, "the purchase stayed armed")
end)

test("events: token: closing the auction house disarms the purchase", function()
  for _, price in ipairs({ TOKEN_PRICE, false }) do
    local w = new_world({ client = "retail", money = 5000000 })
    if price then tokenPrice(w, price) end
    w:login()
    w:fire("AUCTION_HOUSE_SHOW")
    w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
    w:fire("AUCTION_HOUSE_CLOSED")
    w:wait(1)
    w:pay(-TOKEN_PRICE)
    eq(#w:events("token"), 0, tostring(price))
    eq(#w:events("other"), 1, tostring(price))
  end
end)

test("events: token: past 60 s the purchase is no longer armed", function()
  local w = new_world({ client = "retail", money = 5000000 })
  tokenPrice(w, TOKEN_PRICE)
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:wait(61)
  w:pay(-TOKEN_PRICE)
  eq(#w:events("token"), 0)
  eq(#w:events("ahbuy"), 1)
end)

test("events: token: its exact price wins over an owed AH deposit, which stays owed", function()
  local w = new_world({ client = "retail", money = 5000000 })
  tokenPrice(w, TOKEN_PRICE)
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 765 }, 1, 1, 100, 200)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:pay(-TOKEN_PRICE)
  eq(#w:events("token"), 1)
  eq(#w:events("ahdeposit"), 0)
  eq(w.ns.state.posts, 1, "the deposit is still owed")
  w:pay(-30)
  eq(w:events("ahdeposit")[1].d, -30)
  eq(w.ns.state.posts, 0)
end)

test("events: token: the server's answer alone does not arm a purchase", function()
  local w = new_world({ client = "retail", money = 5000000 })
  tokenPrice(w, TOKEN_PRICE)
  w:login()
  w:fire("TOKEN_BUY_RESULT")
  w:pay(-TOKEN_PRICE)
  eq(#w:events("token"), 0)
  eq(#w:events("other"), 1)
end)

test("events: token: a WoW Token sold comes by mail as other income, not an AH sale", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  takeMail(w, { sender = "Auction House", subject = "Auction successful: WoW Token", money = 2400000,
    invoice = { type = "seller", name = "WoW Token", bid = 2500000, deposit = 0, cut = 100000, count = 1 } }, 2400000)
  eq(#w:events("ah"), 0)
  eq(#w:events("token"), 1)
  eq(w:events("token")[1].d, 2400000)
  eq(w:session().activity.income.token[0], { 2400000, 0 }, "other income, channel token")
end)

test("events: crafting orders: the fee for a placed order is spent on crafting orders", function()
  local w = new_world({ client = "retail", money = 100000 })
  w:login()
  w.hooks.PlaceNewOrder()
  w:pay(-12000)
  eq(#w:events("craftorder"), 1)
  eq(w:events("craftorder")[1].d, -12000)
  w:wait(6)
  w:pay(-50)
  eq(#w:events("craftorder"), 1, "after the window it is other")
  eq(w:events("other")[1].d, -50)
end)

test("events: crafting orders: a fulfilled order's commission by mail is crafted income", function()
  local w = new_world({ client = "retail", money = 0 })
  craftMail(w, 5, 9000)
  w:login()
  takeMail(w, { sender = "Crafting Orders", subject = "Order complete", money = 9000 }, 9000)
  local r = w:events("craftorder")
  eq(#r, 1)
  eq(r[1].o, "crafted")
  eq(r[1].ch, "commission")
  eq(r[1].d, 9000)
  eq(w:session().activity.crafted.commission[0], { 9000, 0 })
end)

test("events: crafting orders: a cancelled or expired order's refund is other income", function()
  local w = new_world({ client = "retail", money = 0 })
  craftMail(w, 2, 0)
  w:login()
  takeMail(w, { sender = "Crafting Orders", subject = "Order cancelled", money = 7000 }, 7000)
  eq(#w:events("craftorder"), 1)
  eq(w:events("craftorder")[1].o, nil)
  eq(w:events("craftorder")[1].d, 7000)
  eq(w:session().activity.income.craftorder[0], { 7000, 0 })
  eq(w:session().activity.crafted, nil)
end)

test("events: crafting orders: Mists has none of these and a money change is other", function()
  local w = new_world({ client = "mists", money = 100000 })
  w:login()
  w:pay(-12000)
  eq(#w:events("other"), 1)
  eq(#w:events("craftorder"), 0)
end)

test("events: token: an open merchant decides over a token window", function()
  local w = new_world({ client = "retail", money = 5000 })
  w:login()
  w:fire("MERCHANT_SHOW")
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:pay(-40)
  eq(#w:events("token"), 0)
  eq(#w:events("vendorbuy"), 1)
end)

test("events: crafting orders: an AH deposit inside the order window is a deposit and is charged", function()
  local w = new_world({ client = "retail", money = 5000 })
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PlaceNewOrder()
  w.hooks.PostItem({ id = 765 }, 1, 1, 100, 200)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  eq(w.ns.state.posts, 1)
  w:pay(-30)
  eq(#w:events("ahdeposit"), 1)
  eq(#w:events("craftorder"), 0)
  eq(w.ns.state.posts, 0, "the deposit was charged")
end)

test("events: token: a token bought at the AH with nothing owed is the token", function()
  local w = new_world({ client = "retail", money = 5000000 })
  w:login()
  w:fire("AUCTION_HOUSE_SHOW")
  w:fire("TOKEN_BUY_CONFIRM_REQUIRED")
  w:pay(-2500000)
  eq(#w:events("token"), 1)
  eq(#w:events("ahbuy"), 0)
end)

test("events: token: the token's name is requested, so a fresh session still finds the sale", function()
  local w = new_world({ client = "retail", money = 0 })
  local loaded = false
  w.api.C_Item.RequestLoadItemDataByID = function(id) if id == 122270 then loaded = true end end
  local base = w.api.GetItemInfo
  w.api.GetItemInfo = function(item) if item == 122270 and not loaded then return nil end return base(item) end
  w.api.C_Item.GetItemInfo = nil
  w:login()
  takeMail(w, { sender = "Auction House", subject = "Auction successful: WoW Token", money = 2400000,
    invoice = { type = "seller", name = "WoW Token", bid = 2500000, deposit = 0, cut = 100000, count = 1 } }, 2400000)
  eq(#w:events("ah"), 0)
  eq(#w:events("token"), 1)
end)

test("events: crafting orders: Open All pays a commission, a token sale and a player mail at once", function()
  local w = new_world({ client = "retail", money = 0 })
  craftMail(w, 5, 9000, 1)
  w:login()
  w.inbox[1] = { sender = "Crafting Orders", subject = "Order complete", money = 9000 }
  w.inbox[2] = { sender = "Auction House", subject = "Auction successful: WoW Token", money = 2400000,
    invoice = { type = "seller", name = "WoW Token", bid = 2500000, deposit = 0, cut = 100000, count = 1 } }
  w.inbox[3] = { sender = "Stranger", subject = "Hi", money = 500 }
  w:fire("MAIL_SHOW")
  for i = 1, 3 do w.hooks.TakeInboxMoney(i) end
  w:pay(9000 + 2400000 + 500)
  eq(w:events("craftorder")[1].d, 9000)
  eq(w:events("craftorder")[1].o, "crafted")
  eq(w:events("token")[1].d, 2400000)
  eq(w:events("mail")[1].d, 500)
  eq(#w:events("other"), 0)
end)

test("events: crafting orders: refund reasons 1, 3, 4 are refunds; reason 0 and unknown ones are plain mail", function()
  for _, c in ipairs({ { 1, "craftorder" }, { 3, "craftorder" }, { 4, "craftorder" }, { 0, "mail" }, { 99, "mail" } }) do
    local w = new_world({ client = "retail", money = 0 })
    craftMail(w, c[1], 0)
    w:login()
    takeMail(w, { sender = "Crafting Orders", subject = "x", money = 700 }, 700)
    eq(#w:events(c[2]), 1, "reason " .. c[1])
    eq(w:events(c[2])[1].o, nil)
  end
end)

-- Warband bank (Retail and Forever): items keep their origin through the account-wide pool.
local function herbs(w, n)
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = n, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, n)
  w:fire("LOOT_CLOSED")
end
local function poolHeld(w, id)
  local n = 0
  for _, e in ipairs(w:db().warband and w:db().warband[id] or {}) do n = n + e.n end
  return n
end

test("events: pickups are remembered for reports", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local r = w:db().recentPickups
  local last = r[#r]
  eq(last.item, 765)
  eq(last.n, 5)
  eq(last.o, "herbing")
  truthy(last.t, "has a time")
end)

test("bug: the context lists gold and pickups in time order, with wall-clock times", function()
  local w = new_world({ client = "retail", money = 1000 })
  w:login()
  w:wait(10)
  w:pay(500)
  w:wait(10)
  herbs(w, 5)
  w:wait(10)
  w:pay(700)
  local out = w.ns.Events.ContextText()
  local l = {}
  for line in (out .. "\n"):gmatch("(.-)\n") do l[#l + 1] = line end
  eq(#l, 4, out)
  truthy(l[1]:find(", at %d%d%d%d%-%d%d%-%d%d %d%d:%d%d$"), "summary has the date: " .. l[1])
  truthy(l[2]:find("^%d%d%-%d%d %d%d:%d%d:%d%d gold 500 "), l[2])
  truthy(l[3]:find("^%d%d%-%d%d %d%d:%d%d:%d%d item 765 x5 herbing"), l[3])
  truthy(l[4]:find("^%d%d%-%d%d %d%d:%d%d:%d%d gold 700 "), l[4])
end)

test("bug: a guessed pickup is marked in the context", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  w:add(765, 2)
  local out = w.ns.Events.ContextText()
  truthy(out:find("item 765 x2 %S+ %(guess%)"), out)
end)

local INSTALL = "Coffer: to report a problem, install or update Snag. It makes a report to paste at bugs.chrissiena.com."

local function snagWorld(snag)
  local w = new_world({ client = "retail", money = 0 })
  local said = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
  w.api.SnagAPI = snag
  return w, said
end

test("bug: /coffer bug opens Snag's report box for Coffer", function()
  local opened = {}
  local w = snagWorld({ API = 1, SetContext = function() end,
    ReportProblem = function(f) opened[#opened + 1] = f end })
  w:login()
  w.ns.Events.Slash("bug")
  eq(#opened, 1)
  eq(opened[1], "Coffer")
end)

test("bug: Coffer gives Snag its context at load", function()
  local folder, fn
  local w = snagWorld({ API = 1, ReportProblem = function() end,
    SetContext = function(f, c) folder, fn = f, c end })
  w:login()
  eq(folder, "Coffer")
  eq(type(fn), "function")
  herbs(w, 5)
  local text = fn()
  eq(type(text), "string")
  eq(text:sub(1, 7), "Coffer ")
  truthy(text:find("item 765 x5 herbing", 1, true), "has the pickup")
end)

test("bug: a Snag that loads later still gets the context at the first report", function()
  local w = snagWorld(nil)
  w:login()
  local fn
  w.api.SnagAPI = { API = 1, ReportProblem = function() end, SetContext = function(_, c) fn = c end }
  w.ns.Events.Slash("bug")
  eq(type(fn), "function")
end)

test("bug: without a usable SnagAPI, one install line", function()
  local cases = {
    { "nil", nil },
    { "no API", {} },
    { "raises", { API = 1, ReportProblem = function() error("x") end } },
  }
  for _, c in ipairs(cases) do
    local w, said = snagWorld(c[2])
    w:login()
    w.ns.Events.Slash("bug")
    eq(#said, 1, c[1])
    eq(said[1], INSTALL, c[1])
  end
end)

test("warband items: herbs deposited by one character keep their origin for another", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  eq(w:char().tally.bags[765], nil, "the herbs left Mainy's tally")
  eq(w:db().warband[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })

  local b = new_world({ client = "retail", db = w:db(), name = "Banky", warband = w.warband, money = 0 })
  b:login()
  truthy(b:session().id ~= sid, "Banky has a session of its own")
  b:fire("BANKFRAME_OPENED")
  b:withdraw(765, 5)
  b:fire("BANKFRAME_CLOSED")
  eq(b:char().tally.bags[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(b:db().warband[765], nil, "the pool gave them up")
  b:fire("MERCHANT_SHOW")
  b:sell(765)
  b:fire("MERCHANT_CLOSED")
  local sale = b:events("vendor")
  eq(#sale, 1)
  eq(sale[1].o, "herbing")
  eq(sale[1].s, sid)
  eq(sale[1].est, nil)
  eq(sale[1].d, 25)
end)

test("warband items: a reconcile drops pool items no longer there", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  eq(poolHeld(w, 765), 5)
  -- Changed where Coffer could not see it: 3 herbs gone, 3 Linen Cloth that never went through it.
  eq(w.warband[1].id, 765)
  w.warband[1].n = 2
  w.warband[2] = { id = 2589, n = 3 }
  w:wait(60)
  w:fire("BANKFRAME_OPENED")
  eq(w:db().warband[765], { { o = "herbing", n = 2, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:db().warband[2589][1].n, 3)
  eq(w:db().warband[2589][1].est, true, "what the pool never saw is a guess")
  eq(w:db().warbandCounts, { [765] = 2, [2589] = 3 })
  w:fire("BANKFRAME_CLOSED")
end)

test("warband items: an unreadable warband bank leaves the pool alone", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  eq(poolHeld(w, 765), 5)
  local pool = deepcopy(w:db().warband)
  local slots = w.api.C_Container.GetContainerNumSlots
  w.api.C_Container.GetContainerNumSlots = function(bag)
    if bag == w.api.Enum.BagIndex.AccountBankTab_1 then return nil end
    return slots(bag)
  end
  w:wait(60)
  w:fire("BANKFRAME_OPENED")
  w:withdraw(765, 5)
  w:fire("BANKFRAME_CLOSED")
  eq(w:db().warband, pool, "pool unchanged")
  eq(w:db().warbandCounts, { [765] = 5 }, "last seen warband kept")
  eq(w:char().bagCounts[765], 5, "the bags are still followed")
end)

test("warband items: a client without a warband bank keeps the bank as before", function()
  local w = new_world({ client = "mists", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:remove(765, 2) -- into the character bank
  w:fire("BANKFRAME_CLOSED")
  eq(w:db().warband, nil, "no pool")
  eq(w:db().warbandCounts, nil)
  eq(w:char().bankCounts, {})
  eq(w:char().bagCounts, { [765] = 3 })
  eq(w:char().tally.bags[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
end)

test("warband items: moved between a character bank tab and the warband bank they keep their origin", function()
  local w = new_world({ client = "retail", money = 0 })
  local tab, wtab = w.api.Enum.BagIndex.CharacterBankTab_9, w.api.Enum.BagIndex.AccountBankTab_9
  w:container(tab, 98); w:container(wtab, 98)
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:move(765, 5, 0, tab)           -- into the character bank: still this character's
  eq(w:char().bankCounts, { [765] = 5 })
  eq(poolHeld(w, 765), 0)
  w:move(765, 5, tab, wtab)        -- from the character bank into the warband bank
  eq(w:db().warband[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:char().tally.bags[765], nil)
  w:move(765, 2, wtab, tab)        -- some back into the character bank
  eq(w:char().tally.bags[765], { { o = "herbing", n = 2, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(poolHeld(w, 765), 3)
  w:fire("BANKFRAME_CLOSED")
end)

-- Ruling: a warband bank read before its items load would strip every pooled origin.
test("warband items: a warband bank read empty keeps the pool", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  eq(poolHeld(w, 765), 5)
  local pool, loaded = deepcopy(w:db().warband), w.warband
  w.warband = {}                   -- readable, but its items are not there yet
  w:wait(60)
  w:fire("BANKFRAME_OPENED")
  eq(w:db().warband, pool, "pool unchanged")
  eq(w:db().warbandCounts, {})
  w:fire("BANKFRAME_CLOSED")
  w.warband = loaded               -- next visit, loaded
  w:wait(60)
  w:fire("BANKFRAME_OPENED")
  eq(w:db().warband, pool)
  eq(w:db().warbandCounts, { [765] = 5 })
  w:fire("BANKFRAME_CLOSED")
end)

-- Classic clients: the bank is BANK_CONTAINER and the bags after the carried ones.
test("classic bank: items in the bank and its first bag stay in the tally", function()
  for _, c in ipairs({ "era", "tbc", "mists" }) do
    local w = new_world({ client = c, money = 0 })
    w:container(-1, 24); w:container(5, 10)
    w:login()
    herbs(w, 5)
    local sid = w:session().id
    settle(w)
    w:fire("BANKFRAME_OPENED")
    w:move(765, 3, 0, -1)
    w:move(765, 2, 0, 5)
    w:fire("BANKFRAME_CLOSED")
    w:wait(10)
    w:add(2589, 1)                 -- a bag update with nothing open: the tally is reconciled
    eq(w:char().bankCounts, { [765] = 5 }, c)
    eq(w:char().bagCounts[765], nil, c)
    eq(w:char().tally.bags[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }, c)
  end
end)

local function probeHas(w, text)
  for _, line in ipairs(w:db().probe or {}) do
    if line:find(text, 1, true) then return true end
  end
  return false
end

test("probe: containers and their slots at a loading screen, at the bank and when switched on", function()
  local w = new_world({ client = "era", money = 0 })
  w:container(-1, 24)
  w:login()
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w.ns.Events.Slash("probe")
  truthy(probeHas(w, "probe on: carried 0:32 1:0 2:0 3:0 4:0 | bank -1:24 5:0 6:0 7:0 8:0 9:0 10:0 | warband none"),
    "switched on")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  truthy(probeHas(w, "entering world: carried 0:32"), "loading screen")
  w:fire("BANKFRAME_OPENED")
  truthy(probeHas(w, "bank opened: carried 0:32"), "bank")
  local r = new_world({ client = "retail", money = 0 })
  r:login()
  r.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  r.ns.Events.Slash("probe")
  truthy(probeHas(r, "| bank 6:0 7:0 8:0 9:0 10:0 11:0 12:0 13:0 14:0 | warband 15:98 16:0"), "retail")
end)

test("probe: the bank's moves, an empty warband read and what the reconcile dropped", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  settle(w)
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w.ns.state.probe = true
  w:fire("BANKFRAME_OPENED")
  truthy(probeHas(w, "bank: warband 98 slots, empty: pool not reconciled"), "first read")
  w:deposit(765, 5)
  truthy(probeHas(w, "bank: item 765 own -5 warband +5: 5 to the pool"), "deposit")
  w.warband[1].n = 2               -- 3 taken where Coffer could not see
  w:fire("BAG_UPDATE_DELAYED")
  truthy(probeHas(w, "bank: item 765 own +0 warband -3: waiting"), "unseen change: half a move?")
  eq(probeHas(w, "bank: reconcile dropped"), false, "not yet")
  w:wait(5)
  w:fire("BAG_UPDATE_DELAYED")
  truthy(probeHas(w, "bank: reconcile dropped 3 of item 765"), "reconcile")
  w:fire("BANKFRAME_CLOSED")
end)

-- Round 1, Mists: a teleport rebuilt the world, the bags read before they had loaded, and the next
-- read picked every item up again as this session's loot.
local function unload(w, mode)
  local saved = { bag = w.bag, one = w.containers[1] }
  if mode == "slots" then
    w.containers[1] = nil          -- the bag in slot 1 is not there yet: no slots
  else
    w.bag = {}                     -- slots, but no items yet
    w.containers[1] = { slots = 16, items = {} }
  end
  return function() w.bag, w.containers[1] = saved.bag, saved.one end
end

test("bags: a read while the world loads is not a loss and picks nothing up again", function()
  for _, c in ipairs({ "mists", "retail", "era", "tbc", "forever" }) do
    for _, mode in ipairs({ "slots", "items" }) do
      local label = c .. " " .. mode
      local w = new_world({ client = c, money = 0 })
      w:container(1, 16)
      w:login()
      herbs(w, 5)
      w:move(765, 2, 0, 1)         -- two of them in the bag in slot 1
      local sid = w:session().id
      w:fire("BANKFRAME_OPENED")   -- the bank seen: a loss with nothing open now drops from the tally
      w:fire("BANKFRAME_CLOSED")
      w:wait(60)
      w:fire("PLAYER_LEAVING_WORLD")
      local reload = unload(w, mode)
      w:fire("BAG_UPDATE_DELAYED") -- during the loading screen
      w:fire("PLAYER_ENTERING_WORLD", false, false)
      w:wait(1)
      w:fire("BAG_UPDATE_DELAYED")
      reload()
      w:wait(1)
      w:fire("BAG_UPDATE_DELAYED")
      local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
      eq(w:char().tally.bags[765], herb, label)
      eq(w:char().bagCounts[765], 5, label)
      settle(w)                    -- the window over: its timer reads the bags again
      eq(w:char().tally.bags[765], herb, label .. ", after the window")
      eq(w:char().bagCounts[765], 5, label .. ", after the window")
    end
  end
end)

test("bags: right after a loading screen a pickup counts at once and a real loss when the window ends", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  w:fire("BANKFRAME_OPENED")
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  herbs(w, 1)                      -- looted straight away: more than ever seen, a pickup
  eq(w:char().tally.bags[765], { { o = "herbing", n = 6, s = sid, c = "Mainy-Realm", z = 1448 } })
  w:remove(765, 2)                 -- used straight away: held until the window ends
  eq(w:char().bagCounts[765], 6, "held")
  eq(w:char().tally.bags[765][1].n, 6, "held")
  settle(w)                        -- the timer's read: a real loss
  eq(w:char().bagCounts[765], 4)
  eq(w:char().tally.bags[765], { { o = "herbing", n = 4, s = sid, c = "Mainy-Realm", z = 1448 } })
end)

test("bags: an unloaded read long after a loading screen is taken as it is", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  w:move(765, 5, 0, 1)
  w:fire("PLAYER_LEAVING_WORLD")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(60)
  w.containers[1] = nil            -- a read missing a bag long after the loading screen is believed
  w:fire("BAG_UPDATE_DELAYED")
  eq(w:char().bagCounts[765], nil, "no settling window any more")
end)

test("probe: a read while the bags load is held, and the carried item total", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w.ns.state.probe = true
  w:fire("PLAYER_LEAVING_WORLD")
  local reload = unload(w, "items")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  truthy(probeHas(w, "entering world: carried 0:32 1:16 2:0 3:0 4:0"), "slots")
  truthy(probeHas(w, "| items 0"), "item total")
  truthy(probeHas(w, "bags: settling, 48 slots, 0 items, 1 fewer than last seen: held"), "held")
  reload()
end)

-- Round 1, Retail: the bags and the warband bank showed one deposit in two bank updates.
local function depositTwice(w, first)
  if first == "bags" then
    w:remove(765, 5)
    w.warband[1] = { id = 765, n = 5 }; w:fire("BAG_UPDATE_DELAYED")
  else
    w.warband[1] = { id = 765, n = 5 }; w:fire("BAG_UPDATE_DELAYED")
    w:remove(765, 5)
  end
end

test("warband items: a move the client shows in two bank updates keeps its origin", function()
  for _, first in ipairs({ "bags", "warband" }) do
    local w = new_world({ client = "retail", money = 0 })
    w:login()
    herbs(w, 5)
    local sid = w:session().id
    local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
    settle(w)
    w:fire("BANKFRAME_OPENED")
    depositTwice(w, first)
    eq(w:char().tally.bags[765], nil, "deposit, " .. first .. " first: left the tally")
    eq(w:db().warband[765], herb, "deposit, " .. first .. " first: in the pool")
    w:wait(1)
    if first == "bags" then
      w:add(765, 5)
      w.warband[1] = nil; w:fire("BAG_UPDATE_DELAYED")
    else
      w.warband[1] = nil; w:fire("BAG_UPDATE_DELAYED")
      w:add(765, 5)
    end
    eq(w:char().tally.bags[765], herb, "withdrawal, " .. first .. " first: back in the tally")
    eq(w:db().warband[765], nil, "withdrawal, " .. first .. " first: out of the pool")
    w:fire("BANKFRAME_CLOSED")
  end
end)

test("warband items: half a move that never completes is left to the reconcile", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w.warband[2] = { id = 2589, n = 1 } -- so the warband bank never reads empty below
  w.warband[1] = { id = 765, n = 3 }; w:fire("BAG_UPDATE_DELAYED") -- never left these bags
  eq(poolHeld(w, 765), 0, "the other side may still come with their origin: nothing guessed yet")
  eq(w:char().tally.bags[765][1].n, 5, "the bags kept theirs")
  w:wait(5)
  w:fire("BAG_UPDATE_DELAYED")
  eq(poolHeld(w, 765), 3, "it never came: guessed")
  eq(w:db().warband[765][1].est, true)
  w:remove(765, 3)                 -- used up long after: no move
  eq(w:db().warband[765][1].est, true, "still the guess")
  eq(poolHeld(w, 765), 3)
  w.warband[1] = nil; w:fire("BAG_UPDATE_DELAYED") -- taken where Coffer could not see
  eq(poolHeld(w, 765), 3, "on its way out: kept for now")
  w:wait(5)
  w:fire("BAG_UPDATE_DELAYED")
  eq(poolHeld(w, 765), 0, "never arrived: dropped")
  w:fire("BANKFRAME_CLOSED")
end)

test("warband items: an empty read before the items load, then the loaded read, is no move", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  local pool = deepcopy(w:db().warband)
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  local loaded = w.warband
  w.warband = {}
  w:fire("BANKFRAME_OPENED")       -- first read: not loaded
  w.warband = loaded; w:fire("BAG_UPDATE_DELAYED")
  eq(w:db().warband, pool, "first read empty, then loaded")
  w.warband = {}; w:fire("BAG_UPDATE_DELAYED")
  w.warband = loaded; w:fire("BAG_UPDATE_DELAYED")
  eq(w:db().warband, pool, "an empty read inside the visit")
  w:fire("BANKFRAME_CLOSED")
end)

-- Round 1 fixes, review: the settling window inside and after a loading screen.
test("bags: inside the settling window an item that leaves and comes back is not picked up again", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  w:add(2589, 3)                   -- the bags never read empty below
  local sid = w:session().id
  local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(1)
  w:remove(765, 5)
  w:wait(1)
  w:add(765, 5)
  eq(w:char().tally.bags[765], herb, "inside the window")
  settle(w)
  eq(w:char().tally.bags[765], herb, "after the window")
  eq(w:char().bagCounts[765], 5)
end)

-- The Mists case from round 1: the bank never seen, the read at entering world unloaded.
test("bags: an unloaded read at entering world, then the loaded one, doubles nothing (bank never seen)", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  local reload = unload(w, "items")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(1)
  reload()
  w:fire("BAG_UPDATE_DELAYED")
  eq(w:char().tally.bags[765], herb, "inside the window")
  settle(w)
  eq(w:char().tally.bags[765], herb, "after the window")
  eq(w:char().bagCounts[765], 5)
end)

test("bags: the timer's read after the window takes bags that loaded with no bag update", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  w:fire("BANKFRAME_OPENED")       -- the bank seen: a loss with nothing open drops from the tally
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  local reload = unload(w, "items")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(1)
  reload()
  w:remove(765, 2, false)          -- the bags load with two really gone, and no update says so
  settle(w)
  eq(w:char().bagCounts[765], 3, "read by the timer")
  eq(w:char().tally.bags[765], { { o = "herbing", n = 3, s = sid, c = "Mainy-Realm", z = 1448 } })
end)

test("bags: a partial read in the window (every slot, some items missing) picks nothing up again", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  w:add(2589, 3)
  local sid = w:session().id
  w:fire("BANKFRAME_OPENED")
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  local slot = w:slotOf(765)
  local saved = w.bag[slot]
  w.bag[slot] = nil                -- the herbs not loaded yet, the cloth is
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(1)
  w:fire("BAG_UPDATE_DELAYED")
  w.bag[slot] = saved
  w:wait(1)
  w:fire("BAG_UPDATE_DELAYED")
  local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
  eq(w:char().tally.bags[765], herb, "inside the window")
  settle(w)
  eq(w:char().tally.bags[765], herb, "after the window")
  eq(w:char().tally.bags[2589][1].n, 3)
end)

test("bags: the bank opened and closed in the window before the bags load picks nothing up again", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  w:move(765, 5, 0, 1)
  local sid = w:session().id
  w:fire("BANKFRAME_OPENED")
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  local one = w.containers[1]
  w.containers[1] = nil            -- the bag holding the herbs is not there yet
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(2)
  w:fire("BANKFRAME_OPENED")
  w:fire("BANKFRAME_CLOSED")
  w.containers[1] = one
  w:wait(1)
  w:fire("BAG_UPDATE_DELAYED")
  local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
  eq(w:char().tally.bags[765], herb, "inside the window")
  settle(w)
  eq(w:char().tally.bags[765], herb, "after the window")
  eq(w:char().bagCounts[765], 5)
end)

test("bags: an entering world that stops early still ends the window", function()
  local w = new_world({ client = "mists", money = 0 })
  w:login()
  herbs(w, 5)
  w:wait(60)
  w:fire("PLAYER_LEAVING_WORLD")
  local name = w.name
  w.name = nil                     -- UnitName("player") answers nothing: no character key
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w.name = name
  w:wait(3600)
  w:remove(765, 5)                 -- an hour later, really used up
  eq(w:char().bagCounts[765], nil)
end)

test("probe: leaving the world, reads in the settling window and a read taken as real", function()
  local w = new_world({ client = "mists", money = 0 })
  w:container(1, 16)
  w:login()
  herbs(w, 5)
  w:move(765, 5, 0, 1)
  w:wait(60)
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w.ns.state.probe = true
  w:fire("PLAYER_LEAVING_WORLD")
  truthy(probeHas(w, "leaving world: bag reads held until 10 s after entering"), "leaving")
  local one = w.containers[1]
  w.containers[1] = nil
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  truthy(probeHas(w, "bags: settling, 32 slots, 0 items, 1 fewer than last seen: held"), "held")
  w.containers[1] = one
  w:wait(1)
  w:fire("BAG_UPDATE_DELAYED")
  truthy(probeHas(w, "bags: settling, 48 slots, 5 items, 0 fewer than last seen: taken"), "taken")
  settle(w)
  eq(probeHas(w, "taken as real"), false, "nothing lost")
  w.containers[1] = nil            -- a bag missing long after: believed
  w:fire("BAG_UPDATE_DELAYED")
  truthy(probeHas(w, "bags: 32 slots, 0 items (was 48 slots, 5 items): taken as real"), "taken as real")
end)

-- Review S1: depositing onto a stack the warband bank already holds (the client merges it).
test("warband items: a second character's deposit shown warband side first keeps both origins", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sidA = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  local b = new_world({ client = "retail", db = w:db(), name = "Banky", warband = w.warband, money = 0 })
  b:login()
  herbs(b, 5)
  local sidB = b:session().id
  settle(b)
  b:fire("BANKFRAME_OPENED")
  b.warband[1].n = 10; b:fire("BAG_UPDATE_DELAYED") -- the warband side first
  b:remove(765, 5)
  b:fire("BANKFRAME_CLOSED")
  eq(b:db().warband[765], {
    { o = "herbing", n = 5, s = sidA, c = "Mainy-Realm", z = 1448 },
    { o = "herbing", n = 5, s = sidB, c = "Banky-Realm", z = 1448 },
  })
end)

-- Review S2 and S3: the visit's first read finds the warband bank not loaded, so the loaded read
-- after it shows everything there as arriving.
local function loadsLate(w)
  local loaded = w.warband
  w.warband = {}
  w:fire("BANKFRAME_OPENED")       -- first read: not loaded
  w:wait(1)
  w.warband = loaded; w:fire("BAG_UPDATE_DELAYED")
  w:wait(1)
end

test("warband items: a withdrawal just after the warband bank loads keeps its origin", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  loadsLate(w)
  w:withdraw(765, 5)               -- both sides in one update
  w:fire("BANKFRAME_CLOSED")
  w:wait(10)
  w:add(2589, 1)                   -- a quiet bag update: the tally is reconciled
  eq(w:char().tally.bags[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:db().warband[765], nil)
end)

test("warband items: a deposit shown bags side first just after the warband bank loads", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  w:wait(60)
  herbs(w, 3)
  w:wait(10)
  loadsLate(w)
  w:remove(765, 3)                 -- the bags side
  w.warband[1].n = 8; w:fire("BAG_UPDATE_DELAYED") -- the warband side
  w:fire("BANKFRAME_CLOSED")
  eq(w:db().warband[765], { { o = "herbing", n = 8, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:char().tally.bags[765], nil)
end)

-- Review S13b. As before half moves waited: the pool follows the warband bank as last read, and
-- the bags side landing after the close is a guessed pickup.
test("warband items: a withdrawal whose bags side lands after the bank closes leaves no copy in the pool", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w.warband[2] = { id = 2589, n = 1 } -- so the warband bank never reads empty below
  w:deposit(765, 5)
  w:wait(5)
  w.warband[1] = nil; w:fire("BAG_UPDATE_DELAYED") -- the warband side
  eq(poolHeld(w, 765), 5, "on its way out: kept for now")
  w:fire("BANKFRAME_CLOSED")
  eq(poolHeld(w, 765), 0, "the bank closed: the pool follows the warband bank")
  w:add(765, 5)                    -- the bags side, after the close
  eq(w:char().tally.bags[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", est = true } })
end)

-- Fix round 2. Inside the window the bank skips only a read with less of some item across the
-- bags, the character bank and the warband bank: moving items between them keeps every total.
test("bank: a deposit into the character bank inside the settling window keeps its origin", function()
  for _, c in ipairs({ "mists", "retail" }) do
    local w = new_world({ client = c, money = 0 })
    local tab = c == "mists" and -1 or w.api.Enum.BagIndex.CharacterBankTab_1
    w:container(tab, 24)
    w:login()
    herbs(w, 5)
    local sid = w:session().id
    w:wait(2)
    w:fire("BANKFRAME_OPENED")
    w:move(765, 5, 0, tab)
    w:wait(1)
    w:fire("BANKFRAME_CLOSED")
    settle(w)
    eq(w:char().bankCounts, { [765] = 5 }, c)
    eq(w:char().tally.bags[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }, c)
  end
end)

test("warband items: a deposit inside the settling window goes into the pool", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  w:wait(2)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:wait(1)
  w:fire("BANKFRAME_CLOSED")
  settle(w)
  eq(w:db().warband[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:char().tally.bags[765], nil)
end)

test("warband items: a deposit shown in two reads inside the settling window keeps its origin", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sid = w:session().id
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w.ns.state.probe = true
  w:wait(2)
  w:fire("BANKFRAME_OPENED")
  w:remove(765, 5)                 -- the bags side: less of it overall, so skipped
  truthy(probeHas(w, "bank: settling, 32 slots, 0 items, 1 fewer than last seen: held"), "skipped")
  eq(w:char().bagCounts[765], 5, "skipped")
  w.warband[1] = { id = 765, n = 5 }; w:fire("BAG_UPDATE_DELAYED") -- the warband side
  truthy(probeHas(w, "bank: settling, 32 slots, 0 items, 0 fewer than last seen: taken"), "taken")
  eq(w:db().warband[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
  eq(w:char().tally.bags[765], nil)
  w:fire("BANKFRAME_CLOSED")
  settle(w)
  eq(w:db().warband[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
end)

test("bags: entering world picks nothing up; what grew while Coffer was off is guessed after the window", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 3)
  local sid = w:session().id
  settle(w)
  eq(w:char().bagCounts, { [765] = 3 })
  local again = new_world({ client = "retail", money = 0, db = w:db() })
  again.bag = { { id = 765, n = 5 } } -- two more, put there while Coffer was off
  again:login()
  local s2 = again:session().id
  truthy(s2 ~= sid, "a session of its own")
  local function tagged()
    for _, e in ipairs(again:char().tally.bags[765] or {}) do
      if e.s == s2 then return true end
    end
    return false
  end
  eq(tagged(), false, "entering world")
  eq(again:char().bagCounts, { [765] = 5 })
  settle(again)
  eq(tagged(), false, "after the window")
  eq(again:char().tally.bags[765], {
    { o = "herbing", n = 3, s = sid, c = "Mainy-Realm", z = 1448 },
    { o = "herbing", n = 2, est = true },
  })
end)

test("probe: a bank read skipped inside the settling window leaves the next read the visit's first", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  settle(w)
  w:fire("BANKFRAME_OPENED")       -- the warband bank seen empty
  w:fire("BANKFRAME_CLOSED")
  w.warband[1] = { id = 2589, n = 3 } -- put there where Coffer could not see
  w:fire("PLAYER_LEAVING_WORLD")
  local reload = unload(w, "items")
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w.ns.state.probe = true
  w:wait(1)
  w:fire("BANKFRAME_OPENED")       -- the bags not loaded: skipped
  reload()
  w:wait(1)
  w:fire("BAG_UPDATE_DELAYED")
  truthy(probeHas(w, "bank: item 2589 own +0 warband +3: no move"), "compared with the last visit")
  w:fire("BANKFRAME_CLOSED")
end)

-- Fix round 3. Inside the settling window, a move whose gaining side shows first: the snapshot
-- already holds that half, so the read completing the move must not look like a loss.
test("warband items: inside the settling window a move shown in two reads keeps its origin", function()
  for _, first in ipairs({ "bags", "warband" }) do
    local w = new_world({ client = "retail", money = 0 })
    w:login()
    herbs(w, 5)
    local sid = w:session().id
    local herb = { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } }
    w:wait(2)
    w:fire("BANKFRAME_OPENED")
    depositTwice(w, first)
    eq(w:char().tally.bags[765], nil, "deposit, " .. first .. " first: left the tally")
    eq(w:db().warband and w:db().warband[765], herb, "deposit, " .. first .. " first: in the pool")
    w:wait(1)
    if first == "bags" then
      w:add(765, 5)
      w.warband[1] = nil; w:fire("BAG_UPDATE_DELAYED")
    else
      w.warband[1] = nil; w:fire("BAG_UPDATE_DELAYED")
      w:add(765, 5)
    end
    eq(w:char().tally.bags[765], herb, "withdrawal, " .. first .. " first: back in the tally")
    eq(w:db().warband[765], nil, "withdrawal, " .. first .. " first: out of the pool")
    w:fire("BANKFRAME_CLOSED")
    settle(w)
    eq(w:char().tally.bags[765], herb, first .. " first: after the window")
    eq(w:db().warband[765], nil, first .. " first: after the window")
  end
end)

test("warband items: in the settling window a warband-first deposit onto a pool stack keeps both origins", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herbs(w, 5)
  local sidA = w:session().id
  w:wait(2)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 5)
  w:fire("BANKFRAME_CLOSED")
  local b = new_world({ client = "retail", db = w:db(), name = "Banky", warband = w.warband, money = 0 })
  b:login()
  herbs(b, 5)
  local sidB = b:session().id
  b:wait(2)
  b:fire("BANKFRAME_OPENED")
  b.warband[1].n = 10; b:fire("BAG_UPDATE_DELAYED") -- the warband side first
  b:remove(765, 5)
  b:fire("BANKFRAME_CLOSED")
  settle(b)
  eq(b:db().warband[765], {
    { o = "herbing", n = 5, s = sidA, c = "Mainy-Realm", z = 1448 },
    { o = "herbing", n = 5, s = sidB, c = "Banky-Realm", z = 1448 },
  })
  eq(b:char().tally.bags[765], nil)
end)

test("bank: inside the settling window, after a move shown in two reads, later moves still count", function()
  local w = new_world({ client = "retail", money = 0 })
  local tab = w.api.Enum.BagIndex.CharacterBankTab_1
  w:container(tab, 24)
  w:login()
  herbs(w, 5)
  w:add(2589, 3)
  local sid = w:session().id
  local cloth = deepcopy(w:char().tally.bags[2589])
  w:wait(2)
  w:fire("BANKFRAME_OPENED")
  w.warband[1] = { id = 765, n = 5 }; w:fire("BAG_UPDATE_DELAYED") -- the warband side first
  w:remove(765, 5)
  w:move(2589, 3, 0, tab)          -- cloth into the character bank
  w:wait(1)
  w:fire("BANKFRAME_CLOSED")
  settle(w)
  eq(w:char().bankCounts, { [2589] = 3 })
  eq(w:char().tally.bags[2589], cloth, "the cloth keeps its origin")
  eq(w:db().warband[765], { { o = "herbing", n = 5, s = sid, c = "Mainy-Realm", z = 1448 } })
end)

test("events: the first load seeds the sales list from the log once", function()
  local function saved(seeded)
    return { v = 1, chars = {}, alts = {}, days = {}, nextSession = 2, salesSeeded = seeded,
             sessions = { [1] = { id = 1, char = "Tester-Realm", start = 50 } },
             events = {
               { t = 100, d = 285, cat = "ah", ch = "ah", item = 7, n = 3, o = "mining", sid = 1 },
               { t = 100, d = 95, cat = "ah", ch = "ah", item = 7, n = 1, o = "mining", sid = 1 },
             } }
  end
  local w = new_world({ db = saved() })
  w:login()
  eq(#w:db().sales, 1)
  eq(w:db().salesSeeded, true)
  w:fire("ADDON_LOADED", "Coffer")
  eq(#w:db().sales, 1)
  local w2 = new_world({ db = saved(true) })
  w2:login()
  eq(w2:db().sales, nil)
end)

test("events: the warband bank is read at login, on ACCOUNT_MONEY and at the bank", function()
  for _, client in ipairs({ "retail", "forever" }) do
    local w = new_world({ money = 1000, client = client })
    w.warbandMoney = 123456
    w:login()
    local today = w.ns.DayKey(w.api.time())
    eq(w:db().warbandGold[today], 123456, client .. ": read at login")
    w.warbandMoney = 200000
    w:fire("ACCOUNT_MONEY")
    eq(w:db().warbandGold[today], 200000, client .. ": read on ACCOUNT_MONEY")
    w.warbandMoney = 210000
    w:fire("BANKFRAME_OPENED")
    eq(w:db().warbandGold[today], 210000, client .. ": read at the bank")
  end
end)

test("events: no warband bank, no reading", function()
  for _, client in ipairs({ "era", "tbc", "mists" }) do
    local w = new_world({ money = 1000, client = client })
    w:login()
    w:fire("ACCOUNT_MONEY")
    eq(w:db().warbandGold, nil, client)
  end
end)

-- At login the account's data may not have loaded yet, so a 0 there is not saved; once the game
-- says the balance changed, or at the bank, 0 is a real balance.
test("events: a 0 at login is not saved, a 0 on ACCOUNT_MONEY is", function()
  local w = new_world({ money = 1000, client = "retail" })
  w.warbandMoney = 0
  w:login()
  eq(w:db().warbandGold, nil)
  w:fire("ACCOUNT_MONEY")
  eq(w:db().warbandGold[w.ns.DayKey(w.api.time())], 0)
  local b = new_world({ money = 1000, client = "forever" })
  b.warbandMoney = 0
  b:login()
  eq(b:db().warbandGold, nil)
  b:fire("BANKFRAME_OPENED")
  eq(b:db().warbandGold[b.ns.DayKey(b.api.time())], 0)
end)

test("events: a missing balance is not saved", function()
  local w = new_world({ money = 1000, client = "retail" })
  w.warbandMoney = nil
  w:login()
  eq(w:db().warbandGold, nil)
end)

test("probe: a quiet line is saved without printing, and the save keeps the newest 3000", function()
  local w = new_world()
  local printed = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
  w:login()
  w.ns.state.probe = true
  local E = w.ns.Events
  E.probe("said aloud")
  E.probe("kept quiet", true)
  eq(#printed, 1)
  truthy(printed[1]:find("said aloud", 1, true), printed[1])
  truthy(probeHas(w, "said aloud"), "the printed line is saved too")
  truthy(probeHas(w, "kept quiet"), "the quiet line is saved")
  for i = 1, 4000 do E.probe("line " .. i, true) end
  local p = w:db().probe
  eq(#p, 3000)
  truthy(p[1]:find("line 1001$"), p[1])
  truthy(p[3000]:find("line 4000$"), p[3000])
  eq(#printed, 1, "none of them printed")
end)

test("probe: entering the world names the character and says whether the farming clock was kept or restarted", function()
  local w = new_world()
  local printed = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
  w:login()
  w.ns.state.probe = true
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  truthy(probeHas(w, "world: Mainy-Realm login false reload false, clock kept"), "a loading screen")
  w:fire("PLAYER_ENTERING_WORLD", false, true)
  truthy(probeHas(w, "world: Mainy-Realm login false reload true, clock restarted"), "a reload")
  w:fire("PLAYER_ENTERING_WORLD", true, false)
  truthy(probeHas(w, "world: Mainy-Realm login true reload false, clock restarted"), "a login")
  local seen = 0
  for _, m in ipairs(printed) do if m:find("world: Mainy-Realm login", 1, true) then seen = seen + 1 end end
  eq(seen, 3, "each one printed")
end)

-- A world for one character on the account whose save is db (nil: a new one), on Forever, with
-- what it prints collected in w.printed.
local function probeWorld(db, name)
  local w = new_world({ client = "forever", db = db, name = name })
  w.api.GetBuildInfo = function() return "x", "1", "d", 16001 end
  w.printed = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) w.printed[#w.printed + 1] = m end }
  return w
end

local function saidOn(w)
  local n = 0
  for _, m in ipairs(w.printed) do if m == "Coffer probe: on" then n = n + 1 end end
  return n
end

test("probe: switched on, it stays on across a login and a reload and names the character each time", function()
  local w = probeWorld()
  w:login()
  eq(w.ns.state.probe, false)
  w.ns.Events.Slash("probe")
  eq(w:db().probeOn, true, "saved on")
  eq(saidOn(w), 1)
  truthy(probeHas(w, "on: Mainy-Realm (forever)"), "the on line names the character and the client")
  -- Another character logs in on the account: a fresh copy of the addon with the same save.
  local alt = probeWorld(w:db(), "Bob")
  alt:login()
  eq(alt.ns.state.probe, true, "on again after the login")
  eq(saidOn(alt), 1, "said once")
  truthy(probeHas(alt, "on: Bob-Realm (forever)"), "the on line names the new character")
  truthy(probeHas(alt, "world: Bob-Realm login true reload false, clock restarted"), "the login's world line")
  -- A reload: a fresh copy again.
  local re = probeWorld(w:db(), "Bob")
  re:fire("ADDON_LOADED", "Coffer")
  re:fire("PLAYER_ENTERING_WORLD", false, true)
  eq(re.ns.state.probe, true, "on again after the reload")
  eq(saidOn(re), 1)
  truthy(probeHas(re, "world: Bob-Realm login false reload true, clock restarted"), "the reload's world line")
  -- A loading screen keeps it on without saying so again.
  re:fire("PLAYER_ENTERING_WORLD", false, false)
  eq(saidOn(re), 1)
  truthy(probeHas(re, "world: Bob-Realm login false reload false, clock kept"), "the loading screen's world line")
end)

test("probe: switched off, it saves off and stays off at the next login", function()
  local w = probeWorld()
  w:login()
  w.ns.Events.Slash("probe")
  w.ns.Events.Slash("probe")
  eq(w.ns.state.probe, false)
  eq(w:db().probeOn, false, "saved off")
  eq(w.printed[#w.printed], "Coffer probe: off")
  local count = #w:db().probe
  local alt = probeWorld(w:db(), "Bob")
  alt:login()
  eq(alt.ns.state.probe, false)
  eq(saidOn(alt), 0)
  eq(#alt:db().probe, count, "nothing saved")
end)

test("probe: quiet keeps saving without a word in chat, across a login, until it is said again", function()
  local QUIET = "Coffer probe: on, saved but not shown in chat"
  local w = probeWorld()
  w:login()
  w.ns.Events.Slash("probe quiet")
  eq({ w.ns.state.probe, w:db().probeOn, w:db().probeQuiet }, { true, true, true }, "it switches the probe on too")
  eq(w.printed, { QUIET }, "said once, and nothing else")
  w.ns.Events.probe("hush")
  eq(#w.printed, 1)
  truthy(probeHas(w, "hush"), "still saved")
  -- The next login says nothing at all.
  local alt = probeWorld(w:db(), "Bob")
  alt:login()
  eq(alt.ns.state.probe, true)
  eq(alt.printed, {})
  truthy(probeHas(alt, "on: Bob-Realm (forever)"), "the on line is saved")
  truthy(probeHas(alt, "world: Bob-Realm login true"), "and so are the others")
  -- Off and on again keeps it quiet.
  alt.ns.Events.Slash("probe")
  alt.ns.Events.Slash("probe")
  eq(alt.printed, { "Coffer probe: off", QUIET })
  -- Said again while quiet, the lines come back and the probe stays on.
  alt.ns.Events.Slash("probe quiet")
  eq({ alt.ns.state.probe, alt:db().probeOn, alt:db().probeQuiet }, { true, true, nil })
  eq(alt.printed[3], "Coffer probe: on")
  alt.ns.Events.probe("aloud")
  truthy(alt.printed[#alt.printed]:find("aloud", 1, true), "printed again")
end)

test("probe: each saved line starts with the date and the time", function()
  local w = new_world()
  w.api.date = function(fmt) if fmt == "%m/%d %H:%M:%S " then return "12/19 15:20:01 " end end
  w:login()
  w.ns.state.probe = true
  w.ns.Events.probe("hello", true)
  local p = w:db().probe
  eq(p[#p], "12/19 15:20:01 hello")
end)

test("events: help lists the board commands", function()
  local BOARD = {
    "  /coffer board check - test whether your guild messages and a whisper to yourself come back",
    "  /coffer board echo - show your own shared lines as others would see them (until /reload)",
    "  /coffer board fake - fill the board with six made-up players (until /reload)",
  }
  local w = new_world()
  w:login()
  local said = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
  w.ns.Events.Slash("help")
  local at
  for i, line in ipairs(said) do
    if line:find("^  /coffer probe ") then at = i end
  end
  truthy(at, "the probe line")
  eq({ said[at + 1], said[at + 2], said[at + 3] }, BOARD, "right after the probe line")
  eq(said[at + 4], "  /coffer help - this list")
  -- /coffer board alone, or with anything else, lists the three.
  for _, msg in ipairs({ "board", "board bogus", "BOARD help" }) do
    for i = #said, 1, -1 do said[i] = nil end
    w.ns.Events.Slash(msg)
    eq(said, BOARD, msg)
  end
end)

-- Mob drops: the loot window fills db.mobs and db.drops.
local G1 = "Creature-0-1-0-1-116-0000000001"
local G2 = "Creature-0-1-0-1-116-0000000002"
local GB = "Creature-0-1-0-1-117-00000000B1"

local function dropWorld()
  local w = new_world()
  w:login()
  w.map = 1436
  w.subzone = "The Molsen Farm"
  return w
end

test("events: a mob corpse counts once, with its items, name and place", function()
  local w = dropWorld()
  w.units.target = { guid = G1, name = "Defias Pillager" }
  local slots = { { n = 0, guid = G1 }, { id = 2589, n = 2, guid = G1 } }
  loot(w, slots)
  w:fire("LOOT_CLOSED")
  loot(w, slots)
  local db = w:db()
  eq(db.mobs[116], { name = "Defias Pillager", n = 1 })
  local d = db.drops[2589][116]
  eq(d.k, 1)
  eq(d.n, 2)
  eq(d.w, { ["1436:The Molsen Farm"] = { k = 1, t = d.t } })
end)

test("events: a coin-only corpse counts with no item", function()
  local w = dropWorld()
  loot(w, { { n = 0, guid = G2 } })
  eq(w:db().mobs[116], { n = 1 })
  eq(next(w:db().drops), nil)
end)

test("events: the name fills in when that kind of mob is targeted later", function()
  local w = dropWorld()
  loot(w, { { n = 0, guid = G2 } })
  w.units.target = { guid = "Creature-0-1-0-1-116-0000000003", name = "Defias Pillager" }
  w:fire("PLAYER_TARGET_CHANGED")
  eq(w:db().mobs[116].name, "Defias Pillager")
  w.units.mouseover = { guid = "Creature-0-1-0-1-999-0000000003", name = "Nobody" }
  w:fire("UPDATE_MOUSEOVER_UNIT")
  eq(w:db().mobs[999], nil, "a name never makes an entry")
end)

-- A client that knows creatures by npc id (names: id -> name). The first time it is asked for one it only starts
-- loading it, and inside an instance what it gives is secret, as are a unit's guid and name.
local function namedWorld(names)
  local w = dropWorld()
  local SECRET, asked = "a secret name", {}
  w:wait(15) -- past the pass a login makes
  w.asked = asked
  w.api.RETRIEVING_DATA, w.api.UNKNOWNOBJECT = "Retrieving data", "Unknown"
  w.api.issecretvalue = function(v) return v == SECRET end
  w.api.C_TooltipInfo = { GetHyperlink = function(link)
    local id = tonumber(link:match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-0000000000$"))
    asked[id] = (asked[id] or 0) + 1
    if w.api.IsInInstance() then return { lines = { { leftText = SECRET } } } end
    if asked[id] == 1 then return { lines = { { leftText = "Retrieving data" } } } end
    return { lines = { { leftText = names[id] or "Unknown" }, { leftText = "Level 20" } } }
  end }
  return w
end

test("events: a mob looted in a dungeon gets its name once outside", function()
  local w = namedWorld({ [116] = "Mana Phantom" })
  w.instance = { name = "Scarlet Monastery", type = "party", id = 189 }
  loot(w, { { n = 0, guid = G1 } })
  w:fire("LOOT_CLOSED")
  w.ns.Events.Tick()
  eq(w:db().mobs[116], { n = 1 }, "hidden in there")
  eq(w.asked[116], nil, "so it is not asked")
  w.instance = nil
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(15)
  eq(w:db().mobs[116].name, nil, "asked, and loading")
  w.ns.Events.Tick()
  eq(w:db().mobs[116], { n = 1, name = "Mana Phantom" })
  w.ns.Events.Tick()
  eq(w.asked[116], 2, "named: not asked again")
  w.instance = { name = "Scarlet Monastery", type = "party", id = 189 }
  loot(w, { { n = 0, guid = G2 } })
  eq(w:db().mobs[116], { n = 2, name = "Mana Phantom" })
end)

test("events: a mob the client has no name for is asked for a few times, then left for the next login", function()
  local w = namedWorld({})
  loot(w, { { n = 0, guid = G1 } })
  for _ = 1, 20 do w.ns.Events.Tick() end
  eq(w:db().mobs[116], { n = 1 })
  eq(w.asked[116], 5)
end)

test("events: many nameless mobs are asked for a part at a time", function()
  local w = namedWorld({})
  for id = 1, 100 do w:db().mobs[id] = { n = 1 } end
  local function count() local n = 0; for _ in pairs(w.asked) do n = n + 1 end return n end
  w.ns.Events.Tick()
  eq(count(), 40)
  for _ = 1, 20 do w.ns.Events.Tick() end
  eq(count(), 100)
end)

test("events: a client without the lookup, or one whose answer is odd, leaves a mob nameless", function()
  local w = dropWorld()
  loot(w, { { n = 0, guid = G1 } })
  w.api.C_TooltipInfo = nil
  w.ns.Events.Tick()
  for _, answer in ipairs({ {}, { lines = {} }, { lines = { {} } }, { lines = { { leftText = "" } } }, "text" }) do
    w.api.C_TooltipInfo = { GetHyperlink = function() return answer end }
    w.ns.Events.Tick()
  end
  eq(w:db().mobs[116], { n = 1 })
end)

test("events: area loot counts each corpse for its own mob, and mixes the pickup's mob", function()
  local w = dropWorld()
  loot(w, { { id = 2589, n = 3, sources = { G1, 1, GB, 2 } } })
  local db = w:db()
  eq(db.drops[2589][116].n, 1)
  eq(db.drops[2589][117].n, 2)
  eq(db.mobs[116].n, 1)
  eq(db.mobs[117].n, 1)
  eq(w.ns.state.pendingLoot[2589].m, false)
end)

test("events: the same item in two slots from different mobs mixes the pickup's mob", function()
  local w = dropWorld()
  loot(w, { { id = 2589, n = 1, guid = G1 }, { id = 2589, n = 1, guid = GB } })
  eq(w.ns.state.pendingLoot[2589].m, false)
  local w2 = dropWorld()
  loot(w2, { { id = 2589, n = 1, guid = G1 }, { id = 2589, n = 1, guid = G1 } })
  eq(w2.ns.state.pendingLoot[2589].m, 116)
  eq(w2:db().drops[2589][116].k, 1, "one corpse, one count")
end)

test("events: skinning, a secret GUID and a player's GUID record no drop", function()
  local w = dropWorld()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8613)
  loot(w, { { id = 2589, n = 1, guid = G1 } })
  eq(next(w:db().drops), nil, "skinning")
  eq(next(w:db().mobs), nil)
  w:fire("LOOT_CLOSED")

  local w2 = dropWorld()
  w2.api.issecretvalue = function(v) return v == G1 end
  loot(w2, { { n = 0, guid = G1 }, { id = 2589, n = 1, guid = G1 } })
  eq(next(w2:db().drops), nil, "secret")
  eq(next(w2:db().mobs), nil)
  w2:pay(37)
  w2:fire("LOOT_CLOSED")
  eq(#w2:events("loot"), 1, "the gold is still credited")

  local w3 = dropWorld()
  loot(w3, { { id = 2589, n = 1, guid = "Player-4412-0A1B2C3D" } })
  eq(next(w3:db().drops), nil, "player")
  eq(next(w3:db().mobs), nil)
  eq(w3.ns.state.pendingLoot[2589].m, nil)
end)

test("events: a name comes from the mouseover when the target is someone else", function()
  local w = dropWorld()
  w.units.target = { guid = GB, name = "Wrong Mob" }
  w.units.mouseover = { guid = G1, name = "Defias Pillager" }
  loot(w, { { n = 0, guid = G1 } })
  eq(w:db().mobs[116].name, "Defias Pillager")
end)

test("events: a reopened window on a counted corpse reads no place", function()
  local w = dropWorld()
  local slots = { { id = 2589, n = 1, guid = G1 } }
  loot(w, slots)
  w:fire("LOOT_CLOSED")
  local asked = 0
  w.api.GetSubZoneText = function() asked = asked + 1; return "" end
  loot(w, slots)
  eq(asked, 0)
end)

test("events: a mob drop's pickup keeps its mob", function()
  local w = dropWorld()
  loot(w, { { id = 2589, n = 2, guid = G1 } })
  w:add(2589, 2)
  eq(w:char().tally.bags[2589][1].m, 116)
end)

test("events: pickpocketing a mob records no drop, and its corpse still counts later", function()
  local w = dropWorld()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 921)
  loot(w, { { id = 4865, n = 1, guid = G1 } })
  local db = w:db()
  eq(next(db.drops), nil)
  eq(db.mobs[116], nil)
  w:fire("LOOT_CLOSED")
  w:wait(5)
  loot(w, { { id = 2589, n = 1, guid = G1 } })
  eq(db.mobs[116].n, 1)
  eq(db.drops[2589][116].k, 1)
end)

test("events: a living mob's loot records no drop", function()
  local w = dropWorld()
  w.units.target = { guid = G1, name = "Defias Pillager", dead = false }
  loot(w, { { n = 0, guid = G1 }, { id = 2589, n = 1, guid = G1 } })
  eq(next(w:db().drops), nil)
  eq(next(w:db().mobs), nil)
end)

test("events: skinning a corpse after looting it counts nothing more", function()
  local w = dropWorld()
  loot(w, { { id = 2589, n = 2, guid = G1 } })
  w:fire("LOOT_CLOSED")
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 8613)
  loot(w, { { id = 2318, n = 1, guid = G1 } })
  local db = w:db()
  eq(db.mobs[116].n, 1)
  eq(db.drops[2589][116].k, 1)
  eq(db.drops[2589][116].n, 2)
  eq(db.drops[2318], nil)
end)

test("events: only the last 200 corpses are remembered", function()
  local w = dropWorld()
  local function guid(i) return string.format("Creature-0-1-0-1-116-%010d", i) end
  for i = 1, 201 do
    loot(w, { { n = 0, guid = guid(i) } })
    w:fire("LOOT_CLOSED")
  end
  local db = w:db()
  eq(db.mobs[116].n, 201)
  loot(w, { { n = 0, guid = guid(1) } })
  w:fire("LOOT_CLOSED")
  eq(db.mobs[116].n, 202, "the first was forgotten, so it counts again")
  loot(w, { { n = 0, guid = guid(201) } })
  w:fire("LOOT_CLOSED")
  eq(db.mobs[116].n, 202, "the 201st is still remembered")
end)

test("AH mail: the client's own name for the Auction House", function()
  local w = new_world({ money = 1000 })
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  loot(w, { { id = 765, n = 5, guid = "GameObject-0-1-2-3-4-5" } })
  w:add(765, 5)
  w:fire("LOOT_CLOSED")
  w:wait(11)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 765 }, 1, 5)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:remove(765, 5)
  w:fire("AUCTION_HOUSE_CLOSED")
  w.api.BUTTON_LAG_AUCTIONHOUSE = "Auktionshaus"
  w.inbox[1] = { sender = "Auktionshaus", subject = "Etwas anderes", items = { { id = 765, n = 5 } } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxItem(1, 1)
  w:add(765, 5)
  w:fire("MAIL_CLOSED")
  eq(w:char().tally.listed[765], nil)
  eq(w:char().tally.bags[765][1].o, "herbing")
  eq(w:char().tally.bags[765][1].n, 5)
end)

test("AH mail: the client's own name for the Auction House refund", function()
  local w = new_world({ money = 0 })
  w:login()
  w.api.BUTTON_LAG_AUCTIONHOUSE = "Auktionshaus"
  w.inbox[1] = { sender = "Auktionshaus", subject = "Etwas", money = 500 }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1); w:pay(500)
  w:fire("MAIL_CLOSED")
  eq(#w:events("ahbuy"), 1)
  eq(#w:events("mail"), 0)
end)

test("AH mail: English sender still recognised", function()
  local w = new_world({ money = 0 })
  w:login()
  w.api.BUTTON_LAG_AUCTIONHOUSE = "Auktionshaus"
  w.inbox[1] = { sender = "Auction House", subject = "Something", money = 500 }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1); w:pay(500)
  w:fire("MAIL_CLOSED")
  eq(#w:events("ahbuy"), 1)
end)

-- The sender is not the Auction House's name, so only the subject format can mark this as an AH
-- return: the client's numbered blank (%1$s) must match for the listing to be cleared.
test("AH mail: a numbered-blank subject marks an item return", function()
  local function run(format)
    local w = new_world({ money = 1000 })
    w:login()
    w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
    loot(w, { { id = 765, n = 5, guid = "GameObject-0-1-2-3-4-5" } })
    w:add(765, 5)
    w:fire("LOOT_CLOSED")
    w:wait(11)
    w:fire("AUCTION_HOUSE_SHOW")
    w.hooks.PostItem({ id = 765 }, 1, 5)
    w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
    w:remove(765, 5)
    w:fire("AUCTION_HOUSE_CLOSED")
    w.api.AUCTION_EXPIRED_MAIL_SUBJECT = format
    w.inbox[1] = { sender = "Jemand", subject = "Auktion abgelaufen: Leinenstoff", items = { { id = 765, n = 5 } } }
    w:fire("MAIL_SHOW")
    w.hooks.TakeInboxItem(1, 1)
    w:add(765, 5)
    w:fire("MAIL_CLOSED")
    return w
  end
  local w = run("Auktion abgelaufen: %1$s")
  eq(w:char().tally.listed[765], nil)
  eq(w:char().tally.bags[765][1].o, "herbing")
  local other = run("Etwas ganz anderes: %1$s")
  truthy(other:char().tally.listed[765], "a format that does not match leaves the listing")
  eq(other:char().tally.bags[765][1].o, "mail")
end)

-- Items that reach the bags long after their loot window: a group roll, a window left open.
local BOOTS = 4313 -- a green, which E.guess cannot place
local function rollWorld()
  local w = dropWorld()
  settle(w)
  w:char().bankCounts = {} -- the bank seen, so a reconcile lowers the tally too
  return w
end
local function bootsLooted(w, n)
  loot(w, { { id = BOOTS, n = n or 1, guid = G1 } })
  w:fire("LOOT_CLOSED")
end

test("events: an item won on a roll keeps the mob it dropped from", function()
  for _, delay in ipairs({ 6, 18, 60 }) do
    local w = rollWorld()
    bootsLooted(w)
    w:wait(delay)
    w:add(BOOTS, 1)
    eq(w:char().tally.bags[BOOTS], { { o = "mob", n = 1, s = w:session().id, c = "Mainy-Realm", z = 1436, m = 116 } },
      delay .. " s after the window")
  end
end)

test("events: an item taken from a loot window left open keeps its mob", function()
  local w = rollWorld()
  loot(w, { { id = BOOTS, n = 1, guid = G1 } })
  w:wait(20)
  w:add(BOOTS, 1)
  w:fire("LOOT_CLOSED")
  eq(w:char().tally.bags[BOOTS][1].o, "mob")
end)

test("events: loot remembered too long ago is a guess again", function()
  local w = rollWorld()
  bootsLooted(w)
  w:wait(w.ns.Bags.LATE_WINDOW + 1)
  w:add(BOOTS, 1)
  eq(w:char().tally.bags[BOOTS][1].o, "unknown")
end)

test("events: remembered loot covers only as many as the window held", function()
  local w = rollWorld()
  bootsLooted(w)
  w:wait(10)
  w:add(BOOTS, 3)
  local list = w:char().tally.bags[BOOTS]
  eq({ list[1].o, list[1].n, list[2].o, list[2].n }, { "mob", 1, "unknown", 2 })
  w:wait(10)
  w:add(BOOTS, 1)
  eq(list[2].n, 3, "the drop is used up")
end)

test("events: loot already in the bags is not remembered for a later pickup", function()
  local w = rollWorld()
  loot(w, { { id = BOOTS, n = 1, guid = G1 } })
  w:add(BOOTS, 1)
  w:fire("LOOT_CLOSED")
  w:wait(10)
  w:add(BOOTS, 1)
  local list = w:char().tally.bags[BOOTS]
  eq({ list[1].o, list[1].n, list[2].o, list[2].n }, { "mob", 1, "unknown", 1 })
end)

test("events: a corpse opened again while its roll runs is remembered once", function()
  local w = rollWorld()
  bootsLooted(w)
  w:wait(5)
  bootsLooted(w)
  w:wait(10)
  w:add(BOOTS, 2)
  local list = w:char().tally.bags[BOOTS]
  eq({ list[1].o, list[1].n, list[2].o, list[2].n }, { "mob", 1, "unknown", 1 })
end)

test("events: two rolls for the same item each keep their own mob, oldest first", function()
  local w = rollWorld()
  bootsLooted(w)
  w:wait(5)
  loot(w, { { id = BOOTS, n = 1, guid = GB } })
  w:fire("LOOT_CLOSED")
  w:wait(10)
  w:add(BOOTS, 1)
  eq(w:char().tally.bags[BOOTS][1].m, 116)
  w:remove(BOOTS, 1)
  w:add(BOOTS, 1)
  eq(w:char().tally.bags[BOOTS][1].m, 117)
end)

test("events: late loot is credited to the zone it dropped in", function()
  local w = rollWorld()
  bootsLooted(w)
  w.map = 1440
  w:wait(30)
  w:add(BOOTS, 1)
  eq(w:char().tally.bags[BOOTS][1].z, 1436)
end)

test("events: late loot ticks the farming clock when it lands, in its own zone", function()
  local w = rollWorld()
  bootsLooted(w)
  w:wait(30)
  w:add(BOOTS, 1)
  local days = w:db().farm["Mainy-Realm"]
  local day = days[next(days)]
  eq(day.mob[1436][1], 30 + w.ns.Bags.SETTLE + 1)
end)

test("events: a lost roll does not claim the same item bought back or traded", function()
  local w = rollWorld()
  bootsLooted(w)
  w:wait(10)
  w:fire("MERCHANT_SHOW")
  w:add(BOOTS, 1)
  w:fire("MERCHANT_CLOSED")
  eq(w:char().tally.bags[BOOTS][1].o, "unknown")
end)

test("events: waiting for a roll does not hold up the reconcile", function()
  local w = rollWorld()
  w:add(2589, 5)
  bootsLooted(w)
  w:wait(5)
  w:remove(2589, 5)
  eq(w:char().tally.bags[2589], nil)
end)

-- Quest gold can land before QUEST_TURNED_IN. GetQuestReward (the Complete Quest click) comes first.
test("events: quest gold paid before the turn-in event is quest gold", function()
  for _, grouped in ipairs({ false, true }) do
    local w = new_world({ money = 0 })
    w.api.IsInGroup = function() return grouped end
    w:login()
    w.hooks.GetQuestReward(1)
    w:wait(0.5)
    w:pay(10000)
    w:wait(1)
    w:fire("QUEST_TURNED_IN", 1, 100, 10000)
    w:add(2318, 1)
    local who = grouped and "in a group" or "alone"
    eq(#w:events("quest"), 1, who)
    eq(w:events("quest")[1].d, 10000, who)
    eq(w:session().activity.quest.reward[0], { 10000, 0 }, who)
    eq(w:session().activity.income, nil, who)
    eq(w:session().activity.mob, nil, who)
    eq(w:char().tally.bags[2318][1].o, "quest", who)
  end
end)

test("events: gold long after a Complete Quest click that went nowhere stays Other", function()
  local w = new_world({ money = 0 })
  w:login()
  w.hooks.GetQuestReward(1)
  w:wait(10)
  w:pay(33)
  eq(w:events("other")[1].d, 33)
end)

test("events: probe logs a turn-in with the money the game says it pays", function()
  local w = new_world({ money = 0 })
  w:login()
  w.ns.state.probe = true
  w:fire("QUEST_TURNED_IN", 77, 100, 250)
  local p = w:db().probe
  truthy(p[#p]:find("quest 77 turned in, money 250", 1, true), p[#p])
end)

-- The probe's group roll lines (kept, not printed): they read rolls, and count nothing.
local CLEAVER = "|cnIQ2:|Hitem:15232::::::::35:1484::1:1:12732::::::|h[Hacking Cleaver of Strength]|h|r"

local function rollLines(w)
  local out = {}
  for _, line in ipairs(w:db().probe or {}) do
    local text = line:match("(roll .*)$")
    if text then out[#out + 1] = text end
  end
  return out
end

local function historyDrop(w, info)
  w.api.C_LootHistory = { GetSortedInfoForDrop = function() return info end }
  w:fire("LOOT_HISTORY_UPDATE_DROP", 2712, 5)
end

test("events: the probe keeps a group roll's start, win and result", function()
  local w = rollWorld()
  w.ns.state.probe = true
  w.api.GetLootRollItemLink = function(id) return id == 12 and CLEAVER or nil end
  w:fire("START_LOOT_ROLL", 12, 60000, 77)
  w:fire("LOOT_ITEM_ROLL_WON", CLEAVER, 1, 2, 88, false)
  historyDrop(w, { itemHyperlink = CLEAVER, winner = { isSelf = true, playerName = "Someone Else" } })
  historyDrop(w, { itemHyperlink = CLEAVER, winner = { isSelf = false, playerName = "Someone Else" } })
  eq(rollLines(w), {
    "roll 12 started: item 15232, loot 77",
    "roll won: item 15232 x1, type 2, rolled 88",
    "roll result: item 15232, drop 5 of encounter 2712, won by you",
    "roll result: item 15232, drop 5 of encounter 2712, won by another player",
  })
end)

test("events: a roll still open, or all passed, adds no result line", function()
  local w = rollWorld()
  w.ns.state.probe = true
  historyDrop(w, { itemHyperlink = CLEAVER })
  historyDrop(w, { itemHyperlink = CLEAVER, allPassed = true })
  historyDrop(w, nil)
  eq(rollLines(w), {})
end)

test("events: roll lines need the probe, and survive missing or secret values", function()
  local w = rollWorld()
  w:fire("START_LOOT_ROLL", 12, 60000, 77)
  w:fire("LOOT_ITEM_ROLL_WON", CLEAVER, 1, 2, 88, false)
  historyDrop(w, { itemHyperlink = CLEAVER, winner = { isSelf = true } })
  eq(rollLines(w), {})
  w.ns.state.probe = true
  w.api.C_LootHistory, w.api.GetLootRollItemLink = nil, nil
  w.api.issecretvalue = function(v) return v == CLEAVER end
  w:fire("LOOT_HISTORY_UPDATE_DROP", 2712, 5)
  w:fire("START_LOOT_ROLL", 12, 60000, nil)
  w:fire("LOOT_ITEM_ROLL_WON", CLEAVER, 1, 2, 88, false)
  historyDrop(w, { itemHyperlink = CLEAVER, winner = { isSelf = true } })
  eq(rollLines(w), {
    "roll 12 started: item ?, loot ?",
    "roll won: item ? x1, type 2, rolled 88",
    "roll result: item ?, drop 5 of encounter 2712, won by you",
  })
end)

-- A roll won on a corpse someone else opened: no loot window here ever held the item.
local BOOTS_LINK = "|cnIQ2:|Hitem:4313::::::::35:1484|h[Red Linen Boots]|h|r"
local function won(w, key, winner)
  w.api.C_LootHistory = { GetSortedInfoForDrop = function()
    return { itemHyperlink = BOOTS_LINK, winner = winner or { isSelf = true } }
  end }
  w:fire("LOOT_HISTORY_UPDATE_DROP", 2712, key or 5)
end
local function boots(w)
  local out = {}
  for _, e in ipairs(w:char().tally.bags[BOOTS] or {}) do out[#out + 1] = e.o .. (e.est and "*" or "") .. " " .. e.n end
  return out
end

test("events: a roll won on someone else's corpse is a mob drop, whichever comes first", function()
  local w = rollWorld()
  won(w)
  w:wait(4)
  w:add(BOOTS, 1)
  local drop = { { o = "mob", n = 1, s = w:session().id, c = "Mainy-Realm", z = 1436 } }
  eq(w:char().tally.bags[BOOTS], drop, "the win, then the item")
  w = rollWorld()
  w:add(BOOTS, 1)
  eq(boots(w), { "unknown* 1" })
  w:wait(2)
  won(w)
  eq(w:char().tally.bags[BOOTS], drop, "the item, then the win")
end)

test("events: a win someone else had, or one long after the item, changes nothing", function()
  local w = rollWorld()
  w:add(BOOTS, 1)
  won(w, 5, { isSelf = false })
  eq(boots(w), { "unknown* 1" })
  w:wait(w.ns.Bags.WIN_WINDOW + 1)
  won(w, 6)
  eq(boots(w), { "unknown* 1" })
end)

test("events: a win is used once, however often its drop is reported", function()
  local w = rollWorld()
  won(w); won(w)
  w:add(BOOTS, 1)
  won(w)
  w:wait(20)
  w:add(BOOTS, 1)
  eq(boots(w), { "mob 1", "unknown* 1" })
  won(w)
  eq(boots(w), { "mob 1", "unknown* 1" })
end)

test("events: two wins of one item cover two", function()
  local w = rollWorld()
  won(w, 5); won(w, 6)
  w:add(BOOTS, 2)
  eq(boots(w), { "mob 2" })
  w = rollWorld()
  w:add(BOOTS, 2)
  won(w, 5)
  eq(boots(w), { "unknown* 1", "mob 1" })
  won(w, 6)
  eq(boots(w), { "mob 2" })
end)

test("events: a drop key rolling again for a new drop counts again", function()
  local w = rollWorld()
  won(w)
  w:add(BOOTS, 1)
  w:wait(20)
  historyDrop(w, { itemHyperlink = BOOTS_LINK })
  won(w)
  w:add(BOOTS, 1)
  eq(boots(w), { "mob 2" })
end)

test("events: a win of loot seen in its own window adds nothing to it", function()
  local w = rollWorld()
  bootsLooted(w)
  won(w)
  w:wait(5)
  w:add(BOOTS, 1)
  eq(w:char().tally.bags[BOOTS][1].m, 116, "the window knows the mob")
  w:wait(20)
  w:add(BOOTS, 1)
  eq(boots(w), { "mob 1", "unknown* 1" })
  w = rollWorld()
  bootsLooted(w)
  w:wait(5)
  w:add(BOOTS, 1)
  won(w)
  w:wait(20)
  w:add(BOOTS, 1)
  eq(boots(w), { "mob 1", "unknown* 1" }, "the win reported after the item")
end)

test("events: a win corrects only the unit that just came, never older stock or a sold one", function()
  local w = rollWorld()
  w:add(BOOTS, 1)
  w:wait(60)
  w:add(BOOTS, 1)
  won(w)
  eq(boots(w), { "unknown* 1", "mob 1" })
  w = rollWorld()
  w:add(BOOTS, 1)
  w:remove(BOOTS, 1)
  won(w)
  eq(boots(w), {})
end)

test("events: a win counts with the probe off, and never overrides a purchase", function()
  local w = rollWorld()
  won(w)
  w:fire("MERCHANT_SHOW")
  w.ns.state.buys[BOOTS] = { cost = 50 }
  w:add(BOOTS, 1)
  eq(boots(w), { "bought 1" })
end)

test("events: a win reported again for a new roll leaves other remembered loot alone", function()
  local w = rollWorld()
  won(w)                 -- not landed yet
  loot(w, { { id = 2589, n = 1, guid = G1 } })
  w:fire("LOOT_CLOSED")
  historyDrop(w, { itemHyperlink = BOOTS_LINK })
  won(w)                 -- the same drop key, rolled again
  for _, e in ipairs(w.ns.state.lateLoot) do eq(e.won, e.id == BOOTS or nil, tostring(e.id)) end
end)
