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

-- Called as a session folds into daily totals: keeps a character's best session (most earned, the
-- Earned card's figure) and best gold per hour (the Per hour card's figure, active time at least 30
-- minutes). A tie keeps the earlier one. A kept best saved before `activity` existed uses its earned.
function Records.Keep(db, s)
  local activity, earned = ns.Query.Earned(s)
  local active = s.active
  for _, b in pairs(s.extraDays or {}) do
    local a, e = ns.Query.Earned(b)
    activity, earned = activity + a, earned + e
    active = active + b.active
  end
  local function kept()
    local k = { earned = earned, activity = activity, active = active, id = s.id, start = s.start,
                day = s.startDay }
    if s.name then k.name = s.name end
    return k
  end
  if earned <= 0 and activity <= 0 then return end
  db.records = db.records or {}
  local r = db.records[s.char]
  if not r then r = {}; db.records[s.char] = r end
  if earned > 0 and (not r.best or earned > r.best.earned) then r.best = kept() end
  if activity > 0 and active >= MIN_RATE_ACTIVE then
    local rate = math.floor(activity * 3600 / active)
    local old = r.rate and math.floor((r.rate.activity or r.rate.earned) * 3600 / r.rate.active)
    if not old or rate > old then r.rate = kept() end
  end
end

-- A date's own day total belongs to a character only when no other character shares it. Pooled
-- legacy days (several characters in one total) count on All characters only.
local function ownedBy(d, char)
  if char == nil then return true end
  local only, count = nil, 0
  for c in pairs(d.chars or {}) do only, count = c, count + 1 end
  return count == 1 and only == char
end

-- Per played date in scope: { earned (the Earned card's figure), net, played, moved } (played = active seconds; moved = money
-- changed hands that date, transfers aside), plus the dates in order. A date is played when a session
-- bucket or an own daily total holds it. Pooled days count when char is nil. Streaks share this.
local function dateData(db, char)
  local by, dates = {}, {}
  local function add(day, bucket)
    if not day then return end
    local x = by[day]
    if not x then
      x = { earned = 0, net = 0, played = 0, moved = false }
      by[day] = x
      dates[#dates + 1] = day
    end
    local _, earned = ns.Query.Earned(bucket)
    x.earned = x.earned + earned
    local net, moved = ns.Query.CashNet(bucket)
    x.net = x.net + net
    x.moved = x.moved or moved
    x.played = x.played + (bucket.active or 0)
  end
  for _, s in pairs(db.sessions or {}) do
    if s.char and (char == nil or s.char == char) then
      add(s.startDay or ns.DayKey(s.start), s)
      for day, b in pairs(s.extraDays or {}) do add(day, b) end
    end
  end
  for key, d in pairs(db.days or {}) do
    if ownedBy(d, char) then add(d.day or key:sub(1, 8), d) end
  end
  table.sort(dates)
  return by, dates
end
Records.DateData = dateData

local function sessionOrder(a, b)
  if a.start ~= b.start then return a.start < b.start end
  return a.id < b.id
end

-- The best session and best gold per hour: every kept session and every saved best in one list,
-- oldest first, so a tie keeps the earlier one.
local function sessionRecords(db, char)
  local list = {}
  local function item(s, earned, activity, active, char2, kept)
    return { earned = earned, activity = activity, active = active, id = s.id, char = char2, start = s.start,
             name = s.name, day = s.startDay or s.day or ns.DayKey(s.start), kept = kept }
  end
  for id, s in pairs(db.sessions or {}) do
    if s.char and (char == nil or s.char == char) and s.start then
      local activity, earned = ns.Query.Earned(s)
      local active = s.active or 0
      for _, b in pairs(s.extraDays or {}) do
        local a, e = ns.Query.Earned(b)
        activity, earned = activity + a, earned + e
        active = active + (b.active or 0)
      end
      list[#list + 1] = item(s, earned, activity, active, s.char, true)
    end
  end
  for key, r in pairs(db.records or {}) do
    if char == nil or key == char then
      for _, k in pairs({ r.best, r.rate }) do
        if k and k.start and k.id then
          local seen
          for _, x in ipairs(list) do
            if x.id == k.id and x.char == key then seen = true; break end
          end
          if not seen then
            list[#list + 1] = item(k, k.earned, k.activity or k.earned, k.active, key, db.sessions[k.id] ~= nil)
          end
        end
      end
    end
  end
  table.sort(list, sessionOrder)
  local best, rate
  for _, x in ipairs(list) do
    if x.earned > 0 and (not best or x.earned > best.earned) then best = x end
    if x.activity > 0 and x.active >= MIN_RATE_ACTIVE then
      local perHour = math.floor(x.activity * 3600 / x.active)
      if perHour > 0 and (not rate or perHour > rate.perHour) then
        rate = {}
        for k, v in pairs(x) do rate[k] = v end
        rate.perHour = perHour
      end
    end
  end
  return best, rate
end

-- The streaks over periods (dates or reset weeks, oldest first): { key, net }, only those where
-- money moved. A profitable period has net above 0; any other is simply absent (a few minutes past
-- midnight, or gold moved between your own characters, is no day at all); one where money moved
-- without profit breaks the run. The current run ends at the last period, except that today, while not yet
-- profitable, is left out and the run before it stays alive. A tie keeps the earlier longest run.
local function streaks(items, todayKey)
  local out = { current = 0, longest = 0, played = #items > 0 }
  local runStart
  for i, it in ipairs(items) do
    if it.net > 0 then
      runStart = runStart or i
      if i - runStart + 1 > out.longest then
        out.longest = i - runStart + 1
        out.first, out.last = items[runStart].key, it.key
      end
    else
      runStart = nil
    end
  end
  local e = #items
  if e > 0 and items[e].key == todayKey and items[e].net <= 0 then e = e - 1 end
  local i = e
  while i >= 1 and items[i].net > 0 do i = i - 1 end
  if e >= 1 and i < e then
    out.current = e - i
    out.from, out.to = items[i + 1].key, items[e].key
  end
  return out
end

-- The records of the picked character (char nil: All characters), over all time:
-- opts = { char, now, resetWday }. A record is nil when nothing earns it.
function Records.View(db, opts)
  opts = opts or {}
  local char = opts.char
  local clock = type(time) == "function" and time or os.time
  local now = opts.now or clock()
  local resetWday = opts.resetWday or 3
  local r = { resetWday = resetWday }

  r.session, r.rate = sessionRecords(db, char)

  local by, dates = dateData(db, char)
  local weeks, nets, moved, weekOrder, dayItems = {}, {}, {}, {}, {}
  for _, day in ipairs(dates) do
    local e = by[day].earned
    if e > 0 and (not r.day or e > r.day.earned) then r.day = { earned = e, day = day } end
    if by[day].moved then dayItems[#dayItems + 1] = { key = day, net = by[day].net } end
    local first = Records.WeekStart(day, resetWday)
    if not weeks[first] then weeks[first] = 0; nets[first] = 0; weekOrder[#weekOrder + 1] = first end
    weeks[first] = weeks[first] + e
    if by[day].moved then
      nets[first] = nets[first] + by[day].net
      moved[first] = true
    end
  end
  table.sort(weekOrder)
  local today = ns.DayKey(now)
  local weekItems = {}
  for _, first in ipairs(weekOrder) do
    if moved[first] then weekItems[#weekItems + 1] = { key = first, net = nets[first] } end
  end
  r.days = streaks(dayItems, today)
  r.weeks = streaks(weekItems, Records.WeekStart(today, resetWday))
  for _, first in ipairs(weekOrder) do
    local e = weeks[first]
    if e > 0 and (not r.week or e > r.week.earned) then
      r.week = { earned = e, first = first, last = Records.DayOf(Records.Serial(first) + 6) }
    end
  end

  local m = ns.Wealth.Model(db, char)
  if m.first then
    local last = Records.Serial(ns.DayKey(now))
    for serial = Records.Serial(m.first), last do
      local day = Records.DayOf(serial)
      local chars, by = m.gold(day)
      if chars then
        local wb = m.warband(day)
        local total = chars + (wb or 0)
        if total > 0 and (not r.gold or total > r.gold.total) then
          r.gold = { total = total, day = day, chars = chars, warband = wb, byChar = by }
        end
      end
    end
  end

  for _, sale in ipairs(db.sales or {}) do
    if (char == nil or sale.c == char) and type(sale.d) == "number" and sale.d > 0
        and (not r.sale or sale.d > r.sale.d) then
      r.sale = sale
    end
  end
  return r
end
