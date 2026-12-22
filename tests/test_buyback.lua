require("fake_wow")
-- Buying an item back from a vendor undoes its sale: the sale leaves the log and every total, and the
-- item is what it was before (where it came from, what it cost).

local BOOTS, CLOTH, WATER, HERB, WOOD = 4313, 2589, 159, 765, 4470

local function deep(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = deep(v) end
  return c
end

-- At an open merchant, holding `entries` (tally entries) of an item, on this session and character.
local function world(id, entries, money)
  local w = new_world({ money = money or 0 })
  w:login()
  w:wait(60)
  w.hold = function(self, item, list)
    local n = 0
    for _, e in ipairs(list) do
      e.s, e.c = self:session().id, self:key()
      n = n + e.n
    end
    self:add(item, n)
    self:char().tally.bags[item] = deep(list)
  end
  w:hold(id, entries)
  w.start = w.money
  w:fire("MERCHANT_SHOW")
  return w
end

-- What a buyback must put back: the item's entries and this session's totals.
local function snap(w, id)
  local s = w:session()
  return deep({ held = w:char().tally.bags[id], cash = s.cash["in"] or {}, out = s.cash.out or {},
    activity = s.activity, events = #w:db().events })
end

local function unchanged(w, id, before, msg)
  eq(snap(w, id), before, msg)
  eq(w:recordedSum(), w.money - w.start, msg)
end

test("buyback: a crafted item bought back keeps its cost, and its sale is gone", function()
  for _, bagFirst in ipairs({ false, true }) do
    local w = world(BOOTS, { { o = "crafted", n = 1, mc = 1910, mest = true } })
    local before = snap(w, BOOTS)
    w:sell(BOOTS)
    eq(w:events("vendor")[1].profit, 220 - 1910)
    w:wait(4)
    w:buyback(nil, bagFirst)
    unchanged(w, BOOTS, before, bagFirst and "item first" or "money first")
    w:fire("MERCHANT_CLOSED")
    w:wait(30)
    w:add(CLOTH, 1) -- a later bag change reconciles
    eq(w:char().tally.bags[BOOTS], before.held)
  end
end)

test("buyback: sold again afterwards, the item counts once", function()
  local w = world(BOOTS, { { o = "crafted", n = 1, mc = 100 } })
  w:sell(BOOTS)
  w:buyback()
  w:sell(BOOTS)
  eq(#w:events("vendor"), 1)
  eq(w:session().activity.crafted.vendor[BOOTS], { 120, 1, k = { n = 1, c = 100, g = 220 }, p = { [220] = 1 } })
  eq(w:recordedSum(), w.money)
end)

test("buyback: a loss comes off a cell another sale's profit is in", function()
  local w = world(BOOTS, { { o = "crafted", n = 1, mc = 20 } })
  w:sell(BOOTS)
  w:hold(BOOTS, { { o = "crafted", n = 1, mc = 1385 } })
  local before = snap(w, BOOTS)
  w:sell(BOOTS)
  eq(w:session().activity.crafted.vendor[BOOTS][1], 200 - 1165)
  w:buyback()
  unchanged(w, BOOTS, before)
end)

test("buyback: a stack from several pickups goes back to each of them", function()
  local w = world(CLOTH, {
    { o = "mob", n = 2, z = 1429, m = 6 }, { o = "mob", n = 1, z = 1436, m = false },
    { o = "bought", n = 3, cost = 4.6 }, { o = "unknown", n = 1, est = true } })
  local before = snap(w, CLOTH)
  w:sell(CLOTH)
  eq(#w:events("vendor"), 4)
  w:buyback()
  unchanged(w, CLOTH, before)
end)

test("buyback: worn gear stays worn, with what it cost", function()
  local w = world(BOOTS, { { o = "bought", n = 1, cost = 900, worn = true } })
  local before = snap(w, BOOTS)
  w:sell(BOOTS)
  eq(w:events("vendor")[1].o, "gear")
  w:buyback()
  unchanged(w, BOOTS, before)
end)

test("buyback: the farming board takes the sale's gold back", function()
  local w = world(HERB, { { o = "herbing", n = 4, z = 1448 } })
  local function gold()
    local days = w:db().farm and w:db().farm["Mainy-Realm"]
    local day = days and days[next(days)]
    return day and day.herbing and day.herbing[1448] and day.herbing[1448][2] or 0
  end
  w:sell(HERB)
  eq(gold(), 20)
  w:buyback()
  eq(gold(), 0)
  w:sell(HERB)
  eq(gold(), 20)
end)

test("buyback: works at a later vendor visit", function()
  local w = world(BOOTS, { { o = "mob", n = 1, z = 1429, m = 6 } })
  local before = snap(w, BOOTS)
  w:sell(BOOTS)
  w:fire("MERCHANT_CLOSED")
  w:wait(600)
  w:fire("MERCHANT_SHOW")
  w:buyback()
  eq(w:char().tally.bags[BOOTS], before.held)
  eq(#w:events("vendor"), 0)
  eq(#w:events("vendorbuy"), 0)
end)

test("buyback: of several sales, the one picked comes back", function()
  local w = world(BOOTS, { { o = "mob", n = 1, z = 1429, m = 6 } })
  w:hold(CLOTH, { { o = "quest", n = 5 } })
  w:sell(BOOTS)
  w:sell(CLOTH)
  w:buyback(1)
  eq(w:char().tally.bags[BOOTS][1].o, "mob")
  eq(w:char().tally.bags[CLOTH], nil)
  eq(#w:events("vendor"), 1)
  eq(w:events("vendor")[1].item, CLOTH)
end)

test("buyback: two charged as one money change both come back", function()
  local w = world(BOOTS, { { o = "mob", n = 1, z = 1429, m = 6 } })
  w:hold(CLOTH, { { o = "quest", n = 5 } })
  local boots, cloth = deep(w:char().tally.bags[BOOTS]), deep(w:char().tally.bags[CLOTH])
  w:sell(BOOTS)
  w:sell(CLOTH)
  w.hooks.BuybackItem(1)
  w.hooks.BuybackItem(2)
  w:pay(-220 - 65)
  w:add(BOOTS, 1, false)
  w:add(CLOTH, 5)
  eq(w:char().tally.bags[BOOTS], boots)
  eq(w:char().tally.bags[CLOTH], cloth)
  eq(#w:db().events, 0)
end)

test("buyback: charged together with a purchase, only the purchase is spent", function()
  local w = world(CLOTH, { { o = "mob", n = 5, z = 1429, m = 6 } }, 1000)
  w.merchant[1] = { id = CLOTH, price = 40, stack = 1 } -- the vendor sells the same item
  w:sell(CLOTH)
  w.hooks.BuybackItem(1)
  w.hooks.BuyMerchantItem(1)
  w:pay(-65 - 40)
  w:add(CLOTH, 6)
  eq(#w:events("vendor"), 0)
  eq(#w:db().events, 1)
  local buy = w:events("vendorbuy")[1]
  eq({ buy.d, buy.item, buy.n }, { -40, CLOTH, 1 })
  local list = w:char().tally.bags[CLOTH]
  eq({ list[1].o, list[1].n, list[2].o, list[2].n, list[2].cost }, { "mob", 5, "bought", 1, 40 })
  eq(w:recordedSum(), w.money - w.start)
end)

test("buyback: an item the vendor also sells is not taken for a purchase", function()
  local w = world(WATER, { { o = "mob", n = 5, z = 1429, m = 6 } }, 1000)
  w.merchant[1] = { id = WATER, price = 25, stack = 5 }
  local before = snap(w, WATER)
  w:buy(1)
  w:remove(WATER, 5)
  w:db().events = {}
  w:char().tally.bags[WATER] = deep(before.held)
  w:sell(WATER)
  w:buyback()
  eq(w:char().tally.bags[WATER], before.held)
end)

test("buyback: a refused click changes nothing, and a second one works", function()
  local w = world(BOOTS, { { o = "mob", n = 1, z = 1429, m = 6 } })
  local before = snap(w, BOOTS)
  w:sell(BOOTS)
  w.hooks.BuybackItem(1) -- bags full, or too little gold
  eq(#w:events("vendor"), 1)
  eq(w:char().tally.bags[BOOTS], nil)
  w:wait(1)
  w:buyback()
  unchanged(w, BOOTS, before)
end)

test("buyback: the same item picked up long after a buyback is a new pickup", function()
  local w = world(BOOTS, { { o = "mob", n = 1, z = 1429, m = 6 } })
  w:sell(BOOTS)
  w:buyback()
  w:fire("MERCHANT_CLOSED")
  w:wait(60)
  w:add(BOOTS, 1)
  local list = w:char().tally.bags[BOOTS]
  eq({ #list, list[2].o, list[2].n }, { 2, "unknown", 1 })
end)

test("buyback: a sale moved to another activity in the Log comes back as that", function()
  local w = world(BOOTS, { { o = "unknown", n = 1, est = true } })
  w:sell(BOOTS)
  truthy(w.ns.Log.Fix(w:db(), w:events("vendor")[1], "mob"))
  w:buyback()
  local e = w:char().tally.bags[BOOTS][1]
  eq({ e.o, e.est, e.fx }, { "mob", nil, { o = "unknown", est = true } })
  eq(#w:db().events, 0)
  eq(w:session().activity, {})
end)

test("buyback: a sale Coffer did not see is a purchase of that item, its origin unknown", function()
  local w = world(CLOTH, { { o = "mob", n = 1, z = 1429, m = 6 } }, 1000)
  w.sold[1] = { id = BOOTS, n = 1, price = 220 } -- sold before a reload, say
  w:buyback()
  local buy = w:events("vendorbuy")[1]
  eq({ buy.d, buy.item, buy.n }, { -220, BOOTS, 1 })
  eq(w:char().tally.bags[BOOTS][1].o, "unknown")
  eq(w:recordedSum(), w.money - w.start)
end)

test("buyback: junk sold in one go comes back one stack at a time", function()
  local w = world(CLOTH, { { o = "mob", n = 2, z = 1429, m = 6 } })
  w:hold(WOOD, { { o = "quest", n = 3 } })
  local cloth = deep(w:char().tally.bags[CLOTH])
  w.hooks.UseContainerItem(0, w:slotOf(CLOTH))
  w.hooks.UseContainerItem(0, w:slotOf(WOOD))
  w:remove(CLOTH, 2, false); w:remove(WOOD, 3, false)
  w.sold = { { id = CLOTH, n = 2, price = 26 }, { id = WOOD, n = 3, price = 15 } }
  w:pay(41)
  w:fire("BAG_UPDATE_DELAYED")
  w:buyback(1)
  eq(w:char().tally.bags[CLOTH], cloth)
  eq(#w:db().events, 1)
  eq(w:events("vendor")[1].item, WOOD)
end)
