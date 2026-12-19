-- Farm: the per-activity clock by zone, credit back to the pickup's date and zone, pruning and sums.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/Sales.lua")
load_addon(ns, "Coffer/Wealth.lua")
load_addon(ns, "Coffer/Records.lua")
load_addon(ns, "Coffer/Farm.lua")
local F, S = ns.Farm, ns.Sessions

local T = os.time({ year = 2026, month = 12, day = 15, hour = 12 })
local DAY = 86400
local function newdb() return ns.InitDB({ chars = { ["Ann-R"] = {}, ["Bob-R"] = {} } }) end

local MAPS = {
  [1448] = { mapID = 1448, name = "Felwood", mapType = 3, parentMapID = 1414 },
  [9001] = { mapID = 9001, name = "Shadow Hold", mapType = 5, parentMapID = 1448 },
  [9002] = { mapID = 9002, name = "Shadow Hold Depths", mapType = 5, parentMapID = 9001 },
  [291] = { mapID = 291, name = "The Deadmines", mapType = 4, parentMapID = 52 },
  [292] = { mapID = 292, name = "The Deadmines", mapType = 4, parentMapID = 52 },
}
local CMAP = {
  GetMapInfo = function(id) return MAPS[id] end,
  GetMapGroupID = function(id) return (id == 291 or id == 292) and 7 or nil end,
  GetMapGroupMembersInfo = function(g) if g == 7 then return { { mapID = 292 }, { mapID = 291 } } end end,
}

-- A sale of herbs picked by Ann on 15 Dec in zone 1448, sold the next day, shaped as Money.Attribute makes it.
local function sale(extra)
  local rec = { t = T + DAY, d = 150, cat = "vendor", ch = "vendor", item = 765, n = 10, o = "herbing",
                h = true, c = "Ann-R", z = 1448 }
  for k, v in pairs(extra or {}) do rec[k] = v end
  return rec
end

test("farm: a cave counts as its zone, a dungeon's floors as one place", function()
  eq(F.ZoneOf(9002, CMAP), 1448)
  eq(F.ZoneOf(9001, CMAP), 1448)
  eq(F.ZoneOf(292, CMAP), 291)
  eq(F.ZoneOf(291, CMAP), 291)
  eq(F.ZoneOf(1448, CMAP), 1448)
  eq(F.ZoneOf(nil, CMAP), 0)
  eq(F.ZoneOf(1448, {}), 1448)
  eq(F.ZoneOf(777, CMAP), 777)
end)

test("farm: pickups of one activity within 5 minutes add the time between them", function()
  local db = newdb()
  F.Start("Ann-R", T)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 60), 60)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 180), 120)
  eq(db.farm["Ann-R"]["20261215"].herbing[1448], { 180, 0 })
end)

test("farm: a gap over 5 minutes adds only the lead-in, capped at 5 minutes", function()
  local db = newdb()
  F.Start("Ann-R", T)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T), 0)
  eq(F.Clock(db, "Ann-R", "mob", 1448, T + 300), 300)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 360), 60)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 2000), 300)
end)

test("farm: killing and skinning both count the time", function()
  local db = newdb()
  F.Start("Ann-R", T)
  for i = 0, 4 do
    F.Clock(db, "Ann-R", "mob", 1448, T + i * 60)
    F.Clock(db, "Ann-R", "skinning", 1448, T + i * 60 + 3)
  end
  local day = db.farm["Ann-R"]["20261215"]
  eq(day.mob[1448][1], 240)
  eq(day.skinning[1448][1], 243)
end)

test("farm: pickups off the board add no time but count as the previous pickup", function()
  local db = newdb()
  F.Start("Ann-R", T)
  eq(F.Clock(db, "Ann-R", "container", nil, T + 100), 0)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 160), 60)
  eq(db.farm["Ann-R"]["20261215"].container, nil)
end)

test("farm: the time lands in the zone and on the date of the pickup that adds it", function()
  local db = newdb()
  local late = os.time({ year = 2026, month = 12, day = 15, hour = 23, min = 58 })
  F.Start("Ann-R", late - 60)
  F.Clock(db, "Ann-R", "fishing", 1448, late)
  F.Clock(db, "Ann-R", "fishing", 1440, late + 240)
  eq(db.farm["Ann-R"]["20261215"].fishing[1448], { 60, 0 })
  eq(db.farm["Ann-R"]["20261216"].fishing[1440], { 240, 0 })
end)

test("farm: a pickup earlier than the last adds nothing", function()
  local db = newdb()
  F.Start("Ann-R", T)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 100), 100)
  eq(F.Clock(db, "Ann-R", "herbing", 1448, T + 50), 0)
end)

test("farm: without Start the first pickup gets no lead-in", function()
  local db = newdb()
  eq(F.Clock(db, "Ann-R", "mining", 1448, T), 0)
end)

test("farm: a sale credits the picker on the pickup date, in the pickup zone", function()
  local db = newdb()
  local s = S.Begin(db, "Ann-R", T, true, false)
  local s2 = S.Begin(db, "Ann-R", T + DAY, true, false)
  S.Record(db, s2, { sale({ s = s.id }) })
  eq(db.farm["Ann-R"]["20261215"].herbing[1448], { 0, 150 })
  S.Record(db, s2, { sale({ s = s.id, day = "20261216" }) })
  eq(db.farm["Ann-R"]["20261216"].herbing[1448], { 0, 150 })
  local b = S.Begin(db, "Bob-R", T + DAY, true, false)
  S.Record(db, b, { sale({ s = s.id, c = "Bob-R" }) })
  eq(db.farm["Bob-R"]["20261215"].herbing[1448], { 0, 150 })
end)

test("farm: guesses, other activities and items from before this version credit nothing", function()
  local variants = {
    { est = true },
    { z = false },
    { o = "bought", cost = 100, profit = 50 },
    { o = "container" },
  }
  for i, v in ipairs(variants) do
    local db = newdb()
    local s = S.Begin(db, "Ann-R", T, true, false)
    local s2 = S.Begin(db, "Ann-R", T + DAY, true, false)
    local rec = sale({ s = s.id })
    for k, val in pairs(v) do rec[k] = val end
    if v.z == false then rec.z = nil end
    S.Record(db, s2, { rec })
    truthy(next(db.farm) == nil, "variant " .. i .. " credited")
  end
end)

test("farm: a pickup older than the window credits nothing", function()
  local db = newdb()
  local s = S.Begin(db, "Ann-R", T, true, false)
  local s2 = S.Begin(db, "Ann-R", T + 31 * DAY, true, false)
  S.Record(db, s2, { sale({ s = s.id, t = T + 31 * DAY, day = "20261215" }) })
  truthy(next(db.farm) == nil, "credited")
end)

test("farm: credit for a deleted character is dropped", function()
  local db = newdb()
  db.chars["Bob-R"] = nil
  local s = S.Begin(db, "Ann-R", T, true, false)
  local s2 = S.Begin(db, "Ann-R", T + DAY, true, false)
  S.Record(db, s2, { sale({ s = s.id, c = "Bob-R" }) })
  eq(db.farm["Bob-R"], nil)
end)

test("farm: looted coin credits at once, in its zone", function()
  local db = newdb()
  local s = S.Begin(db, "Ann-R", T, true, false)
  S.Record(db, s, { { t = T + 30, d = 37, cat = "loot", ch = "coin", o = "mob", s = s.id, z = 1448 } })
  eq(db.farm["Ann-R"]["20261215"].mob[1448], { 0, 37 })
end)

test("farm: prune drops dates before the window and empty characters", function()
  local db = newdb()
  for _, t in ipairs({ T - 40 * DAY, T - 10 * DAY }) do
    F.Start("Ann-R", t - 60)
    F.Clock(db, "Ann-R", "herbing", 1448, t)
  end
  F.Start("Bob-R", T - 40 * DAY - 60)
  F.Clock(db, "Bob-R", "herbing", 1448, T - 40 * DAY)
  F.Prune(db, T)
  local keys = {}
  for day in pairs(db.farm["Ann-R"]) do keys[#keys + 1] = day end
  eq(keys, { ns.DayKey(T - 10 * DAY) })
  eq(db.farm["Bob-R"], nil)
end)

test("farm: the summary adds up the window by activity and zone", function()
  local db = newdb()
  local function clock(t, z, secs)
    F.Start("Ann-R", t - secs)
    F.Clock(db, "Ann-R", "herbing", z, t)
  end
  clock(T, 1448, 180)
  clock(T - 5 * DAY, 1440, 300)
  clock(T - 40 * DAY, 1448, 300)
  local s = S.Begin(db, "Ann-R", T, true, false)
  S.Record(db, s, { sale({ t = T + 10, s = s.id }) })
  eq(F.Summary(db, "Ann-R", T).herbing,
    { sec = 480, cu = 150, zones = { [1448] = { sec = 180, cu = 150 }, [1440] = { sec = 300, cu = 0 } } })
end)
