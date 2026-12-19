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

-- A sale counted where it was sold (h) lives in its own session: moving it needs no pickup home.
test("log: a sale counted where it was sold moves within its own session, pickup session or not", function()
  local db = ns.InitDB({})
  local cur = ns.Sessions.Begin(db, "Me-R", NOW - 600, true, false)
  ns.Sessions.Record(db, cur, { { t = NOW - 300, d = 40, cat = "vendor", ch = "vendor", o = "herbing", est = true,
                                  item = 2589, n = 3, s = 7, c = "Gone-R", h = true } })
  eq(cur.activity["herbing*"].vendor[2589], { 40, 3 })
  local ev = db.events[1]
  assert(Log.Targets(db, ev), "fixable with its pickup session gone")
  Log.Fix(db, ev, "mob")
  eq(cur.activity["herbing*"], nil)
  eq(cur.activity.mob.vendor[2589], { 40, 3 })
end)

-- Sales logged before 2026-12-19 carry no h and count where their items were picked up.
local function oldSales()
  local db = ns.InitDB({})
  local S = ns.Sessions
  local old = S.Begin(db, "Me-R", NOW - 2 * DAY, true, false)
  local cur = S.Begin(db, "Me-R", NOW - 600, true, false)
  S.Record(db, cur, {
    { t = NOW - 300, d = 1669, cat = "vendor", ch = "vendor", o = "crafted", item = 4051, n = 1, s = old.id },
    { t = NOW - 200, d = 5, cat = "vendor", ch = "vendor", o = "bought", item = 159, n = 5, s = old.id,
      cost = 23, profit = -18 },
    { t = NOW - 100, d = 40, cat = "ah", ch = "ah", o = "herbing", item = 765, n = 4, s = cur.id },
  })
  return db, old, cur
end

test("log: older sales move once to the session they were sold in, with their cost and price", function()
  local db, old, cur = oldSales()
  eq(old.activity.crafted.vendor[4051], { 1669, 1 })
  eq(old.activity.bought.vendor[159].k, { n = 5, c = 23, g = 5 })
  eq(Log.MoveOldSales(db), 2, "the sale picked up in its own session stays put")
  eq({ old.activity.crafted, old.activity.bought }, { nil, nil })
  eq(cur.activity.crafted.vendor[4051], { 1669, 1 })
  local water = cur.activity.bought.vendor[159]
  eq({ water[1], water[2], water.k, water.p }, { -18, 5, { n = 5, c = 23, g = 5 }, { [1] = 5 } })
  eq(cur.activity.herbing.ah[765], { 40, 4 })
  eq({ db.events[1].h, db.events[2].h, db.events[3].h }, { true, true, true })
  eq(db.events[1].s, old.id, "it still says where it was picked up")
  eq(Log.MoveOldSales(db), 0, "once")
  eq(cur.activity.crafted.vendor[4051], { 1669, 1 })
end)

test("log: an older sale filed under another activity moves under it, and undoes to where it was sold", function()
  local db, old, cur = oldSales()
  assert(Log.Fix(db, db.events[1], "mob"))
  eq(old.activity.mob.vendor[4051], { 1669, 1 })
  eq(Log.MoveOldSales(db), 2)
  eq({ old.activity.mob, cur.activity.mob.vendor[4051] }, { nil, { 1669, 1 } })
  assert(Log.Fix(db, db.events[1], Log.OriginalKey(db.events[1])))
  eq({ cur.activity.mob, cur.activity.crafted.vendor[4051] }, { nil, { 1669, 1 } })
end)

test("log: an older sale whose pickup session is gone, its credit with it, stays as it is", function()
  local db, old, cur = oldSales()
  db.sessions[old.id] = nil
  eq(Log.MoveOldSales(db), 0)
  eq({ db.events[1].h, db.events[2].h, db.events[3].h }, { nil, nil, true })
  eq({ cur.activity.crafted, cur.activity.bought }, { nil, nil }, "nothing comes back twice")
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
  eq(Log.Text({ t = 1, d = 95, cat = "ah", ch = "ah", n = 2, o = "unknown", nm = "Mystery" }, name), "AH sale · Mystery ×2 · " .. ns.Labels.Origin("unknown"))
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

-- Two characters; pickup 1 was Me-R's session 1. Sale 1 is logged in Me-R's session, sale 2 in
-- Alt-R's, both of the same guessed herbing pickup, so both credit session 1.
local DAY1 = ns.DayKey(NOW - 600)

local function held(o, est, n, extra)
  local e = { o = o, est = est, n = n, s = 1, day = DAY1, c = "Me-R" }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end

local function pickupWorld()
  local db = newdb()
  local me = S.Begin(db, "Me-R", NOW - 600, true, false)
  local alt = S.Begin(db, "Alt-R", NOW - 500, true, false)
  local function sale(session, t, d, n)
    return { t = t, d = d, cat = "vendor", ch = "vendor", item = 2589, n = n, o = "herbing", est = true,
             s = 1, day = DAY1, c = "Me-R" }
  end
  S.Record(db, me, { sale(me, NOW - 100, 60, 3) })
  S.Record(db, alt, { sale(alt, NOW - 90, 40, 2) })
  db.chars["Me-R"] = { tally = {
    bags = { [2589] = { held("herbing", true, 2), held("mob", nil, 1), held("herbing", true, 4, { s = 2 }) } },
    listed = { [2589] = { name = "Peacebloom", entries = { held("herbing", true, 3, { p = 50 }) } } },
  } }
  db.chars["Alt-R"] = { tally = { bags = {}, listed = {} } }
  db.transit = { ["Alt-R"] = { [2589] = { held("herbing", true, 5) } } }
  db.warband = { [2589] = { held("herbing", true, 6) } }
  return db, me, alt
end

local function holdings(db)
  return deepcopy({ sessions = db.sessions, chars = db.chars, transit = db.transit, warband = db.warband })
end

test("log: a fixed sale moves its pickup's other sales and held units everywhere", function()
  local db, me = pickupWorld()
  eq(me.activity["herbing*"].vendor[2589], { 100, 5 })
  local events, heldList = L.Batch(db, db.events[1])
  eq(#events, 2)
  eq(events[1], db.events[1])
  eq(#heldList, 4)
  truthy(L.Fix(db, db.events[1], "mob"))
  eq(me.activity["herbing*"], nil)
  eq(me.activity.mob.vendor[2589], { 100, 5 })
  eq(db.events[2].o, "mob"); eq(db.events[2].est, nil)
  eq(db.events[2].fx, { o = "herbing", est = true, cat = "vendor", ch = "vendor" })
  local fx = { o = "herbing", est = true }
  local bags = db.chars["Me-R"].tally.bags[2589]
  eq(bags[1].o, "mob"); eq(bags[1].est, nil); eq(bags[1].fx, fx)
  eq(bags[2], held("mob", nil, 1))
  eq(bags[3], held("herbing", true, 4, { s = 2 }))
  local l = db.chars["Me-R"].tally.listed[2589].entries[1]
  eq(l.o, "mob"); eq(l.est, nil); eq(l.fx, fx); eq(l.p, 50)
  local t = db.transit["Alt-R"][2589][1]
  eq(t.o, "mob"); eq(t.est, nil); eq(t.fx, fx)
  local w = db.warband[2589][1]
  eq(w.o, "mob"); eq(w.est, nil); eq(w.fx, fx)
end)

test("log: undo moves back only the fixed entries", function()
  local db = pickupWorld()
  local before = holdings(db)
  local events = deepcopy(db.events)
  truthy(L.Fix(db, db.events[1], "mob"))
  truthy(L.Fix(db, db.events[1], "herbing*"))
  eq(holdings(db), before)
  eq(db.events, events)
  eq(db.chars["Me-R"].tally.bags[2589][2], held("mob", nil, 1))
  eq(db.chars["Me-R"].tally.bags[2589][2].fx, nil)
end)

test("log: a batch fix is all or nothing", function()
  local db, me = pickupWorld()
  -- the shared credit cell holds less than both sales together, more than either
  me.activity["herbing*"].vendor[2589] = { 70, 4 }
  local start = deepcopy(db)
  eq(L.Fix(db, db.events[1], "mob"), false)
  eq(db, start)
  eq(L.Fix(db, db.events[2], "mob"), false)
  eq(db, start)
end)

test("log: an untraced sale moves that character's untraced units and sales only", function()
  local db = newdb()
  local me1 = S.Begin(db, "Me-R", NOW - 900, true, false)
  me1["end"] = NOW - 800; db.open["Me-R"] = nil
  local me2 = S.Begin(db, "Me-R", NOW - 600, true, false)
  local alt = S.Begin(db, "Alt-R", NOW - 500, true, false)
  local function sale(t, d, n)
    return { t = t, d = d, cat = "vendor", ch = "vendor", item = 2589, n = n, o = "unknown", est = true }
  end
  S.Record(db, me1, { sale(NOW - 850, 30, 1) })
  S.Record(db, me2, { sale(NOW - 100, 60, 3) })
  S.Record(db, alt, { sale(NOW - 90, 40, 2) })
  local function bare(n) return { o = "unknown", est = true, n = n } end
  db.chars["Me-R"] = { tally = { bags = { [2589] = { bare(2) } },
    listed = { [2589] = { name = "P", entries = { bare(3) } } } } }
  db.chars["Alt-R"] = { tally = { bags = { [2589] = { bare(4) } }, listed = {} } }
  db.transit = { ["Alt-R"] = { [2589] = { bare(5) } } }
  db.warband = { [2589] = { bare(6) } }
  local altBefore = deepcopy(db.chars["Alt-R"])
  local altSession = deepcopy(alt)
  truthy(L.Fix(db, db.events[1], "mob"))
  eq(me1.activity.mob.vendor[2589], { 30, 1 }); eq(me1.activity["unknown*"], nil)
  eq(me2.activity.mob.vendor[2589], { 60, 3 }); eq(me2.activity["unknown*"], nil)
  local fx = { o = "unknown", est = true }
  local m = db.chars["Me-R"].tally
  eq(m.bags[2589][1], { o = "mob", n = 2, fx = fx })
  eq(m.listed[2589].entries[1], { o = "mob", n = 3, fx = fx })
  eq(db.chars["Alt-R"], altBefore)
  eq(alt, altSession)
  eq(db.transit["Alt-R"][2589][1], bare(5))
  eq(db.warband[2589][1], bare(6))
  eq(db.events[3].o, "unknown")
  truthy(L.Fix(db, db.events[1], "unknown*"))
  eq(m.bags[2589][1], bare(2))
  eq(me2.activity["unknown*"].vendor[2589], { 60, 3 })
end)

test("log: a sale whose pickup session was folded is fixed in the daily totals", function()
  local db = newdb()
  local p = S.Begin(db, "Me-R", NOW - 100 * DAY, true, false)
  p["end"] = NOW - 100 * DAY + 3600; db.open["Me-R"] = nil
  local day = p.startDay
  S.Compact(db, NOW)
  eq(db.sessions[1], nil)
  local me = S.Begin(db, "Me-R", NOW - 600, true, false)
  S.Record(db, me, { { t = NOW - 100, d = 60, cat = "vendor", ch = "vendor", item = 2589, n = 3,
    o = "herbing", est = true, s = 1, day = day, c = "Me-R" } })
  local key = day .. ":Me-R"
  eq(db.days[key].activity["herbing*"].vendor[2589], { 60, 3 })
  local start = deepcopy(db)
  truthy(L.Fix(db, db.events[1], "mob"))
  eq(db.days[key].activity.mob.vendor[2589], { 60, 3 })
  eq(db.days[key].activity["herbing*"], nil)
  truthy(L.Fix(db, db.events[1], "herbing*"))
  eq(db, start)
end)

test("log: a transfer in reads right after each fix", function()
  local db, s = world()
  S.Record(db, s, { { t = NOW - 60, d = 500, cat = "transfer" } })
  local ev = db.events[1]
  local start = deepcopy(s)
  eq(Log.Text(ev, name), "Transfer")
  eq(s.cash["in"].transfer ~= nil, true)
  truthy(L.Fix(db, ev, "income"))
  eq(Log.Text(ev, name), "Transfer · Other income")
  eq(s.cash["in"].transfer, nil)
  eq(s.cash["in"].other["-"][0], { 500, 0 })
  eq(s.activity.income.other[0], { 500, 0 })
  truthy(L.Fix(db, ev, "mob"))
  eq(Log.Text(ev, name), "Transfer · Mob drops")
  eq(s.cash["in"].other["-"][0], { 500, 0 })
  eq(s.activity.income, nil)
  eq(s.activity.mob.other[0], { 500, 0 })
  truthy(L.Fix(db, ev, "transfer"))
  eq(Log.Text(ev, name), "Transfer")
  eq(s, start)
end)

test("log: coin, quest and commission moved to Other income keep saying where", function()
  local db = newdb()
  session(db, 1, "Me-R", MIDNIGHT)
  local function fixed(ev) ev.fx = { o = ev.o, cat = ev.cat, ch = ev.ch }; ev.o = nil; return ev end
  eq(Log.Text(fixed({ cat = "loot", ch = "coin", o = "mob", d = 120, coins = 2 }), name),
    "Looted coin ×2 · Other income")
  eq(Log.Text(fixed({ cat = "quest", ch = "reward", o = "quest", d = 900 }), name), "Quest reward · Other income")
  eq(Log.Text(fixed({ cat = "craftorder", ch = "commission", o = "crafted", d = 900 }), name),
    "Crafting order commission · Other income")
end)

test("log: Entries is newest first even when the log is out of time order", function()
  local db = newdb()
  session(db, 1, "Me-R", MIDNIGHT)
  local function coin(t, d) return { sid = 1, t = t, d = d, cat = "loot", ch = "coin", o = "mob" } end
  local a, b, c, d = coin(MIDNIGHT + 500, 1), coin(MIDNIGHT + 100, 2), coin(MIDNIGHT + 500, 3), coin(MIDNIGHT + 300, 4)
  db.events = { a, b, c, d }
  local got = Log.Entries(db, { range = "all", now = NOW })
  eq(got, { c, a, d, b })
  got = Log.Entries(db, { range = "today", now = NOW })
  eq(got, { c, a, d, b })
  db.events = { b, d, a, c }  -- already in time order: reversed, ties later first
  eq(Log.Entries(db, { range = "all", now = NOW }), { c, a, d, b })
end)

-- A crafted sale whose cost is pending is fixable; held units whose cost is known stay put.
test("log: a held crafted unit with a known cost is left out of a pending sale's batch", function()
  local db = newdb()
  local me = S.Begin(db, "Me-R", NOW - 600, true, false)
  S.Record(db, me, { { t = NOW - 100, d = 800, cat = "vendor", ch = "vendor", item = 2589, n = 2,
    o = "crafted", mp = true, s = 1, day = DAY1, c = "Me-R" } })
  local pending = held("crafted", nil, 1, { mp = true })
  local known = held("crafted", nil, 2, { mc = 100 })
  local priced = held("crafted", nil, 1, { cost = 40 })
  db.chars["Me-R"] = { tally = { bags = { [2589] = { pending, known, priced } }, listed = {} } }
  local before = holdings(db)
  local events, heldList = L.Batch(db, db.events[1])
  eq(#events, 1)
  eq(#heldList, 1)
  eq(heldList[1], pending)
  truthy(L.Fix(db, db.events[1], "mob"))
  eq(pending.o, "mob")
  eq(known.o, "crafted"); eq(known.fx, nil)
  eq(priced.o, "crafted"); eq(priced.fx, nil)
  truthy(L.Fix(db, db.events[1], "crafted"))
  eq(holdings(db), before)
end)
