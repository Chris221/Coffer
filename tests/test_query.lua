local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
local S, Q, F = ns.Sessions, ns.Query, ns.Format

local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15, min = 0, sec = 0 })
local MIDNIGHT = os.time({ year = 2026, month = 12, day = 10, hour = 0, min = 0, sec = 0 })

local function newdb()
  return { v = 1, chars = {}, alts = {}, sessions = {}, days = {}, events = {}, nextSession = 1 }
end

-- Spent rows without their details, for tests about the categories alone.
local function cats(spent)
  local out = {}
  for i, r in ipairs(spent) do out[i] = { cat = r.cat, copper = r.copper } end
  return out
end

local function rec(d, cat, ch, item, n, o, extra)
  local r = { t = 1, d = d, cat = cat, ch = ch, item = item, n = n, o = o }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

test("format: money", function()
  eq(F.Money(10520), "1g 05s 20c")
  eq(F.Money(1500), "15s")
  eq(F.Money(0), "0c")
  eq(F.Money(-2500), "-25s")
  eq(F.Money(5), "5c")
  eq(F.Money(10100), "1g 01s")
  eq(F.Money(1234567), "123g 45s 67c")
end)

test("format: thousands separator groups gold digits only", function()
  F.SetSeparator(",")
  local ok, err = pcall(function()
    eq(F.Money(12345678), "1,234g 56s 78c")
    eq(F.Money(1234567890), "123,456g 78s 90c")
    eq(F.Money(10000000000), "1,000,000g")
    eq(F.Money(-12345678), "-1,234g 56s 78c")
    eq(F.Money(9990000), "999g")
    eq(F.Money(1234567), "123g 45s 67c")
    eq(F.Money(10520), "1g 05s 20c")
    F.SetSeparator("."); eq(F.Money(12340000), "1.234g")
    F.SetSeparator(" "); eq(F.Money(12340000), "1 234g")
    F.SetSeparator("'"); eq(F.Money(12340000), "1'234g")
    F.SetSeparator(""); eq(F.Money(12340000), "1234g")
    F.SetSeparator(nil); eq(F.Money(12340000), "1234g")
  end)
  F.SetSeparator("")
  if not ok then error(err, 0) end
end)

test("query: earned grouped by origin with channels", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(30, "vendor", "vendor", 5, 3, "herbing"),
    rec(100, "ah", "ah", 5, 2, "herbing"),
    rec(20, "vendor", "vendor", 6, 1, "herbing"),
    rec(10, "loot", nil, nil, nil, "mob"),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  eq(#v.earned, 2)
  local h = v.earned[1]
  eq(h.origin, "herbing")
  eq(h.copper, 150)
  eq(h.estimated, false)
  eq(h.channels, { { ch = "ah", copper = 100 }, { ch = "vendor", copper = 50 } })
  eq(h.items, { { itemID = 5, n = 5, copper = 130 }, { itemID = 6, n = 1, copper = 20 } })
  eq(v.earned[2].origin, "mob")
  eq(v.earned[2].copper, 10)
  eq(v.cashIn, 160)
end)

test("query: estimated origin is a separate row", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(40, "vendor", "vendor", 5, 1, "herbing", { est = true }),
    rec(60, "vendor", "vendor", 5, 2, "herbing"),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  eq(#v.earned, 2)
  eq(v.earned[1].origin, "herbing"); eq(v.earned[1].estimated, false); eq(v.earned[1].copper, 60)
  eq(v.earned[2].origin, "herbing"); eq(v.earned[2].estimated, true); eq(v.earned[2].copper, 40)
end)

test("query: transfers excluded from earned and spent", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(500, "transfer", "mail", nil, nil, nil),
    rec(-300, "transfer", "trade", nil, nil, nil),
    rec(100, "loot", nil, nil, nil, "mob"),
    rec(-40, "repair", nil, nil, nil, nil),
    rec(-10, "flight", nil, nil, nil, nil),
    rec(-25, "repair", nil, nil, nil, nil),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.transfersIn, 500)
  eq(v.transfersOut, 300)
  eq(v.cashIn, 100)
  eq(cats(v.spent), { { cat = "repair", copper = 65 }, { cat = "flight", copper = 10 } })
  eq(v.net, 25)
  eq(#v.earned, 1)
end)

test("query: per hour uses active seconds", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 5000, true, false)
  S.Tick(s, NOW - 5000 + 120, false)
  S.Record(db, s, { rec(1000, "loot", nil, nil, nil, "mob") })
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.active, 120)
  eq(v.perHour, 30000)
  -- under a minute: no rate
  local db2 = newdb()
  local s2 = S.Begin(db2, "Me-R", NOW - 100, true, false)
  S.Tick(s2, NOW - 100 + 59, false)
  S.Record(db2, s2, { rec(1000, "loot", nil, nil, nil, "mob") })
  eq(Q.View(db2, { range = "all", now = NOW }).perHour, nil)
  -- floored
  local db3 = newdb()
  local s3 = S.Begin(db3, "Me-R", NOW - 1000, true, false)
  S.Tick(s3, NOW - 1000 + 70, false)
  S.Record(db3, s3, { rec(7, "loot", nil, nil, nil, "mob") })
  eq(Q.View(db3, { range = "all", now = NOW }).perHour, math.floor(7 * 3600 / 70))
end)

test("query: unsold counts listed and bags across chars", function()
  local db = newdb()
  local a = S.Begin(db, "Me-R", NOW - 500, true, false)
  local b = S.Begin(db, "Alt-R", NOW - 400, true, false)
  local old = S.Begin(db, "Old-R", NOW - 30 * DAY, true, false)
  S.Record(db, a, { rec(100, "ah", "ah", 5, 1, "herbing") })
  db.chars["Me-R"] = { tally = {
    bags = { [5] = { { o = "herbing", n = 4, s = a.id }, { o = "herbing", n = 2, s = b.id, est = true } } },
    listed = { [6] = { name = "X", entries = { { o = "herbing", n = 3, s = a.id } } } },
  } }
  db.chars["Alt-R"] = { tally = { bags = { [7] = { { o = "herbing", n = 5, s = b.id } } }, listed = {} } }
  db.chars["Old-R"] = { tally = { bags = { [8] = { { o = "herbing", n = 9, s = old.id } } }, listed = {} } }
  local v = Q.View(db, { range = "week", now = NOW })
  eq(v.earned[1].origin, "herbing")
  eq(v.earned[1].unsold, 4 + 3 + 5, "bags + listed, both chars, in-range sessions, exact origin")
  eq(Q.View(db, { range = "session", char = "Me-R", now = NOW }).earned[1].unsold, 7)
end)

test("query: range selection by calendar date", function()
  local db = newdb()
  local old = S.Begin(db, "Me-R", NOW - 10 * DAY, true, false)
  local wk = S.Begin(db, "Me-R", NOW - 3 * DAY, true, false)
  local yday = S.Begin(db, "Me-R", MIDNIGHT - 1, true, false)
  local td = S.Begin(db, "Me-R", MIDNIGHT + 60, true, false)
  S.Record(db, old, { rec(1, "loot", nil, nil, nil, "mob") })
  S.Record(db, wk, { rec(10, "loot", nil, nil, nil, "mob") })
  S.Record(db, yday, { rec(100, "loot", nil, nil, nil, "mob") })
  S.Record(db, td, { rec(1000, "loot", nil, nil, nil, "mob") })
  local function earned(range, char)
    local e = Q.View(db, { range = range, char = char, now = NOW }).earned
    return e[1] and e[1].copper or 0
  end
  eq(earned("today"), 1000)
  eq(earned("week"), 1110)
  eq(earned("all"), 1111)
  eq(earned("session", "Me-R"), 1000, "open session")
  -- Week includes today plus six preceding dates.
  local edge = S.Begin(db, "Edge-R", NOW - 7 * DAY, true, false)
  S.Record(db, edge, { rec(5, "loot", nil, nil, nil, "mob") })
  eq(earned("week", "Edge-R"), 0)
end)

test("query: calendar week spans a year boundary and history opens one complete run", function()
  local db = ns.InitDB({})
  local now = os.time({ year = 2027, month = 1, day = 2, hour = 14 })
  local boundary = os.time({ year = 2026, month = 12, day = 27, hour = 0 })
  S.Begin(db, "Main", boundary - 300, true, false)
  local run = S.Begin(db, "Main", boundary - 60, true, false)
  S.Record(db, run, {
    { t = boundary - 30, d = 10, cat = "quest", o = "quest" },
    { t = boundary, d = 15, cat = "quest", o = "quest" },
  })
  S.Begin(db, "Main", now, true, false)
  eq(Q.View(db, { range = "week", now = now }).net, 15)
  local history = Q.Sessions(db, "Main", 20, "week", now)
  eq(#history, 2)
  eq(history[2].id, run.id)
  eq(Q.View(db, { sessionID = run.id }).net, 25)
end)

test("query: session range is latest per char and char filter", function()
  local db = newdb()
  local a1 = S.Begin(db, "A-R", NOW - 900, true, false)
  S.Record(db, a1, { rec(1, "loot", nil, nil, nil, "mob") })
  local a2 = S.Begin(db, "A-R", NOW - 800, true, false)
  S.Record(db, a2, { rec(20, "loot", nil, nil, nil, "mob") })
  local b1 = S.Begin(db, "B-R", NOW - 700, true, false)
  S.Record(db, b1, { rec(300, "loot", nil, nil, nil, "mob") })
  eq(Q.View(db, { range = "session", now = NOW }).earned[1].copper, 320)
  eq(Q.View(db, { range = "all", char = "A-R", now = NOW }).earned[1].copper, 21)
  -- closed session: latest by id when none open
  db.open = {}
  eq(Q.View(db, { range = "session", char = "A-R", now = NOW }).earned[1].copper, 20)
end)

test("query: compacted days count only in all, filtered by char", function()
  local db = newdb()
  db.days["20260101"] = { cash = { ["in"] = { loot = { coin = { [0] = { 70, 1 } } } } },
    activity = { herbing = { ah = { [7] = { 70, 1 } } } }, active = 600, chars = { ["A-R"] = true } }
  eq(Q.View(db, { range = "all", now = NOW }).earned[1].copper, 70)
  eq(Q.View(db, { range = "all", char = "A-R", now = NOW }).earned[1].copper, 70)
  eq(#Q.View(db, { range = "all", char = "B-R", now = NOW }).earned, 0)
  eq(#Q.View(db, { range = "week", now = NOW }).earned, 0)
end)

test("query: a westward timezone change preserves the recorded date through reload and archive", function()
  local db = ns.InitDB({})
  local t = MIDNIGHT + 1800
  local run = S.Begin(db, "Main", t, true, false)
  S.Record(db, run, { { t = t, cat = "quest", o = "quest", d = 100 } })
  eq(run.startLabel, nil, "a saved start label is no longer written")
  eq(run.start ~= nil, true)
  local original = _G.date
  _G.date = function(fmt, stamp) return os.date(fmt, stamp - 3 * 3600) end
  local ok, err = pcall(function()
    db = ns.InitDB(deepcopy(db))
    eq(db.sessions[run.id].startLabel, nil)
    eq(Q.View(db, { range = "today", now = t }).net, 0)
    eq(Q.View(db, { range = "today", now = t + 4 * 3600 }).net, 100)
    S.Begin(db, "Main", t + 100 * DAY, true, false)
    S.Compact(db, t + 100 * DAY)
    eq(db.days[db.sessionDay[run.id]].day, "20261210")
    eq(Q.View(db, { char = "Main" }).net, 100)
  end)
  _G.date = original
  if not ok then error(err) end
end)

test("query: archived characters keep their own time, unsold stock and late sale credit", function()
  local db = ns.InitDB({})
  local main = S.Begin(db, "Main", MIDNIGHT - 30, true, false)
  S.Tick(main, MIDNIGHT + 30, false)
  S.Record(db, main, { { t = MIDNIGHT, d = 100, o = "quest", cat = "quest", s = main.id } })
  local alt = S.Begin(db, "Alt", MIDNIGHT, true, false)
  S.Record(db, alt, { { t = MIDNIGHT, d = 30, o = "quest", cat = "quest" } })
  local later = NOW + 100 * DAY
  S.Begin(db, "Main", later, true, false)
  local seller = S.Begin(db, "Alt", later, true, false)
  S.Compact(db, later)
  db.chars.Alt = {}
  ns.Tally.Add(db.chars.Alt, 765, { o = "herbing", n = 2, s = main.id, c = "Main", day = "20261210" })
  ns.Tally.List(db.chars.Alt, 765, "Silverleaf", 1)
  S.Record(db, seller, { { t = later, cat = "vendor", d = 5, item = 765, n = 1,
                          o = "herbing", s = main.id, c = "Main", day = "20261210" } })
  local a, b = Q.View(db, { char = "Main" }), Q.View(db, { char = "Alt" })
  eq({ a.net, b.net, a.active, b.active }, { 100, 35, 60, 0 })
  eq({ a.earned[2].copper, a.earned[2].unsold, #b.earned }, { 5, 2, 1 })
  eq(a.earned[2].items[1], { itemID = 765, copper = 5, n = 1, held = 1, listed = 1 })
  eq(Q.View(db, {}).net, 135)
end)

test("query: mixed legacy days count once account-wide", function()
  local db = ns.InitDB({})
  db.days["20260101"] = { chars = { Main = true, Alt = true }, active = 75,
    cash = { ["in"] = { loot = { coin = { [0] = { 130, 1 } } } } } }
  eq(Q.View(db, {}).net, 130)
  for _, char in ipairs({ "Main", "Alt" }) do
    local view = Q.View(db, { char = char })
    eq({ view.net, view.active, view.sharedArchive }, { 0, 0, true })
  end
end)

test("query: sessions list newest first with limit", function()
  local db = newdb()
  local a = S.Begin(db, "A-R", NOW - 3000, true, false)
  S.Tick(a, NOW - 3000 + 120, false)
  S.Record(db, a, { rec(1000, "loot", nil, nil, nil, "mob"), rec(-200, "repair", nil, nil, nil, nil) })
  local b = S.Begin(db, "B-R", NOW - 2000, true, false)
  local c = S.Begin(db, "A-R", NOW - 1000, true, false)
  local l = Q.Sessions(db, "A-R", 5)
  eq(#l, 2)
  eq(l[1].id, c.id)
  eq(l[2], { id = a.id, char = "A-R", start = NOW - 3000, active = 120, net = 800, earned = 1000, activity = 1000,
                perHour = 30000 })
  eq(#Q.Sessions(db, nil, 2), 2)
  eq(Q.Sessions(db, nil, 2)[1].id, c.id)
  eq(#Q.Sessions(db, nil), 3)
end)

test("query: unsold with no sales still gets a zero-copper row, sorted last", function()
  local db = newdb()
  local a = S.Begin(db, "Me-R", NOW - 500, true, false)
  S.Record(db, a, { rec(100, "loot", nil, nil, nil, "mob") })
  db.chars["Me-R"] = { tally = { bags = {
    [5] = { { o = "herbing", n = 40, s = a.id } },
    [6] = { { o = "herbing", n = 3, s = a.id, est = true } },
  }, listed = {} } }
  local v = Q.View(db, { range = "session", char = "Me-R", now = NOW })
  eq(#v.earned, 3)
  eq(v.earned[1].origin, "mob")
  eq(v.earned[2].copper, 0); eq(v.earned[3].copper, 0)
  local by = {}
  for _, r in ipairs(v.earned) do by[r.origin .. (r.estimated and "*" or "")] = r end
  eq(by.herbing.unsold, 40); eq(by.herbing.estimated, false)
  eq(by["herbing*"].unsold, 3); eq(by["herbing*"].estimated, true)
  eq(by.herbing.channels, {}); eq(by.herbing.items, { { itemID = 5, n = 0, copper = 0, held = 40, listed = 0 } })
  eq(v.cashIn, 100)
end)

test("query: opposite flows in one session count both ways", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(500, "transfer", "mail"), rec(-300, "transfer", "mail"),
    rec(120, "trade"), rec(-40, "trade"),
    rec(30, "ahdeposit", "ah"), rec(-30, "ahdeposit", "ah"),
    rec(25, "other"), rec(-10, "other"),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.transfersIn, 500)
  eq(v.transfersOut, 300)
  eq(v.cashIn, 120 + 30 + 25)
  eq(cats(v.spent), { { cat = "trade", copper = 40 }, { cat = "ahdeposit", copper = 30 }, { cat = "other", copper = 10 } })
  eq(v.net, 175 - 80)
end)

test("query: other income row so earned minus spent matches net", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 1000, true, false)
  S.Tick(s, NOW - 1000 + 240, false)
  S.Record(db, s, {
    rec(100, "loot", "coin", nil, nil, "mob"),
    rec(77, "mail"), rec(30, "ahdeposit", "ah"), rec(50, "trade"), rec(5, "other"), rec(12, "ahbuy"),
    rec(-30, "ahdeposit", "ah"), rec(-20, "repair"),
    rec(400, "transfer", "mail"),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  local by = {}
  for _, r in ipairs(v.earned) do by[r.origin] = r end
  eq(by.income.copper, 77 + 30 + 50 + 5 + 12)
  eq(by.income.channels, { { ch = "mail", copper = 77 }, { ch = "trade", copper = 50 },
    { ch = "ahdeposit", copper = 30 }, { ch = "ahbuy", copper = 12 }, { ch = "other", copper = 5 } })
  local earned, spent = 0, 0
  for _, r in ipairs(v.earned) do earned = earned + r.copper end
  for _, r in ipairs(v.spent) do spent = spent + r.copper end
  eq(earned - spent, v.net)
  eq(v.cashIn, 274)
  eq(v.perHour, math.floor(100 * 3600 / 240), "per hour counts activity only")
  eq(Q.Sessions(db, "Me-R")[1].earned, earned, "a session's earned is the Earned card's figure")
  eq(Q.Sessions(db, "Me-R")[1].activity, 100, "less other income, for per hour")
end)

test("query: uses the game's time and date when they exist", function()
  local calls = {}
  local saved = { time = _G.time, date = _G.date }
  _G.time = function(t) calls[#calls + 1] = "time"; return os.time(t) end
  _G.date = function(f, t) calls[#calls + 1] = "date"; return os.date(f, t) end
  local ok, err = pcall(function()
    local db = newdb()
    db.days["20261210"] = { cash = {}, activity = { mob = { coin = { [0] = { 5, 0 } } } }, active = 0, chars = {} }
    Q.View(db, { range = "today" })
  end)
  _G.time, _G.date = saved.time, saved.date
  if not ok then error(err, 0) end
  local seen = {}
  for _, c in ipairs(calls) do seen[c] = true end
  truthy(seen.time and seen.date, "time and date called: " .. table.concat(calls, ","))
end)

test("query: gear resold shows as earned but not in gold per hour", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 1000, true, false)
  S.Tick(s, NOW - 1000 + 3600, false)
  S.Record(db, s, { rec(100, "loot", "coin", nil, nil, "mob"), rec(5382, "vendor", "vendor", 13057, 1, "gear") })
  local v = Q.View(db, { range = "all", now = NOW })
  local by = {}
  for _, r in ipairs(v.earned) do by[r.origin] = r end
  eq(by.gear.copper, 5382)
  eq(v.perHour, math.floor(100 * 3600 / v.active), "gear money back is not farming income")
end)

test("query: unsold stock valued with opts.price, unpriced units counted apart", function()
  local db = newdb()
  local a = S.Begin(db, "Me-R", NOW - 500, true, false)
  S.Record(db, a, { rec(100, "ah", "ah", 5, 1, "herbing") })
  db.chars["Me-R"] = { tally = {
    bags = { [5] = { { o = "herbing", n = 4, s = a.id } }, [9] = { { o = "herbing", n = 2, s = a.id } },
             [11] = { { o = "mob", n = 3, s = a.id } } },
    listed = { [6] = { name = "X", entries = { { o = "herbing", n = 1, s = a.id } } } },
  } }
  local prices = { [5] = 50, [6] = 200 }
  local v = Q.View(db, { range = "session", char = "Me-R", now = NOW, price = function(id) return prices[id] end })
  local by = {}
  for _, r in ipairs(v.earned) do by[r.origin] = r end
  eq(by.herbing.unsold, 7)
  eq(by.herbing.unsoldValue, 4 * 50 + 200)
  eq(by.herbing.unpriced, 2, "item 9 has no price")
  eq(by.mob.unsoldValue, 0); eq(by.mob.unpriced, 3)
  eq(v.unsoldValue, 400)
  -- Without a price source nothing is valued and nothing is said to be unpriced.
  local plain = Q.View(db, { range = "session", char = "Me-R", now = NOW })
  eq(plain.unsoldValue, nil)
  eq(plain.earned[1].unsoldValue, nil)
end)

test("query: transfersBy splits transfers by channel", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(500, "transfer", "mail", nil, nil, nil),
    rec(-300, "transfer", "warband", nil, nil, nil),
    rec(700, "transfer", "guild", nil, nil, nil),
    rec(-100, "transfer", "guild", nil, nil, nil),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.transfersIn, 1200)
  eq(v.transfersOut, 400)
  eq(v.transfersBy.warband, { 0, 300 })
  eq(v.transfersBy.guild, { 700, 100 })
end)

test("query: spent rows carry details, old cells read as no detail", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(-300, "vendorbuy", nil, 2320, 3, nil),
    rec(-50, "flight", "Sentinel Hill", nil, nil, nil),
    rec(-200, "repair", nil, nil, nil, nil),
    rec(-100, "vendorbuy", nil, 2320, 1, nil),
    rec(-45, "vendorbuy", nil, nil, nil, nil),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  local by = {}
  for _, r in ipairs(v.spent) do by[r.cat] = r.details end
  eq(by.vendorbuy, { { item = 2320, copper = 400, n = 4 }, { copper = 45, n = 0 } })
  eq(by.flight, { { ch = "Sentinel Hill", copper = 50, n = 0 } })
  eq(by.repair, { { copper = 200, n = 0 } })
end)

test("query: earned items carry costed units, cost, gross and prices", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 100, true, false)
  S.Record(db, s, {
    rec(2375, "ah", "ah", 4313, 1, "crafted", { cost = 1736, profit = 639 }),
    rec(2180, "ah", "ah", 4313, 1, "crafted", { cost = 1736, profit = 444, costEst = true }),
    rec(50, "vendor", "vendor", 4313, 1, "crafted"),
  })
  local v = Q.View(db, { range = "all", now = NOW })
  local it = v.earned[1].items[1]
  eq({ it.itemID, it.n, it.copper, it.costed, it.cost, it.costGross, it.costEst },
     { 4313, 3, 1133, 2, 3472, 4555, true })
  eq(it.prices, { [2375] = 1, [2180] = 1 })
end)

test("query: Earned and CashNet agree with the views", function()
  local db = ns.InitDB({})
  local s = S.Begin(db, "Main", NOW, true, false)
  S.Record(db, s, {
    { t = NOW, d = 500, cat = "quest", o = "quest" },
    { t = NOW, d = 100, cat = "mail" },
    { t = NOW, d = 200, cat = "vendor", o = "gear", item = 765, n = 1 },
    { t = NOW, d = -50, cat = "repair" },
    { t = NOW, d = -300, cat = "transfer", ch = "warband" },
  })
  local activity, all = Q.Earned(s)
  eq(activity, 500)
  local card = 0
  for _, row in ipairs(Q.View(db, {}).earned) do card = card + row.copper end
  eq(all, card, "the second figure is the Earned card's")
  eq(all, 800)
  eq(Q.CashNet(s), 750)
  eq(Q.View(db, {}).net, 750)
  eq(Q.Sessions(db)[1].earned, 800)
  eq(Q.Sessions(db)[1].activity, 500)
end)

test("coins: the client's own letters, g s c when absent", function()
  local keys = { "GOLD_AMOUNT_SYMBOL", "SILVER_AMOUNT_SYMBOL", "COPPER_AMOUNT_SYMBOL" }
  local saved = {}
  for _, k in ipairs(keys) do saved[k] = _G[k] end
  local ok, err = pcall(function()
    for _, k in ipairs(keys) do _G[k] = nil end
    eq(F.Money(1234567), "123g 45s 67c")
    eq(F.Money(0), "0c")
    _G.GOLD_AMOUNT_SYMBOL, _G.SILVER_AMOUNT_SYMBOL, _G.COPPER_AMOUNT_SYMBOL = "G", "S", "C"
    eq(F.Money(1234567), "123G 45S 67C")
    eq(F.Money(0), "0C")
    _G.GOLD_AMOUNT_SYMBOL = ""
    eq(F.Money(1234567), "123g 45S 67C")
  end)
  for _, k in ipairs(keys) do _G[k] = saved[k] end
  if not ok then error(err, 0) end
end)

-- Already owned: each item says when it was picked up.
local function pickedDb()
  local db = newdb()
  local old = S.Begin(db, "A-R", NOW - 3 * DAY, true, false)
  local s = S.Begin(db, "A-R", NOW - 3600, true, false)
  return db, s, old
end
local function unknownItem(db, opts, id)
  for _, row in ipairs(Q.View(db, opts).earned) do
    for _, it in ipairs(row.items) do
      if row.origin == "unknown" and it.itemID == id then return it end
    end
  end
end

test("query: an Already owned sale says which session it was picked up in", function()
  local db, s, old = pickedDb()
  S.Record(db, s, { rec(94, "vendor", "vendor", 13057, 1, "unknown", { t = NOW, est = true, s = old.id, h = true, c = "A-R" }) })
  local it = unknownItem(db, { range = "today", now = NOW }, 13057)
  eq(it.picked, { [old.id] = { n = 1, day = old.startDay, start = old.start } })
end)

test("query: an Already owned sale Coffer never saw arrive says so", function()
  local db, s = pickedDb()
  S.Record(db, s, { rec(14, "vendor", "vendor", 13057, 2, "unknown", { t = NOW, est = true }) })
  eq(unknownItem(db, { range = "today", now = NOW }, 13057).picked, { none = { n = 2 } })
end)

test("query: sales outside the range shown don't add their pickups", function()
  local db, s, old = pickedDb()
  S.Record(db, old, { rec(14, "vendor", "vendor", 13057, 1, "unknown", { t = NOW - 3 * DAY, est = true }) })
  S.Record(db, s, { rec(14, "vendor", "vendor", 13057, 1, "unknown", { t = NOW, est = true, s = s.id, h = true }) })
  local it = unknownItem(db, { range = "today", now = NOW }, 13057)
  eq(it.picked, { [s.id] = { n = 1, day = s.startDay, start = s.start } })
end)

test("query: held and listed Already owned items carry their pickup too", function()
  local db, s = pickedDb()
  db.chars["A-R"] = { tally = {
    bags = { [4313] = { { o = "unknown", n = 1, est = true, s = s.id } } },
    listed = { [4313] = { name = "Boots", entries = { { o = "unknown", n = 2, est = true, s = s.id } } } } } }
  local it = unknownItem(db, { range = "today", now = NOW }, 4313)
  eq(it.picked, { [s.id] = { n = 3, day = s.startDay, start = s.start } })
end)

test("query: only Already owned items carry their pickup", function()
  local db, s = pickedDb()
  S.Record(db, s, { rec(14, "vendor", "vendor", 13057, 1, "mob", { t = NOW, s = s.id, h = true }) })
  for _, row in ipairs(Q.View(db, { range = "today", now = NOW }).earned) do
    for _, it in ipairs(row.items) do eq(it.picked, nil) end
  end
end)

test("query: a pickup whose session was compacted keeps its date", function()
  local db, s = pickedDb()
  db.sessionDay = { [77] = "20261117:A-R" }
  S.Record(db, s, { rec(14, "vendor", "vendor", 13057, 1, "unknown", { t = NOW, est = true, s = 77, h = true }) })
  eq(unknownItem(db, { range = "today", now = NOW }, 13057).picked, { [77] = { n = 1, day = "20261117" } })
end)

test("query: guessed and corrected Already owned sales each keep their own pickups", function()
  local db, s, old = pickedDb()
  S.Record(db, s, { rec(500, "vendor", "vendor", 13057, 1, "unknown", { t = NOW, est = true, s = old.id, h = true }),
    rec(14, "vendor", "vendor", 4313, 1, "unknown", { t = NOW, s = s.id, h = true }) })
  local opts = { range = "today", now = NOW }
  eq(unknownItem(db, opts, 13057).picked[old.id].n, 1)
  eq(unknownItem(db, opts, 4313).picked[s.id].n, 1)
end)
