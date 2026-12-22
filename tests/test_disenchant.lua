-- Disenchanting, prospecting and milling: a loot window that comes out of an item in the bags, which is a craft and
-- not a box. What comes out carries what the item cost.
require("fake_wow")

local DISENCHANT, PROSPECT, MILL = 13262, 31252, 51005
local ITEM = "Item-1-0-4000000000000001"
local MOB = "Creature-0-1-0-1-116-0000000001"
local PIKE, DUST, SHARD, ORE = 13057, 2589, 2592, 765 -- the fake client's items standing in
local CLAM = 5523

-- A world whose bags hold n of id, tallied as entry says. The client can read what the window's item is.
local function owner(id, n, entry)
  local w = new_world({ money = 0 })
  w:login()
  w:add(id, n)
  entry.n, entry.s, entry.c = n, w:session().id, w:key()
  w:char().tally.bags[id] = { entry }
  w.api.C_Item.GetItemIDByGUID = function(guid) return guid == ITEM and id or nil end
  w:wait(15) -- past the settling after a login
  return w
end

local function cast(w, id) w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", id) end

local function open(w, slots)
  w.loot = slots
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
end

local function close(w)
  w.loot = {}
  w:fire("LOOT_CLOSED")
end

local function first(w, id) return (w:char().tally.bags[id] or {})[1] or {} end

test("disenchant: the dust is Crafted at what the item cost, the item gone with it", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:remove(PIKE, 1, false)
  w:add(DUST, 3)
  close(w)
  local e = first(w, DUST)
  eq({ e.o, e.n, e.mc, e.mp, e.est, e.loot }, { "crafted", 3, 300 })
  eq(w:char().tally.bags[PIKE], nil)
  eq(w:db().crafts[DUST].mats[1], { id = PIKE, n = 1, copper = 900, how = "bought" })
  eq(w:db().recentPickups[#w:db().recentPickups].o, "crafted")
end)

test("disenchant: the item leaving after the dust, once the window closed, still gives its cost", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:wait(20)                                               -- no auto loot: the player reads the window first
  w:add(DUST, 3)
  eq(first(w, DUST).mp, true, "its cost is not known yet, never 0")
  close(w)
  w:wait(0.4)
  w:remove(PIKE, 1)
  local e = first(w, DUST)
  eq({ e.o, e.mc, e.mp }, { "crafted", 300, nil })
end)

test("disenchant: a bag change while the window waits does not lose what is in it", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:wait(20)
  w.ns.Events.lootWaiting()                                -- asked on any quiet bag update
  w:add(DUST, 3)
  close(w)
  w:remove(PIKE, 1)
  eq({ first(w, DUST).o, first(w, DUST).mc }, { "crafted", 300 })
end)

test("disenchant: the item leaving before the dust gives its cost", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  w:remove(PIKE, 1)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:wait(5)
  w:add(DUST, 3)
  close(w)
  local e = first(w, DUST)
  eq({ e.o, e.mc, e.mp }, { "crafted", 300, nil })
end)

test("disenchant: a drop costs nothing, so its dust is all profit", function()
  local w = owner(PIKE, 1, { o = "mob" })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:add(DUST, 3)
  close(w)
  w:remove(PIKE, 1)
  local e = first(w, DUST)
  eq({ e.o, e.mc, e.mp, e.mun }, { "crafted", 0 })
end)

test("disenchant: the sale counts as Crafted, less what the item cost", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 9 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:remove(PIKE, 1, false)
  w:add(DUST, 3)
  close(w)
  w:wait(10)
  w:fire("MERCHANT_SHOW")
  w:sell(DUST)                                             -- 3 at 13
  w:fire("MERCHANT_CLOSED")
  local e = w:events("vendor")[1]
  eq({ e.o, e.d, e.cost or e.mc }, { "crafted", 39, 9 })
end)

test("disenchant: something else leaving the bags meanwhile is no part of the cost", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  w:add(SHARD, 2)
  w:char().tally.bags[SHARD] = { { o = "bought", cost = 50, n = 2, s = w:session().id, c = w:key() } }
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:remove(SHARD, 1, false)
  w:add(DUST, 3)
  close(w)
  w:remove(PIKE, 1)
  eq(first(w, DUST).mc, 300)
  eq(#w:db().crafts[DUST].mats, 1)
end)

test("disenchant: something else arriving meanwhile is not Crafted", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:remove(PIKE, 1, false)
  w:add(4865, 1, false)                                    -- a grey item from nowhere
  w:add(DUST, 3)
  close(w)
  eq(first(w, DUST).mc, 300)
  eq({ first(w, 4865).o, first(w, 4865).est }, { "mob", true })
end)

test("disenchant: with a source the client hides, the cast is enough", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3 } })
  w:remove(PIKE, 1, false)
  w:add(DUST, 3)
  close(w)
  local e = first(w, DUST)
  eq({ e.o, e.mc, e.est }, { "crafted", 300, nil })
end)

test("disenchant: one after another each keep their own cost", function()
  local w = owner(PIKE, 2, { o = "bought", cost = 900 })
  w:char().tally.bags[PIKE] = {
    { o = "bought", cost = 900, n = 1, s = w:session().id, c = w:key() },
    { o = "bought", cost = 300, n = 1, s = w:session().id, c = w:key() },
  }
  for _ = 1, 2 do
    cast(w, DISENCHANT)
    open(w, { { id = DUST, n = 3, guid = ITEM } })
    w:add(DUST, 3)
    close(w)
    w:remove(PIKE, 1)
    w:wait(3)
  end
  local costs = {}
  for _, e in ipairs(w:char().tally.bags[DUST]) do costs[#costs + 1] = e.mc end
  eq(costs, { 300, 100 })
end)

test("disenchant: a clam or a corpse opened right after is still a chest or a mob drop", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:remove(PIKE, 1, false)
  w:add(DUST, 3)
  close(w)
  w:add(CLAM, 1)
  local slot = w:slotOf(CLAM)
  w.bag[slot].hasLoot = true
  w.hooks.UseContainerItem(0, slot)
  open(w, { { id = SHARD, n = 1, guid = "Item-1-0-4000000000000002" } })
  w:add(SHARD, 1)
  close(w)
  eq(first(w, SHARD).o, "container")
  open(w, { { id = 2318, n = 1, guid = MOB } })
  w:add(2318, 1)
  close(w)
  eq(first(w, 2318).o, "mob")
end)

test("disenchant: a cast that failed to open a window does not claim a clam opened later", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  w:wait(1)
  w:add(CLAM, 1)
  local slot = w:slotOf(CLAM)
  w.bag[slot].hasLoot = true
  w.hooks.UseContainerItem(0, slot)
  open(w, { { id = SHARD, n = 1, guid = "Item-1-0-4000000000000002" } })
  w:add(SHARD, 1)
  eq(first(w, SHARD).o, "container")
end)

test("disenchant: with the enchanting window open it is the same", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  w:fire("TRADE_SKILL_SHOW")
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:add(DUST, 3)
  close(w)
  w:wait(2)
  w:remove(PIKE, 1)
  local e = first(w, DUST)
  eq({ e.o, e.mc, e.mp }, { "crafted", 300, nil })
end)

test("disenchant: a window whose closing was never heard does not hold up the bags for good", function()
  local w = owner(PIKE, 1, { o = "bought", cost = 900 })
  cast(w, DISENCHANT)
  open(w, { { id = DUST, n = 3, guid = ITEM } })
  w:wait(60)
  eq(w.ns.Events.lootWaiting(), true)
  w:wait(180)
  eq(w.ns.Events.lootWaiting(), false)
end)

test("prospecting and milling: five of the stack are used and what comes out shares their cost", function()
  for _, spell in ipairs({ PROSPECT, MILL }) do
    local w = owner(ORE, 12, { o = "bought", cost = 20 })
    cast(w, spell)
    open(w, { { id = DUST, n = 1, guid = ITEM }, { id = SHARD, n = 1, guid = ITEM } })
    w:add(DUST, 1)
    w:add(SHARD, 1)
    close(w)
    w:remove(ORE, 5)
    eq({ first(w, DUST).o, first(w, DUST).mc, first(w, SHARD).o, first(w, SHARD).mc }, { "crafted", 50, "crafted", 50 })
    eq(first(w, ORE).n, 7)
  end
end)
