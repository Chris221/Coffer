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

test("farm: the clock says why it added what it did", function()
  local db = newdb()
  eq({ F.Clock(db, "Cat-R", "mining", 1448, T) }, { 0, "first" })
  eq({ F.Clock(db, "Cat-R", "mining", 1448, T + 60) }, { 60, "same" })
  eq({ F.Clock(db, "Cat-R", "herbing", 1448, T + 100) }, { 40, "lead" })
  eq({ F.Clock(db, "Cat-R", "mining", 1448, T + 1000) }, { 300, "lead" })
  eq({ F.Clock(db, "Cat-R", "container", nil, T + 1010) }, { 0, "lead" }, "off the board: still 0")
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

-- In the game: pickups carry their zone, the clock runs on loot and coin, sales credit the picker.

-- Loot window with the given slots (left open).
local function loot(w, slots)
  w.loot = slots
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
end

-- Herb n Silverleaf from a node: the cast, its loot window, the herbs in the bag.
local function herb(w, n)
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  w:wait(0.3)
  loot(w, { { id = 765, n = n, guid = "GameObject-0-1-2-3-4-5" } })
  w:wait(0.2)
  w:add(765, n)
  w:fire("LOOT_CLOSED")
end

local function settle(w) w:wait(w.ns.Bags.SETTLE + 1) end

-- Sell n of an item's stack at the open merchant (w:sell sells the whole stack).
local function sellSome(w, id, n)
  local slot = w:slotOf(id)
  local all = w.bag[slot].n
  w.bag[slot].n = n
  w.hooks.UseContainerItem(0, slot)
  w.bag[slot].n = all
  w:remove(id, n, false)
  w:pay(w.items[id].sell * n)
  w:fire("BAG_UPDATE_DELAYED")
end

local function today(w) return w.ns.DayKey(w.api.time()) end

-- The probe's saved clock lines, oldest first (each saved line may start with the time).
local function clockLines(w)
  local out = {}
  for _, line in ipairs(w:db().probe or {}) do
    local clock = line:match("(clock: .*)$")
    if clock then out[#out + 1] = clock end
  end
  return out
end

test("farm: a herb carries its zone and a vendor sale credits its pickup date and zone", function()
  local w = new_world()
  w:login()
  w:wait(400)
  herb(w, 3)
  local t1 = w.api.time()
  w:wait(120)
  herb(w, 3)
  local t2 = w.api.time()
  eq(w:char().tally.bags[765][1].z, 1448)
  w:fire("MERCHANT_SHOW")
  w:sell(765)
  eq(w:db().farm["Mainy-Realm"][today(w)].herbing[1448], { 300 + (t2 - t1), 30 })
end)

test("farm: a cave counts as the zone around it", function()
  local w = new_world()
  w:login()
  w.map = 9001
  herb(w, 1)
  eq(w:char().tally.bags[765][1].z, 1448)
end)

test("farm: no map gives zone 0", function()
  local w = new_world()
  w:login()
  local t0 = w.api.time()
  w.api.C_Map = nil
  w:wait(30)
  herb(w, 2)
  local t1 = w.api.time()
  eq(w:char().tally.bags[765][1].z, 0)
  eq(w:db().farm["Mainy-Realm"][today(w)].herbing[0], { t1 - t0, 0 })

  local nowhere = new_world()
  nowhere:login()
  nowhere.map = nil -- C_Map is there but gives no map for this place
  herb(nowhere, 1)
  eq(nowhere:char().tally.bags[765][1].z, 0)
end)

-- A mob looted for `coin` copper: its loot window, the coin, the window closed.
local function kill(w, coin)
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(coin)
  w:fire("LOOT_CLOSED")
end

-- What Forever's game gives inside the Deadmines: no map at all, and the instance by its own number.
local DEADMINES = { name = "The Deadmines", type = "party", id = 36 }

test("farm: a dungeon the game gives no map for counts as one place by its instance, and keeps its name", function()
  local w = new_world({ money = 10 })
  load_addon(w.ns, "Coffer/Query.lua")
  load_addon(w.ns, "Coffer/UI.lua")
  w:login()
  w.ns.state.probe = true
  w.map = nil
  w.instance = DEADMINES
  w:wait(60)
  kill(w, 37)
  w:wait(20)
  herb(w, 1)
  eq(w:events("loot")[1].z, -36)
  eq(w:char().tally.bags[765][1].z, -36)
  eq(w:db().farm["Mainy-Realm"][today(w)].mob[-36], { 60, 37 })
  eq(w.ns.UI.ZoneName(-36), "The Deadmines")
  eq(clockLines(w)[1], "clock: mob +60s (lead) zone -36 The Deadmines map 0 type ? instance party 36")
  -- Out of the dungeon, and in a later login on the same save, the board still names it.
  w.instance, w.map = nil, 1448
  eq(w.ns.UI.ZoneName(-36), "The Deadmines")
  local later = new_world({ db = w:db() })
  load_addon(later.ns, "Coffer/Query.lua")
  load_addon(later.ns, "Coffer/UI.lua")
  later:login()
  eq(later.ns.UI.ZoneName(-36), "The Deadmines")
  eq(later.ns.UI.ZoneName(-99), "Unknown zone")
end)

test("farm: inside a dungeon the instance counts whatever map the game gives, so it is always one place", function()
  local w = new_world({ money = 10 })
  w:login()
  w.instance = DEADMINES
  local day = function() return w:db().farm["Mainy-Realm"][today(w)].mob end
  w.map = 292 -- a floor the game maps
  w:wait(60)
  kill(w, 37)
  w.map = 1415 -- the continent, as in the Deadmines' tunnel
  w:wait(30)
  kill(w, 5)
  w.map = 1436 -- the zone outside
  w:wait(30)
  kill(w, 5)
  eq(day()[-36], { 120, 47 })
  eq(day()[291], nil)
  eq(day()[1436], nil)
end)

test("farm: a client that answers IsInInstance with 1 or nil counts the dungeon too", function()
  local w = new_world({ money = 10 })
  w:login()
  w.api.IsInInstance = function() return w.instance and 1 or nil end
  w.map = nil
  w.instance = DEADMINES
  w:wait(60)
  kill(w, 37)
  w.instance, w.map = nil, 1448
  w:wait(30)
  kill(w, 5)
  local day = w:db().farm["Mainy-Realm"][today(w)].mob
  eq(day[-36], { 60, 37 })
  eq(day[1448], { 30, 5 })
end)

test("farm: inside an instance the game won't number, the map counts, else zone 0", function()
  local w = new_world({ money = 10 })
  w:login()
  w.api.GetInstanceInfo = nil
  w.map = nil
  w.instance = DEADMINES
  w:wait(60)
  kill(w, 37)
  local other = new_world({ money = 10 })
  other:login()
  other.map = 1448
  other.instance = { name = "Nowhere", type = "party", id = 0 }
  other:wait(60)
  kill(other, 37)
  eq(w:db().farm["Mainy-Realm"][today(w)].mob[0], { 60, 37 })
  eq(other:db().farm["Mainy-Realm"][today(other)].mob[1448], { 60, 37 })
  eq(other:db().instances, nil)
end)

test("farm: a probe line names a dungeon even before the window's code loads", function()
  local w = new_world({ money = 10 })
  w:login()
  w.ns.state.probe = true
  w.map = nil
  w.instance = DEADMINES
  w:wait(60)
  kill(w, 37)
  eq(clockLines(w), { "clock: mob +60s (lead) zone -36 The Deadmines map 0 type ? instance party 36" })
end)

test("farm: a place the game files under a whole continent counts as the zone at the player's spot", function()
  local w = new_world({ money = 10 })
  w:login()
  w.ns.state.probe = true
  -- The Deadmines' entrance tunnel, as Forever's game gave it: the Eastern Kingdoms map.
  w.map = 1415
  w.spot = { on = 1415, x = 0.4, y = 0.7, map = 1436 }
  w:wait(60)
  kill(w, 37)
  local day = w:db().farm["Mainy-Realm"][today(w)]
  eq(day.mob[1436], { 60, 37 })
  eq(clockLines(w)[1], "clock: mob +60s (lead) zone 1436 Westfall map 1415 type 2 spot 1436")
  -- A spot in a cave counts as the zone around it.
  w.map = 1414
  w.spot = { on = 1414, x = 0.5, y = 0.5, map = 9001 }
  w:wait(30)
  kill(w, 5)
  eq(day.mob[1448], { 30, 5 })
  -- Where the spot finds nothing, the continent stays: it still names the place.
  w.spot = nil
  w:wait(30)
  kill(w, 5)
  eq(day.mob[1414], { 30, 5 })
  eq(clockLines(w)[3], "clock: mob +30s (same) zone 1414 Kalimdor map 1414 type 2")
  -- From the world map the spot steps down through the continent to the zone.
  w.map = 947
  w.spot = { { on = 947, x = 0.2, y = 0.3, map = 1415 }, { on = 1415, x = 0.4, y = 0.7, map = 1436 } }
  w:wait(30)
  kill(w, 5)
  eq(day.mob[1436], { 90, 42 })
end)

test("farm: looted coin from a mob counts time and gold at once", function()
  local w = new_world({ money = 10 })
  w:login()
  w:wait(90)
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(37)
  w:fire("LOOT_CLOSED")
  local r = w:events("loot")
  eq(#r, 1)
  eq(r[1].z, 1448)
  eq(w:db().farm["Mainy-Realm"][today(w)].mob[1448], { 90, 37 })
end)

test("farm: a party member's coin share is mob coin in the zone; coin from a chest has none", function()
  local w = new_world({ money = 0 })
  w.api.IsInGroup = function() return true end
  w:login()
  w:wait(60)
  w:pay(33)
  eq(w:events("loot")[1].z, 1448)
  eq(w:db().farm["Mainy-Realm"][today(w)].mob[1448], { 60, 33 })

  local c = new_world({ money = 0 })
  c:login()
  loot(c, { { n = 0, guid = "GameObject-0-1-2-3-4-5" } })
  c:pay(20)
  c:fire("LOOT_CLOSED")
  local r = c:events("loot")
  eq({ r[1].o, r[1].z }, { "container", nil })
  eq(next(c:db().farm), nil)
end)

test("farm: coin from a loot window whose source was guessed counts nothing", function()
  local w = new_world({ money = 0 })
  w:login()
  w:wait(60)
  loot(w, { { id = 765, n = 1 }, { n = 0 } }) -- the source could not be read, and no cast
  w:pay(25)
  w:add(765, 1)
  w:fire("LOOT_CLOSED")
  local r = w:events("loot")
  eq(#r, 1)
  eq({ r[1].o, r[1].d, r[1].est, r[1].z }, { "herbing", 25, nil, nil })
  local e = w:char().tally.bags[765][1]
  eq({ e.o, e.est, e.z }, { "herbing", true, nil })
  eq(next(w:db().farm), nil)

  local c = new_world({ money = 0 })
  c:login()
  c:wait(60)
  loot(c, { { n = 0 } })                     -- coin alone, the source could not be read
  c:pay(12)
  c:fire("LOOT_CLOSED")
  r = c:events("loot")
  eq({ r[1].o, r[1].d, r[1].est, r[1].z }, { "mob", 12, nil, nil })
  eq(next(c:db().farm), nil)
end)

test("farm: guessed pickups and items from before this version credit nothing", function()
  local w = new_world()
  w:login()
  w:wait(60)
  w:add(765, 2)
  eq(w:char().tally.bags[765][1].est, true)
  eq(next(w:db().farm), nil, "a guess adds no time")
  w:fire("MERCHANT_SHOW")
  w:sell(765)
  eq(#w:events("vendor"), 1)
  eq(next(w:db().farm), nil, "a guess earns no gold")

  local old = new_world()
  old:login()
  old:wait(60)
  herb(old, 2)
  local e = old:char().tally.bags[765][1]
  eq(e.z, 1448)
  e.z = nil -- the shape a save from before this version has
  old:fire("MERCHANT_SHOW")
  old:sell(765)
  eq(#old:events("vendor"), 1)
  eq(old:db().farm["Mainy-Realm"][today(old)].herbing[1448][2], 0)
end)

test("farm: herbs mailed to an alt and sold there credit the picker", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w.ns.Alts.Add(w:db(), "Alty", "Realm")
  herb(w, 4)
  w:wait(10)
  w:fire("MAIL_SHOW")
  w.send[1] = { id = 765, n = 4 }
  w:remove(765, 4)
  w.hooks.SendMail("Alty", "herbs", "")
  w:fire("MAIL_SEND_SUCCESS")
  w.send = {}
  w:pay(-30)
  w:fire("MAIL_CLOSED")

  local alt = new_world({ name = "Alty", money = 50, db = w:db(), client = "forever" })
  alt:login()
  alt.inbox[1] = { sender = "Mainy", subject = "herbs", items = { { id = 765, n = 4 } } }
  alt:fire("MAIL_SHOW")
  alt.hooks.TakeInboxItem(1, 1)
  alt:add(765, 4)
  alt:fire("MAIL_CLOSED")
  eq(alt:char().tally.bags[765][1].z, 1448)
  alt:fire("MERCHANT_SHOW")
  alt:sell(765)
  alt:fire("MERCHANT_CLOSED")
  local farm = w:db().farm
  eq(farm["Mainy-Realm"][today(w)].herbing[1448][2], 20)
  eq(farm["Alty-Realm"], nil)
end)

test("farm: a Log fix moves later credit and leaves credit already given", function()
  local w = new_world()
  w:login()
  local t0 = w.api.time()
  w:wait(60)
  herb(w, 4)
  local t1 = w.api.time()
  w:fire("MERCHANT_SHOW")
  sellSome(w, 765, 2)
  local day = w:db().farm["Mainy-Realm"][today(w)]
  eq(day.herbing[1448], { t1 - t0, 10 })
  truthy(w.ns.Log.Fix(w:db(), w:events("vendor")[1], "mining"), "the sale moves to mining")
  sellSome(w, 765, 2)
  eq(#w:events("vendor"), 2)
  eq(day.mining[1448], { 0, 10 })
  eq(day.herbing[1448], { t1 - t0, 10 })
end)

test("farm: herbs moved through the warband bank and sold by an alt credit the picker", function()
  local w = new_world({ client = "retail", money = 0 })
  w:login()
  herb(w, 4)
  settle(w)
  w:fire("BANKFRAME_OPENED")
  w:deposit(765, 4)
  w:fire("BANKFRAME_CLOSED")
  eq(w:db().warband[765][1].z, 1448)

  local b = new_world({ client = "retail", db = w:db(), name = "Alty", warband = w.warband })
  b:login()
  b:fire("BANKFRAME_OPENED")
  b:withdraw(765, 4)
  b:fire("BANKFRAME_CLOSED")
  b:fire("MERCHANT_SHOW")
  b:sell(765)
  b:fire("MERCHANT_CLOSED")
  local farm = w:db().farm
  eq(farm["Mainy-Realm"][today(w)].herbing[1448][2], 20)
  eq(farm["Alty-Realm"], nil)
end)

test("farm: an AH sale split across two pickups credits each its share", function()
  local w = new_world({ money = 1000 })
  w:login()
  herb(w, 3)
  w:wait(60)
  w.map = 1440
  herb(w, 2)
  eq(#w:char().tally.bags[765], 2)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 5)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w:remove(765, 5, false)
  w:pay(-30)
  w:fire("BAG_UPDATE_DELAYED")
  w:fire("AUCTION_HOUSE_CLOSED")
  w.inbox[1] = { sender = "Auction House", subject = "Auction successful: Silverleaf", money = 1000 - 50 + 30,
    invoice = { type = "seller", name = "Silverleaf", bid = 1000, deposit = 30, cut = 50, count = 5 } }
  w:fire("MAIL_SHOW")
  w.hooks.TakeInboxMoney(1)
  w:pay(980)
  w:fire("MAIL_CLOSED")
  local net = 1000 - 50
  local day = w:db().farm["Mainy-Realm"][today(w)]
  local first = math.floor(net * 3 / 5)
  eq(day.herbing[1448][2], first)
  eq(day.herbing[1440][2], net - first)
  eq(day.herbing[1448][2] + day.herbing[1440][2], net)
end)

test("farm: a reload restarts the clock", function()
  local w = new_world()
  w:login()
  local t0 = w.api.time()
  herb(w, 1)
  local t1 = w.api.time()
  w:wait(60)
  local tR = w.api.time()
  w:fire("PLAYER_ENTERING_WORLD", false, true)
  w:wait(60)
  herb(w, 1)
  local t2 = w.api.time()
  eq(w:db().farm["Mainy-Realm"][today(w)].herbing[1448][1], (t1 - t0) + (t2 - tR))
end)

test("farm: a loading screen keeps the clock running", function()
  local w = new_world()
  w:login()
  local t0 = w.api.time()
  herb(w, 1)
  local t1 = w.api.time()
  w:wait(60)
  w:fire("PLAYER_ENTERING_WORLD", false, false)
  w:wait(60)
  herb(w, 1)
  local t2 = w.api.time()
  eq(w:db().farm["Mainy-Realm"][today(w)].herbing[1448][1], (t1 - t0) + (t2 - t1))
end)

test("farm: the tally drops old dates at initial login, not on a reload", function()
  local w = new_world()
  w:login()
  local key, old = w:key(), w.api.time() - 40 * DAY
  w.ns.Farm.Start(key, old - 60)
  w.ns.Farm.Clock(w:db(), key, "herbing", 1448, old)
  local function kept() return (w:db().farm[key] or {})[w.ns.DayKey(old)] end
  eq(kept().herbing[1448], { 60, 0 })
  w:fire("PLAYER_ENTERING_WORLD", false, true)
  truthy(kept(), "a reload keeps it")
  w:login()
  eq(kept(), nil)
end)

test("farm: class and level are saved at login and on level-up", function()
  local w = new_world()
  w.level = 12
  w:login()
  eq({ w:char().class, w:char().level }, { "DRUID", 12 })
  w:fire("PLAYER_LEVEL_UP", 13)
  eq(w:char().level, 13)
  w.api.UnitClass, w.api.UnitLevel = nil, nil
  w:fire("PLAYER_ENTERING_WORLD", false, true)
  eq({ w:char().class, w:char().level }, { "DRUID", 13 }, "a client that gives none keeps them")
end)

test("farm: a herb listed at the AH and cancelled keeps its zone", function()
  local w = new_world({ money = 1000, client = "forever" })
  w:login()
  w:wait(11)
  herb(w, 2)
  eq(w:char().tally.bags[765][1].z, 1448)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostItem({ id = 765 }, 1, 1, nil, 500)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 9)
  w:remove(765, 2, false)
  w.owned[1] = { auctionID = 9, itemKey = { itemID = 765 }, quantity = 2, status = 0 }
  w:wait(30)
  w.hooks.CancelAuction(9)
  w:add(765, 2)
  w:fire("BAG_UPDATE_DELAYED")
  local e = w:char().tally.bags[765][1]
  truthy(e, "the herbs are back in the bags")
  eq(e.z, 1448)
end)

test("farm: with the probe on, each pickup's clock step is saved with its seconds and why, not printed", function()
  local w = new_world({ money = 10 })
  local printed = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
  w:login()
  local t0 = w.api.time()
  w.ns.state.probe = true
  w:wait(40)
  herb(w, 1)
  local t1 = w.api.time()
  w:wait(60)
  w.map = 9001 -- a cave in Felwood: credited to Felwood, on the cave's map
  herb(w, 1)
  local t2 = w.api.time()
  w:wait(400)
  w.map = 1448
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(37)
  w:fire("LOOT_CLOSED")
  eq(clockLines(w), {
    "clock: herbing +" .. (t1 - t0) .. "s (lead) zone 1448 Felwood map 1448 type 3",
    "clock: herbing +" .. (t2 - t1) .. "s (same) zone 1448 Felwood map 9001 type 5",
    "clock: mob +300s (lead) zone 1448 Felwood map 1448 type 3",
  })
  eq(w:db().farm["Mainy-Realm"][today(w)].herbing[1448][1], t2 - t0)
  for _, m in ipairs(printed) do eq(m:find("clock:", 1, true), nil, "printed: " .. m) end
end)

test("farm: a mob looted between two herbs saves the time counted twice, and its probe line says so", function()
  local w = new_world({ money = 10 })
  w:login()
  local t0 = w.api.time()
  w.ns.state.probe = true
  w:wait(40)
  herb(w, 1)
  local t1 = w.api.time()
  w:wait(30)
  kill(w, 37)
  local t2 = w.api.time()
  w:wait(30)
  herb(w, 1)
  local t3 = w.api.time()
  local at = " zone 1448 Felwood map 1448 type 3"
  eq(clockLines(w), {
    "clock: herbing +" .. (t1 - t0) .. "s (lead)" .. at,
    "clock: mob +" .. (t2 - t1) .. "s (lead)" .. at,
    "clock: herbing +" .. (t3 - t1) .. "s (same)" .. at .. " twice " .. (t2 - t1) .. "s",
  })
  eq(w:db().farm["Mainy-Realm"][today(w)].overlap[1448], { t2 - t1, 0 })
  eq(w.ns.Farm.Summary(w:db(), "Mainy-Realm", t3).all, { sec = t3 - t0, cu = 37, zones = { [1448] = { sec = t3 - t0, cu = 37 } } })
end)

test("farm: with the probe off, a pickup writes no probe line", function()
  local w = new_world({ money = 10 })
  w:login()
  w:wait(40)
  herb(w, 1)
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(37)
  w:fire("LOOT_CLOSED")
  eq(w:db().probe, nil)
end)

test("farm: a clock line on a client without C_Map reads 0 and ?", function()
  local w = new_world()
  w:login()
  local t0 = w.api.time()
  w.ns.state.probe = true
  w.api.C_Map = nil
  w:wait(30)
  herb(w, 1)
  eq(clockLines(w), { "clock: herbing +" .. (w.api.time() - t0) .. "s (lead) zone 0 ? map 0 type ?" })
end)

test("farm: with the window's code loaded, a clock line with no map still reads ?", function()
  local w = new_world()
  load_addon(w.ns, "Coffer/Query.lua")
  load_addon(w.ns, "Coffer/UI.lua")
  w:login()
  local t0 = w.api.time()
  w.ns.state.probe = true
  w.map = nil -- C_Map is there but gives no map for this place
  w:wait(30)
  herb(w, 1)
  local t1 = w.api.time()
  w:wait(30)
  w.map = 9001
  herb(w, 1)
  local t2 = w.api.time()
  eq(clockLines(w), {
    "clock: herbing +" .. (t1 - t0) .. "s (lead) zone 0 ? map 0 type ?",
    "clock: herbing +" .. (t2 - t1) .. "s (same) zone 1448 Felwood map 9001 type 5",
  })
end)
