-- The clock for times Coffer shows: 12- or 24-hour text, and the realm's clock or this computer's.
local ns = load_addon({}, "Coffer/Core.lua")

local function at(h, m) return os.time({ year = 2026, month = 12, day = 19, hour = h, min = m, sec = 0 }) end

-- Runs fn with the realm APIs set as given (nil clears one), then puts them and the clock back.
local function withRealm(cal, game, fn)
  local savedCal, savedGame = _G.C_DateAndTime, _G.GetGameTime
  _G.C_DateAndTime, _G.GetGameTime = cal, game
  local ok, err = pcall(fn)
  _G.C_DateAndTime, _G.GetGameTime = savedCal, savedGame
  ns.clock.twelve, ns.clock.realm = false, false
  if not ok then error(err, 0) end
end

test("clock: 24-hour local by default, as Coffer always showed", function()
  eq(ns.clock, { twelve = false, realm = false })
  eq(ns.Date("%b %d %H:%M", at(21, 5)), os.date("%b %d %H:%M", at(21, 5)))
  eq(ns.Date("%H:00", at(9, 0)), "09:00")
end)

test("clock: a 12-hour clock reads 9:05 PM, 12:30 AM and noon as 12 PM", function()
  ns.clock.twelve = true
  eq(ns.Date("%H:%M", at(21, 5)), "9:05 PM")
  eq(ns.Date("%H:%M", at(0, 30)), "12:30 AM")
  eq(ns.Date("%H:%M", at(12, 0)), "12:00 PM")
  eq(ns.Date("%H:00", at(9, 0)), "9 AM")
  eq(ns.Date("%b %d %H:%M", at(21, 5)), "Dec 19 9:05 PM")
  eq(ns.Date("%b %d", at(21, 5)), "Dec 19", "a date alone is unchanged")
  ns.clock.twelve = false
end)

test("clock: the 12-hour layout is a language line, with AM and PM from rows", function()
  local L = ns.Locale
  L.add("{hour}:%M {ampm}", "a", "b", "c", "d", "e", "f", "g", "{ampm} {hour}:%M", "i")
  L.add("AM", "a", "b", "c", "d", "e", "f", "g", "上午", "i")
  L.add("PM", "a", "b", "c", "d", "e", "f", "g", "下午", "i")
  ns.clock.twelve = true
  L.Use("zhCN")
  local ok, err = pcall(function()
    eq(ns.Date("%H:%M", at(21, 5)), "下午 9:05")
    eq(ns.Date("%H:00", at(9, 0)), "9 上午")
  end)
  L.Use(nil)
  ns.clock.twelve = false
  -- the rows are shared with the tests below: take them out again
  for _, k in ipairs({ "{hour}:%M {ampm}", "AM", "PM" }) do L.Rows()[k] = nil end
  if not ok then error(err, 0) end
  eq(ns.Date("%H:%M", at(21, 5)), os.date("%H:%M", at(21, 5)))
end)

test("clock: the realm's offset from its calendar time, else its hour and minute, to 15 minutes", function()
  -- The realm's calendar says 13:00 at 10:00 here: three hours ahead.
  local cal = { GetCurrentCalendarTime = function()
    return { year = 2026, month = 12, monthDay = 19, hour = 13, minute = 0 }
  end }
  withRealm(cal, nil, function() eq(ns.RealmOffset(at(10, 0)), 3 * 3600) end)
  -- Only GetGameTime: 01:52 there at 23:50 here is two hours ahead, across midnight (122 minutes,
  -- rounded to 120).
  withRealm(nil, function() return 1, 52 end, function() eq(ns.RealmOffset(at(23, 50)), 2 * 3600) end)
  -- 22:50 there at 01:50 here: three hours behind, across midnight the other way.
  withRealm(nil, function() return 22, 50 end, function() eq(ns.RealmOffset(at(1, 50) + 86400), -3 * 3600) end)
  -- Neither: no offset.
  withRealm(nil, nil, function() eq(ns.RealmOffset(at(1, 50) + 2 * 86400), 0) end)
end)

test("clock: realm time shifts the text, and both choices combine", function()
  local function ahead()  -- the realm's clock three hours ahead of this computer's, now
    local x = os.date("*t", os.time() + 3 * 3600)
    return x.hour, x.min
  end
  withRealm(nil, ahead, function()
    ns.RealmOffset(at(0, 0) - 86400)  -- forget the last lookup
    ns.clock.realm = true
    eq(ns.Date("%b %d %H:%M", at(21, 5)), os.date("%b %d %H:%M", at(21, 5) + 3 * 3600))
    ns.clock.twelve = true
    eq(ns.Date("%H:%M", at(21, 5)), "12:05 AM")
  end)
end)

test("clock: a local-clock date ignores the realm setting, and still uses the %b and AM/PM lookups", function()
  local function ahead()
    local x = os.date("*t", os.time() + 3 * 3600)
    return x.hour, x.min
  end
  withRealm(nil, ahead, function()
    ns.RealmOffset(at(0, 0) - 86400)  -- forget the last lookup
    ns.clock.realm = true
    eq(ns.Date("%b %d", at(21, 5), true), "Dec 19", "the realm's clock would make it Dec 20")
    eq(ns.Date("%b %d", at(21, 5)), "Dec 20", "without the flag it still follows the realm")
    ns.clock.twelve = true
    eq(ns.Date("%H:%M", at(21, 5), true), "9:05 PM", "the 12-hour text applies on the local clock too")
    eq(ns.clock.realm, true, "the setting is left as it was")
  end)
end)

test("clock: a session's start follows the clock; one with no start keeps its saved text", function()
  ns.clock.twelve = true
  eq(ns.StartText({ start = at(21, 5), startLabel = "Dec 19 21:05" }), "Dec 19 9:05 PM")
  eq(ns.StartText({ startLabel = "Dec 19 21:05" }), "Dec 19 21:05")
  ns.clock.twelve = false
end)

test("date: English month names match %b for all twelve months", function()
  for m = 1, 12 do
    local t = os.time({ year = 2026, month = m, day = 15, hour = 12, min = 0, sec = 0 })
    eq(ns.Date("%b", t), os.date("%b", t))
  end
  eq(ns.Date("100%% %b", at(9, 0)), "100% Dec")
end)

test("date: %b comes from the file", function()
  ns.Locale.add("Dec", "Dez.", "d\195\169c.", "dic", "dez", "dic", "x", "x", "x", "x")
  ns.Locale.Use("deDE")
  local ok, err = pcall(function() eq(ns.Date("%d %b", at(9, 0)), "19 Dez.") end)
  ns.Locale.Use(nil)
  if not ok then error(err, 0) end
end)

test("date: AM/PM from the file", function()
  ns.Locale.add("PM", "nachm.", "x", "x", "x", "x", "x", "x", "x", "x")
  ns.Locale.Use("deDE")
  ns.clock.twelve = true
  local ok, err = pcall(function() eq(ns.Date("%H:%M", at(21, 5)), "9:05 nachm.") end)
  ns.Locale.Use(nil)
  ns.clock.twelve = false
  if not ok then error(err, 0) end
end)

test("date: a % in a translated month or AM/PM stays literal", function()
  ns.Locale.add("Dec", "D%ez", "x", "x", "x", "x", "x", "x", "x", "x")
  ns.Locale.Use("deDE")
  local ok, err = pcall(function() eq(ns.Date("%b", at(9, 0)), "D%ez") end)
  ns.Locale.Use(nil)
  if not ok then error(err, 0) end
end)
