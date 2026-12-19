-- The Log: which entries a view shows, what each one reads as, and where it can be moved.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/UI.lua")
load_addon(ns, "Coffer/Log.lua")
_G.Coffer_OnCompartmentClick = nil  -- defined by UI.lua for the game; not needed here
local Log = ns.Log

local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15, min = 0, sec = 0 })
local MIDNIGHT = os.time({ year = 2026, month = 12, day = 10, hour = 0, min = 0, sec = 0 })

local function newdb()
  return { v = 1, chars = {}, alts = {}, sessions = {}, days = {}, events = {}, nextSession = 1 }
end

local function session(db, id, char, start)
  db.sessions[id] = { id = id, char = char, start = start, startDay = ns.DayKey(start) }
end

local function name(id) return "Item" .. id end

local function list(t)
  local out = {}
  for i, v in ipairs(t) do out[i] = v end
  return out
end

local function extend(base, ...)
  local out = list(base)
  for _, k in ipairs({ ... }) do out[#out + 1] = k end
  return out
end

test("log: entries follow the range and character, newest first", function()
  local db = newdb()
  session(db, 1, "Me-R", MIDNIGHT + 3600)
  session(db, 2, "Alt-R", MIDNIGHT + 3600)
  db.sessions[3] = { id = 3, char = "Me-R", start = NOW - 3 * DAY, startDay = ns.DayKey(NOW - 3 * DAY) }
  local a = { sid = 1, t = MIDNIGHT + 4000, d = 1, cat = "loot", ch = "coin", o = "mob" }
  local b = { sid = 1, t = MIDNIGHT + 5000, d = 2, cat = "loot", ch = "coin", o = "mob" }
  local c = { sid = 2, t = MIDNIGHT + 4500, d = 3, cat = "loot", ch = "coin", o = "mob" }
  local d = { sid = 3, t = NOW - 3 * DAY, d = 4, cat = "loot", ch = "coin", o = "mob" }
  local e = { sid = 1, t = MIDNIGHT + 5000, d = 5, cat = "loot", ch = "coin", o = "mob" }
  db.events = { a, b, c, d, e }
  local got = Log.Entries(db, { range = "today", char = "Me-R", now = NOW })
  eq(#got, 3)
  eq(got[1], e)  -- same time as b, later in the log: first
  eq(got[2], b)
  eq(got[3], a)
  eq(#Log.Entries(db, { range = "all", now = NOW }), 5)
  eq(Log.Entries(db, { range = "all", now = NOW })[5], d)
end)

test("log: an entry whose session is gone is skipped and not fixable", function()
  local db = newdb()
  session(db, 1, "Me-R", MIDNIGHT)
  local ev = { sid = 99, t = MIDNIGHT + 10, d = 50, cat = "loot", ch = "coin", o = "mob" }
  db.events = { ev }
  eq(#Log.Entries(db, { range = "all", now = NOW }), 0)
  eq(Log.Targets(db, ev), nil)
  eq(Log.Char(db, ev), nil)
end)

test("log: a sale whose picking character was deleted can't be fixed", function()
  local db = newdb()
  session(db, 1, "Me-R", MIDNIGHT)
  local ev = { sid = 1, t = MIDNIGHT + 10, d = 40, cat = "vendor", ch = "vendor", o = "herbing", est = true,
               item = 2589, n = 3, s = 7, c = "Gone-R" }
  db.events = { ev }
  eq(Log.Targets(db, ev), nil)
  -- With the pickup session still there, the same sale can be moved.
  session(db, 7, "Gone-R", MIDNIGHT - DAY)
  eq(Log.Char(db, ev), "Me-R")
  assert(Log.Targets(db, ev), "a sale with its pickup session is fixable")
end)

test("log: each kind of entry reads as it should", function()
  eq(Log.Text({ cat = "loot", ch = "coin", o = "mob", d = 120, coins = 37 }, name), "Looted coin ×37 · Mob drops")
  eq(Log.Text({ cat = "loot", ch = "coin", o = "mob", d = 120 }, name), "Looted coin · Mob drops")
  eq(Log.Text({ cat = "vendor", ch = "vendor", o = "herbing", item = 765, n = 4, d = 20 }, name),
    "Vendor sale · Item765 ×4 · Herbing")
  eq(Log.Text({ cat = "ah", ch = "ah", o = "herbing", est = true, item = 765, n = 20, d = 400 }, name),
    "AH sale · Item765 ×20 · Herbing (estimated)")
  eq(Log.Text({ cat = "quest", ch = "reward", o = "quest", d = 900 }, name), "Quest reward · Quests")
  eq(Log.Text({ cat = "craftorder", ch = "commission", o = "crafted", d = 900 }, name),
    "Crafting order commission · Crafted")
  eq(Log.Text({ cat = "mail", ch = "mail", o = "mob", d = 90, fx = { cat = "mail", ch = "mail", d = 90 } }, name),
    "Mail · Mob drops")
  eq(Log.Text({ cat = "mail", ch = "mail", d = 90 }, name), "Mail · Other income")
  eq(Log.Text({ cat = "ahdeposit", ch = "ah", d = 90 }, name), "AH deposit back · Other income")
  eq(Log.Text({ cat = "weird", d = 90 }, name), "weird · Other income")
  eq(Log.Text({ cat = "transfer", ch = "warband", d = -5000 }, name), "Transfer · Warband bank")
  eq(Log.Text({ cat = "transfer", ch = "mystery", d = 5000 }, name), "Transfer")
  eq(Log.Text({ cat = "flight", ch = "Ironforge", d = -150 }, name), "Flights · Ironforge")
  eq(Log.Text({ cat = "vendorbuy", item = 159, n = 5, d = -5 }, name), "Vendor purchases · Item159 ×5")
  eq(Log.Text({ cat = "repair", ch = "-", d = -500 }, name), "Repairs")
end)

test("log: entries with missing fields read without errors", function()
  eq(Log.Text({ cat = "vendor", ch = "vendor", o = "unknown", d = 30 }, name), "Vendor sale · Already owned")
  eq(Log.Text({ cat = "vendorbuy", item = 159, d = -5 }, name), "Vendor purchases · Item159")
  eq(Log.Text({ cat = "ah", ch = "ah", o = "unknown", d = 900 }, name), "AH sale · Already owned")
  eq(Log.Text({ cat = "ah", ch = "ah", d = 900 }, name), "AH sale")
  eq(Log.Text({ cat = "quest", d = 900 }, name), "Quest reward")
end)

test("log: targets for each kind of entry", function()
  local db = newdb()
  session(db, 1, "Me-R", MIDNIGHT)
  local function targets(ev)
    ev.sid = 1
    return Log.Targets(db, ev)
  end
  local A = Log.ACTIVITIES
  eq(targets({ cat = "vendor", ch = "vendor", o = "herbing", est = true, item = 2589, n = 1, d = 10 }),
    extend(A, "herbing*"))
  eq(targets({ cat = "vendor", ch = "vendor", o = "bought", item = 2589, n = 1, d = 10, cost = 30 }), nil)
  eq(targets({ cat = "vendor", ch = "vendor", o = "gear", item = 2589, n = 1, d = 10 }), nil)
  eq(targets({ cat = "ah", ch = "ah", o = "mob", item = 2589, n = 1, d = 10 }), A)
  eq(targets({ cat = "transfer", ch = "warband", d = -100 }), nil)
  eq(targets({ cat = "transfer", ch = "guild", d = 100 }), nil)
  eq(targets({ cat = "mail", ch = "mail", d = 100 }), extend(A, "income", "transfer"))
  eq(targets({ cat = "loot", ch = "coin", o = "mob", d = 100 }), extend(A, "income"))
  local want = {}
  for _, c in ipairs(Log.SPENT) do want[#want + 1] = "spent:" .. c end
  eq(#want, 16)
  want[#want + 1] = "transfer"
  eq(targets({ cat = "repair", ch = "-", d = -100 }), want)
  eq(targets({ cat = "transfer", ch = "player", d = -100 }), want)
  eq(targets({ cat = "transfer", ch = "player", d = 100 }), extend(A, "income", "transfer"))
  -- A spending category outside the list is still offered, so a fix can be undone.
  local odd = targets({ cat = "strange", d = -100 })
  eq(odd[#odd], "spent:strange")
  eq(#odd, 18)
  -- A sale moved elsewhere still offers its original, and the list doesn't change.
  local fixed = { sid = 1, cat = "vendor", ch = "vendor", o = "mob", item = 2589, n = 1, d = 10,
                  fx = { o = "herbing", est = true, cat = "vendor", ch = "vendor" } }
  eq(Log.Targets(db, fixed), extend(A, "herbing*"))
  -- Each call returns a list the caller may keep.
  local x, y = Log.Targets(db, fixed), Log.Targets(db, fixed)
  assert(x ~= y, "a fresh list each call")
  -- A sale whose pickup session is gone, with no folded day, has no home to credit.
  eq(targets({ cat = "vendor", ch = "vendor", o = "mob", item = 2589, n = 1, d = 10, s = 5 }), nil)
end)

test("log: current and original of a fixed entry", function()
  local ev = { o = "mob", cat = "vendor", d = 50, fx = { o = "herbing", est = true, cat = "vendor", ch = "vendor" } }
  eq(Log.Current(ev), "mob")
  eq(Log.OriginalKey(ev), "herbing*")
  assert(Log.Original(ev) == ev.fx, "the original is the saved one")
  eq(Log.Current({ o = "herbing", est = true, cat = "vendor", d = 50 }), "herbing*")
  eq(Log.Key({ cat = "transfer" }, 5), "transfer")
  eq(Log.Key({ cat = "repair" }, -5), "spent:repair")
  eq(Log.Key({ cat = "mail" }, 5), "income")
end)

local S, Q, L = ns.Sessions, ns.Query, ns.Log

local function world()
  local db = newdb()
  local s = S.Begin(db, "Me-R", NOW - 600, true, false)
  return db, s
end

local function spentOf(v, cat)
  for _, r in ipairs(v.spent) do
    if r.cat == cat then return r.copper end
  end
  return nil
end

test("log: other income fixed to an activity leaves Other income, cash unchanged", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = 500, cat = "mail" } })
  local before = Q.View(db, { range = "all", now = NOW })
  truthy(L.Fix(db, db.events[1], "mob"))
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.net, before.net); eq(v.cashIn, before.cashIn)
  eq(#v.earned, 1); eq(v.earned[1].origin, "mob"); eq(v.earned[1].copper, 500)
  eq(s.activity.income, nil); eq(s.activity.mob.mail[0], { 500, 0 })
  eq(db.events[1].fx, { cat = "mail" })
end)

test("log: other income to Transfer and back", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = 500, cat = "mail" } })
  local start = deepcopy(s)
  local before = Q.View(db, { range = "all", now = NOW })
  truthy(L.Fix(db, db.events[1], "transfer"))
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.cashIn, before.cashIn - 500)
  eq(v.transfersIn, before.transfersIn + 500)
  eq(v.net, before.net - 500)
  eq(db.events[1].cat, "transfer")
  truthy(L.Fix(db, db.events[1], "income"))
  eq(s, start)
  eq(db.events[1].fx, nil)
  eq(db.events[1].cat, "mail")
end)

test("log: spending moved to another category and to Transfer", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = -300, cat = "repair" } })
  local start = deepcopy(s)
  local before = Q.View(db, { range = "all", now = NOW })
  truthy(L.Fix(db, db.events[1], "spent:vendorbuy"))
  local v = Q.View(db, { range = "all", now = NOW })
  eq(v.net, before.net)
  eq(spentOf(v, "repair"), nil); eq(spentOf(v, "vendorbuy"), 300)
  truthy(L.Fix(db, db.events[1], "transfer"))
  v = Q.View(db, { range = "all", now = NOW })
  eq(v.net, before.net + 300)
  eq(v.transfersOut, before.transfersOut + 300)
  truthy(L.Fix(db, db.events[1], "spent:repair"))
  eq(s, start)
  eq(db.events[1].fx, nil)
end)

test("log: coin fixed to Other income and back", function()
  local db, s = world()
  S.Record(db, s, {
    { t = NOW - 100, d = 30, cat = "loot", ch = "coin", o = "mob" },
    { t = NOW - 90, d = 40, cat = "loot", ch = "coin", o = "mob" },
  })
  eq(#db.events, 1)
  local start = deepcopy(s)
  truthy(L.Fix(db, db.events[1], "income"))
  eq(s.activity.income.loot[0], { 70, 0 })
  eq(s.activity.mob, nil)
  eq(db.events[1].cat, "loot"); eq(db.events[1].ch, "coin")
  truthy(L.Fix(db, db.events[1], "mob"))
  eq(s, start)
end)

local function guessed()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = 60, cat = "vendor", ch = "vendor", item = 2589, n = 3, o = "herbing", est = true } })
  return db, s
end

test("log: a guessed sale with no pickup moves its credit and keeps its cash", function()
  local db, s = guessed()
  local start = deepcopy(s)
  local cash = deepcopy(s.cash)
  truthy(L.Fix(db, db.events[1], "mob"))
  eq(s.activity["herbing*"], nil)
  eq(s.activity.mob.vendor[2589], { 60, 3 })
  eq(s.cash, cash)
  truthy(L.Fix(db, db.events[1], "herbing*"))
  eq(db.events[1].est, true)
  eq(s, start)
end)

test("log: confirming a guess drops the mark, and the guess undoes it", function()
  local db, s = guessed()
  local start = deepcopy(s)
  eq(L.Fix(db, db.events[1], "herbing*"), false)
  truthy(L.Fix(db, db.events[1], "herbing"))
  eq(db.events[1].o, "herbing"); eq(db.events[1].est, nil)
  eq(s.activity.herbing.vendor[2589], { 60, 3 })
  truthy(db.events[1].fx)
  truthy(L.Fix(db, db.events[1], "herbing*"))
  eq(s, start)
  eq(db.events[1].fx, nil)
end)

test("log: a fix refuses targets the entry does not offer", function()
  local db, s = world()
  S.Record(db, s, {
    { t = NOW - 60, d = 100, cat = "vendor", ch = "vendor", item = 2589, n = 1, o = "bought", cost = 30 },
    { t = NOW - 50, d = -100, cat = "transfer", ch = "warband" },
    { t = NOW - 40, d = -300, cat = "repair" },
    { t = NOW - 30, d = 60, cat = "vendor", ch = "vendor", item = 2589, n = 3, o = "herbing", est = true },
  })
  local start = deepcopy(db)
  eq(L.Fix(db, db.events[1], "mob"), false)
  eq(L.Fix(db, db.events[2], "transfer"), false)
  eq(L.Fix(db, db.events[2], "spent:repair"), false)
  eq(L.Fix(db, db.events[3], "mob"), false)
  eq(L.Fix(db, db.events[3], "spent:repair"), false)
  eq(L.Fix(db, db.events[4], "income"), false)
  eq(db, start)
end)

test("log: a fixed coin entry stays a coin entry and takes no later coin", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 100, d = 30, cat = "loot", ch = "coin", o = "mob" } })
  local first = deepcopy(db.events[1])
  truthy(L.Fix(db, db.events[1], "container"))
  S.Record(db, s, { { t = NOW - 90, d = 40, cat = "loot", ch = "coin", o = "mob" } })
  eq(#db.events, 2)
  truthy(L.Fix(db, db.events[1], L.OriginalKey(db.events[1])))
  eq(db.events[1], first)
end)

test("log: a fix refuses an entry whose cash cell is gone", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = 500, cat = "mail" } })
  s.cash["in"] = {}
  local start = deepcopy(db)
  eq(L.Fix(db, db.events[1], "mob"), false)
  eq(db, start)
  -- a day key that no bucket holds (the clock moved): nothing is created either
  db.events[1].t = NOW + 3 * 86400
  start = deepcopy(db)
  eq(L.Fix(db, db.events[1], "mob"), false)
  eq(db, start)
end)

test("log: a fix refuses an entry whose activity cell holds less than the entry", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = 500, cat = "mail" } })
  s.activity.income.mail[0][1] = 200
  local start = deepcopy(db)
  eq(L.Fix(db, db.events[1], "mob"), false)
  eq(db, start)
end)
