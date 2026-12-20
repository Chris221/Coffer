local _, ns = ...

-- Wealth: the characters' gold by date, worked backward from each one's gold now through the cash
-- Coffer recorded, and the warband bank from its saved readings. Pure: no frames, no game API.

local Wealth = {}
ns.Wealth = Wealth

local L = ns.L

-- Saves the warband bank's balance for the date of t. Only a number of copper (0 or more) counts; the
-- table is made on the first reading, so clients with no warband bank keep none. A later reading of
-- the same date replaces the earlier one.
function Wealth.Reading(db, copper, t)
  if type(copper) ~= "number" or copper < 0 then return end
  db.warbandGold = db.warbandGold or {}
  db.warbandGold[ns.DayKey(t)] = copper
end

-- The sum of every cash cell of a bucket, and of its warband transfer cells.
local function netOf(cash)
  local net, wb = 0, 0
  for dir, cats in pairs(cash or {}) do
    for cat, chs in pairs(cats) do
      for ch, items in pairs(chs) do
        for _, cell in pairs(items) do
          net = net + (cell[1] or 0)
          if cat == "transfer" and ch == "warband" then wb = wb + (cell[1] or 0) end
        end
      end
    end
  end
  return net, wb
end

-- A date -> net map as sorted dates with running sums from the end: after(day) is the net of every
-- date after day, from(day) of every date from day on.
local function series(nets)
  local dates = {}
  for d in pairs(nets) do dates[#dates + 1] = d end
  table.sort(dates)
  local n = #dates
  local suffix = {}  -- suffix[i] = net of dates[i..n]; suffix[n + 1] = 0
  suffix[n + 1] = 0
  for i = n, 1, -1 do suffix[i] = suffix[i + 1] + nets[dates[i]] end
  local s = { dates = dates, first = dates[1] }
  -- Index of the first date after day, or on or after it with `on` (n + 1 when none).
  local function index(day, on)
    local lo, hi = 1, n + 1
    while lo < hi do
      local mid = math.floor((lo + hi) / 2)
      if dates[mid] > day or (on and dates[mid] == day) then hi = mid else lo = mid + 1 end
    end
    return lo
  end
  function s.after(day) return suffix[index(day)] end
  function s.from(day) return suffix[index(day, true)] end
  -- Net of every date up to and including day.
  function s.upTo(day) return suffix[1] - suffix[index(day)] end
  return s
end

function Wealth.Model(db, char)
  local nets, pooled, wnet = {}, {}, {}  -- nets[key][date], pooled[date], wnet[date]

  local function add(key, day, cashT)
    if not day then return end
    local net, wb = netOf(cashT)
    local own = nets[key]
    if not own then own = {}; nets[key] = own end
    own[day] = (own[day] or 0) + net
    wnet[day] = (wnet[day] or 0) + wb
  end

  for _, s in pairs(db.sessions or {}) do
    local key = s.char
    if key then
      add(key, s.startDay or (s.start and ns.DayKey(s.start)), s.cash)
      for day, bucket in pairs(s.extraDays or {}) do add(key, day, bucket.cash) end
    end
  end
  for key, d in pairs(db.days or {}) do
    local day = d.day or key:sub(1, 8)
    local only, count = nil, 0
    for c in pairs(d.chars or {}) do only, count = c, count + 1 end
    if count == 1 then
      add(only, day, d.cash)
    else
      local net, wb = netOf(d.cash)
      pooled[day] = (pooled[day] or 0) + net
      wnet[day] = (wnet[day] or 0) + wb
    end
  end

  -- Only characters with a known gold now count (and only the picked one).
  local counted, order = {}, {}
  for key, own in pairs(nets) do
    local info = db.chars and db.chars[key]
    if type(info) == "table" and type(info.lastMoney) == "number" and (char == nil or char == key) then
      counted[key] = { now = info.lastMoney, s = series(own) }
      order[#order + 1] = key
    end
  end
  local poolS = char == nil and series(pooled) or nil

  local m = {}
  for _, key in ipairs(order) do
    local f = counted[key].s.first
    if f and (not m.first or f < m.first) then m.first = f end
  end

  -- The characters counted on day: each one's gold now less the nets `part` gives ("after" day, or
  -- "from" day on), never below 0; on All characters, less the pooled nets too.
  local function sum(day, part)
    if not m.first or day < m.first then return nil end
    local total, by = 0, {}
    for _, key in ipairs(order) do
      local c = counted[key]
      if day >= c.s.first then
        local g = c.now - c.s[part](day)
        if g < 0 then g = 0 end
        by[key] = g
        total = total + g
      end
    end
    if poolS then total = total - poolS[part](day) end
    if total < 0 then total = 0 end
    return total, by
  end

  -- The gold at the end of day, and at its start.
  function m.gold(day) return sum(day, "after") end
  function m.before(day) return sum(day, "from") end

  -- The warband bank: the reading nearest after the day (else the last before it), carried to the day
  -- over the warband transfers in between. W(D) = W(R) + net(<= R) - net(<= D) either way. `plus`
  -- (that date's transfers after some time, for an hour) is added before the floor: never below 0,
  -- as a value under 0 only means some transfers were missed.
  local readings = {}
  for d in pairs(db.warbandGold or {}) do readings[#readings + 1] = d end
  table.sort(readings)
  m.hasWarband = #readings > 0
  local wS = series(wnet)
  function m.warband(day, plus)
    if not m.hasWarband then return nil end
    -- Binary search: the first reading on or after the day, else the last one.
    local lo, hi = 1, #readings
    while lo < hi do
      local mid = math.floor((lo + hi) / 2)
      if readings[mid] >= day then hi = mid else lo = mid + 1 end
    end
    local r = readings[lo]
    local w = db.warbandGold[r] + wS.upTo(r) - wS.upTo(day) + (plus or 0)
    if w < 0 then w = 0 end
    return w
  end

  -- The warband bank at the start of day: its end-of-day balance with that date's transfers undone.
  function m.warbandBefore(day) return m.warband(day, wnet[day] or 0) end

  return m
end

-- The game's time/date (tests have only os.*), looked up at call time.
local function dateFn()
  return (type(date) == "function") and date or os.date
end

local function timeFn()
  return (type(time) == "function") and time or os.time
end

-- A date with no time of day, on this computer's calendar: never moved by the realm clock. The
-- layout is looked up when the date is made, so it follows the game's language.
local function dayText(t)
  local realm = ns.clock.realm
  ns.clock.realm = false
  local ok, text = pcall(ns.Date, L("%b %d"), t)
  ns.clock.realm = realm
  if not ok then error(text, 0) end
  return text
end

-- The start of the hour that t falls in.
local function hourStart(t)
  local x = dateFn()("*t", t)
  return timeFn()({ year = x.year, month = x.month, day = x.day, hour = x.hour, min = 0, sec = 0 })
end

-- Local midnight starting t's date, or the date `days` later.
local function midnight(t, days)
  local x = dateFn()("*t", t)
  return timeFn()({ year = x.year, month = x.month, day = x.day + (days or 0), hour = 0, min = 0, sec = 0 })
end

-- The log's entries of the dates from first's to stop's, by date, each with the character it belongs
-- to. Entries whose session is gone are left out. The times are compared first, so only the entries
-- of those dates have their date worked out.
local function logByDate(db, first, stop)
  local lo, hi = midnight(first), midnight(stop, 1)
  local sessions = db.sessions or {}
  local by = {}
  for _, ev in ipairs(db.events or {}) do
    local t = ev.t
    if type(t) == "number" and t >= lo and t < hi and type(ev.d) == "number" then
      local s = sessions[ev.sid]
      if s and s.char then
        local day = ns.DayKey(t)
        local list = by[day]
        if not list then list = {}; by[day] = list end
        list[#list + 1] = { t = t, d = ev.d, char = s.char, warband = ev.cat == "transfer" and ev.ch == "warband" }
      end
    end
  end
  return by
end

-- One point for the date: its end-of-day gold.
local function datePoint(m, day, t, weekly)
  local total, by = m.gold(day)
  if not total then return nil end
  local wb = m.warband(day)
  local label = dayText(t)
  return { label = label, title = weekly and L("Week to {date}", { date = label }) or label, chars = total, warband = wb,
           total = total + (wb or 0), byChar = by }
end

-- One point for the hour starting at h: the gold at `stop`, worked back from the end of its date over
-- the log's entries after `stop` on that date.
local function hourPoint(m, log, h, stop)
  local day = ns.DayKey(h)
  local total, by = m.gold(day)
  if not total then return nil end
  local wbAfter, after = 0, {}
  for _, e in ipairs(log[day] or {}) do
    if e.t > stop then
      if e.warband then wbAfter = wbAfter + e.d end
      if by[e.char] then
        total = total - e.d
        after[e.char] = (after[e.char] or 0) + e.d
      end
    end
  end
  local byChar = {}
  for key, g in pairs(by) do byChar[key] = math.max(0, g - (after[key] or 0)) end
  total = math.max(0, total)
  local wb = m.warband(day, wbAfter)
  -- On a realm clock a half or quarter hour away, an hour starts at :30 or :45 there.
  local hm = (ns.clock.realm and ns.RealmOffset((timeFn())()) % 3600 ~= 0) and "%H:%M" or "%H:00"
  local title = hm == "%H:%M" and ns.Date(L("%b %d %H:%M"), h) or ns.Date(L("%b %d %H:00"), h)
  return { label = ns.Date(hm, h), title = title, chars = total, warband = wb,
           total = total + (wb or 0), byChar = byChar }
end

-- The hours from `first` to `stop`, one point each; the last one ends at `stop`.
local function hourPoints(m, log, first, stop)
  local points = {}
  local h = hourStart(first)
  while h <= stop do
    local p = hourPoint(m, log, h, math.min(h + 3600, stop))
    if p then points[#points + 1] = p end
    h = h + 3600
  end
  return points
end

-- The picked session that started last, and the time it stopped. Only the session running on the
-- logged-in character (opts.live) runs to now: Coffer closes a session only when its character logs
-- in again, so an alt's last session stays open, and it stopped at its last activity.
local function newestSession(db, opts, now)
  local sel = ns.Query.Select(db, { range = "session", char = opts.char, sessionID = opts.sessionID, now = now })
  local best
  for id in pairs(sel.ids) do
    local s = db.sessions[id]
    if s and s.start and (not best or s.start > best.start or (s.start == best.start and s.id > best.id)) then
      best = s
    end
  end
  if not best then return nil end
  local stop
  if opts.live ~= nil and best.id == opts.live then stop = now else stop = best["end"] or best.last or best.start end
  return best, math.max(math.min(stop, now), best.start)
end

-- The dates the range shows, oldest first, as { day, t, weekly }, and the first date the first
-- point covers (the range's change counts from the start of it).
local function datePlan(m, range, now)
  local fmt, mk = dateFn(), timeFn()
  local today = ns.DayKey(now)
  local x = fmt("*t", now)
  local function back(n)
    local t = mk({ year = x.year, month = x.month, day = x.day - n, hour = 12 })
    return ns.DayKey(t), t
  end
  local plan = {}
  if range == "week" then
    for n = 6, 0, -1 do
      local day, t = back(n)
      if day >= m.first then plan[#plan + 1] = { day = day, t = t } end
    end
    return plan, plan[1] and plan[1].day
  end
  -- All time: a date each, or every 7th date back from today when there are more than 60.
  local n = 0
  while back(n) >= m.first do n = n + 1 end  -- n dates from today back to the first
  local step = n > 60 and 7 or 1
  for k = n - 1, 0, -1 do
    if k % step == 0 then
      local day, t = back(k)
      plan[#plan + 1] = { day = day, t = t, weekly = step == 7 }
    end
  end
  -- The first point is the first date, or a week that holds it: either way it covers m.first.
  return plan, m.first
end

-- The points for the window's range: `opts = { range, char, sessionID, now, clock, live }`, live being the
-- id of the session running on the logged-in character (nil when there is none).
function Wealth.Series(db, opts)
  opts = opts or {}
  -- now: the end of the range; clock: the time it is, when now ends dates opened from Records (else
  -- now is the clock). Those dates end at their last second, which can be later today or later this
  -- week: points stop at the clock, and the line says "End" for dates in the past.
  local now = opts.now or timeFn()()
  local clock = opts.clock or now
  local range = opts.sessionID and "session" or opts.range or "all"
  local m = Wealth.Model(db, opts.char)
  local out = { points = {}, hasWarband = m.hasWarband, ended = now < clock }
  if not m.first then return out end

  -- start: the total at the start of the range, as the points work it out (the change counts from it)
  local points, start = out.points, nil
  local today = ns.DayKey(clock)
  local day = ns.DayKey(now)
  if range == "today" and day <= ns.DayKey(clock - ns.Sessions.LOG_AGE) then
    -- A date the log no longer holds (whole, or the oldest, cut part-way): its hours can't be worked
    -- back, so one bar for the date, and the change from the date's start.
    local pt = datePoint(m, day, now)
    if pt then points[#points + 1] = pt end
    local chars = m.before(day)
    if chars then start = chars + (m.warbandBefore(day) or 0) end
  elseif range == "today" or range == "session" then
    local first, stop
    if range == "today" then
      first, stop = midnight(now), math.min(now, clock)
    else
      local s
      s, stop = newestSession(db, opts, now)
      first = s and s.start
    end
    if first then
      local log = logByDate(db, first, stop)
      points = hourPoints(m, log, first, stop)
      local p = hourPoint(m, log, first, first)
      start = p and p.total
    end
  else
    local plan, from = datePlan(m, range, now)
    for _, p in ipairs(plan) do
      local pt = p.day <= today and datePoint(m, p.day, p.t, p.weekly)
      if pt then points[#points + 1] = pt end
    end
    local chars = from and m.before(from)
    if chars then start = chars + (m.warbandBefore(from) or 0) end
  end

  out.points = points
  local last = points[#points]
  if last then
    out.total, out.warband = last.total, last.warband
    out.change = last.total - (start or points[1].total)
  end
  return out
end

-- The axis for the bars: from a little under the lowest total up to the highest. Returns bottom, top,
-- low, high.
function Wealth.Scale(points)
  local low, high
  for _, p in ipairs(points) do
    if not low or p.total < low then low = p.total end
    if not high or p.total > high then high = p.total end
  end
  if not low then return 0, 1, 0, 0 end
  local pad = low == high and math.floor(high / 20) or math.floor((high - low) / 5)
  local bottom = math.max(0, low - pad)
  local top = high
  if top <= bottom then top = bottom + 1 end
  return bottom, top, low, high
end

-- The line under the cards: the gold now (at the end, for dates in the past), the warband bank, and the
-- change over the period.
function Wealth.SubText(series)
  local Money = ns.Format.Money
  local change = series.change or 0
  local total = Money(series.total or 0)
  local parts = { series.ended and L("End {money}", { money = total }) or L("Now {money}", { money = total }) }
  if series.hasWarband and series.warband then
    parts[#parts + 1] = L("warband {money}", { money = Money(series.warband) })
  end
  local moved = Money(math.abs(change))
  parts[#parts + 1] = change >= 0 and L("+{money} this period", { money = moved })
                                    or L("-{money} this period", { money = moved })
  return table.concat(parts, L(" · "))
end
