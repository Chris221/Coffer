local _, ns = ...

-- Records: reset weeks, calendar dates by arithmetic and the bests kept when a session folds into
-- daily totals. Pure: no frames, no game API. It reads the clock only through `date`, looked up at
-- call time, as Wealth does.

local Records = {}
ns.Records = Records

local MIN_RATE_ACTIVE = 1800 -- gold per hour needs at least 30 minutes of active time

-- Days since 1970-01-01 of a "YYYYMMDD" date (days_from_civil, integer arithmetic).
function Records.Serial(day)
  local y, m, d = tonumber(day:sub(1, 4)), tonumber(day:sub(5, 6)), tonumber(day:sub(7, 8))
  if m <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

-- The "YYYYMMDD" date of a day serial (civil_from_days).
function Records.DayOf(serial)
  local z = serial + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  local y = yoe + era * 400 + (m <= 2 and 1 or 0)
  return string.format("%04d%02d%02d", y, m, d)
end

-- 1 = Sunday .. 7 = Saturday, as date("*t").wday. 1970-01-01 was a Thursday.
function Records.Weekday(day)
  return (Records.Serial(day) + 4) % 7 + 1
end

-- The reset weekday when the game gives no countdown, from the region's reset time read in local time.
local REFERENCE = {
  [1] = 1797346800, -- Americas: Tue 2026-12-15 15:00 UTC
  [3] = 1797393600, -- Europe: Wed 2026-12-16 04:00 UTC
  [2] = 1797462000, -- Korea: Wed 2026-12-16 23:00 UTC
  [4] = 1797462000, -- Taiwan
  [5] = 1797462000, -- China
}

-- The weekday (1..7) the weekly reset falls on locally. The game's countdown (seconds to the next
-- reset, 0 < seconds <= 7 days) wins; otherwise the region's reset time (unknown: as Americas).
function Records.ResetWday(seconds, region, now)
  local fmt = type(date) == "function" and date or os.date
  if type(seconds) == "number" and seconds > 0 and seconds <= 7 * 86400 then
    return fmt("*t", now + seconds).wday
  end
  return fmt("*t", REFERENCE[region] or REFERENCE[1]).wday
end

-- The latest date on or before `day` whose weekday is `wday`.
function Records.WeekStart(day, wday)
  local serial = Records.Serial(day)
  return Records.DayOf(serial - (Records.Weekday(day) - wday) % 7)
end

-- Called as a session folds into daily totals: keeps a character's best session (most earned) and
-- best gold per hour (active time at least 30 minutes). A tie keeps the earlier one.
function Records.Keep(db, s)
  local earned, active = ns.Query.Earned(s), s.active
  for _, b in pairs(s.extraDays or {}) do
    earned = earned + ns.Query.Earned(b)
    active = active + b.active
  end
  local function kept()
    local k = { earned = earned, active = active, id = s.id, start = s.start, day = s.startDay }
    if s.name then k.name = s.name end
    return k
  end
  if earned <= 0 then return end
  db.records = db.records or {}
  local r = db.records[s.char]
  if not r then r = {}; db.records[s.char] = r end
  if not r.best or earned > r.best.earned then r.best = kept() end
  if active >= MIN_RATE_ACTIVE then
    local rate = math.floor(earned * 3600 / active)
    if not r.rate or rate > math.floor(r.rate.earned * 3600 / r.rate.active) then r.rate = kept() end
  end
end
