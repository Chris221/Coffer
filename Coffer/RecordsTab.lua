local _, ns = ...

-- The Records tab: your best session, day, reset week, gold per hour, most gold and biggest AH
-- sale, and the streaks of profitable days and reset weeks, for the picked character(s) over all
-- time, so the cards above show All time too. A record opens what it names: a session, a date or a
-- reset week (Back returns here), or the Wealth or AH Sales tab. The numbers come from Records.View; this file lays them out and reads the reset weekday
-- from the game. The window's own code stays in UI.lua.

local UI, Records = ns.UI, ns.Records
local L = ns.L

local GREY = "|cff999999"

-- The weekday names, 1 = Sunday, looked up when shown.
local function weekdayName(i)
  local names = {
    L("Sunday"), L("Monday"), L("Tuesday"), L("Wednesday"), L("Thursday"), L("Friday"), L("Saturday"),
  }
  return names[i]
end

-- A date with no time of day, on this computer's calendar: never moved by the realm clock.
local function dateOf(fmt, t)
  return ns.Date(fmt, t, true)
end

local function noon(day)
  return (_G.time or os.time)({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                                day = tonumber(day:sub(7, 8)), hour = 12 })
end

-- "YYYYMMDD" as "Dec 15" (noon, so a clock change can't move the date).
local function dayText(day)
  return dateOf(L("%b %d"), noon(day))
end

-- The last second of a "YYYYMMDD" date: where dates opened from a record end.
local function endOf(day)
  return (_G.time or os.time)({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                                day = tonumber(day:sub(7, 8)), hour = 23, min = 59, sec = 59 })
end

-- A span of dates: "Dec 15" for one, "Dec 15-21" within a month, "Nov 30-Dec 06" across months. In a
-- translated language the end day has no leading zero, like the start (ns.Date): "3.-9. Mai".
local function spanText(from, to)
  if from == to then return dayText(from) end
  if from:sub(5, 6) == to:sub(5, 6) then
    local toDay = to:sub(7, 8)
    if ns.Locale.Code() then toDay = tostring(tonumber(toDay)) end
    return dateOf(L("%b %d-{to}", { to = toDay }), noon(from))
  end
  return L("{from}-{to}", { from = dayText(from), to = dayText(to) })
end

local function name(key)
  return key:match("^[^-]+") or key
end

-- The reset weekday (1 = Sunday), read from the game each draw: its countdown, else its region.
local function resetWday(now)
  local api = ns.Events.api
  local ask = ns.Events.ask
  local dt = api.C_DateAndTime
  local seconds = dt and ask(dt.GetSecondsUntilWeeklyReset)
  local region = ask(api.GetCurrentRegion)
  return Records.ResetWday(tonumber(seconds), tonumber(region), now)
end

local function row(label, detail, right, tip, click)
  local text = label
  if detail and detail ~= "" then text = text .. "  " .. GREY .. detail .. "|r" end
  return { kind = "row", text = text, right = right or "-", tip = tip, click = click }
end

local function join(parts)
  return table.concat(parts, L(" · "))
end

local function tipOf(lines)
  return function(tooltip, line)
    tooltip:SetText((line.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
    for _, text in ipairs(lines) do tooltip:AddLine(text, 0.8, 0.8, 0.8, true) end
  end
end

-- The row of a session record: its date, `extra` (the duration of a rate), character (All characters
-- only) and name, and a click
-- that opens it while Coffer still keeps it.
local function sessionRow(label, x, extra, all)
  if not x then return row(label, nil, "-") end
  local parts = { dayText(x.day) }
  if extra then parts[#parts + 1] = extra(x) end
  if all then parts[#parts + 1] = name(x.char) end
  if x.name then parts[#parts + 1] = L('"{name}"', { name = x.name }) end
  local detail = join(parts)
  local note = x.kept and L("Click to open the session.") or L("Its session is in the daily totals now.")
  local line = row(label, detail, nil, tipOf({ detail, note }))
  if x.kept then line.click = function() UI.OpenSession(x.id, "records") end end
  return line
end

local function streakRow(label, s, last, note)
  local right = s.played and L("current {n}", { n = s.current }) or "-"
  local detail = L("longest {n}", { n = s.longest })
  if s.longest > 0 and s.first then detail = detail .. L(" · ") .. spanText(s.first, last(s.last)) end
  local lines = { detail }
  if note then lines[#lines + 1] = note end
  return row(label, detail, right, tipOf(lines))
end

local function lines(ctx)
  local clock = _G.time or os.time
  local now = clock()
  local wday = resetWday(now)
  local r = Records.View(ctx.db, { char = ctx.char, now = now, resetWday = wday })
  local all = ctx.char == nil
  local who = ctx.state.who
  local weekNote = L("Weeks start on {day}, the weekly reset.", { day = weekdayName(r.resetWday) })
  local picked = (who == "me" or who == "all") and UI.WhoLabel(who) or name(who)
  local out = { { text = L("All time · {who}", { who = picked }) }, { text = L("Records") } }
  out[#out + 1] = sessionRow(L("Best session"), r.session, nil, all)
  if r.session then out[#out].right = UI.Coin(r.session.earned) end

  local d = r.day
  out[#out + 1] = row(L("Best day"), d and dayText(d.day), d and UI.Coin(d.earned),
    d and tipOf({ dayText(d.day), L("Click to open that date.") }))
  if d then
    out[#out].click = function() UI.OpenDates("today", endOf(d.day), dayText(d.day), "records") end
  end

  local wk = r.week
  local wkDetail = wk and spanText(wk.first, wk.last)
  out[#out + 1] = row(L("Best week"), wkDetail, wk and UI.Coin(wk.earned),
    tipOf(wk and { wkDetail, weekNote, L("Click to open that week.") } or { weekNote }))
  if wk then
    out[#out].click = function() UI.OpenDates("week", endOf(wk.last), wkDetail, "records") end
  end

  out[#out + 1] = sessionRow(L("Best gold/hour"), r.rate, function(x) return UI.Duration(x.active) end, all)
  if r.rate then out[#out].right = L("{price}/h", { price = UI.Coin(r.rate.perHour) }) end

  local g = r.gold
  local goldTip
  if g then
    goldTip = { dayText(g.day) }
    if all then
      local list = {}
      for key, gold in pairs(g.byChar or {}) do list[#list + 1] = { name(key), gold } end
      table.sort(list, function(a, b)
        if a[2] ~= b[2] then return a[2] > b[2] end
        return a[1] < b[1]
      end)
      for _, c in ipairs(list) do goldTip[#goldTip + 1] = c[1] .. "  " .. UI.Coin(c[2]) end
    end
    if g.warband and g.warband > 0 then goldTip[#goldTip + 1] = L("Warband bank {price}", { price = UI.Coin(g.warband) }) end
    goldTip[#goldTip + 1] = L("Click to open Wealth on All time.")
  end
  out[#out + 1] = row(L("Most gold"), g and dayText(g.day), g and UI.Coin(g.total), goldTip and tipOf(goldTip))
  if g then out[#out].click = function() UI.ShowTab("wealth", "all", L("All time")) end end

  local sale = r.sale
  if sale then
    local item = sale.i and sale.i ~= 0 and UI.ItemText(sale.i) or sale.nm or L("Unknown item")
    local detail = L("{item} ×{n} · {date}", { item = item, n = sale.n or 0, date = dateOf(L("%b %d"), sale.t) })
    out[#out + 1] = row(L("Biggest AH sale"), detail, UI.Coin(sale.d),
      tipOf({ detail, L("Click to open AH Sales on All time.") }))
    out[#out].click = function() UI.ShowTab("sales", "all", L("All time")) end
  else
    out[#out + 1] = row(L("Biggest AH sale"), nil, "-")
  end

  out[#out + 1] = { text = L("Streaks") }
  out[#out + 1] = streakRow(L("Profitable days"), r.days, function(day) return day end,
    L("Days when no money changed hands are skipped."))
  out[#out + 1] = streakRow(L("Profitable weeks"), r.weeks, function(first)
    return Records.DayOf(Records.Serial(first) + 6)
  end, weekNote)
  return out
end

UI.AddTab({ key = "records", label = function() return L("Records") end,
            empty = function() return L("No records yet.") end, lines = lines, allTime = true })
