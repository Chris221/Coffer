-- Board: ranking of characters by gold per hour for an activity.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/Sales.lua")
load_addon(ns, "Coffer/Wealth.lua")
load_addon(ns, "Coffer/Chars.lua")
load_addon(ns, "Coffer/Records.lua")
load_addon(ns, "Coffer/Farm.lua")
load_addon(ns, "Coffer/Board.lua")
local F, S, B = ns.Farm, ns.Sessions, ns.Board

local T = os.time({ year = 2026, month = 12, day = 15, hour = 6 })
local NOW = T + 2 * 86400
local calls = 0

local function newdb(names)
  local chars = {}
  for _, n in ipairs(names) do chars[n] = {} end
  return ns.InitDB({ chars = chars })
end

-- Clocks herbing once a minute for `minutes` minutes after a Start, then records one herbing sale
-- of `copper` credited to that zone. Each call gets its own hour, clear of the 5-minute gap.
local function farmFor(db, char, zone, minutes, copper)
  calls = calls + 1
  local t0 = T + calls * 3600 * 2
  F.Start(char, t0)
  for i = 1, minutes do F.Clock(db, char, "herbing", zone, t0 + i * 60) end
  local s = S.Begin(db, char, t0, true, false)
  S.Record(db, s, { { t = t0 + minutes * 60 + 10, d = copper, cat = "vendor", ch = "vendor", item = 765,
                      n = 1, o = "herbing", s = s.id, h = true, c = char, z = zone } })
end

local function names(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.entry.name end
  return out
end

test("board: ranked by gold per hour, under 30 minutes kept apart", function()
  local db = newdb({ "Ann-R", "Bob-R", "Cid-R" })
  farmFor(db, "Ann-R", 1448, 60, 1000)
  farmFor(db, "Bob-R", 1448, 30, 800)
  farmFor(db, "Cid-R", 1448, 20, 5000)
  local ranked, under = B.Rows(B.Own(db, NOW, "Ann-R"), "herbing")
  eq(names(ranked), { "Bob", "Ann" })
  eq({ ranked[1].perHour, ranked[2].perHour }, { 1600, 1000 })
  eq(names(under), { "Cid" })
end)

test("board: ties go to more time, then the name", function()
  local db = newdb({ "Ann-R", "Abe-R", "Zed-R" })
  farmFor(db, "Ann-R", 1448, 60, 1000)
  farmFor(db, "Abe-R", 1448, 30, 500)
  farmFor(db, "Zed-R", 1448, 60, 1000)
  local ranked = B.Rows(B.Own(db, NOW, "Ann-R"), "herbing")
  eq(names(ranked), { "Ann", "Zed", "Abe" })
end)

test("board: the best zone needs 30 minutes, else the most time", function()
  local db = newdb({ "Ann-R", "Bob-R" })
  farmFor(db, "Ann-R", 1448, 40, 1000)
  farmFor(db, "Ann-R", 1440, 20, 1000)
  farmFor(db, "Bob-R", 1448, 20, 1000)
  farmFor(db, "Bob-R", 1440, 25, 1000)
  local ranked = B.Rows(B.Own(db, NOW, "Ann-R"), "herbing")
  local by = {}
  for _, r in ipairs(ranked) do by[r.entry.name] = r end
  eq(by.Ann.zone, 1448)
  eq(by.Bob.zone, 1440)
  eq(by.Bob.sec, 45 * 60)
  eq(#by.Ann.zones, 2)
  eq(by.Ann.zones[1].zone, 1448)
end)

test("board: with two zones over 30 minutes the higher rate wins, not the longer stay", function()
  local db = newdb({ "Ann-R" })
  farmFor(db, "Ann-R", 1448, 60, 1000)
  farmFor(db, "Ann-R", 1440, 40, 1000)
  local ranked = B.Rows(B.Own(db, NOW, "Ann-R"), "herbing")
  eq(ranked[1].zone, 1440)
  eq(#ranked[1].zones, 2)
end)

test("board: other players' short entries are left out", function()
  local db = newdb({ "Ann-R" })
  farmFor(db, "Ann-R", 1448, 20, 100)
  local own = B.Own(db, NOW, "Ann-R")
  local peer = { name = "Peer", acts = own[1].acts }
  local ranked, under = B.Rows({ peer }, "herbing")
  eq(#ranked, 0)
  eq(#under, 0)
end)

test("board: an activity with no time has no row", function()
  local db = newdb({ "Ann-R", "Bob-R" })
  farmFor(db, "Ann-R", 1448, 40, 100)
  farmFor(db, "Bob-R", 1448, 40, 100)
  local ranked, under = B.Rows(B.Own(db, NOW, "Ann-R"), "mining")
  eq(#ranked, 0)
  eq(#under, 0)
end)

test("board: a zero-second activity has no row", function()
  local db = newdb({ "Dee-R" })
  F.Clock(db, "Dee-R", "mining", 1448, T + 60) -- no Start, no earlier pickup: adds 0 seconds
  local own = B.Own(db, NOW, "Dee-R")
  eq(own[1].acts.mining.sec, 0)
  local ranked, under = B.Rows(own, "mining")
  eq(#ranked, 0)
  eq(#under, 0)
  eq(B.Rate(100, 0), 0)
end)

test("board: a zero-second zone is not listed or chosen", function()
  local db = newdb({ "Eve-R" })
  F.Clock(db, "Eve-R", "herbing", 1440, T + 60) -- a 0-second cell in zone 1440
  farmFor(db, "Eve-R", 1448, 40, 1000)
  local own = B.Own(db, NOW, "Eve-R")
  eq(own[1].acts.herbing.zones[1440].sec, 0)
  local ranked = B.Rows(own, "herbing")
  eq(#ranked, 1)
  eq(ranked[1].zone, 1448)
  eq(#ranked[1].zones, 1)
  eq(ranked[1].zones[1].zone, 1448)
end)

test("board: the name breaks a full tie whatever order the entries come in", function()
  local db = newdb({ "Ann-R", "Zed-R" })
  farmFor(db, "Ann-R", 1448, 60, 1000)
  farmFor(db, "Zed-R", 1448, 60, 1000)
  local own = B.Own(db, NOW, "Ann-R")
  local rev = {}
  for i = #own, 1, -1 do rev[#rev + 1] = own[i] end
  eq(names((B.Rows(rev, "herbing"))), { "Ann", "Zed" })
end)

test("board: a character with no class or level saved", function()
  local db = newdb({ "Ann-R" })
  farmFor(db, "Ann-R", 1448, 40, 100)
  local own = B.Own(db, NOW, "Ann-R")
  eq(own[1].class, nil)
  eq(own[1].level, nil)
  eq(own[1].you, true)
  eq(own[1].current, true)
end)

test("board: a character on another realm is marked", function()
  local db = newdb({ "Ann-R", "Bob-R", "Cy-Other" })
  farmFor(db, "Ann-R", 1448, 40, 100)
  farmFor(db, "Bob-R", 1448, 40, 100)
  farmFor(db, "Cy-Other", 1448, 40, 100)
  local by = {}
  for _, e in ipairs(B.Own(db, NOW, "Ann-R")) do by[e.key] = e end
  eq(by["Cy-Other"].name, "Cy (*)")
  eq(by["Bob-R"].name, "Bob")
  eq(by["Bob-R"].current, false)
end)

test("board: other players rank with your characters", function()
  load_addon(ns, "Coffer/Share.lua")
  local db = newdb({ "Ann-R" })
  farmFor(db, "Ann-R", 1448, 60, 1000)
  local odb = newdb({ "Bob-R", "Bobalt-R", "Tiny-R" })
  farmFor(odb, "Bob-R", 1448, 60, 5000)
  farmFor(odb, "Bobalt-R", 1448, 60, 500)
  farmFor(odb, "Tiny-R", 1448, 10, 9000)
  local p = ns.Share.Decode(ns.Share.Encode(ns.Share.Payload(odb, NOW, "Bob-R")))
  ns.Share.Apply(db, "AbCdEfGh12", "Bob", p, NOW)
  local peers = B.Peers(db)
  eq(#peers, 3)
  eq(peers[1].key, "AbCdEfGh12#1")
  eq(peers[1].peer, "AbCdEfGh12")
  eq(peers[1].you, false)
  eq(peers[1].heard, NOW)
  eq(peers[1].name, "Bob")
  eq(peers[2].name, "alt of Bob")
  local all = B.Own(db, NOW, "Ann-R")
  for _, e in ipairs(peers) do all[#all + 1] = e end
  eq(names((B.Rows(all, "herbing"))), { "Bob", "Ann", "alt of Bob" })
  local ex = B.Peers(db, { { id = "Echo000001", name = "Me", heard = NOW, chars = p.chars, names = p.names, mark = "echo" } })
  eq(#ex, 6)
  eq(ex[4].name, "Me (echo)")
  eq(ex[5].name, "alt of Me (echo)")
  eq(ex[4].mark, "echo")
  local tm = B.Peers(db, { { id = "Test000001", name = "Zed", heard = NOW, chars = p.chars, names = p.names, mark = "test" } })
  eq(tm[4].name, "Zed")
  eq(tm[4].mark, "test")
end)

test("board: hidden echo and made-up players give no entries until shown again", function()
  load_addon(ns, "Coffer/Share.lua")
  local db = newdb({})
  local odb = newdb({ "Bob-R" })
  farmFor(odb, "Bob-R", 1448, 60, 5000)
  local p = ns.Share.Decode(ns.Share.Encode(ns.Share.Payload(odb, NOW, "Bob-R")))
  local extra = {
    { id = "Echo000001", name = "Me", heard = NOW, chars = p.chars, names = p.names, mark = "echo" },
    { id = "Test000001", name = "Zed", heard = NOW, chars = p.chars, names = p.names, mark = "test" },
  }
  eq(#B.Peers(db, extra), 2)
  ns.Share.Hide(db, "Echo000001", "Me")
  eq(#B.Peers(db, extra), 1)
  ns.Share.Hide(db, "Test000001", "Zed")
  eq(#B.Peers(db, extra), 0)
  ns.Share.ShowHidden(db)
  eq(#B.Peers(db, extra), 2)
end)
