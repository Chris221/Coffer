local _, ns = ...

-- v1 kept cash as cash[category][channel][itemID]; v2 splits it by direction first, so money in
-- and out of one category no longer cancel. A v1 cell moves under "in" or "out" by its sign.
local function splitCash(cash)
  local out = { ["in"] = {}, out = {} }
  for cat, chans in pairs(cash or {}) do
    for ch, items in pairs(chans) do
      for item, e in pairs(items) do
        local dir = out[(e[1] or 0) < 0 and "out" or "in"]
        dir[cat] = dir[cat] or {}
        dir[cat][ch] = dir[cat][ch] or {}
        dir[cat][ch][item] = e
      end
    end
  end
  return out
end

function ns.DayKey(t)
  return (date or os.date)("%Y%m%d", t)
end

-- How Coffer writes a time of day: twelve (a 12-hour clock) and realm (the realm's clock, not this
-- computer's). Options sets them from the settings page. Dates still split at local midnight
-- (DayKey): only the text follows the clock.
ns.clock = { twelve = false, realm = false }

local offsetAt, offset = nil, 0

-- Seconds to add to a time to read it on the realm's clock: from the realm's calendar time where the
-- client has it, else its hour and minute (GetGameTime, taken as the nearest within 12 hours).
-- Rounded to 15 minutes, as every zone offset is; 0 when the client says neither. Looked up at most
-- once a minute.
function ns.RealmOffset(now)
  if offsetAt and now >= offsetAt and now - offsetAt < 60 then return offset end
  local d, mk = date or os.date, time or os.time
  local x = d("*t", now)
  local secs = 0
  local cal = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
  local c = cal and cal()
  if type(c) == "table" and c.year and c.month and c.monthDay and c.hour and c.minute then
    secs = mk({ year = c.year, month = c.month, day = c.monthDay, hour = c.hour, min = c.minute, sec = x.sec,
                isdst = x.isdst }) - now
  elseif type(GetGameTime) == "function" then
    local h, m = GetGameTime()
    if type(h) == "number" and type(m) == "number" then
      local diff = (h * 60 + m) - (x.hour * 60 + x.min)
      if diff > 720 then diff = diff - 1440 elseif diff <= -720 then diff = diff + 1440 end
      secs = diff * 60
    end
  end
  offsetAt, offset = now, math.floor(secs / 900 + 0.5) * 900
  return offset
end

-- date(fmt, t) for times shown to the player: on the realm's clock when that is chosen, and on a
-- 12-hour clock %H:%M reads "9:05 PM" and %H:00 "9 PM". With localClock true the realm's offset is
-- skipped, for a calendar date that is not a time of day. In a translated language %d is the day
-- with no leading zero ("3. Mai"); English keeps "May 03".
function ns.Date(fmt, t, localClock)
  local d, now = date or os.date, (time or os.time)()
  t = t or now
  if ns.clock.realm and not localClock then t = t + ns.RealmOffset(now) end
  local function plain(s) return (s:gsub("%%", "%%%%")) end
  if ns.clock.twelve and fmt:find("%H", 1, true) then
    local h = tonumber(d("%H", t))
    local h12, ampm = tostring(h % 12 == 0 and 12 or h % 12), plain(h < 12 and ns.L("AM") or ns.L("PM"))
    local function layout(hasMinutes)
      local values = { hour = h12, ampm = ampm }
      return hasMinutes and ns.L("{hour}:%M {ampm}", values) or ns.L("{hour} {ampm}", values)
    end
    fmt = fmt:gsub("%%H:00", function() return layout(false) end)
      :gsub("%%H:%%M", function() return layout(true) end):gsub("%%H", function() return h12 end)
  end
  local translated = ns.Locale.Code() ~= nil
  if fmt:find("%b", 1, true) or (translated and fmt:find("%d", 1, true)) then
    fmt = fmt:gsub("%%(.)", function(c)
      if c == "d" and translated then return tostring(tonumber(d("%d", t))) end
      if c ~= "b" then return nil end
      local months = {
        function() return ns.L("Jan") end, function() return ns.L("Feb") end, function() return ns.L("Mar") end,
        function() return ns.L("Apr") end, function() return ns.L("May") end, function() return ns.L("Jun") end,
        function() return ns.L("Jul") end, function() return ns.L("Aug") end, function() return ns.L("Sep") end,
        function() return ns.L("Oct") end, function() return ns.L("Nov") end, function() return ns.L("Dec") end }
      local month = months[tonumber(d("%m", t))]
      return plain(month and month() or d("%b", t))
    end)
  end
  return d(fmt, t)
end

-- A session's start as shown: "Dec 19 9:05 PM", on the clock chosen. (startLabel is the old saved
-- text, for a session with no start.)
function ns.StartText(s)
  if s.start then return ns.Date(ns.L("%b %d %H:%M"), s.start) end
  return s.startLabel or ""
end

function ns.StampSession(s)
  if not s.start then return end
  s.startDay = s.startDay or ns.DayKey(s.start)
end

-- Fill a saved-variables table with defaults, keeping anything already there.
function ns.InitDB(saved)
  saved = saved or {}
  if saved.v == 1 then
    for _, s in pairs(saved.sessions or {}) do s.cash = splitCash(s.cash) end
    for _, d in pairs(saved.days or {}) do d.cash = splitCash(d.cash) end
    saved.v = 2
  end
  if saved.v == nil then saved.v = 2 end
  if saved.chars == nil then saved.chars = {} end
  if saved.alts == nil then saved.alts = {} end
  if saved.sessions == nil then saved.sessions = {} end
  if saved.days == nil then saved.days = {} end
  if saved.events == nil then saved.events = {} end
  if saved.recentPickups == nil then saved.recentPickups = {} end
  if saved.settings == nil then saved.settings = {} end
  if saved.crafts == nil then saved.crafts = {} end
  if saved.farm == nil then saved.farm = {} end
  if saved.mobs == nil then saved.mobs = {} end
  if saved.drops == nil then saved.drops = {} end
  if saved.picks == nil then saved.picks = {} end
  if saved.peers == nil then saved.peers = {} end
  if saved.hidden == nil then saved.hidden = {} end
  if saved.nextSession == nil then saved.nextSession = 1 end
  for _, s in pairs(saved.sessions) do ns.StampSession(s) end
  return saved
end
