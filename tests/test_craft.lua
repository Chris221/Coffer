-- What a craft's materials cost: Chris's rule (bought: what was paid; crafted: its own cost; a drop:
-- free; anything else: market price, estimated).
local ns = load_addon({}, "Coffer/Craft.lua")
local C = ns.Craft
local price = function(id) return ({ [2592] = 40 })[id] end

test("craft: bought, crafted, free, market and unpriced materials", function()
  eq({ C.Value({ o = "bought", n = 3, cost = 30 }, 2592, price) }, { 90, "bought" })
  eq({ C.Value({ o = "crafted", n = 2, mc = 120 }, 2996, price) }, { 240, "crafted" })
  eq({ C.Value({ o = "mob", n = 5 }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "quest", n = 1 }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "herbing", n = 5, est = true, loot = true }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "unknown", n = 2, loot = true }, 2592, price) }, { 0, "free" })
  eq({ C.Value({ o = "herbing", n = 5, est = true }, 2592, price) }, { 200, "market" })
  eq({ C.Value({ o = "unknown", n = 1, est = true }, 2592, price) }, { 40, "market" })
  eq({ C.Value({ o = "mail", n = 1 }, 2592, price) }, { 40, "market" })
  eq({ C.Value({ o = "trade", n = 1 }, 2592, price) }, { 40, "market" })
  eq({ C.Value({ o = "crafted", n = 1 }, 2592, price) }, { 40, "market" })  -- made before costs were kept
  eq({ C.Value({ o = "unknown", n = 2, est = true }, 9999, price) }, { 0, "unpriced" })
  eq({ C.Value({ o = "unknown", n = 2, est = true }, 2592, nil) }, { 0, "unpriced" })
end)

test("craft: a pool fills the product per unit and carries the flags", function()
  local p = C.New(10)
  truthy(C.Empty(p))
  C.Use(p, 2996, { { o = "crafted", n = 4, mc = 180 } }, price)
  C.Use(p, 2318, { { o = "bought", n = 1, cost = 50 }, { o = "unknown", n = 1, est = true } }, price)
  truthy(not C.Empty(p))
  local extra, b = C.Fill(p, 1)
  eq(extra, { mc = 720 + 50 + 0, mun = true })
  eq(b.n, 1)
  eq(b.cost, 770)
  eq(b.mats[1], { id = 2996, n = 4, copper = 720, how = "crafted" })
  eq(b.mats[2], { id = 2318, n = 2, copper = 50, how = "mixed" })
  eq({ b.est, b.unpriced }, { false, true })
  truthy(C.Empty(p))
end)

test("craft: an estimated crafted material makes the product estimated", function()
  local p = C.New(10)
  C.Use(p, 2996, { { o = "crafted", n = 2, mc = 10, mest = true } }, price)
  eq((C.Fill(p, 2)), { mc = 10, mest = true })
end)

test("craft: a market-priced material makes the product estimated; several units share the cost", function()
  local p = C.New(10)
  C.Use(p, 2592, { { o = "unknown", n = 3, est = true } }, price)
  local extra, b = C.Fill(p, 2)
  eq(extra, { mc = 60, mest = true })
  eq(b.mats[1], { id = 2592, n = 3, copper = 120, how = "market" })
end)

-- One craft that makes several kinds of item (mass milling, a transmute with a bonus): the cost is
-- shared by auction value when every item has a price, else by count. The split is a guess (mest).
test("craft: one craft making several items splits its cost by auction value", function()
  local p = C.New(10)
  C.Use(p, 2320, { { o = "bought", n = 5, cost = 100 } }, price)        -- 500c
  local shares = C.Split(p, { { id = 1, n = 3 }, { id = 2, n = 2 } },
    function(id) return ({ [1] = 10, [2] = 60 })[id] end)               -- worth 30 and 120 of 150
  eq({ shares[1].breakdown.cost, shares[2].breakdown.cost }, { 100, 400 })
  eq(shares[1].extra, { mc = 100 / 3, mest = true })  -- exact: three of them cost 100c
  eq(shares[2].extra, { mc = 200, mest = true })
  eq({ shares[1].breakdown.n, shares[1].breakdown.others }, { 3, 1 })
  eq(shares[2].breakdown.mats[1], { id = 2320, n = 5, copper = 500, how = "bought" })
  truthy(C.Empty(p))
end)

test("craft: without a price for every item the cost splits by count, and rounding loses nothing", function()
  local p = C.New(10)
  C.Use(p, 2320, { { o = "bought", n = 1, cost = 100 } }, price)
  local shares = C.Split(p, { { id = 1, n = 1 }, { id = 2, n = 1 }, { id = 3, n = 1 } },
    function(id) return id == 1 and 50 or nil end)
  eq({ shares[1].breakdown.cost, shares[2].breakdown.cost, shares[3].breakdown.cost }, { 33, 33, 34 })
  eq(shares[3].extra, { mc = 34, mest = true })
end)

test("craft: an unpriced material still marks every share", function()
  local p = C.New(10)
  C.Use(p, 2318, { { o = "unknown", n = 1, est = true } }, nil)
  local shares = C.Split(p, { { id = 1, n = 1 }, { id = 2, n = 1 } }, nil)
  eq(shares[1].extra, { mc = 0, mest = true, mun = true })
end)
