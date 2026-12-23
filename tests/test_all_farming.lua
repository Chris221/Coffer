-- All farming: the five farming activities as one, with time spent on two at once counted once.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
for _, f in ipairs({ "Sessions", "Query", "Sales", "Wealth", "Chars", "Records", "Farm", "Board", "Share", "Alts", "Log" }) do
  load_addon(ns, "Coffer/" .. f .. ".lua")
end
local F, S, B = ns.Farm, ns.Sessions, ns.Board

local T = os.time({ year = 2026, month = 12, day = 15, hour = 12 })
local function newdb() return ns.InitDB({ chars = { ["Ann-R"] = {}, ["Bob-R"] = {} } }) end
local function sum(db, now) return F.Summary(db, "Ann-R", now or T) end
-- Runs { seconds after T, activity, zone (Felwood when left out) } through the clock, started at T.
local function run(db, ticks, start)
  F.Start("Ann-R", start or T)
  for _, k in ipairs(ticks) do F.Clock(db, "Ann-R", k[2], k[3] or 1448, T + k[1]) end
end

test("all farming: one activity alone is the same as that activity", function()
  local db = newdb()
  run(db, { { 60, "herbing" }, { 200, "herbing" }, { 900, "herbing" } })
  local acts = sum(db)
  eq(acts.all, acts.herbing)
  eq(acts.all.sec, 500)
end)

test("all farming: killing and skinning at once counts the time once", function()
  local db = newdb()
  local ticks = {}
  for i = 0, 4 do
    ticks[#ticks + 1] = { i * 60, "mob" }
    ticks[#ticks + 1] = { i * 60 + 3, "skinning" }
  end
  run(db, ticks)
  local acts = sum(db)
  eq({ acts.mob.sec, acts.skinning.sec }, { 240, 243 })
  eq(acts.all.sec, 243)
  eq(acts.all.zones[1448].sec, 243)
end)

test("all farming: a chest between two kinds of farming costs no time", function()
  local db = newdb()
  run(db, { { 60, "mob" }, { 100, "container" }, { 130, "herbing" }, { 160, "mob" } })
  local acts = sum(db)
  eq({ acts.mob.sec, acts.herbing.sec }, { 160, 30 })
  eq(acts.all.sec, 160)
end)

test("all farming: a break over 5 minutes adds only the 5-minute lead-in", function()
  local db = newdb()
  run(db, { { 60, "herbing" }, { 100, "mob" }, { 2000, "herbing" } })
  eq(sum(db).all.sec, 400)
end)

test("all farming: with no login time and nothing before it, the first pickup adds nothing", function()
  local db = newdb()
  F.Clock(db, "Dot-R", "mob", 1448, T)
  eq(F.Summary(db, "Dot-R", T).all.sec, 0)
  F.Clock(db, "Dot-R", "herbing", 1448, T + 30)
  eq(F.Summary(db, "Dot-R", T).all.sec, 30)
end)

test("all farming: a pickup earlier than the last adds nothing", function()
  local db = newdb()
  run(db, { { 100, "herbing" }, { 50, "mob" } })
  eq(sum(db).all.sec, 100)
end)

test("all farming: pickpocketing is part of the mob run here too", function()
  local db = newdb()
  run(db, { { 60, "pickpocket" }, { 90, "mob" }, { 100, "skinning" } })
  eq(sum(db).all.sec, 100)
end)

test("all farming: each stretch lands in the zone of the pickup that ends it", function()
  local db = newdb()
  run(db, { { 60, "herbing", 1448 }, { 100, "mob", 1440 }, { 160, "herbing", 1440 } })
  local all = sum(db).all
  eq(all.sec, 160)
  eq({ all.zones[1448].sec, all.zones[1440].sec }, { 60, 100 })
end)

test("all farming: a run over midnight counts once, across both dates", function()
  local db = newdb()
  local late = os.time({ year = 2026, month = 12, day = 15, hour = 23, min = 58 })
  F.Start("Ann-R", late)
  F.Clock(db, "Ann-R", "herbing", 1448, late + 60)
  F.Clock(db, "Ann-R", "mob", 1448, late + 100)
  F.Clock(db, "Ann-R", "herbing", 1448, late + 240)
  eq(sum(db, late + 240).all.sec, 240)
end)

-- A chest between two activities can make it more than them added up: like one activity on its own, All
-- farming counts the whole stretch between two pickups, where each activity has only its lead-in.
test("all farming: a chest between two activities leaves no hole", function()
  local db = newdb()
  run(db, { { 0, "herbing" }, { 200, "container" }, { 240, "mob" } })
  local acts = sum(db)
  eq({ acts.herbing.sec, acts.mob.sec, acts.all.sec }, { 0, 40, 240 })
end)

test("all farming: over any run it is at least each activity, and without chests at most them added up", function()
  local farmed = { "herbing", "mining", "skinning", "fishing", "mob" }
  local withChests = { "herbing", "mining", "skinning", "fishing", "mob", "container" }
  local seed = 7
  local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return math.floor(seed / 65536) % n + 1 end
  for n = 1, 60 do
    local kinds = n % 2 == 0 and farmed or withChests
    local db, ticks, at = newdb(), {}, 0
    for i = 1, 40 do
      at = at + rnd(rnd(4) == 1 and 900 or 120)
      ticks[i] = { at, kinds[rnd(#kinds)], 1440 + rnd(3) }
    end
    run(db, ticks)
    local acts, most, added, zones = sum(db), 0, 0, 0
    for _, o in ipairs(F.ORDER) do
      local sec = acts[o] and acts[o].sec or 0
      most, added = math.max(most, sec), added + sec
    end
    truthy(acts.all.sec >= most, acts.all.sec .. " under one activity's " .. most)
    if kinds == farmed then truthy(acts.all.sec <= added, acts.all.sec .. " over their sum " .. added) end
    for _, z in pairs(acts.all.zones) do
      truthy(z.sec >= 0, "a zone below zero")
      zones = zones + z.sec
    end
    eq(zones, acts.all.sec)
  end
end)

test("all farming: dates from before this version add the activities up", function()
  local db = newdb()
  db.farm["Ann-R"] = { ["20261214"] = { mob = { [1448] = { 600, 900 } }, herbing = { [1448] = { 300, 50 }, [1440] = { 60, 5 } } } }
  local all = sum(db).all
  eq({ all.sec, all.cu }, { 960, 955 })
  eq(all.zones, { [1448] = { sec = 900, cu = 950 }, [1440] = { sec = 60, cu = 5 } })
end)

test("all farming: gold is every activity's, and a sale undone comes off", function()
  local db = newdb()
  run(db, { { 60, "herbing" }, { 90, "mob" } })
  local s = S.Begin(db, "Ann-R", T, true, false)
  S.Record(db, s, {
    { t = T + 100, d = 37, cat = "loot", ch = "coin", o = "mob", s = s.id, z = 1448 },
    { t = T + 200, d = 150, cat = "vendor", ch = "vendor", item = 765, n = 10, o = "herbing", h = true, c = "Ann-R",
      s = s.id, z = 1448 },
  })
  eq(sum(db).all.cu, 187)
  F.Credit(db, s, { t = T + 200, d = 150, item = 765, o = "herbing", c = "Ann-R", s = s.id, z = 1448 }, -1)
  eq(sum(db).all.cu, 37)
end)

test("all farming: a summary holds the activities and All farming, nothing else", function()
  local db = newdb()
  run(db, { { 60, "mob" }, { 70, "herbing" }, { 90, "mob" } })
  local names = {}
  for o in pairs(sum(db)) do names[#names + 1] = o end
  table.sort(names)
  eq(names, { "all", "herbing", "mob" })
  eq(F.Summary(db, "Bob-R", T), {})
  eq(F.For("all"), nil)
end)

test("all farming: characters rank by it", function()
  local db = newdb()
  db.farm["Ann-R"] = { ["20261215"] = { mob = { [1448] = { 1800, 900 } }, herbing = { [1448] = { 1800, 900 } } } }
  db.farm["Bob-R"] = { ["20261215"] = { mob = { [1440] = { 3600, 3000 } } } }
  local ranked = B.Rows(B.Own(db, T, "Ann-R"), F.ALL)
  eq({ ranked[1].entry.name, ranked[1].perHour, ranked[1].zone }, { "Bob", 3000, 1440 })
  eq({ ranked[2].entry.name, ranked[2].perHour, ranked[2].sec }, { "Ann", 1800, 3600 })
end)

test("all farming: what is shared does not change", function()
  local db = newdb()
  run(db, { { 60, "mob" }, { 70, "herbing" }, { 90, "mob" }, { 120, "skinning" } })
  local with = ns.Share.Encode(ns.Share.Payload(db, T, "Ann-R"))
  for _, day in pairs(db.farm["Ann-R"]) do
    truthy(day[F.OVERLAP], "the overlap is saved")
    day[F.OVERLAP] = nil
  end
  eq(with, ns.Share.Encode(ns.Share.Payload(db, T, "Ann-R")))
end)
