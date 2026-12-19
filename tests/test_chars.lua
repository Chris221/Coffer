local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/Chars.lua")
load_addon(ns, "Coffer/Wealth.lua")
load_addon(ns, "Coffer/Records.lua")
load_addon(ns, "Coffer/Farm.lua")
local S, Q, C = ns.Sessions, ns.Query, ns.Chars

local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15, min = 0, sec = 0 })
local DAYKEY = ns.DayKey(NOW)

test("chars: list sorts and marks the logged-in character", function()
  local db = ns.InitDB({ chars = { Zed = {}, Amy = {}, Bob = {} } })
  eq(C.List(db, "Bob"), { { key = "Amy", current = false }, { key = "Bob", current = true },
                          { key = "Zed", current = false } })
end)

test("chars: delete refuses the logged-in and unknown characters", function()
  local db = ns.InitDB({ chars = { Main = {}, Alt = {} }, alts = { Main = true } })
  eq(C.Delete(db, "Main", "Main"), false)
  eq(C.Delete(db, "Nobody", "Main"), false)
  eq(db.chars.Main ~= nil and db.alts.Main, true)
end)

test("chars: delete removes sessions, own days, events, alt, open and transit; keeps the rest", function()
  local db = ns.InitDB({})
  local old = S.Begin(db, "Main", NOW, true, false)
  S.Record(db, old, { { t = NOW, d = 100, o = "quest", cat = "quest" } })
  local altOld = S.Begin(db, "Alt", NOW, true, false)
  S.Record(db, altOld, { { t = NOW, d = 30, o = "quest", cat = "quest" } })
  local later = NOW + 100 * DAY
  local cur = S.Begin(db, "Main", later, true, false)
  S.Begin(db, "Alt", later, true, false)
  S.Record(db, cur, { { t = later, d = 7, o = "loot", cat = "loot" } })
  S.Compact(db, later)
  db.chars.Main, db.chars.Alt = {}, {}
  db.alts.Main, db.alts.Alt = true, true
  db.transit = { Main = { [765] = {} } }
  db.transitAt = { Main = { [765] = 1 } }
  db.days["20250101"] = { cash = {}, activity = {}, active = 0, day = "20250101",
                          chars = { Main = true, Alt = true } }
  local mainDay, altDay = db.sessionDay[old.id], db.sessionDay[altOld.id]
  eq(C.Delete(db, "Main", "Alt"), true)
  eq({ db.chars.Main, db.alts.Main, db.open.Main, db.sessions[cur.id] }, {})
  eq({ db.days[mainDay], db.sessionDay[old.id], db.transit.Main, db.transitAt.Main }, {})
  truthy(db.days[altDay] and db.chars.Alt and db.alts.Alt, "Alt kept")
  eq(db.sessionDay[altOld.id], altDay)
  eq(db.days["20250101"].chars, { Main = true, Alt = true })
  eq(#db.events, 1)
  eq(db.events[1].sid, altOld.id)
  eq(Q.View(db, {}).net, 30)
end)

-- The warband bank's readings belong to the account, not to the character that read them.
test("chars: deleting a character keeps the warband bank's readings", function()
  local db = ns.InitDB({})
  local alt = S.Begin(db, "Alt", NOW, true, false)
  S.Record(db, alt, { { t = NOW + 10, d = -500, cat = "transfer", ch = "warband" } })
  ns.Wealth.Reading(db, 50000, NOW + 20)
  S.Begin(db, "Main", NOW + DAY, true, false)
  ns.Wealth.Reading(db, 60000, NOW + DAY)
  db.chars.Main, db.chars.Alt = {}, {}
  eq(C.Delete(db, "Alt", "Main"), true)
  eq(db.warbandGold, { [DAYKEY] = 50000, [ns.DayKey(NOW + DAY)] = 60000 })
end)

-- Sales logged before 2026-12-19 (no h) count where the items were picked up, so they go with the gatherer.
test("chars: credit for its pickups another character sold goes with it; the seller keeps its cash", function()
  local db = ns.InitDB({})
  local main = S.Begin(db, "Main", NOW, true, false)
  local alt = S.Begin(db, "Alt", NOW + 10, true, false)
  db.chars.Main, db.chars.Alt = {}, {}
  S.Record(db, alt, { { t = NOW + 20, cat = "vendor", ch = "vendor", d = 5, item = 765, n = 1,
                        o = "herbing", s = main.id, c = "Main", day = DAYKEY } })
  ns.Tally.Add(db.chars.Alt, 765, { o = "herbing", n = 2, s = main.id, c = "Main", day = DAYKEY })
  eq(Q.View(db, {}).earned[1].unsold, 2)
  eq(C.Delete(db, "Main", "Alt"), true)
  local v = Q.View(db, {})
  eq({ v.net, #v.earned }, { 5, 0 })
  -- A later sale of a held item counts for the seller (Sessions' existing fallback).
  S.Record(db, alt, { { t = NOW + 30, cat = "vendor", ch = "vendor", d = 5, item = 765, n = 1,
                        o = "herbing", s = main.id, c = "Main", day = DAYKEY } })
  local a = Q.View(db, { char = "Alt" })
  eq({ a.earned[1].origin, a.earned[1].copper }, { "herbing", 5 })
end)

test("chars: a sale counted where it was sold stays with the seller when the gatherer goes", function()
  local db = ns.InitDB({})
  local main = S.Begin(db, "Main", NOW, true, false)
  local alt = S.Begin(db, "Alt", NOW + 10, true, false)
  db.chars.Main, db.chars.Alt = {}, {}
  S.Record(db, alt, { { t = NOW + 20, cat = "vendor", ch = "vendor", d = 5, item = 765, n = 1,
                        o = "herbing", s = main.id, c = "Main", day = DAYKEY, h = true } })
  eq(C.Delete(db, "Main", "Alt"), true)
  local a = Q.View(db, { char = "Alt" })
  eq({ a.net, a.earned[1].origin, a.earned[1].copper }, { 5, "herbing", 5 })
end)

test("chars: deleting a character drops its sales", function()
  local db = ns.InitDB({})
  db.chars["Alt-Realm"], db.chars["Main-Realm"] = {}, {}
  db.sales = {
    { t = 1, i = 7, n = 1, d = 95, c = "Alt-Realm", sid = 1 },
    { t = 2, i = 7, n = 1, d = 95, c = "Main-Realm", sid = 2 },
    { t = 3, i = 8, n = 1, d = 95, sid = 3 },
  }
  eq(C.Delete(db, "Alt-Realm", "Main-Realm"), true)
  eq(db.sales, { { t = 2, i = 7, n = 1, d = 95, c = "Main-Realm", sid = 2 },
                 { t = 3, i = 8, n = 1, d = 95, sid = 3 } })
  local bare = ns.InitDB({})
  bare.chars["Alt-Realm"] = {}
  bare.sales = nil
  eq(C.Delete(bare, "Alt-Realm", "Main-Realm"), true)
  eq(bare.sales, nil)
end)

test("chars: deleting a character drops its saved records", function()
  local db = ns.InitDB({})
  local alt = S.Begin(db, "Alt", NOW, true, false)
  S.Record(db, alt, { { t = NOW, d = 100, o = "quest", cat = "quest" } })
  local main = S.Begin(db, "Main", NOW, true, false)
  S.Record(db, main, { { t = NOW, d = 200, o = "quest", cat = "quest" } })
  local later = NOW + 100 * DAY
  S.Begin(db, "Main", later, true, false)
  S.Begin(db, "Alt", later, true, false)
  S.Compact(db, later)
  truthy(db.records.Alt and db.records.Main, "both kept a best")
  local mainRecords = deepcopy(db.records.Main)
  db.chars.Main, db.chars.Alt = {}, {}
  eq(C.Delete(db, "Alt", "Main"), true)
  eq(db.records.Alt, nil)
  eq(db.records.Main, mainRecords)
end)

test("chars: deleting a character drops its farming tally", function()
  local db = ns.InitDB({ chars = { Main = {}, Alt = {} } })
  ns.Farm.Start("Alt", NOW - 60)
  ns.Farm.Clock(db, "Alt", "herbing", 1448, NOW)
  ns.Farm.Start("Main", NOW - 60)
  ns.Farm.Clock(db, "Main", "mining", 1448, NOW)
  local main = deepcopy(db.farm.Main)
  eq(C.Delete(db, "Alt", "Main"), true)
  eq(db.farm.Alt, nil)
  eq(db.farm.Main, main)
end)
