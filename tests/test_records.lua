-- Records: reset weeks, calendar dates by arithmetic and the bests kept when a session folds.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/Sales.lua")
load_addon(ns, "Coffer/Wealth.lua")
load_addon(ns, "Coffer/Chars.lua")
load_addon(ns, "Coffer/Records.lua")
local S, R = ns.Sessions, ns.Records

local function at(day, hour, min)  -- local time on a "YYYYMMDD" date
  return os.time({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                   day = tonumber(day:sub(7, 8)), hour = hour or 12, min = min or 0 })
end
local function newdb() return ns.InitDB({}) end

-- A login of `char` at `hour` on `day`, active `mins` minutes, earning `earned` (a quest: an activity)
-- and spending `spent` (a repair). Built only through Coffer's writers.
local function play(db, char, day, hour, mins, earned, spent)
  local t = at(day, hour)
  local s = S.Begin(db, char, t, true, false)
  if earned then S.Record(db, s, { { t = t + 60, d = earned, cat = "quest", o = "quest" } }) end
  if spent then S.Record(db, s, { { t = t + 120, d = -spent, cat = "repair" } }) end
  for m = 5, mins or 0, 5 do S.Touch(s, t + m * 60, false) end
  return s
end

-- Runs fn with the game's date() set to a zone `offsetHours` from UTC, restoring it even on error.
local function zone(offsetHours, fn)
  local original = _G.date
  _G.date = function(fmt, t) return os.date("!" .. fmt, (t or os.time()) + offsetHours * 3600) end
  local ok, err = pcall(fn)
  _G.date = original
  if not ok then error(err, 0) end
end

test("records: calendar dates count across months and years", function()
  eq(R.DayOf(R.Serial("20261231") + 1), "20270101")
  eq(R.DayOf(R.Serial("20240228") + 1), "20240229")
  eq(R.Weekday("20261215"), 3)
  eq(R.Weekday("19700101"), 5)
end)

test("records: the reset weekday comes from the game's countdown", function()
  zone(0, function()
    local now = 1797336000 -- Tue 12:00 UTC
    eq(R.ResetWday(3 * 3600, nil, now), 3)
    eq(R.ResetWday(2 * 86400, 3, now), 5)
  end)
end)

test("records: without a countdown, the region gives the weekday in local time", function()
  local now = 1797336000
  zone(-5, function() eq({ R.ResetWday(nil, 1, now), R.ResetWday(nil, nil, now) }, { 3, 3 }) end)
  zone(1, function() eq(R.ResetWday(nil, 3, now), 4) end)
  zone(9, function() eq(R.ResetWday(nil, 2, now), 5) end)
  zone(8, function() eq({ R.ResetWday(nil, 4, now), R.ResetWday(nil, 5, now) }, { 5, 5 }) end)
  zone(10, function() eq(R.ResetWday(nil, 1, now), 4) end)
  zone(-5, function()
    for _, bad in ipairs({ 0, -5, 8 * 86400, "x" }) do eq(R.ResetWday(bad, 1, now), 3) end
  end)
end)

test("records: reset weeks run from reset day to the day before the next", function()
  eq(R.WeekStart("20261215", 3), "20261215")
  eq(R.WeekStart("20261221", 3), "20261215")
  eq(R.WeekStart("20261222", 3), "20261222")
  eq(R.WeekStart("20261215", 4), "20261209")
end)

test("records: a folding session keeps its character's best session and gold per hour", function()
  local db = newdb()
  local A = play(db, "Ann-R", "20260101", 12, 30, 1000)
  local B = play(db, "Ann-R", "20260102", 12, 60, 500)
  local C = play(db, "Ann-R", "20260103", 12, 10, 2000)
  local D = play(db, "Bob-R", "20260104", 12, 10, nil, 50)
  C.name = "Silk run"
  local later = at("20260601", 12)
  S.Begin(db, "Ann-R", later, true, false)
  S.Begin(db, "Bob-R", later, true, false)
  S.Compact(db, later)
  eq(db.records["Ann-R"].best, { earned = 2000, activity = 2000, active = 600, id = C.id, start = C.start,
                                 day = C.startDay, name = "Silk run" })
  eq(db.records["Ann-R"].rate.id, A.id)
  eq(db.records["Bob-R"], nil)
  local nameless = newdb()
  local E = play(nameless, "Ann-R", "20260101", 12, 30, 1000)
  S.Begin(nameless, "Ann-R", later, true, false)
  S.Compact(nameless, later)
  eq(nameless.records["Ann-R"].best, { earned = 1000, activity = 1000, active = 1800, id = E.id, start = E.start,
                                       day = E.startDay })
end)

test("records: a session that crossed midnight keeps both dates' earned and active time", function()
  local db = newdb()
  local t = at("20260101", 22)
  local night = S.Begin(db, "Ann-R", t, true, false)
  S.Record(db, night, { { t = t + 60, d = 100, cat = "quest", o = "quest" },
                        { t = t + 3 * 3600, d = 250, cat = "quest", o = "quest" } })
  for m = 5, 130, 5 do S.Touch(night, t + m * 60, false) end
  truthy(night.extraDays and night.extraDays["20260102"], "the run reached the next date")
  local later = at("20260601", 12)
  S.Begin(db, "Ann-R", later, true, false)
  S.Compact(db, later)
  eq(db.records["Ann-R"].best, { earned = 350, activity = 350, active = 7800, id = night.id, start = night.start,
                                 day = "20260101" })
  eq(db.records["Ann-R"].rate.earned, 350)
  eq(db.records["Ann-R"].rate.active, 7800)
end)

test("records: a tie keeps the earlier session", function()
  local db = newdb()
  local first = play(db, "Ann-R", "20260101", 12, 30, 1000)
  play(db, "Ann-R", "20260102", 12, 30, 1000)
  local later = at("20260601", 12)
  S.Begin(db, "Ann-R", later, true, false)
  S.Compact(db, later)
  eq(db.records["Ann-R"].best.id, first.id)
  eq(db.records["Ann-R"].rate.id, first.id)
end)

-- A session of `char` starting `hour`:`min` on `day` and running `mins` minutes. Returns it.
local function span(db, char, day, hour, min, mins)
  local s = S.Begin(db, char, at(day, hour, min), true, false)
  for m = 5, mins, 5 do S.Touch(s, at(day, hour, min) + m * 60, false) end
  return s
end

test("records: best session is the highest earned, saved bests included", function()
  local db = newdb()
  play(db, "Bob-R", "20261210", 12, 30, 300)
  local second = play(db, "Bob-R", "20261212", 12, 30, 700)
  play(db, "Bob-R", "20261214", 12, 30, 700)
  play(db, "Ann-R", "20260901", 12, 30, 900)
  db.chars["Ann-R"] = { lastMoney = 0 }
  db.chars["Bob-R"] = { lastMoney = 0 }
  local now = at("20261220", 12)
  S.Begin(db, "Ann-R", now, true, false)
  S.Compact(db, now)
  local r = R.View(db, { now = now })
  eq(r.session.earned, 900)
  eq(r.session.kept, false)
  eq(r.session.char, "Ann-R")
  ns.Chars.Delete(db, "Ann-R", "Bob-R")
  r = R.View(db, { now = now })
  eq(r.session.earned, 700)
  eq(r.session.kept, true)
  eq(r.session.id, second.id)
  eq(r.session.char, "Bob-R")
  eq(R.View(db, { now = now, char = "Bob-R" }).session.id, second.id)
end)

test("records: earned is credited by pickup date and is the Earned card's figure; gold/hour is Per hour's", function()
  local db = newdb()
  local A = span(db, "Ann-R", "20261214", 12, 0, 30)
  local B = S.Begin(db, "Ann-R", at("20261216", 12), true, false)
  S.Record(db, B, { { t = at("20261216", 12) + 60, d = 400, cat = "vendor", o = "herbing", s = A.id, item = 765, n = 1 },
                    { t = at("20261216", 12) + 120, d = 5000, cat = "mail" } })
  local r = R.View(db, { now = at("20261217", 12) })
  local by = R.DateData(db)
  eq(by["20261214"].earned, 400, "the sale counts on the date it was picked up")
  eq(r.session.id, B.id, "other income counts, as on the Earned card")
  eq(r.session.earned, 5000)
  eq(r.day, { earned = 5000, day = "20261216" })
  local card = 0
  for _, row in ipairs(ns.Query.View(db, { sessionID = B.id }).earned) do card = card + row.copper end
  eq(r.session.earned, card, "the session's Earned card shows the same figure")
  eq(r.rate.id, A.id, "gold/hour leaves other income out, as Per hour does")
  eq(r.rate.perHour, math.floor(400 * 3600 / A.active))
end)

test("records: a best kept before the split figures rates by its earned", function()
  local db = newdb()
  db.records = { ["Ann-R"] = { rate = { earned = 3600, active = 1800, id = 99, start = at("20260101", 12),
                                        day = "20260101" } } }
  local r = R.View(db, { now = at("20261217", 12), char = "Ann-R" })
  eq(r.rate.perHour, 7200)
  eq(r.rate.kept, false)
end)

test("records: a session over midnight is one best session but two days", function()
  local db = newdb()
  local s = S.Begin(db, "Ann-R", at("20261215", 23, 30), true, false)
  S.Record(db, s, { { t = at("20261215", 23, 40), d = 300, cat = "quest", o = "quest" } })
  for m = 5, 50, 5 do S.Touch(s, at("20261215", 23, 30) + m * 60, false) end
  S.Record(db, s, { { t = at("20261216", 0, 20), d = 500, cat = "quest", o = "quest" } })
  S.Touch(s, at("20261216", 0, 20), false)
  local r = R.View(db, { now = at("20261217", 12) })
  eq(r.session.earned, 800)
  eq(r.session.id, s.id)
  eq(r.day, { earned = 500, day = "20261216" })
end)

test("records: best day adds the characters together on All characters only", function()
  local db = newdb()
  play(db, "Ann-R", "20261215", 12, 10, 300)
  play(db, "Bob-R", "20261215", 14, 10, 400)
  play(db, "Ann-R", "20261216", 12, 10, 500)
  local now = at("20261217", 12)
  eq(R.View(db, { now = now }).day, { earned = 700, day = "20261215" })
  eq(R.View(db, { now = now, char = "Ann-R" }).day, { earned = 500, day = "20261216" })
end)

test("records: best week follows the reset weekday", function()
  local db = newdb()
  play(db, "Ann-R", "20261214", 12, 10, 300)
  play(db, "Ann-R", "20261215", 12, 10, 200)
  play(db, "Ann-R", "20261216", 12, 10, 200)
  local now = at("20261217", 12)
  eq(R.View(db, { now = now, resetWday = 3 }).week, { earned = 400, first = "20261215", last = "20261221" })
  eq(R.View(db, { now = now, resetWday = 4 }).week, { earned = 500, first = "20261209", last = "20261215" })
  eq(R.View(db, { now = now }).resetWday, 3)
end)

test("records: best gold/hour needs 30 minutes", function()
  local db = newdb()
  play(db, "Ann-R", "20261210", 12, 10, 5000)
  local now = at("20261220", 12)
  eq(R.View(db, { now = now }).rate, nil)
  play(db, "Ann-R", "20261211", 12, 60, 3000)
  eq(R.View(db, { now = now }).rate.perHour, 3000)
  local fast = play(db, "Ann-R", "20261212", 12, 30, 2000)
  local rate = R.View(db, { now = now }).rate
  eq(rate.perHour, 4000)
  eq(rate.id, fast.id)
  eq(rate.active, 1800)
  eq(rate.earned, 2000)
end)

test("records: an alt's open last session counts its recorded time only", function()
  local db = newdb()
  local bob = play(db, "Bob-R", "20261210", 12, 30, 1000)
  play(db, "Ann-R", "20261213", 12, 30, 100)
  local r = R.View(db, { now = at("20261220", 12), char = "Bob-R" })
  eq(r.rate.active, 1800)
  eq(r.rate.id, bob.id)
  eq(r.session.active, 1800)
  eq(r.day.day, "20261210")
end)

test("records: most gold is the richest date, warband included, today with gold now", function()
  local function world()
    local db = newdb()
    play(db, "Ann-R", "20261214", 12, 10, 3000)
    play(db, "Ann-R", "20261215", 12, 10, nil, 4000)
    play(db, "Ann-R", "20261216", 12, 10, 500)
    db.chars["Ann-R"] = { lastMoney = 10000 }
    ns.Wealth.Reading(db, 2000, at("20261215"))
    return db
  end
  local db = world()
  local r = R.View(db, { now = at("20261217", 12) })
  eq(r.gold, { total = 15500, day = "20261214", chars = 13500, warband = 2000, byChar = { ["Ann-R"] = 13500 } })

  db = world()
  play(db, "Ann-R", "20261217", 12, 10, 10000)
  db.chars["Ann-R"].lastMoney = 20000
  eq(R.View(db, { now = at("20261217", 13) }).gold, { total = 22000, day = "20261217", chars = 20000, warband = 2000, byChar = { ["Ann-R"] = 20000 } })

  db = world()
  play(db, "Bob-R", "20261214", 9, 10)
  db.chars["Bob-R"] = { lastMoney = 1000 }
  r = R.View(db, { now = at("20261217", 12) })
  eq(r.gold.total, 16500)
  eq(r.gold.chars, 14500)
  eq(R.View(db, { now = at("20261217", 12), char = "Ann-R" }).gold.total, 15500)

  local none = newdb()
  play(none, "Ann-R", "20261214", 12, 10, 100)
  none.chars["Ann-R"] = { lastMoney = 500 }
  eq(R.View(none, { now = at("20261217", 12) }).gold.warband, nil)
end)

test("records: biggest AH sale is the largest single sale", function()
  local db = newdb()
  local ann = S.Begin(db, "Ann-R", at("20261214", 12), true, false)
  local bob = S.Begin(db, "Bob-R", at("20261214", 12), true, false)
  ns.Sales.Add(db, ann, { { t = at("20261214", 13), i = 765, n = 1, d = 2000 }, { t = at("20261214", 14), i = 765, n = 1, d = 8800 } })
  ns.Sales.Add(db, bob, { { t = at("20261214", 15), i = 765, n = 1, d = 9000 } })
  local now = at("20261217", 12)
  eq(R.View(db, { now = now, char = "Ann-R" }).sale.d, 8800)
  eq(R.View(db, { now = now }).sale.d, 9000)
  ns.Sales.Add(db, ann, { { t = at("20261214", 16), nm = "Bolt of Silk", n = 1, d = 9500 } })
  local sale = R.View(db, { now = now, char = "Ann-R" }).sale
  eq(sale.d, 9500)
  eq(sale.nm, "Bolt of Silk")
end)

test("records: nothing recorded leaves every record empty", function()
  local r = R.View(ns.InitDB({}), {})
  eq({ r.session, r.rate, r.day, r.week, r.gold, r.sale }, {})
end)

-- A day of `char` on `day`: earns `earned` and spends `spent` (nil: not played at all).
local function streakDay(db, char, day, earned, spent)
  return play(db, char, day, 12, 10, earned, spent)
end

test("records: days off neither count nor break a streak", function()
  local db = newdb()
  for _, day in ipairs({ "20261201", "20261202", "20261204" }) do streakDay(db, "Ann-R", day, 100) end
  local d = R.View(db, { now = at("20261206", 12) }).days
  eq(d.current, 3)
  eq(d.from, "20261201")
  eq(d.to, "20261204")
  eq(d.longest, 3)
  eq(d.played, true)
end)

test("records: a losing played day breaks it", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  streakDay(db, "Ann-R", "20261202", 100)
  streakDay(db, "Ann-R", "20261203", 50, 80)
  streakDay(db, "Ann-R", "20261204", 100)
  local d = R.View(db, { now = at("20261206", 12) }).days
  eq(d.longest, 2)
  eq(d.first, "20261201")
  eq(d.last, "20261202")
  eq(d.current, 1)
  eq(d.from, "20261204")
  eq(d.to, "20261204")
end)

test("records: transfers are left out of a day's net", function()
  local db = newdb()
  local s = S.Begin(db, "Ann-R", at("20261201", 12), true, false)
  S.Record(db, s, { { t = at("20261201", 12) + 60, d = 5000, cat = "transfer", ch = "warband" },
                    { t = at("20261201", 12) + 120, d = -10, cat = "repair" } })
  local s2 = S.Begin(db, "Ann-R", at("20261202", 12), true, false)
  S.Record(db, s2, { { t = at("20261202", 12) + 60, d = 100, cat = "mail" } })
  local d = R.View(db, { now = at("20261204", 12) }).days
  eq(d.longest, 1)
  eq(d.first, "20261202")
  eq(d.current, 1)
  eq(d.to, "20261202")
end)

test("records: a few minutes past midnight don't break a streak", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  local night = S.Begin(db, "Ann-R", at("20261202", 22), true, false)
  S.Record(db, night, { { t = at("20261202", 22) + 60, d = 100, cat = "quest", o = "quest" } })
  for m = 5, 130, 5 do S.Touch(night, at("20261202", 22) + m * 60, false) end
  truthy(night.extraDays and night.extraDays["20261203"], "the run reached the next date")
  streakDay(db, "Ann-R", "20261204", 100)
  local d = R.View(db, { now = at("20261206", 12) }).days
  eq(d.current, 3)
  eq(d.from, "20261201")
  eq(d.to, "20261204")
  eq(d.longest, 3)
end)

test("records: a played date where only gold moved between your characters is a day off", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  local t = at("20261202", 12)
  local s = S.Begin(db, "Ann-R", t, true, false)
  S.Record(db, s, { { t = t + 60, d = 5000, cat = "transfer", ch = "warband" } })
  for m = 5, 10, 5 do S.Touch(s, t + m * 60, false) end
  streakDay(db, "Ann-R", "20261203", 100)
  local d = R.View(db, { now = at("20261205", 12) }).days
  eq(d.current, 2)
  eq(d.from, "20261201")
  eq(d.to, "20261203")
end)

test("records: a date that made exactly what it spent breaks a streak", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  streakDay(db, "Ann-R", "20261202", 100, 100)
  streakDay(db, "Ann-R", "20261203", 100)
  local d = R.View(db, { now = at("20261205", 12) }).days
  eq(d.longest, 1)
  eq(d.first, "20261201")
  eq(d.current, 1)
  eq(d.from, "20261203")
end)

test("records: today counts once it is profitable", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  streakDay(db, "Ann-R", "20261202", 100)
  local today = S.Begin(db, "Ann-R", at("20261203", 9), true, false)
  S.Record(db, today, { { t = at("20261203", 9) + 60, d = -20, cat = "repair" } })
  local now = at("20261203", 12)
  local d = R.View(db, { now = now }).days
  eq(d.current, 2)
  eq(d.to, "20261202")
  S.Record(db, today, { { t = at("20261203", 9) + 120, d = 500, cat = "mail" } })
  d = R.View(db, { now = now }).days
  eq(d.current, 3)
  eq(d.to, "20261203")
end)

test("records: the last played day losing ends the current streak", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  streakDay(db, "Ann-R", "20261202", 100)
  streakDay(db, "Ann-R", "20261203", nil, 50)
  local d = R.View(db, { now = at("20261205", 12) }).days
  eq(d.current, 0)
  eq(d.from, nil)
  eq(d.to, nil)
  eq(d.longest, 2)
end)

test("records: ties keep the earlier longest streak", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  streakDay(db, "Ann-R", "20261202", 100)
  streakDay(db, "Ann-R", "20261203", nil, 50)
  streakDay(db, "Ann-R", "20261204", 100)
  streakDay(db, "Ann-R", "20261205", 100)
  local d = R.View(db, { now = at("20261206", 12) }).days
  eq(d.longest, 2)
  eq(d.first, "20261201")
  eq(d.last, "20261202")
  eq(d.current, 2)
end)

test("records: ties keep the earlier record for best day and best week", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 300)
  streakDay(db, "Ann-R", "20261202", 300)
  streakDay(db, "Ann-R", "20261209", 300)
  local r = R.View(db, { now = at("20261212", 12), resetWday = 3 })
  eq(r.day, { earned = 300, day = "20261201" })
  eq(r.week, { earned = 600, first = "20261201", last = "20261207" })
  db = newdb()
  streakDay(db, "Ann-R", "20261201", 300)
  streakDay(db, "Ann-R", "20261208", 300)
  eq(R.View(db, { now = at("20261212", 12), resetWday = 3 }).week.first, "20261201")
end)

test("records: a pooled legacy day counts on All characters only", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261109", 100)
  streakDay(db, "Ann-R", "20261111", 100)
  db.days["20261110"] = { day = "20261110", chars = { ["Ann-R"] = true, ["Bob-R"] = true },
    cash = { ["in"] = { quest = { ["-"] = { [0] = { 300, 1 } } } } }, activity = {}, active = 0 }
  local now = at("20261112", 12)
  local all = R.View(db, { now = now }).days
  eq(all.current, 3)
  eq(all.from, "20261109")
  local ann = R.View(db, { now = now, char = "Ann-R" }).days
  eq(ann.current, 2)
  eq(ann.from, "20261109")
end)

test("records: an alt's open last session is played on its own date only", function()
  local db = newdb()
  play(db, "Bob-R", "20261210", 12, 30, 1000)
  play(db, "Ann-R", "20261213", 12, 30, 100)
  local d = R.View(db, { now = at("20261220", 12), char = "Bob-R" }).days
  eq(d.to, "20261210")
  eq(d.current, 1)
  eq(d.longest, 1)
end)

test("records: the weekly streak counts profitable reset weeks", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261124", 100)
  streakDay(db, "Ann-R", "20261201", 100)
  streakDay(db, "Ann-R", "20261215", 100)
  local today = S.Begin(db, "Ann-R", at("20261222", 9), true, false)
  S.Record(db, today, { { t = at("20261222", 9) + 60, d = -20, cat = "repair" } })
  local w = R.View(db, { now = at("20261222", 12), resetWday = 3 }).weeks
  eq(w.current, 3)
  eq(w.from, "20261124")
  eq(w.to, "20261215")
  eq(w.longest, 3)
  eq(w.played, true)
end)

test("records: an earlier weekly run longer than the current one keeps its weeks", function()
  local db = newdb()
  for _, day in ipairs({ "20261117", "20261124", "20261201" }) do streakDay(db, "Ann-R", day, 100) end
  streakDay(db, "Ann-R", "20261208", 50, 80)
  streakDay(db, "Ann-R", "20261215", 100)
  local w = R.View(db, { now = at("20261220", 12), resetWday = 3 }).weeks
  eq(w.longest, 3)
  eq(w.first, "20261117")
  eq(w.last, "20261201")
  eq(w.current, 1)
  eq(w.from, "20261215")
  eq(w.to, "20261215")
end)

test("records: a week counts through its dates where money moved", function()
  local db = newdb()
  streakDay(db, "Ann-R", "20261201", 100)
  -- Dec 9 is played with only a transfer; its week (from Dec 8) has no counted date and is skipped.
  local t = at("20261209", 12)
  local s = S.Begin(db, "Ann-R", t, true, false)
  S.Record(db, s, { { t = t + 60, d = 5000, cat = "transfer", ch = "warband" } })
  for m = 5, 10, 5 do S.Touch(s, t + m * 60, false) end
  streakDay(db, "Ann-R", "20261215", 100)
  local w = R.View(db, { now = at("20261220", 12), resetWday = 3 }).weeks
  eq(w.current, 2)
  eq(w.from, "20261201")
  eq(w.to, "20261215")
end)

test("records: no play leaves both streaks at 0", function()
  local r = R.View(newdb(), { now = at("20261220", 12) })
  eq(r.days, { current = 0, longest = 0, played = false })
  eq(r.weeks, { current = 0, longest = 0, played = false })
end)
