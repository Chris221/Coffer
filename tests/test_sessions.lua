local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Sessions.lua")
local S = ns.Sessions

local DAY = 86400
local function newdb()
  return { v = 1, chars = {}, alts = {}, sessions = {}, days = {}, events = {}, nextSession = 1 }
end

test("sessions: reload continues", function()
  local db = newdb()
  local a = S.Begin(db, "Me-R", 1000, true, false)
  local b = S.Begin(db, "Me-R", 1100, false, true)
  eq(a.id, b.id)
  eq(b.active, 100)
  eq(b.last, 1100)
end)

test("sessions: zone change continues, or starts if none open", function()
  local db = newdb()
  local a = S.Begin(db, "Me-R", 1000, false, false)
  eq(a.id, 1)
  local b = S.Begin(db, "Me-R", 1050, false, false)
  eq(b.id, 1)
end)

test("sessions: new login starts new", function()
  local db = newdb()
  local a = S.Begin(db, "Me-R", 1000, true, false)
  S.Tick(a, 1060, false)
  local b = S.Begin(db, "Me-R", 5000, true, false)
  truthy(b.id ~= a.id)
  eq(a["end"], 1060)
  eq(db.open["Me-R"], b.id)
  eq(b.char, "Me-R")
  eq(b.start, 5000)
  eq(db.nextSession, 3)
  -- other character's session is untouched
  local c = S.Begin(db, "Alt-R", 5001, true, false)
  eq(db.sessions[b.id]["end"], nil)
  truthy(c.id ~= b.id)
end)

test("sessions: time counts only up to 5 minutes after the last activity", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  -- Ticks alone are not activity: 10 minutes of 30s ticks count the first 5.
  for t = 1030, 1600, 30 do S.Tick(s, t, false) end
  eq(s.active, 300)
  eq(s.last, 1600)
  -- Activity starts the clock again; the idle stretch before it stays uncounted.
  S.Touch(s, 1630, false)
  eq(s.active, 300)
  for t = 1660, 1720, 30 do S.Tick(s, t, false) end
  eq(s.active, 300 + 90)
  -- A long gap with nothing in it (no ticks, e.g. a reload much later) is capped the same way.
  S.Tick(s, 5000, false)
  eq(s.active, 300 + 300)
end)

test("sessions: activity every minute counts every tick", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  for t = 1030, 1600, 30 do
    if t % 60 == 40 then S.Touch(s, t, false) else S.Tick(s, t, false) end
  end
  eq(s.active, 600)
end)

test("sessions: afk not counted", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  S.Tick(s, 1100, true)
  eq(s.active, 0)
  eq(s.last, 1100)
end)

test("sessions: cash roll-up and events", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, s, {
    { t = 1, d = 100, cat = "in", ch = "ah", item = 5, n = 2 },
    { t = 2, d = 50, cat = "in", ch = "ah", item = 5, n = 1 },
    { t = 3, d = -30, cat = "repair" },
  })
  eq(s.cash["in"]["in"].ah[5], { 150, 3 })
  eq(s.cash.out.repair["-"][0], { -30, 0 })
  eq(#db.events, 3)
  eq(db.events[1].sid, s.id)
  eq(db.events[1].d, 100)
end)

test("sessions: a sale marked h counts in the session it is sold in, with its cost", function()
  local db = newdb()
  local old = S.Begin(db, "Me-R", 1000, true, false)
  local cur = S.Begin(db, "Me-R", 9000, true, false)
  S.Record(db, cur, { { t = 9001, d = 5, cat = "vendor", ch = "vendor", item = 159, n = 5, o = "bought", s = old.id,
                        h = true, cost = 23, profit = -18 } })
  eq(cur.activity.bought.vendor[159][1], -18)
  eq(cur.activity.bought.vendor[159][2], 5)
  eq(old.activity.bought, nil)
end)

-- Sales logged before 2026-12-19 have no h: they still count where the items were picked up.
test("sessions: late sale credits old session activity", function()
  local db = newdb()
  local old = S.Begin(db, "Me-R", 1000, true, false)
  local cur = S.Begin(db, "Me-R", 9000, true, false)
  S.Record(db, cur, { { t = 9001, d = 500, cat = "in", ch = "ah", item = 7, n = 1, o = "herbing", s = old.id } })
  eq(old.activity.herbing.ah[7], { 500, 1 })
  eq(cur.activity.herbing, nil)
  eq(cur.cash["in"]["in"].ah[7], { 500, 1 })
  -- profit overrides d
  S.Record(db, cur, { { t = 9002, d = 500, cat = "in", ch = "ah", item = 7, n = 1, o = "herbing", s = old.id, profit = 120 } })
  eq(old.activity.herbing.ah[7], { 620, 2 })
end)

test("sessions: sale with no s credits current session", function()
  local db = newdb()
  local cur = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, cur, { { t = 1, d = 40, cat = "in", ch = "vendor", item = 9, n = 1, o = "unknown" } })
  eq(cur.activity.unknown.vendor[9], { 40, 1 })
  -- records without o have no activity
  S.Record(db, cur, { { t = 2, d = 40, cat = "in", ch = "vendor", item = 9, n = 1 } })
  eq(cur.activity.unknown.vendor[9], { 40, 1 })
  -- unknown s falls back to current
  S.Record(db, cur, { { t = 3, d = 10, cat = "in", ch = "vendor", item = 9, n = 1, o = "unknown", s = 99 } })
  eq(cur.activity.unknown.vendor[9], { 50, 2 })
end)

test("sessions: late sale after compaction lands in day bucket", function()
  local db = newdb()
  local old = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, old, { { t = 1, d = 70, cat = "in", ch = "ah", item = 7, n = 1, o = "herbing" } })
  S.Tick(old, 1300, false)
  local cur = S.Begin(db, "Me-R", 1000 + 100 * DAY, true, false)
  S.Compact(db, 1000 + 100 * DAY)
  eq(db.sessions[old.id], nil)
  local day = db.sessionDay[old.id]
  truthy(day and db.days[day])
  eq(db.days[day].day, os.date("%Y%m%d", 1000))
  eq(db.days[day].activity.herbing.ah[7], { 70, 1 })
  eq(db.days[day].cash["in"]["in"].ah[7], { 70, 1 })
  eq(db.days[day].active, 300)
  eq(db.days[day].chars["Me-R"], true)
  S.Record(db, cur, { { t = 5, d = 30, cat = "in", ch = "ah", item = 7, n = 1, o = "herbing", s = old.id } })
  eq(db.days[day].activity.herbing.ah[7], { 100, 2 })
  eq(cur.activity.herbing, nil)
  -- open session is never compacted
  eq(db.sessions[cur.id], cur)
  S.Compact(db, 1000 + 1000 * DAY)
  eq(db.sessions[cur.id], cur)
end)

test("sessions: event log capped at 20000", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  local recs = {}
  for i = 1, 20005 do recs[i] = { t = i, d = 1, cat = "other" } end
  S.Record(db, s, recs)
  eq(#db.events, 20000)
  eq(db.events[1].t, 6)
  eq(db.events[20000].t, 20005)
end)

local function coin(t, d, o, extra)
  local r = { t = t, d = d, cat = "loot", ch = "coin", o = o or "mob" }
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end
local T0 = os.time({ year = 2026, month = 12, day = 18, hour = 19, min = 0 })

test("sessions: coins within 5 minutes in one session fold into one log entry", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0, true, false)
  S.Record(db, s, { coin(T0 + 10, 30) })
  S.Record(db, s, { { t = T0 + 20, d = -5, cat = "repair" } })   -- an entry in between
  S.Record(db, s, { coin(T0 + 200, 40) })
  S.Record(db, s, { coin(T0 + 450, 50) })                         -- 250s after the last coin
  eq(#db.events, 2)
  local e = db.events[1]
  eq(e.d, 120); eq(e.coins, 3); eq(e.t, T0 + 10); eq(e.tLast, T0 + 450)
  eq(s.activity.mob.coin[0], { 120, 0 })                          -- totals as before
end)

test("sessions: a coin starts a new entry after 5 minutes, another activity, guess or session", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0, true, false)
  S.Record(db, s, { coin(T0 + 10, 1) })
  S.Record(db, s, { coin(T0 + 311, 1) })                          -- 301s later
  S.Record(db, s, { coin(T0 + 320, 1, "container") })
  S.Record(db, s, { coin(T0 + 330, 1, "container", { est = true }) })
  local s2 = S.Begin(db, "Alt-R", T0 + 340, true, false)
  S.Record(db, s2, { coin(T0 + 341, 1, "container", { est = true }) })
  eq(#db.events, 5)
end)

test("sessions: a coin run ends at the top of the hour", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0 - 600, true, false)
  S.Record(db, s, { coin(T0 - 100, 1) })
  S.Record(db, s, { coin(T0 + 100, 1) })                          -- 200s later, next hour
  eq(#db.events, 2)
end)

test("sessions: a coin never folds into a fixed entry", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", T0, true, false)
  S.Record(db, s, { coin(T0 + 10, 30) })
  db.events[1].fx = { o = "container", cat = "loot", ch = "coin" } -- as Log.Fix leaves it
  S.Record(db, s, { coin(T0 + 20, 30) })
  eq(#db.events, 2)
end)

test("sessions: the log keeps 30 days", function()
  local db = newdb()
  db.events = { { t = 100, d = 1, cat = "other" }, { t = 100 + 30 * 86400, d = 2, cat = "other" } }
  S.PruneLog(db, 101 + 30 * 86400)
  eq(#db.events, 1); eq(db.events[1].d, 2)
end)

test("sessions: estimated records roll up under a starred origin key", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, s, {
    { d = 40, cat = "vendor", ch = "vendor", item = 5, n = 1, o = "herbing", est = true },
    { d = 60, cat = "vendor", ch = "vendor", item = 5, n = 2, o = "herbing" },
  })
  eq(s.activity["herbing*"].vendor[5], { 40, 1 })
  eq(s.activity.herbing.vendor[5], { 60, 2 })
end)

test("sessions: opposite flows in one session keep both directions", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, s, {
    { d = 500, cat = "transfer", ch = "mail" }, { d = -300, cat = "transfer", ch = "mail" },
    { d = 120, cat = "trade" }, { d = -40, cat = "trade" },
    { d = 30, cat = "ahdeposit", ch = "ah" }, { d = -30, cat = "ahdeposit", ch = "ah" },
  })
  eq(s.cash["in"].transfer.mail[0], { 500, 0 })
  eq(s.cash.out.transfer.mail[0], { -300, 0 })
  eq(s.cash["in"].trade["-"][0], { 120, 0 })
  eq(s.cash.out.trade["-"][0], { -40, 0 })
  eq(s.cash["in"].ahdeposit.ah[0], { 30, 0 })
  eq(s.cash.out.ahdeposit.ah[0], { -30, 0 })
  -- Compaction keeps both directions.
  S.Tick(s, 1100, false)
  S.Begin(db, "Me-R", 1000 + 100 * DAY, true, false)
  S.Compact(db, 1000 + 100 * DAY)
  local day = db.days[db.sessionDay[s.id]]
  eq(day.cash["in"].transfer.mail[0], { 500, 0 })
  eq(day.cash.out.transfer.mail[0], { -300, 0 })
  eq(day.cash["in"].trade["-"][0], { 120, 0 })
  eq(day.cash.out.trade["-"][0], { -40, 0 })
end)

test("sessions: positive cash with no origin is other income activity", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, s, {
    { d = 77, cat = "mail" }, { d = 30, cat = "ahdeposit", ch = "ah" }, { d = 5, cat = "other" },
    { d = 500, cat = "transfer", ch = "mail" }, { d = -20, cat = "other" },
    { d = 40, cat = "loot", ch = "coin", o = "mob" },
  })
  eq(s.activity.income.mail[0], { 77, 0 })
  eq(s.activity.income.ahdeposit[0], { 30, 0 })
  eq(s.activity.income.other[0], { 5, 0 })
  eq(s.activity.income.transfer, nil, "transfers are never income")
  eq(s.activity.income.loot, nil, "records with an origin credit that origin")
  eq(s.activity.mob.coin[0], { 40, 0 })
end)

test("sessions: costed AH sales keep cost, gross and each price; compaction keeps them", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  S.Record(db, s, {
    { t = 1, d = 2375, cat = "ah", ch = "ah", item = 4313, n = 1, o = "crafted", cost = 1736, profit = 639 },
    { t = 2, d = 2180, cat = "ah", ch = "ah", item = 4313, n = 1, o = "crafted", cost = 1736, profit = 444,
      costEst = true },
    { t = 3, d = 70, cat = "ah", ch = "ah", item = 765, n = 1, o = "herbing" },
  })
  local want = { 1083, 2, k = { n = 2, c = 3472, g = 4555, e = true }, p = { [2375] = 1, [2180] = 1 } }
  eq(s.activity.crafted.ah[4313], want)
  eq(s.activity.herbing.ah[765], { 70, 1 }, "a sale with no cost keeps no prices")
  S.Tick(s, 1300, false)
  S.Begin(db, "Me-R", 1000 + 100 * DAY, true, false)
  S.Compact(db, 1000 + 100 * DAY)
  eq(db.days[db.sessionDay[s.id]].activity.crafted.ah[4313], want)
end)

test("sessions: a cell keeps at most 12 sale prices; more still count in the totals", function()
  local db = newdb()
  local s = S.Begin(db, "Me-R", 1000, true, false)
  for i = 1, 13 do
    S.Record(db, s, { { t = i, d = 100 + i, cat = "ah", ch = "ah", item = 1, n = 1, o = "bought", cost = 50,
      profit = 50 + i } })
  end
  local cell = s.activity.bought.ah[1]
  local prices = 0
  for _ in pairs(cell.p) do prices = prices + 1 end
  eq({ prices, cell[2], cell.k.n, cell.p[113] }, { 12, 13, 13, nil })
end)
