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

-- The tab's rows.
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15 })

local function bucket(cash)
  return { cash = { ["in"] = { ah = { ah = cash } } }, activity = {}, active = 0 }
end

-- A session of char with start, its day and the AH cash it took.
local function cashSession(db, id, char, start, cash)
  local s = bucket(cash)
  s.id, s.char, s.start, s.startDay = id, char, start, ns.DayKey(start)
  db.sessions[id] = s
  return s
end

local function foldedDay(db, day, char, cash)
  local d = bucket(cash)
  d.day, d.chars = day, { [char] = true }
  db.days[day .. ":" .. char] = d
end

test("sales view: totals come from the daily totals, folded days included", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 3600, { [765] = { 950, 10 } })
  foldedDay(db, "20261208", "Ann-Realm", { [765] = { 500, 5 } })
  local rows = ns.Sales.View(db, { range = "all", now = NOW })
  eq(#rows, 1)
  eq(rows[1].item, 765); eq(rows[1].n, 15); eq(rows[1].copper, 1450); eq(rows[1].avg, 96)
  eq(rows[1].low, nil); eq(rows[1].profit, nil); eq(rows[1].sales, {}); eq(rows[1].undated, 15)
end)

test("sales view: sorted by gold, or by newest sale with undated items last", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 3600, { [765] = { 950, 10 }, [2589] = { 10, 1 }, [2770] = { 500, 5 } })
  db.sales = {
    { t = NOW - 200, i = 765, n = 10, d = 950, c = "Ann-Realm", sid = 1 },
    { t = NOW - 100, i = 2589, n = 1, d = 10, c = "Ann-Realm", sid = 1 },
  }
  local function items(rows)
    local out = {}
    for i, r in ipairs(rows) do out[i] = r.item end
    return out
  end
  eq(items(ns.Sales.View(db, { range = "all", now = NOW })), { 765, 2770, 2589 })
  local rows = ns.Sales.View(db, { range = "all", now = NOW, sort = "date" })
  eq(items(rows), { 2589, 765, 2770 })
  eq(rows[1].last, NOW - 100)
  eq(rows[3].last, nil)
end)

test("sales view: low-high and profit from the dated sales; undated units", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 3600, { [100] = { 15120, 140 } })
  db.sales = {
    { t = NOW - 100, i = 100, n = 20, d = 2200, c = "Ann-Realm", sid = 1 },
    { t = NOW - 50, i = 100, n = 40, d = 4080, c = "Ann-Realm", sid = 1, k = 2400, kn = 40, kd = 4080, e = true },
  }
  local row = ns.Sales.View(db, { range = "all", now = NOW })[1]
  eq(row.avg, 108); eq(row.low, 102); eq(row.high, 110)
  eq(row.profit, 42); eq(row.profitEst, true); eq(row.costed, 40)
  eq(row.sales[1].t, NOW - 50); eq(row.sales[2].t, NOW - 100)
  eq(row.undated, 80)
end)

test("sales view: the Session range takes only that session's sales", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 6 * 3600, { [765] = { 200, 2 } })
  cashSession(db, 2, "Ann-Realm", NOW - 3600, { [765] = { 330, 3 } })
  db.open = { ["Ann-Realm"] = 2 }
  db.sales = {
    { t = NOW - 5 * 3600, i = 765, n = 2, d = 200, c = "Ann-Realm", sid = 1 },
    { t = NOW - 600, i = 765, n = 3, d = 330, c = "Ann-Realm", sid = 2 },
  }
  local rows = ns.Sales.View(db, { sessionID = 2, now = NOW })
  eq(#rows[1].sales, 1); eq(rows[1].sales[1].sid, 2); eq(rows[1].n, 3); eq(rows[1].undated, 0)
  rows = ns.Sales.View(db, { range = "session", char = "Ann-Realm", now = NOW })
  eq(#rows[1].sales, 1); eq(rows[1].sales[1].sid, 2)
  rows = ns.Sales.View(db, { range = "today", now = NOW })
  eq(#rows[1].sales, 2); eq(rows[1].n, 5)
end)

test("sales view: range and character filter the dated sales", function()
  local db = newdb()
  local yesterday = NOW - 86400
  cashSession(db, 1, "Ann-Realm", yesterday - 3600, { [765] = { 90, 1 } })
  cashSession(db, 2, "Ann-Realm", NOW - 3600, { [765] = { 100, 1 } })
  cashSession(db, 3, "Bob-Realm", NOW - 3600, { [765] = { 120, 1 } })
  db.sales = {
    { t = yesterday, i = 765, n = 1, d = 90, c = "Ann-Realm", sid = 1 },
    { t = NOW - 300, i = 765, n = 1, d = 100, c = "Ann-Realm", sid = 2 },
    { t = NOW - 200, i = 765, n = 1, d = 120, c = "Bob-Realm", sid = 3 },
  }
  eq(#ns.Sales.View(db, { range = "today", char = "Ann-Realm", now = NOW })[1].sales, 1)
  eq(#ns.Sales.View(db, { range = "week", char = "Ann-Realm", now = NOW })[1].sales, 2)
  eq(#ns.Sales.View(db, { range = "week", now = NOW })[1].sales, 3)
end)

test("sales view: unmatched sales gather on item 0 and keep their names", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 3600, { [0] = { 135, 3 } })
  db.sales = {
    { t = NOW - 200, nm = "Mystery", n = 2, d = 95, c = "Ann-Realm", sid = 1 },
    { t = NOW - 100, n = 1, d = 40, c = "Ann-Realm", sid = 1 },
  }
  local row = ns.Sales.View(db, { range = "all", now = NOW })[1]
  eq(row.item, 0); eq(row.n, 3); eq(row.sales[1].nm, nil); eq(row.sales[2].nm, "Mystery")
end)

test("sales view: odd data never goes negative or divides by zero", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 3600, {
    [765] = { 200, 2 }, [0] = { 0, 0 },
  })
  db.sales = {
    { t = NOW - 200, i = 765, n = 5, d = 500, c = "Ann-Realm", sid = 1 },
    { t = NOW - 100, i = 999, n = 3, d = 300, c = "Ann-Realm", sid = 1 },
  }
  local rows = ns.Sales.View(db, { range = "all", now = NOW })
  eq(#rows, 3)
  eq(rows[1].item, 999); eq(rows[1].n, 3); eq(rows[1].copper, 300); eq(rows[1].avg, 100); eq(rows[1].undated, 0)
  eq(rows[2].item, 765); eq(rows[2].n, 2); eq(rows[2].undated, 0)
  eq(rows[3].item, 0); eq(rows[3].avg, nil); eq(rows[3].undated, 0)
end)

test("sales view: reads the cells Sessions.Record really stores", function()
  local db = newdb()
  local s = { id = 1, char = "Ann-Realm", start = NOW - 3600, last = NOW - 100, cash = {}, activity = {}, active = 0 }
  s.startDay = ns.DayKey(s.start)
  db.sessions[1] = s
  local rec = { t = NOW - 100, d = 950, cat = "ah", ch = "ah", item = 765, n = 10, o = "herbing" }
  ns.Sessions.Record(db, s, { rec })
  ns.Sales.Add(db, s, { { t = NOW - 100, i = 765, n = 10, d = 950 } })
  local row = ns.Sales.View(db, { range = "all", now = NOW })[1]
  eq(row.n, 10); eq(row.copper, 950); eq(row.avg, 95); eq(row.undated, 0)
end)

-- Seeding runs at ADDON_LOADED, so no saved entry may make it throw or leave a bad sale behind.
local function seededNextTo(bad, setup)
  local db = newdb()
  session(db, 1, "Ann-Realm", 1000)
  if setup then setup(db) end
  db.events = { bad, ah(1100, 1, 7, 1, 95) }
  local ok, res
  ok, res = pcall(ns.Sales.Seed, db)
  eq(ok, true, tostring(res))
  eq(res, true)
  eq(db.salesSeeded, true)
  return db
end

local function onlyGood(db)
  eq(#db.sales, 1)
  eq(db.sales[1].t, 1100); eq(db.sales[1].d, 95); eq(db.sales[1].n, 1)
end

test("sales: seeding skips a logged AH entry with no d", function()
  local db = seededNextTo({ t = 1050, cat = "ah", ch = "ah", item = 7, n = 1, sid = 1 })
  onlyGood(db)
end)

test("sales: seeding skips a logged AH entry with no t", function()
  local db = seededNextTo({ d = 50, cat = "ah", ch = "ah", item = 7, n = 1, sid = 1 })
  onlyGood(db)
end)

test("sales: seeding skips a logged AH entry with a string t", function()
  local db = seededNextTo({ t = "1050", d = 50, cat = "ah", ch = "ah", item = 7, n = 1, sid = 1 })
  onlyGood(db)
  for _, sale in ipairs(db.sales) do eq(type(sale.t), "number") end
end)

test("sales: seeding keeps a sale whose folded day is not a string, with no seller", function()
  local db = newdb()
  db.sessionDay = { [5] = 12345 }
  db.events = { ah(1100, 5, 7, 1, 95) }
  eq(ns.Sales.Seed(db), true)
  eq(db.salesSeeded, true)
  eq(#db.sales, 1); eq(db.sales[1].c, nil); eq(db.sales[1].d, 95)
end)

test("sales: seeding keeps a sale with no sid, with no seller", function()
  local db = newdb()
  db.events = { ah(1100, nil, 7, 1, 95) }
  eq(ns.Sales.Seed(db), true)
  eq(db.salesSeeded, true)
  eq(#db.sales, 1); eq(db.sales[1].c, nil); eq(db.sales[1].d, 95)
end)

test("sales: seeding keeps a sale whose folded day does not name a character, with no seller", function()
  local db = newdb()
  db.sessionDay = { [5] = "garbage" }
  db.events = { ah(1100, 5, 7, 1, 95) }
  eq(ns.Sales.Seed(db), true)
  eq(db.salesSeeded, true)
  eq(#db.sales, 1); eq(db.sales[1].c, nil); eq(db.sales[1].d, 95)
end)

-- The view reads db.sales from the end and stops at a cutoff.
test("sales view: Today still shows today's sale when an older one is listed before it", function()
  local db = newdb()
  cashSession(db, 1, "Ann-Realm", NOW - 3 * 86400 - 3600, { [765] = { 90, 1 } })
  cashSession(db, 2, "Ann-Realm", NOW - 3600, { [765] = { 100, 1 } })
  db.sales = {
    { t = NOW - 3 * 86400, i = 765, n = 1, d = 90, c = "Ann-Realm", sid = 1 },
    { t = NOW - 300, i = 765, n = 1, d = 100, c = "Ann-Realm", sid = 2 },
  }
  local rows = ns.Sales.View(db, { range = "today", now = NOW })
  eq(#rows, 1); eq(#rows[1].sales, 1); eq(rows[1].sales[1].t, NOW - 300)
end)

test("sales view: Week shows a sale on the earliest day of the week, not the day before", function()
  local db = newdb()
  local first = os.time({ year = 2026, month = 12, day = 4, hour = 0, min = 30 })
  local before = os.time({ year = 2026, month = 12, day = 3, hour = 23, min = 30 })
  cashSession(db, 1, "Ann-Realm", before - 3600, { [765] = { 90, 1 } })
  cashSession(db, 2, "Ann-Realm", first - 600, { [765] = { 100, 1 } })
  db.sales = {
    { t = before, i = 765, n = 1, d = 90, c = "Ann-Realm", sid = 1 },
    { t = first, i = 765, n = 1, d = 100, c = "Ann-Realm", sid = 2 },
  }
  local rows = ns.Sales.View(db, { range = "week", now = NOW })
  eq(#rows[1].sales, 1); eq(rows[1].sales[1].t, first)
end)

test("sales view: a session's own sale just after its start shows, an older session's does not", function()
  local db = newdb()
  local start = NOW - 3600
  cashSession(db, 1, "Ann-Realm", NOW - 6 * 3600, { [765] = { 200, 2 } })
  cashSession(db, 2, "Ann-Realm", start, { [765] = { 330, 3 } })
  db.open = { ["Ann-Realm"] = 2 }
  db.sales = {
    { t = start - 1, i = 765, n = 2, d = 200, c = "Ann-Realm", sid = 1 },
    { t = start + 1, i = 765, n = 3, d = 330, c = "Ann-Realm", sid = 2 },
  }
  local rows = ns.Sales.View(db, { range = "session", char = "Ann-Realm", now = NOW })
  eq(#rows[1].sales, 1); eq(rows[1].sales[1].sid, 2); eq(rows[1].sales[1].t, start + 1)
end)
