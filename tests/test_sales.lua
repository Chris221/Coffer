-- Sales: the permanent list of auction house sales.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Money.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/UI.lua")
load_addon(ns, "Coffer/Log.lua")
load_addon(ns, "Coffer/Sales.lua")
_G.Coffer_OnCompartmentClick = nil  -- defined by UI.lua for the game; not needed here

local function newdb()
  return { v = 1, chars = {}, alts = {}, sessions = {}, days = {}, events = {}, nextSession = 1 }
end

test("sales: Add stamps the seller and session", function()
  local db = newdb()
  local s = { id = 3, char = "Ann-Realm" }
  ns.Sales.Add(db, s, { { t = 100, i = 7, n = 4, d = 380 }, { t = 100, nm = "Mystery", n = 2, d = 95 } })
  eq(db.sales, { { t = 100, i = 7, n = 4, d = 380, c = "Ann-Realm", sid = 3 },
                 { t = 100, nm = "Mystery", n = 2, d = 95, c = "Ann-Realm", sid = 3 } })
  ns.Sales.Add(db, s, {})
  ns.Sales.Add(db, s, nil)
  eq(#db.sales, 2)
end)

local function ah(t, sid, item, n, d, extra)
  local e = { t = t, d = d, cat = "ah", ch = "ah", item = item, n = n, o = "mining", sid = sid }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

local function session(db, id, char, start)
  db.sessions[id] = { id = id, char = char, start = start }
end

test("sales: the log seeds the list once, one sale per time and item", function()
  local db = newdb()
  session(db, 1, "Ann-Realm", 1000)
  db.events = {
    ah(1100, 1, 7, 3, 285), ah(1100, 1, 7, 1, 95),            -- one mail split across two pickups
    { t = 1100, d = 15, cat = "ahdeposit", ch = "ah", sid = 1 }, -- its deposit back: not a sale
    ah(1100, 1, 8, 2, 200),                                     -- another item, same second
    ah(1200, 1, 7, 2, 190),                                     -- the same item later
    ah(1300, 1, nil, 2, 95, { o = "unknown" }),                 -- unmatched, no name in old logs
    { t = 1400, d = 50, cat = "vendor", ch = "vendor", item = 7, n = 1, o = "mining", sid = 1 },
  }
  eq(ns.Sales.Seed(db), true)
  eq(db.sales, {
    { t = 1100, i = 7, n = 4, d = 380, c = "Ann-Realm", sid = 1 },
    { t = 1100, i = 8, n = 2, d = 200, c = "Ann-Realm", sid = 1 },
    { t = 1200, i = 7, n = 2, d = 190, c = "Ann-Realm", sid = 1 },
    { t = 1300, n = 2, d = 95, c = "Ann-Realm", sid = 1 },
  })
  eq(db.salesSeeded, true)
  db.events[#db.events + 1] = ah(1500, 1, 7, 1, 95)
  eq(ns.Sales.Seed(db), false)
  eq(#db.sales, 4)
end)

test("sales: seeding finds the seller of a folded session, and keeps a sale with none", function()
  local db = newdb()
  db.sessionDay = { [5] = "20261201:Bob-Realm" }
  db.events = { ah(1100, 5, 7, 1, 95), ah(1200, 9, 7, 1, 95) }
  ns.Sales.Seed(db)
  eq(db.sales[1].c, "Bob-Realm"); eq(db.sales[1].sid, 5)
  eq(db.sales[2].c, nil); eq(db.sales[2].sid, 9)
end)

test("sales: seeding keeps the cost of the costed units, old profit-only records too", function()
  local db = newdb()
  session(db, 1, "Ann-Realm", 1000)
  db.events = {
    ah(1100, 1, 7, 2, 200, { o = "bought", cost = 120, profit = 80 }),
    ah(1100, 1, 7, 1, 100, { o = "bought", profit = -25 }),         -- older record: cost = d - profit
    ah(1100, 1, 7, 3, 300),                                         -- no cost
    ah(1200, 1, 9, 2, 300, { o = "crafted", cost = 80, profit = 220, costEst = true }),
  }
  ns.Sales.Seed(db)
  eq(db.sales[1], { t = 1100, i = 7, n = 6, d = 600, c = "Ann-Realm", sid = 1, k = 245, kn = 3, kd = 300 })
  eq(db.sales[2].e, true)
end)
