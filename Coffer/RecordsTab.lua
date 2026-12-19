local _, ns = ...

-- The Records tab: your best session, day, reset week, gold per hour, most gold and biggest AH
-- sale, and the streaks of profitable days and reset weeks, for the picked character(s) over all
-- time, so the cards above show All time too. A record opens what it names: a session, a date or a
-- reset week (Back returns here), or the Wealth or AH Sales tab. The numbers come from Records.View; this file lays them out and reads the reset weekday
-- from the game. The window's own code stays in UI.lua.

local UI, Records = ns.UI, ns.Records

local GREY = "|cff999999"
local WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

local function dateOf(fmt, t)
  return (_G.date or os.date)(fmt, t)
end

-- "YYYYMMDD" as "Dec 15" (noon, so a clock change can't move the date).
local function dayText(day)
  local t = (_G.time or os.time)({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                                   day = tonumber(day:sub(7, 8)), hour = 12 })
  return dateOf("%b %d", t)
end

-- The last second of a "YYYYMMDD" date: where dates opened from a record end.
local function endOf(day)
  return (_G.time or os.time)({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                                day = tonumber(day:sub(7, 8)), hour = 23, min = 59, sec = 59 })
end

-- A span of dates: "Dec 15" for one, "Dec 15-21" within a month, "Nov 30-Dec 06" across months.
local function spanText(from, to)
  if from == to then return dayText(from) end
  local a, b = dayText(from), dayText(to)
  if a:sub(1, 3) == b:sub(1, 3) then b = b:sub(5) end
  return a .. "-" .. b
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
  return table.concat(parts, " · ")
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
  if x.name then parts[#parts + 1] = '"' .. x.name .. '"' end
  local detail = join(parts)
  local note = x.kept and "Click to open the session." or "Its session is in the daily totals now."
  local line = row(label, detail, nil, tipOf({ detail, note }))
  if x.kept then line.click = function() UI.OpenSession(x.id, "records") end end
  return line
end

local function streakRow(label, s, last, note)
  local right = s.played and ("current " .. s.current) or "-"
  local detail = "longest " .. s.longest
  if s.longest > 0 and s.first then detail = detail .. " · " .. spanText(s.first, last(s.last)) end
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
  local weekNote = "Weeks start on " .. WEEKDAYS[r.resetWday] .. ", the weekly reset."
  local picked = (who == "me" or who == "all") and UI.WhoLabel(who) or name(who)
  local out = { { text = "All time · " .. picked }, { text = "Records" } }
  out[#out + 1] = sessionRow("Best session", r.session, nil, all)
  if r.session then out[#out].right = UI.Coin(r.session.earned) end

  local d = r.day
  out[#out + 1] = row("Best day", d and dayText(d.day), d and UI.Coin(d.earned),
    d and tipOf({ dayText(d.day), "Click to open that date." }))
  if d then
    out[#out].click = function() UI.OpenDates("today", endOf(d.day), dayText(d.day), "records") end
  end

  local wk = r.week
  local wkDetail = wk and spanText(wk.first, wk.last)
  out[#out + 1] = row("Best week", wkDetail, wk and UI.Coin(wk.earned),
    tipOf(wk and { wkDetail, weekNote, "Click to open that week." } or { weekNote }))
  if wk then
    out[#out].click = function() UI.OpenDates("week", endOf(wk.last), wkDetail, "records") end
  end

  out[#out + 1] = sessionRow("Best gold/hour", r.rate, function(x) return UI.Duration(x.active) end, all)
  if r.rate then out[#out].right = UI.Coin(r.rate.perHour) .. "/h" end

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
    if g.warband and g.warband > 0 then goldTip[#goldTip + 1] = "Warband bank " .. UI.Coin(g.warband) end
    goldTip[#goldTip + 1] = "Click to open Wealth on All time."
  end
  out[#out + 1] = row("Most gold", g and dayText(g.day), g and UI.Coin(g.total), goldTip and tipOf(goldTip))
  if g then out[#out].click = function() UI.ShowTab("wealth", "all", "All time") end end

  local sale = r.sale
  if sale then
    local item = sale.i and sale.i ~= 0 and UI.ItemText(sale.i) or sale.nm or "Unknown item"
    local detail = item .. " ×" .. (sale.n or 0) .. " · " .. ns.Date("%b %d", sale.t)
    out[#out + 1] = row("Biggest AH sale", detail, UI.Coin(sale.d), tipOf({ detail, "Click to open AH Sales on All time." }))
    out[#out].click = function() UI.ShowTab("sales", "all", "All time") end
  else
    out[#out + 1] = row("Biggest AH sale", nil, "-")
  end

  out[#out + 1] = { text = "Streaks" }
  out[#out + 1] = streakRow("Profitable days", r.days, function(day) return day end,
    "Days when no money changed hands are skipped.")
  out[#out + 1] = streakRow("Profitable weeks", r.weeks, function(first)
    return Records.DayOf(Records.Serial(first) + 6)
  end, weekNote)
  return out
end

UI.AddTab({ key = "records", label = "Records", empty = "No records yet.", lines = lines, allTime = true })
