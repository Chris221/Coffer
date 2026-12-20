local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
local T = ns.Tally

local function total(list)
  local n = 0
  for _, e in ipairs(list or {}) do n = n + e.n end
  return n
end

test("tally: take is oldest first and splits", function()
  local c = {}
  T.Add(c, 1, { o = "mob", n = 5, s = 1, c = "A" })
  T.Add(c, 1, { o = "herbing", n = 5, s = 2, c = "A" })
  local got = T.Take(c, "bags", 1, 7)
  eq(got, { { o = "mob", n = 5, s = 1, c = "A" }, { o = "herbing", n = 2, s = 2, c = "A" } })
  eq(c.tally.bags[1], { { o = "herbing", n = 3, s = 2, c = "A" } })
  got[2].n = 99
  eq(c.tally.bags[1][1].n, 3, "taken entries are copies")
end)

test("tally: take more than held returns unknown remainder", function()
  local c = {}
  T.Add(c, 1, { o = "mob", n = 2, c = "A" })
  local got = T.Take(c, "bags", 1, 5)
  eq(total(got), 5)
  eq(got[2], { o = "unknown", n = 3, est = true })
  eq(c.tally.bags[1], nil)
  local g2 = T.Take(c, "bags", 9, 4)
  eq(g2, { { o = "unknown", n = 4, est = true } })
end)

test("tally: list then sell by name", function()
  local c = {}
  T.Add(c, 7, { o = "mining", n = 10, c = "A" })
  T.List(c, 7, "Copper Ore", 10)
  eq(c.tally.bags[7], nil)
  eq(T.FindListed(c, "Copper Ore"), 7)
  eq(T.FindListed(c, "Nope"), nil)
  local got = T.Take(c, "listed", 7, 4)
  eq(got, { { o = "mining", n = 4, c = "A" } })
  eq(total(c.tally.listed[7].entries), 6)
  T.Take(c, "listed", 7, 6)
  eq(c.tally.listed[7], nil)
  eq(T.FindListed(c, "Copper Ore"), nil)
end)

test("tally: partial listed sale and return", function()
  local c = {}
  T.Add(c, 7, { o = "mob", n = 12, c = "A" })
  T.Add(c, 7, { o = "herbing", n = 8, c = "A" })
  T.List(c, 7, "Thing", 20)
  T.Take(c, "listed", T.FindListed(c, "Thing"), 5)
  T.Unlist(c, 7, 15)
  eq(c.tally.listed[7], nil)
  eq(c.tally.bags[7], { { o = "mob", n = 7, c = "A" }, { o = "herbing", n = 8, c = "A" } })
end)

test("tally: give to alt keeps origin and session", function()
  local a, b = {}, {}
  T.Add(a, 3, { o = "mob", n = 4, s = 9, c = "A", cost = 25 })
  T.Give(a, b, 3, 3)
  eq(b.tally.bags[3], { { o = "mob", n = 3, s = 9, c = "A", cost = 25 } })
  eq(a.tally.bags[3], { { o = "mob", n = 1, s = 9, c = "A", cost = 25 } })
  T.Give(a, b, 3, 2)
  eq(total(b.tally.bags[3]), 5)
  eq(b.tally.bags[3][2], { o = "unknown", n = 1, est = true })
  eq(a.tally.bags[3], nil)
end)

test("tally: reconcile down drops oldest", function()
  local c = {}
  T.Add(c, 1, { o = "mob", n = 3 })
  T.Add(c, 1, { o = "herbing", n = 3 })
  T.Reconcile(c, { [1] = 4 }, function() return "x" end)
  eq(c.tally.bags[1], { { o = "mob", n = 1 }, { o = "herbing", n = 3 } })
end)

test("tally: reconcile up adds estimated", function()
  local c = {}
  T.Add(c, 1, { o = "mob", n = 2 })
  T.Reconcile(c, { [1] = 5, [2] = 3 }, function(id) return id == 1 and "herbing" or "container" end)
  eq(c.tally.bags[1], { { o = "mob", n = 2 }, { o = "herbing", n = 3, est = true } })
  eq(c.tally.bags[2], { { o = "container", n = 3, est = true } })
end)

test("tally: reconcile removes items no longer held", function()
  local c = {}
  T.Add(c, 1, { o = "mob", n = 2 })
  T.Add(c, 2, { o = "mob", n = 2 })
  T.List(c, 2, "Two", 2)
  T.Reconcile(c, { [3] = 0 }, function() return "x" end)
  eq(c.tally.bags[1], nil)
  eq(c.tally.bags[3], nil)
  eq(c.tally.listed[2].entries, { { o = "mob", n = 2 } })
end)

test("tally: repeated adds of same origin merge into one entry", function()
  local c = {}
  local e = { o = "herbing", n = 3, s = 1, c = "A" }
  for _ = 1, 10 do T.Add(c, 5, e) end
  eq(c.tally.bags[5], { { o = "herbing", n = 30, s = 1, c = "A" } })
  eq(e.n, 3, "caller entry not mutated")
  T.Add(c, 5, { o = "herbing", n = 1, s = 2, c = "A" })
  eq(#c.tally.bags[5], 2)
  for _ = 1, 5 do T.Reconcile(c, { [5] = 31 + _ * 2 }, function() return "mob" end) end
  eq(#c.tally.bags[5], 3)
end)

test("tally: crafted entries merge only with the same material cost, never while pending", function()
  local c = {}
  T.Add(c, 1, { o = "crafted", n = 1, mc = 100 })
  T.Add(c, 1, { o = "crafted", n = 1, mc = 100 })
  T.Add(c, 1, { o = "crafted", n = 1, mc = 90 })
  T.Add(c, 1, { o = "crafted", n = 1, mc = 0, mp = true })
  T.Add(c, 1, { o = "crafted", n = 1, mc = 0, mp = true })
  T.Add(c, 1, { o = "crafted", n = 1, mc = 90, mest = true })
  T.Add(c, 1, { o = "mob", n = 1, loot = true })
  T.Add(c, 1, { o = "mob", n = 1 })
  local l = c.tally.bags[1]
  eq(#l, 7)
  eq({ l[1].n, l[2].mc, l[3].mp, l[4].mp, l[5].mest, l[6].loot, l[7].loot }, { 2, 90, true, true, true, true, nil })
end)

test("tally: entries with different fixes don't merge", function()
  local c = {}
  T.Add(c, 2589, { o = "mob", n = 2, s = 1, c = "Me-R", fx = { o = "herbing", est = true } })
  T.Add(c, 2589, { o = "mob", n = 2, s = 1, c = "Me-R" })
  eq(#c.tally.bags[2589], 2)
  T.Add(c, 2589, { o = "mob", n = 3, s = 1, c = "Me-R" })
  eq(#c.tally.bags[2589], 2, "an equal entry merges into the one before it")
  T.Add(c, 2589, { o = "mob", n = 1, s = 1, c = "Me-R", fx = { o = "herbing", est = true } })
  T.Add(c, 2589, { o = "mob", n = 4, s = 1, c = "Me-R", fx = { o = "herbing", est = true } })
  eq(#c.tally.bags[2589], 3, "an equal fix, a new table, merges")
  eq(c.tally.bags[2589][3].n, 5)
  c = {}
  T.Add(c, 2589, { o = "mob", n = 2, s = 1, c = "Me-R" })
  T.Add(c, 2589, { o = "mob", n = 3, s = 1, c = "Me-R", fx = { o = "herbing", est = true } })
  eq(#c.tally.bags[2589], 2)
end)

test("tally: entries in different zones stay apart", function()
  local c = {}
  T.Add(c, 765, { o = "herbing", n = 2, s = 1, c = "A", z = 1448 })
  T.Add(c, 765, { o = "herbing", n = 3, s = 1, c = "A", z = 1440 })
  eq(#c.tally.bags[765], 2)
  T.Add(c, 765, { o = "herbing", n = 1, s = 1, c = "A", z = 1440 })
  eq(c.tally.bags[765], { { o = "herbing", n = 2, s = 1, c = "A", z = 1448 },
    { o = "herbing", n = 4, s = 1, c = "A", z = 1440 } })
end)

test("tally: pickups from different mobs merge, marked mixed", function()
  local c = {}
  T.Add(c, 5, { o = "mob", n = 2, s = 1, c = "A", m = 116 })
  T.Add(c, 5, { o = "mob", n = 2, s = 1, c = "A", m = 116 })
  eq(#c.tally.bags[5], 1)
  eq(c.tally.bags[5][1].n, 4)
  eq(c.tally.bags[5][1].m, 116)
  T.Add(c, 5, { o = "mob", n = 1, s = 1, c = "A", m = 117 })
  eq(#c.tally.bags[5], 1)
  eq(c.tally.bags[5][1].n, 5)
  eq(c.tally.bags[5][1].m, false)
end)
