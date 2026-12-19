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
