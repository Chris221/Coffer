-- Wealth: each character's gold by date, worked back from its gold now, and the warband bank.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/Wealth.lua")

local function at(day, hour, min)  -- local time on a "YYYYMMDD" date
  return os.time({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                   day = tonumber(day:sub(7, 8)), hour = hour or 12, min = min or 0 })
end
local function newdb() return ns.InitDB({}) end
local function cash(cells)  -- { { dir, cat, ch, copper }, ... }
  local c = {}
  for _, x in ipairs(cells) do
    c[x[1]] = c[x[1]] or {}
    c[x[1]][x[2]] = c[x[1]][x[2]] or {}
    c[x[1]][x[2]][x[3]] = c[x[1]][x[2]][x[3]] or {}
    local e = c[x[1]][x[2]][x[3]][0] or { 0, 0 }
    e[1], e[2] = e[1] + x[4], e[2] + 1
    c[x[1]][x[2]][x[3]][0] = e
  end
  return c
end
local function session(db, id, char, day, cells)
  db.sessions[id] = { id = id, char = char, start = at(day, 12), startDay = day, ["end"] = at(day, 13),
                      cash = cash(cells), activity = {} }
end
local function folded(db, day, char, cells)
  db.days[day .. ":" .. char] = { day = day, chars = { [char] = true }, cash = cash(cells), activity = {} }
end
local function char(db, key, money) db.chars[key] = { lastMoney = money } end

test("wealth: a character's gold at the end of each date, back from its gold now", function()
  local db = newdb()
  char(db, "Ann-Realm", 10000)
  folded(db, "20261216", "Ann-Realm", { { "in", "other", "other", 3000 } })
  session(db, 1, "Ann-Realm", "20261217", { { "in", "ah", "ah", 2000 }, { "out", "repair", "repair", -500 } })
  session(db, 2, "Ann-Realm", "20261218", { { "out", "transfer", "warband", -1000 } })
  local m = ns.Wealth.Model(db, nil)
  eq(m.first, "20261216")
  eq(m.gold("20261218"), 10000)
  eq(m.gold("20261217"), 11000)
  eq(m.gold("20261216"), 9500)
  eq(m.gold("20261215"), nil)
  -- the first fixture with its extra day
  local b = ns.Sessions.Bucket(db.sessions[1], "20261218")
  b.cash = cash({ { "in", "other", "other", 250 } })
  m = ns.Wealth.Model(db, nil)
  eq(m.gold("20261218"), 10000)
  eq(m.gold("20261217"), 10750)
  eq(m.gold("20261216"), 9250)
end)

test("wealth: gold mailed between characters leaves one and reaches the other", function()
  local db = newdb()
  char(db, "Ann-Realm", 4000)
  char(db, "Bob-Realm", 1600)
  session(db, 1, "Ann-Realm", "20261216", {})
  session(db, 2, "Bob-Realm", "20261216", {})
  session(db, 3, "Ann-Realm", "20261217", { { "out", "transfer", "mail", -600 } })
  session(db, 4, "Bob-Realm", "20261218", { { "in", "transfer", "mail", 600 } })
  local m = ns.Wealth.Model(db, nil)
  eq({ m.gold("20261218") }, { 5600, { ["Ann-Realm"] = 4000, ["Bob-Realm"] = 1600 } })
  eq(m.gold("20261217"), 5000)
  eq(m.gold("20261216"), 5600)
end)

test("wealth: All characters adds them up; a pooled day counts only there", function()
  local db = newdb()
  char(db, "Ann-Realm", 10000)
  char(db, "Bob-Realm", 5000)
  session(db, 1, "Ann-Realm", "20261216", { { "in", "other", "other", 3000 } })
  session(db, 2, "Bob-Realm", "20261217", { { "in", "other", "other", 2000 } })
  db.days["20261217"] = { day = "20261217", chars = { ["Ann-Realm"] = true, ["Bob-Realm"] = true },
                          cash = cash({ { "in", "other", "other", 700 } }), activity = {} }
  local m = ns.Wealth.Model(db, nil)
  eq(m.first, "20261216")
  eq(m.gold("20261217"), 15000)
  eq(m.gold("20261216"), 9300)
  eq(ns.Wealth.Model(db, "Ann-Realm").gold("20261216"), 10000)
end)

test("wealth: a character with no gold known is left out with its cash", function()
  local db = newdb()
  char(db, "Ann-Realm", 1000)
  db.chars["Cat-Realm"] = {}
  session(db, 1, "Ann-Realm", "20261217", { { "in", "other", "other", 100 } })
  session(db, 2, "Cat-Realm", "20261217", { { "in", "other", "other", 5000 } })
  eq(ns.Wealth.Model(db, nil).gold("20261217"), 1000)
  eq(ns.Wealth.Model(db, "Cat-Realm").first, nil)
end)

test("wealth: gold never shows below zero", function()
  local db = newdb()
  char(db, "Dee-Realm", 100)
  session(db, 1, "Dee-Realm", "20261217", { { "out", "repair", "repair", -300 } })
  session(db, 2, "Dee-Realm", "20261218", { { "in", "other", "other", 500 } })
  local m = ns.Wealth.Model(db, nil)
  eq(m.gold("20261218"), 100)
  eq(m.gold("20261217"), 0)
end)

test("wealth: the warband bank from its readings and the transfers between", function()
  local db = newdb()
  char(db, "Ann-Realm", 0)
  session(db, 1, "Ann-Realm", "20261216", {})
  session(db, 2, "Ann-Realm", "20261217", { { "out", "transfer", "warband", -1000 } })
  session(db, 3, "Ann-Realm", "20261218", { { "in", "transfer", "warband", 400 } })
  ns.Wealth.Reading(db, 50000, at("20261216", 9))
  local m = ns.Wealth.Model(db, nil)
  eq(m.hasWarband, true)
  eq(m.warband("20261216"), 50000)
  eq(m.warband("20261217"), 51000)
  eq(m.warband("20261218"), 50600)
  ns.Wealth.Reading(db, 60000, at("20261218", 20))
  m = ns.Wealth.Model(db, nil)
  eq(m.warband("20261217"), 60400)
  eq(m.warband("20261215"), 50000)
  char(db, "Bob-Realm", 0)
  session(db, 4, "Bob-Realm", "20261218", { { "out", "transfer", "warband", -2000 } })
  eq(ns.Wealth.Model(db, "Ann-Realm").warband("20261217"), 58400)
end)

test("wealth: no reading, no warband layer", function()
  local db = newdb()
  char(db, "Ann-Realm", 100)
  session(db, 1, "Ann-Realm", "20261218", {})
  local m = ns.Wealth.Model(db, nil)
  eq(m.hasWarband, false)
  eq(m.warband("20261218"), nil)
  eq(db.warbandGold, nil)
end)

test("wealth: a reading must be a number of copper", function()
  local db = newdb()
  local t = at("20261218", 10)
  ns.Wealth.Reading(db, nil, t)
  ns.Wealth.Reading(db, -5, t)
  ns.Wealth.Reading(db, "12", t)
  eq(db.warbandGold, nil)
  ns.Wealth.Reading(db, 1, t)
  ns.Wealth.Reading(db, 2, t + 60)
  eq(db.warbandGold[ns.DayKey(t)], 2)
end)

-- The points for each range. Sessions, cash and the log are built by Coffer's own writers.
local NOW = at("20261218", 15, 30)
local Ann, Bob = "Ann-Realm", "Bob-Realm"

local function begin(db, key, t) return ns.Sessions.Begin(db, key, t, true) end
local function rec(db, s, t, d, cat, ch)
  ns.Sessions.Touch(s, t)
  ns.Sessions.Record(db, s, { { t = t, d = d, cat = cat, ch = ch } })
end
local function close(db, s) s["end"] = s.last; db.open[s.char] = nil end
local function totals(series)
  local out = {}
  for i, p in ipairs(series.points) do out[i] = p.total end
  return out
end
local function labels(series)
  local out = {}
  for i, p in ipairs(series.points) do out[i] = p.label end
  return out
end
local function M(c) return ns.Format.Money(c) end

-- Ann's gold by date: 16th 9250, 17th 10750, 18th 10000. The 17th's session runs past midnight.
local function weekDb(early)
  local db = newdb()
  char(db, Ann, 10000)
  if early then
    local e = begin(db, Ann, at(early, 9))
    rec(db, e, at(early, 9, 30), 100, "other")
  end
  local a = begin(db, Ann, at("20261216", 12))
  rec(db, a, at("20261216", 12, 30), 3000, "other")
  local b = begin(db, Ann, at("20261217", 12))
  rec(db, b, at("20261217", 12, 30), 2000, "ah")
  rec(db, b, at("20261217", 13), -500, "repair")
  rec(db, b, at("20261218", 0, 30), 250, "other")
  local c = begin(db, Ann, at("20261218", 12))
  rec(db, c, at("20261218", 12, 30), -1000, "transfer", "warband")
  close(db, c)
  return db
end

test("wealth: Week has one point per date from the first date", function()
  local db = weekDb()
  local series = ns.Wealth.Series(db, { range = "week", char = Ann, now = NOW })
  eq(labels(series), { "Dec 16", "Dec 17", "Dec 18" })
  eq(totals(series), { 9250, 10750, 10000 })
  eq(series.total, 10000)
  eq(series.change, 3750)  -- from 6250 at the start of the 16th
  series = ns.Wealth.Series(weekDb("20261201"), { range = "week", char = Ann, now = NOW })
  eq(#series.points, 7)
  eq(series.points[1].label, "Dec 12")
end)

test("wealth: a day with no login keeps the day before", function()
  local db = newdb()
  char(db, Ann, 1000)
  local a = begin(db, Ann, at("20261216", 12))
  rec(db, a, at("20261216", 12, 30), 300, "other")
  local b = begin(db, Ann, at("20261218", 12))
  rec(db, b, at("20261218", 12, 30), 200, "other")
  eq(totals(ns.Wealth.Series(db, { range = "week", now = NOW })), { 800, 800, 1000 })
end)

local function longDb(daysBack)
  local db = newdb()
  char(db, Ann, 5000)
  local old = os.date("%Y%m%d", NOW - daysBack * 86400)
  local a = begin(db, Ann, at(old, 12))
  rec(db, a, at(old, 12, 30), 100, "other")
  local b = begin(db, Ann, at("20261218", 12))
  rec(db, b, at("20261218", 12, 30), 100, "other")
  return db
end

test("wealth: All time turns weekly past 60 dates", function()
  local series = ns.Wealth.Series(longDb(70), { range = "all", now = NOW })
  eq(#series.points, 11)
  eq(series.points[11].label, "Dec 18")
  eq(series.points[11].title, "Week to Dec 18")
  eq(series.points[1].title, "Week to " .. series.points[1].label)
  series = ns.Wealth.Series(longDb(59), { range = "all", now = NOW })
  eq(#series.points, 60)
  eq(series.points[60].title, series.points[60].label)
  eq(series.points[1].title, series.points[1].label)
end)

-- Ann with 10000 now. Session 1 ran 09:00 to 11:00 (+200 at 10:30); session 2 opened at 13:20 (-50 at 14:10).
local function todayDb()
  local db = newdb()
  char(db, Ann, 10000)
  local s1 = begin(db, Ann, at("20261218", 9))
  rec(db, s1, at("20261218", 10, 30), 200, "other")
  ns.Sessions.Touch(s1, at("20261218", 11))
  local s2 = begin(db, Ann, at("20261218", 13, 20))
  rec(db, s2, at("20261218", 14, 10), -50, "repair")
  return db, s2
end

test("wealth: Today has one point per hour, from the log", function()
  local db = todayDb()
  eq(db.sessions[1]["end"], at("20261218", 11))
  local series = ns.Wealth.Series(db, { range = "today", now = NOW })
  eq(#series.points, 16)
  eq(series.points[1].label, "00:00")
  eq(series.points[16].label, "15:00")
  eq(series.points[1].total, 9850)
  eq(series.points[11].total, 10050)
  eq(series.points[14].total, 10050)
  eq(series.points[15].total, 10000)
  eq(series.points[16].total, 10000)
  eq(series.points[11].title, "Dec 18 10:00")
end)

test("wealth: Today's hours follow the clock; a realm a half hour off shows the minutes", function()
  local db = todayDb()
  ns.clock.twelve = true
  local series = ns.Wealth.Series(db, { range = "today", now = NOW })
  eq({ series.points[1].label, series.points[13].label, series.points[16].label }, { "12 AM", "12 PM", "3 PM" })
  eq(series.points[11].title, "Dec 18 10 AM")
  local had = _G.GetGameTime
  _G.GetGameTime = function()  -- the realm's clock 30 minutes ahead of this computer's
    local x = os.date("*t", os.time() + 1800)
    return x.hour, x.min
  end
  ns.RealmOffset(0)  -- forget the last lookup
  ns.clock.twelve, ns.clock.realm = false, true
  series = ns.Wealth.Series(db, { range = "today", now = NOW })
  eq({ series.points[1].label, series.points[16].label }, { "00:30", "15:30" })
  _G.GetGameTime = had
  ns.RealmOffset(0)
  ns.clock.realm = false
end)

test("wealth: Session has the session's hours", function()
  local db, s2 = todayDb()
  eq(totals(ns.Wealth.Series(db, { range = "session", live = s2.id, now = NOW })), { 10050, 10000, 10000 })
  ns.Sessions.Touch(s2, at("20261218", 14, 50))
  close(db, s2)
  eq(totals(ns.Wealth.Series(db, { sessionID = 2, now = NOW })), { 10050, 10000 })
  -- an earlier session of the date: the date's later entries (-50 at 14:10) still count
  eq(totals(ns.Wealth.Series(db, { sessionID = 1, now = NOW })), { 9850, 10050, 10050 })
end)

-- Dates opened from Records end at their last second and pass the clock: in the past, or running on
-- past it (today, this week).
local function endOf(day) return at(day, 23, 59) + 59 end

test("wealth: an opened date the log no longer holds is one bar, its change from the date's start", function()
  for _, back in ipairs({ 40, 30 }) do  -- 30: the oldest date, its log cut part-way
    local db = longDb(back)
    local old = os.date("%Y%m%d", NOW - back * 86400)
    local series = ns.Wealth.Series(db, { range = "today", char = Ann, now = endOf(old), clock = NOW })
    eq(#series.points, 1, back)
    eq(series.points[1].label, os.date("%b %d", endOf(old)))
    eq(series.total, 4900)  -- 5000 now, less the 100 of Dec 18
    eq(series.change, 100)
    truthy(series.ended)
    truthy(ns.Wealth.SubText(series):find("^End "), ns.Wealth.SubText(series))
  end
end)

test("wealth: opened dates that run past the clock stop at it", function()
  local db = todayDb()
  local series = ns.Wealth.Series(db, { range = "today", now = endOf("20261218"), clock = NOW })
  eq(#series.points, 16)
  eq(series.points[16].label, "15:00")
  eq(series.ended, false)
  truthy(ns.Wealth.SubText(series):find("^Now "))
  series = ns.Wealth.Series(weekDb(), { range = "week", char = Ann, now = endOf("20261221"), clock = NOW })
  eq(labels(series), { "Dec 16", "Dec 17", "Dec 18" })
  eq(series.total, 10000)
  -- An opened week in the past: all seven dates, ending at its last.
  series = ns.Wealth.Series(weekDb("20261201"), { range = "week", char = Ann, now = endOf("20261214"), clock = NOW })
  eq(#series.points, 7)
  eq(series.points[7].label, "Dec 14")
  truthy(series.ended)
end)

test("wealth: Today reads today's entries only, from a long log", function()
  local db = newdb()
  local MONEY = 10000000
  char(db, Ann, MONEY)
  local written = {}
  local function play(start, n)
    local s = begin(db, Ann, start)
    for k = 1, n do
      local t, d = start + k * 120 + 30, (k % 2 == 0) and 37 or -11
      rec(db, s, t, d, d > 0 and "other" or "repair")
      written[#written + 1] = { t = t, d = d }
    end
  end
  for n = 30, 1, -1 do play(at("20261218", 21) - n * 86400, 150) end  -- 21:00 to 02:00, every date
  play(at("20261218", 9), 150)
  truthy(#db.events > 4000, "a long log: " .. #db.events)
  local series = ns.Wealth.Series(db, { range = "today", now = NOW })
  local want, today = {}, 0
  for h = 0, 15 do
    local stop = math.min(at("20261218", h + 1, 0), NOW)
    local g = MONEY
    for _, e in ipairs(written) do
      if os.date("%Y%m%d", e.t) == "20261218" and e.t > stop then g = g - e.d end
    end
    want[#want + 1] = g
  end
  for _, e in ipairs(written) do
    if os.date("%Y%m%d", e.t) == "20261218" then today = today + e.d end
  end
  eq(totals(series), want)
  eq(series.change, today)
end)

-- Coffer closes a session only when its character logs in again, so an alt's last one stays open.
test("wealth: an alt's last session, left open, shows its own hours only", function()
  local db = newdb()
  char(db, Ann, 10000)
  char(db, Bob, 5000)
  local a = begin(db, Ann, at("20261201", 12, 10))
  rec(db, a, at("20261201", 13, 10), 100, "other")
  ns.Sessions.Touch(a, at("20261201", 13, 20))
  local b = begin(db, Bob, at("20261218", 12))
  eq(db.open[Ann], a.id)
  eq(a["end"], nil)
  local series = ns.Wealth.Series(db, { char = Ann, range = "session", live = b.id, now = NOW })
  eq(labels(series), { "12:00", "13:00" })
  eq(totals(series), { 9900, 10000 })
  series = ns.Wealth.Series(db, { sessionID = a.id, live = b.id, now = NOW })
  eq(labels(series), { "12:00", "13:00" })
  eq(totals(series), { 9900, 10000 })
  eq(labels(ns.Wealth.Series(db, { sessionID = a.id, now = NOW })), { "12:00", "13:00" })
  -- the stop is never after now
  eq(labels(ns.Wealth.Series(db, { sessionID = a.id, now = at("20261201", 12, 40) })), { "12:00" })
end)

test("wealth: a session older than the log shows its date's end-of-day gold", function()
  local db = newdb()
  char(db, Ann, 1000)
  local a = begin(db, Ann, at("20261101", 12))
  rec(db, a, at("20261101", 12, 30), 400, "other")
  ns.Sessions.Touch(a, at("20261101", 14, 30))
  begin(db, Ann, at("20261218", 12))
  ns.Sessions.PruneLog(db, NOW)
  eq(#db.events, 0)
  local series = ns.Wealth.Series(db, { sessionID = 1, now = NOW })
  eq(totals(series), { 1000, 1000, 1000 })
end)

test("wealth: the warband layer in the points", function()
  local db = newdb()
  char(db, Ann, 1000)
  local a = begin(db, Ann, at("20261216", 12))
  rec(db, a, at("20261216", 12, 30), 300, "other")
  local b = begin(db, Ann, at("20261218", 12))
  rec(db, b, at("20261218", 12, 30), 200, "other")
  local series = ns.Wealth.Series(db, { range = "week", now = NOW })
  eq(series.hasWarband, false)
  eq(series.points[1].warband, nil)
  eq(totals(series), { 800, 800, 1000 })
  ns.Wealth.Reading(db, 50000, NOW)
  series = ns.Wealth.Series(db, { range = "week", now = NOW })
  eq(series.hasWarband, true)
  for _, p in ipairs(series.points) do
    eq(p.warband, 50000)
    eq(p.total, p.chars + 50000)
  end
  eq(series.warband, 50000)
  eq(series.total, 51000)
end)

test("wealth: the warband by the hour follows the transfers after it", function()
  local db = newdb()
  char(db, Ann, 1000)
  local a = begin(db, Ann, at("20261218", 9))
  rec(db, a, at("20261218", 10, 30), -400, "transfer", "warband")
  ns.Wealth.Reading(db, 50000, NOW)
  local series = ns.Wealth.Series(db, { range = "today", now = NOW })
  eq(series.points[10].warband, 49600)  -- 09:00 ends before the deposit
  eq(series.points[11].warband, 50000)
  eq(series.points[10].chars, 1400)
end)

test("wealth: the warband bank never shows below zero", function()
  local db = newdb()
  char(db, Ann, 1000)
  local a = begin(db, Ann, at("20261217", 12))
  rec(db, a, at("20261217", 12, 30), 200, "other")
  local b = begin(db, Ann, at("20261218", 9))
  rec(db, b, at("20261218", 10, 30), -500, "transfer", "warband")
  ns.Wealth.Reading(db, 100, NOW)
  local m = ns.Wealth.Model(db, nil)
  eq(m.warband("20261218"), 100)
  eq(m.warband("20261217"), 0)  -- worked back: 100 - 500
  local week = ns.Wealth.Series(db, { range = "week", now = NOW })
  eq(week.points[1].warband, 0)
  eq(week.points[1].total, week.points[1].chars)
  local today = ns.Wealth.Series(db, { range = "today", live = b.id, now = NOW })
  eq(today.points[10].warband, 0)  -- 09:00 ends before the deposit
  eq(today.points[10].total, today.points[10].chars)
  eq(today.points[11].warband, 100)
end)

test("wealth: All characters points carry each character's gold", function()
  local db = newdb()
  char(db, Ann, 4000)
  char(db, Bob, 1600)
  begin(db, Ann, at("20261216", 12))
  begin(db, Bob, at("20261216", 13))
  local a = begin(db, Ann, at("20261217", 12))
  rec(db, a, at("20261217", 12, 30), -600, "transfer", "mail")
  local b = begin(db, Bob, at("20261218", 12))
  rec(db, b, at("20261218", 12, 30), 600, "transfer", "mail")
  local series = ns.Wealth.Series(db, { range = "week", now = NOW })
  eq(series.points[3].byChar, { [Ann] = 4000, [Bob] = 1600 })
  eq(series.points[1].total, 5600)
end)

-- The change under the cards: the last bar's total less the gold at the start of the range.
test("wealth: the change on Session counts the first hour's own change", function()
  -- a 30-minute session inside one clock hour: +500
  local db = newdb()
  char(db, Ann, 10500)
  local s = begin(db, Ann, at("20261218", 13, 20))
  rec(db, s, at("20261218", 13, 30), 500, "other")
  local series = ns.Wealth.Series(db, { range = "session", char = Ann, live = s.id, now = at("20261218", 13, 50) })
  eq(totals(series), { 10500 })
  eq(series.change, 500)
  -- 18:10 to 20:05: +300 at 18:30, +200 at 19:30, +100 at 20:02
  db = newdb()
  char(db, Ann, 10600)
  s = begin(db, Ann, at("20261218", 18, 10))
  rec(db, s, at("20261218", 18, 30), 300, "other")
  rec(db, s, at("20261218", 19, 30), 200, "other")
  rec(db, s, at("20261218", 20, 2), 100, "other")
  series = ns.Wealth.Series(db, { range = "session", char = Ann, live = s.id, now = at("20261218", 20, 5) })
  eq(totals(series), { 10300, 10500, 10600 })
  eq(series.change, 600)
end)

test("wealth: the change on Week and All time counts the first date's own change", function()
  local db = newdb()
  char(db, Ann, 10700)
  for n = 6, 0, -1 do
    local s = begin(db, Ann, at("20261218", 12) - n * 86400)
    rec(db, s, s.start + 60, 100, "other")
  end
  local series = ns.Wealth.Series(db, { range = "week", char = Ann, now = NOW })
  eq(totals(series), { 10100, 10200, 10300, 10400, 10500, 10600, 10700 })
  eq(series.change, 700)
  series = ns.Wealth.Series(db, { range = "all", char = Ann, now = NOW })
  eq(#series.points, 7)
  eq(series.change, 700)
  -- weekly bars: from the gold before the first date
  eq(ns.Wealth.Series(longDb(70), { range = "all", now = NOW }).change, 200)
  eq(ns.Wealth.Series(longDb(59), { range = "all", now = NOW }).change, 200)
end)

test("wealth: a deposit to the warband bank inside the range is no change", function()
  local db = newdb()
  char(db, Ann, 1000)
  local a = begin(db, Ann, at("20261216", 12))
  rec(db, a, at("20261216", 12, 30), -400, "transfer", "warband")
  local b = begin(db, Ann, at("20261218", 9))
  rec(db, b, at("20261218", 10, 30), -300, "transfer", "warband")
  ns.Wealth.Reading(db, 50000, NOW)
  local week = ns.Wealth.Series(db, { range = "week", now = NOW })
  eq(totals(week), { 51000, 51000, 51000 })
  eq(week.change, 0)
  local today = ns.Wealth.Series(db, { range = "today", live = b.id, now = NOW })
  eq(today.points[1].chars, 1300)
  eq(today.change, 0)
  local session = ns.Wealth.Series(db, { range = "session", live = b.id, now = NOW })
  eq(session.change, 0)
end)

test("wealth: the scale sits a little below the lowest total", function()
  eq({ ns.Wealth.Scale({ { total = 950000 }, { total = 982000 } }) }, { 943600, 982000, 950000, 982000 })
  eq({ ns.Wealth.Scale({ { total = 5000 }, { total = 5000 } }) }, { 4750, 5000, 5000, 5000 })
  eq({ ns.Wealth.Scale({ { total = 0 } }) }, { 0, 1, 0, 0 })
end)

test("wealth: the sub line", function()
  eq(ns.Wealth.SubText({ total = 982000, warband = 200000, change = 32000, hasWarband = true }),
     "Now " .. M(982000) .. " · warband " .. M(200000) .. " · +" .. M(32000) .. " this period")
  eq(ns.Wealth.SubText({ total = 982000, change = -5000, hasWarband = false }),
     "Now " .. M(982000) .. " · -" .. M(5000) .. " this period")
end)

test("wealth: nothing in scope gives no points", function()
  eq(#ns.Wealth.Series(newdb(), { range = "all", now = NOW }).points, 0)
  eq(#ns.Wealth.Series(newdb(), { range = "today", now = NOW }).points, 0)
end)
