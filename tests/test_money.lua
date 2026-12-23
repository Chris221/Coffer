local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Money.lua")
local T, M = ns.Tally, ns.Money

-- Attribute, then check the wallet invariant: record d sums to delta.
local function attr(delta, ctx, char, alts)
  local recs, sales = M.Attribute(delta, ctx, char or {}, alts)
  local sum = 0
  for _, r in ipairs(recs) do
    truthy(math.type == nil or math.type(r.d) == "integer", "d must be integer copper")
    sum = sum + r.d
  end
  eq(sum, delta, "records sum to delta")
  return recs, sales
end

local function isAlt(name) return name == "Alty" end

test("money: unexplained delta goes to other", function()
  local r = attr(123, nil)
  eq(#r, 1)
  eq(r[1].cat, "other")
  eq(r[1].d, 123)
  r = attr(-45, { kind = "weird" })
  eq(r[1].cat, "other")
  eq(r[1].d, -45)
  eq(attr(7, { now = 1000 })[1].t, 1000)
end)

test("money: vendor split by sell price, remainder on last", function()
  local sold = { { 1, 1, 10 }, { 2, 1, 20 }, { 3, 1, 31 } }
  local r = attr(61, { kind = "merchant", sold = sold })
  eq(#r, 3)
  eq({ r[1].d, r[2].d, r[3].d }, { 10, 20, 31 })
  eq({ r[1].item, r[2].item, r[3].item }, { 1, 2, 3 })
  for _, x in ipairs(r) do
    eq(x.cat, "vendor"); eq(x.ch, "vendor"); eq(x.o, "unknown")
  end
  r = attr(60, { kind = "merchant", sold = sold })
  eq({ r[1].d, r[2].d, r[3].d }, { 9, 19, 32 })
end)

test("money: a vendor sale carries its origin and pickup, and counts where it is sold (h)", function()
  local c = {}
  T.Add(c, 5, { o = "herbing", n = 3, s = 7, c = "A" })
  T.Add(c, 5, { o = "mob", n = 1, s = 8, c = "A" })
  local r = attr(40, { kind = "merchant", session = 99, sold = { { 5, 4, 40 } } }, c)
  eq(#r, 2)
  eq(r[1], { t = r[1].t, d = 30, cat = "vendor", ch = "vendor", item = 5, n = 3, o = "herbing", s = 7, c = "A", h = true })
  eq(r[2], { t = r[2].t, d = 10, cat = "vendor", ch = "vendor", item = 5, n = 1, o = "mob", s = 8, c = "A", h = true })
  eq(c.tally.bags[5], nil, "sold items leave the tally")
end)

test("money: a sale record keeps its entry's zone", function()
  local c = {}
  T.Add(c, 5, { o = "herbing", n = 3, s = 7, c = "A", z = 1448 })
  T.Add(c, 5, { o = "herbing", n = 1, s = 7, c = "A" })
  local r = attr(40, { kind = "merchant", session = 99, sold = { { 5, 4, 40 } } }, c)
  eq(#r, 2)
  eq(r[1], { t = r[1].t, d = 30, cat = "vendor", ch = "vendor", item = 5, n = 3, o = "herbing", s = 7, c = "A", h = true,
             z = 1448 })
  eq(r[2], { t = r[2].t, d = 10, cat = "vendor", ch = "vendor", item = 5, n = 1, o = "herbing", s = 7, c = "A", h = true })
end)

test("money: a sale record keeps its entry's mob, only when it is one", function()
  local c = {}
  T.Add(c, 5, { o = "mob", n = 3, s = 7, c = "A", m = 116 })
  T.Add(c, 5, { o = "mob", n = 1, s = 8, c = "A", m = false })
  local r = attr(40, { kind = "merchant", session = 99, sold = { { 5, 4, 40 } } }, c)
  eq(#r, 2)
  eq(r[1].m, 116)
  eq(r[2].m, nil)
end)

test("money: resold bought item records profit", function()
  local c = {}
  T.Add(c, 6, { o = "ah", n = 1, s = 3, c = "A", cost = 50 })
  local r = attr(80, { kind = "merchant", sold = { { 6, 1, 80 } } }, c)
  eq(#r, 1)
  eq(r[1].o, "bought")
  eq(r[1].profit, 30)
  eq(r[1].d, 80)
  T.Add(c, 6, { o = "ah", n = 2, c = "A", cost = 50 })
  r = attr(60, { kind = "merchant", sold = { { 6, 2, 60 } } }, c)
  eq(r[1].profit, -40, "a loss is negative")
end)

test("money: ah sale credits listed origin", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 3, s = 2, c = "A" })
  T.Add(c, 7, { o = "mob", n = 1, s = 4, c = "A" })
  T.List(c, 7, "Copper Ore", 4)
  local inv = { name = "Copper Ore", count = 4, gross = 400, cut = 20, deposit = 15 }
  local r = attr(395, { kind = "mail", invoice = inv, session = 50 }, c)
  eq(#r, 3)
  eq(r[1], { t = r[1].t, d = 285, cat = "ah", ch = "ah", item = 7, n = 3, o = "mining", s = 2, c = "A", h = true })
  eq(r[2], { t = r[2].t, d = 95, cat = "ah", ch = "ah", item = 7, n = 1, o = "mob", s = 4, c = "A", h = true })
  eq(r[3].cat, "ahdeposit")
  eq(r[3].d, 15)
  eq(c.tally.listed[7], nil)
end)

test("money: ah sale profit, no deposit, mismatch to other", function()
  local c = {}
  T.Add(c, 8, { o = "ah", n = 2, c = "A", cost = 100 })
  T.List(c, 8, "Thing", 2)
  local inv = { name = "Thing", count = 2, gross = 300, cut = 15, deposit = 0 }
  local r = attr(290, { kind = "mail", invoice = inv }, c)
  eq(#r, 2)
  eq(r[1].cat, "ah"); eq(r[1].o, "bought"); eq(r[1].d, 285); eq(r[1].profit, 85)
  eq(r[2].cat, "other"); eq(r[2].d, 5)
end)

test("money: ah sale of unknown listing", function()
  local inv = { name = "Mystery", count = 2, gross = 100, cut = 5, deposit = 0 }
  local r = attr(95, { kind = "mail", invoice = inv }, {})
  eq(#r, 1)
  eq(r[1].cat, "ah"); eq(r[1].o, "unknown"); eq(r[1].d, 95)
end)

test("money: mail from alt is transfer", function()
  eq(attr(500, { kind = "mail", sender = "Alty" }, {}, isAlt)[1].cat, "transfer")
  eq(attr(500, { kind = "mail", sender = "Stranger" }, {}, isAlt)[1].cat, "mail")
  eq(attr(500, { kind = "mail", sender = "Alty" }, {})[1].cat, "mail", "nil alts: nobody is an alt")
end)

test("money: only gold attached to an alt mail is transferred", function()
  local ctx = { kind = "mail", recipient = "Alty", sendMoney = 1000, now = 10 }
  eq(attr(-1030, ctx, {}, isAlt), {
    { t = 10, d = -1000, cat = "transfer" },
    { t = 10, d = -30, cat = "postage", ch = "Alty" },
  })
  eq(attr(-1000, ctx, {}, isAlt), { { t = 10, d = -1000, cat = "transfer" } })
  eq(attr(-500, ctx, {}, isAlt), { { t = 10, d = -500, cat = "transfer" } })
end)

test("money: trade to alt is transfer", function()
  eq(attr(-500, { kind = "trade", tradePartner = "Alty" }, {}, isAlt)[1].cat, "transfer")
  eq(attr(-500, { kind = "trade", tradePartner = "Bob" }, {}, isAlt)[1].cat, "trade")
  eq(attr(500, { kind = "trade", tradePartner = "Alty" }, {}, isAlt)[1].cat, "transfer")
  eq(attr(500, { kind = "trade", tradePartner = "Bob" }, {}, isAlt)[1].cat, "trade")
end)

test("money: repair while merchant open is repair", function()
  eq(attr(-200, { kind = "merchant", repair = true })[1].cat, "repair")
  eq(attr(-200, { kind = "merchant" })[1].cat, "vendorbuy")
end)

test("money: looted coin carries loot origin", function()
  local r = attr(37, { kind = "loot", lootOrigin = "mob", session = 12 })
  eq(r[1].cat, "loot"); eq(r[1].o, "mob"); eq(r[1].s, 12)
  eq(attr(5, { kind = "loot" })[1].o, "unknown")
  r = attr(900, { kind = "quest", session = 12 })
  eq(r[1].cat, "quest"); eq(r[1].o, "quest"); eq(r[1].s, 12)
end)

test("money: negative deltas by context", function()
  local function cat(delta, ctx) return attr(delta, ctx, {}, isAlt)[1].cat end
  eq(cat(-30, { kind = "auction", ahAction = "post" }), "ahdeposit")
  eq(cat(-30, { kind = "auction" }), "ahbuy")
  eq(cat(-30, { kind = "mail", recipient = "Alty" }), "postage")
  eq(cat(-30, { kind = "mail", recipient = "Bob", cod = true }), "cod")
  eq(cat(-30, { kind = "mail", recipient = "Bob" }), "postage")
  eq(cat(-30, { kind = "taxi" }), "flight")
  eq(cat(-30, { kind = "trainer" }), "training")
  eq(cat(-30, { kind = "loot" }), "other")
  eq(cat(-30, { kind = "quest" }), "questcost")
  eq(cat(-30, { kind = "bankslot" }), "bankslot")
  eq(cat(30, { kind = "taxi" }), "other")
  local r = attr(25, { kind = "merchant" })
  eq(r[1].cat, "vendor"); eq(r[1].o, "unknown")
end)

test("money: estimated tally entries carry est onto records", function()
  local c = {}
  T.Add(c, 9, { o = "unknown", n = 2, est = true })
  T.Add(c, 9, { o = "herbing", n = 1, s = 3 })
  local r = attr(30, { kind = "merchant", sold = { { 9, 3, 30 } } }, c)
  eq(#r, 2)
  eq(r[1].est, true)
  eq(r[2].est, nil)
end)

test("money: looted coin and quest money carry a channel", function()
  eq(attr(37, { kind = "loot", lootOrigin = "mob" })[1].ch, "coin")
  eq(attr(900, { kind = "quest" })[1].ch, "reward")
end)

test("money: auction house mail money without a sale is an AH refund", function()
  local r = attr(500, { kind = "mail", sender = "Auction House", ahRefund = true }, {}, isAlt)
  eq(#r, 1)
  eq(r[1].cat, "ahbuy")
  eq(r[1].o, nil)
end)

test("money: bought gear that was worn sells as gear at the full price", function()
  local c = {}
  T.Add(c, 13057, { o = "bought", n = 1, s = 1, c = "A", cost = 11061, worn = true })
  local r = attr(5382, { kind = "merchant", sold = { { 13057, 1, 5382 } } }, c)
  eq(#r, 1)
  eq(r[1].o, "gear")
  eq(r[1].d, 5382)
  eq(r[1].profit, nil)
end)

test("money: bank gold is one transfer record on the bank's channel, either sign", function()
  local r = attr(-500, { kind = "bankmoney", bankCh = "warband" })
  eq(#r, 1); eq(r[1].cat, "transfer"); eq(r[1].ch, "warband"); eq(r[1].d, -500)
  r = attr(700, { kind = "bankmoney", bankCh = "guild" })
  eq(#r, 1); eq(r[1].cat, "transfer"); eq(r[1].ch, "guild"); eq(r[1].d, 700)
end)

test("money: negative deltas at transmog, barber, reforge and Black Market", function()
  local function cat(delta, ctx) return attr(delta, ctx, {}, isAlt)[1].cat end
  eq(cat(-50, { kind = "transmog" }), "transmog")
  eq(cat(-50, { kind = "barber" }), "barber")
  eq(cat(-50, { kind = "reforge" }), "reforge")
  eq(cat(-50, { kind = "blackmarket" }), "ahbuy")
end)

test("money: spending records carry their detail", function()
  eq(attr(-300, { kind = "merchant", vendorBuy = { id = 2320, cost = 100 }, now = 0 })[1],
     { t = 0, d = -300, cat = "vendorbuy", item = 2320, n = 3 })
  eq(attr(-1500, { kind = "trainer", trainerBuy = "Tailoring (Journeyman)", now = 0 })[1].ch, "Tailoring (Journeyman)")
  eq(attr(-50, { kind = "taxi", taxiTo = "Sentinel Hill, Westfall", now = 0 })[1].ch, "Sentinel Hill, Westfall")
  eq(attr(-30, { kind = "mail", recipient = "Bob", now = 0 })[1].ch, "Bob")
  eq(attr(-100, { kind = "mail", cod = true, codFrom = "Seller", now = 0 })[1].ch, "Seller")
  eq(attr(-83, { kind = "auction", ahAction = "post", depositItem = 4313, now = 0 })[1].item, 4313)
  eq(attr(-10, { kind = "trade", tradePartner = "Stranger", now = 0 })[1].ch, "Stranger")
  eq(attr(-200, { kind = "merchant", repair = true, now = 0 })[1].item, nil)
  local alt = attr(-130, { kind = "mail", recipient = "Alty", sendMoney = 100, now = 0 }, nil, isAlt)
  eq({ alt[1].cat, alt[1].ch, alt[2].cat, alt[2].ch }, { "transfer", nil, "postage", "Alty" })
end)

test("money: a crafted sale credits the profit and carries its cost", function()
  local char = {}
  T.Add(char, 4313, { o = "crafted", n = 2, mc = 1736, mest = true, s = 1 })
  T.List(char, 4313, "Red Woolen Boots", 2, 2293)
  local r = attr(4360, { kind = "mail", invoice = { name = "Red Woolen Boots", count = 2, gross = 4586, cut = 226,
    deposit = 0 } }, char)
  eq({ r[1].o, r[1].d, r[1].cost, r[1].profit, r[1].costEst, r[1].p }, { "crafted", 4360, 3472, 4360 - 3472, true, 2293 })
end)

test("money: a crafted sale with no material cost is credited whole", function()
  local char = {}
  T.Add(char, 4313, { o = "crafted", n = 1 })
  local r = attr(50, { kind = "merchant", sold = { { 4313, 1, 50 } } }, char)
  eq({ r[1].o, r[1].d, r[1].profit, r[1].cost }, { "crafted", 50, nil, nil })
  T.Add(char, 4313, { o = "crafted", n = 1, mc = 0, mp = true })
  r = attr(50, { kind = "merchant", sold = { { 4313, 1, 50 } } }, char)
  eq({ r[1].profit, r[1].cost }, { nil, nil }, "a cost still pending is not a cost of 0")
end)

test("money: bought items carry their cost too", function()
  local char = {}
  T.Add(char, 2318, { o = "bought", n = 2, cost = 30 })
  local r = attr(100, { kind = "merchant", sold = { { 2318, 2, 100 } } }, char)
  eq({ r[1].o, r[1].cost, r[1].profit }, { "bought", 60, 40 })
end)

test("money: worn crafted gear sold later is Gear resold at the full price", function()
  local char = {}
  T.Add(char, 4313, { o = "crafted", n = 1, mc = 1736, worn = true })
  local r = attr(300, { kind = "merchant", sold = { { 4313, 1, 300 } } }, char)
  eq({ r[1].o, r[1].d, r[1].profit, r[1].cost }, { "gear", 300, nil, nil })
end)

test("money: a sale of a fixed held entry carries the fix", function()
  local char = {}
  T.Add(char, 2589, { o = "mob", n = 5, s = 1, c = "Me-R", fx = { o = "herbing", est = true } })
  local recs = M.Attribute(65, { kind = "merchant", sold = { { 2589, 5, 13 } }, now = 10 }, char)
  eq(#recs, 1)
  eq(recs[1].o, "mob")
  eq(recs[1].est, nil)
  eq(recs[1].fx, { o = "herbing", est = true, cat = "vendor", ch = "vendor" })
  -- sold as bought or gear: not fixable, so no fix
  T.Add(char, 2589, { o = "mob", n = 1, s = 1, c = "Me-R", cost = 5, fx = { o = "herbing", est = true } })
  recs = M.Attribute(10, { kind = "merchant", sold = { { 2589, 1, 10 } }, now = 10 }, char)
  eq(recs[1].o, "bought")
  eq(recs[1].fx, nil)
end)

test("money: an ah sale mail is one sale, across its pickups", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 3, s = 2, c = "A" })
  T.Add(c, 7, { o = "mob", n = 1, s = 4, c = "A" })
  T.List(c, 7, "Copper Ore", 4)
  local inv = { name = "Copper Ore", count = 4, gross = 400, cut = 20, deposit = 15 }
  local r, sales = attr(395, { kind = "mail", invoice = inv, session = 50 }, c)
  eq(sales, { { t = r[1].t, i = 7, n = 4, d = 380 } })
end)

test("money: a sale keeps the cost of the units that had one", function()
  local c = {}
  T.Add(c, 8, { o = "ah", n = 2, c = "A", cost = 100 })
  T.Add(c, 8, { o = "mob", n = 3, s = 2, c = "A" })
  T.List(c, 8, "Thing", 5)
  local inv = { name = "Thing", count = 5, gross = 500, cut = 25, deposit = 0 }
  local r, sales = attr(475, { kind = "mail", invoice = inv }, c)
  eq(sales, { { t = r[1].t, i = 8, n = 5, d = 475, k = 200, kn = 2, kd = 190 } })
end)

test("money: an estimated craft cost marks the sale", function()
  local c = {}
  T.Add(c, 9, { o = "crafted", n = 2, c = "A", mc = 40, mest = true })
  T.List(c, 9, "Bolt", 2)
  local inv = { name = "Bolt", count = 2, gross = 300, cut = 15, deposit = 0 }
  local _, sales = attr(285, { kind = "mail", invoice = inv }, c)
  eq(sales[1].k, 80); eq(sales[1].kn, 2); eq(sales[1].kd, 285); eq(sales[1].e, true)
end)

test("money: an unmatched sale keeps the mail's name", function()
  local inv = { name = "Mystery", count = 2, gross = 100, cut = 5, deposit = 0 }
  local r, sales = attr(95, { kind = "mail", invoice = inv }, {})
  eq(r[1].nm, "Mystery")
  eq(sales, { { t = r[1].t, nm = "Mystery", n = 2, d = 95 } })
end)

test("money: two sale mails taken at once are two sales", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 4, s = 2, c = "A" })
  T.List(c, 7, "Copper Ore", 2)
  T.List(c, 7, "Copper Ore", 2)
  local m = function() return { invoice = { name = "Copper Ore", count = 2, gross = 200, cut = 10, deposit = 0 } } end
  local _, sales = attr(380, { kind = "mail", mails = { m(), m() } }, c)
  eq(#sales, 2)
  eq(sales[1].n, 2); eq(sales[1].d, 190); eq(sales[2].n, 2); eq(sales[2].d, 190)
end)

test("money: a matched invoice that takes nothing is no sale", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 2, s = 2, c = "A" })
  T.List(c, 7, "Copper Ore", 2)
  local inv = { name = "Copper Ore", count = 0, gross = 0, cut = 0, deposit = 15 }
  local r, sales = attr(15, { kind = "mail", invoice = inv }, c)
  eq(#r, 1); eq(r[1].cat, "ahdeposit")
  eq(sales, {})
end)

test("money: money that is not an ah sale has no sales", function()
  local _, sales = attr(500, { kind = "loot" }, {})
  eq(sales, {})
end)

test("money: SaleAdd takes the cost of an old record from its profit", function()
  local sale = {}
  M.SaleAdd(sale, { d = 100, n = 1, profit = -25 })
  eq(sale, { n = 1, d = 100, k = 125, kn = 1, kd = 100 })
  local plain = {}
  M.SaleAdd(plain, { d = 40, n = 2 })
  eq(plain, { n = 2, d = 40 })
end)
