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
  eq(db.records["Ann-R"].best, { earned = 2000, active = 600, id = C.id, start = C.start,
                                 day = C.startDay, name = "Silk run" })
  eq(db.records["Ann-R"].rate.id, A.id)
  eq(db.records["Bob-R"], nil)
  local nameless = newdb()
  local E = play(nameless, "Ann-R", "20260101", 12, 30, 1000)
  S.Begin(nameless, "Ann-R", later, true, false)
  S.Compact(nameless, later)
  eq(nameless.records["Ann-R"].best, { earned = 1000, active = 1800, id = E.id, start = E.start, day = E.startDay })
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
