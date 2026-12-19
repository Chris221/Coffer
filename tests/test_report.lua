local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Report.lua")
local Report = ns.Report

local function clock(t) return "T" .. t end
local function stamp(t) return "S" .. t end
local function opts(extra)
  local o = { version = "1.1.0", interface = 120107, probe = false, clock = clock, now = 5000, stamp = stamp }
  for k, v in pairs(extra or {}) do o[k] = v end
  return o
end
local function lines(s)
  local out = {}
  for l in (s .. "\n"):gmatch("(.-)\n") do out[#out + 1] = l end
  return out
end

test("report: a folded coin entry shows its count", function()
  local db = { events = { { t = 10, d = 120, cat = "loot", ch = "coin", o = "mob", coins = 3 } } }
  truthy(Report.Context(db, opts()):find("T10 gold 120 loot mob x3", 1, true))
end)

test("report: client names by interface", function()
  eq(Report.Client(16001), "forever")
  eq(Report.Client(11509), "era")
  eq(Report.Client(20506), "tbc")
  eq(Report.Client(50504), "mists")
  eq(Report.Client(120107), "retail")
  eq(Report.Client(nil), "unknown")
  eq(Report.Client(30000), "unknown")
end)

test("report: summary only when nothing happened", function()
  eq(Report.Context({ events = {} }, opts()), "Coffer 1.1.0 on retail (120107), probe off, at S5000")
  eq(Report.Context({}, opts({ probe = true })), "Coffer 1.1.0 on retail (120107), probe on, at S5000")
end)

test("report: gold and pickups merged by time, newest last, no names", function()
  local db = {
    events = {
      { t = 100, d = -24, cat = "vendorbuy", c = "Mainy-Realm", sid = 1, ch = "vendor" },
      { t = 300, d = 500, cat = "vendor" },
      { t = 350, d = 500, cat = "vendor", item = 765, o = "herbing", est = true },
    },
    recentPickups = {
      { t = 200, item = 2450, n = 1, o = "herbing" },
      { t = 400, item = 765, n = 3, o = "unknown", est = true },
    },
  }
  local out = Report.Context(db, opts())
  eq(lines(out), {
    "Coffer 1.1.0 on retail (120107), probe off, at S5000",
    "T100 gold -24 vendorbuy",
    "T200 item 2450 x1 herbing",
    "T300 gold 500 vendor",
    "T350 gold 500 vendor item 765 herbing (guess)",
    "T400 item 765 x3 unknown (guess)",
  })
  eq(out:find("Mainy"), nil)
end)

test("report: only the last 20 of each", function()
  local db = { events = {}, recentPickups = {} }
  for i = 1, 30 do db.events[i] = { t = i * 10, d = i, cat = "loot" } end
  for i = 1, 25 do db.recentPickups[i] = { t = i * 10 + 5, item = i, n = 1, o = "loot" } end
  local l = lines(Report.Context(db, opts()))
  eq(#l, 41)
  local firstGold
  for _, line in ipairs(l) do
    if not firstGold and line:find(" gold ", 1, true) then firstGold = line end
  end
  eq(firstGold, "T110 gold 11 loot")
end)

test("report: old saved data", function()
  local db = { events = { { d = 5, cat = "loot" }, { t = 50, d = 7, cat = "loot" } } }
  eq(lines(Report.Context(db, opts())), {
    "Coffer 1.1.0 on retail (120107), probe off, at S5000",
    "T50 gold 7 loot",
  })
end)

test("report: Remember keeps 20, oldest dropped", function()
  local db = {}
  for i = 1, 25 do Report.Remember(db, { t = i, item = i, n = 1, o = "loot" }) end
  eq(#db.recentPickups, 20)
  eq(db.recentPickups[1].item, 6)
  eq(db.recentPickups[20].item, 25)
end)
