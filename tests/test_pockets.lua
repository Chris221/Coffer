-- Pickpocketing and Lockboxes: which loot windows count as which, and the notes kept about them.
require("fake_wow")

local PICK_POCKET, PICK_LOCK, OPENING, SKINNING = 921, 1804, 3365, 8613
local MOB = "Creature-0-1-0-1-116-0000000001"
local OTHER = "Creature-0-1-0-1-117-00000000B1"
local CHEST = "GameObject-0-1-0-1-2850-0000000001"
local BOX = "Item-1-0-4000000000000001"
local LOCKBOX, JUNKBOX, CLAM = 4632, 16882, 5523
local LINEN, WOOL = 2589, 2592

local function rogue()
  local w = new_world({ money = 0 })
  w.class = "ROGUE"
  w:login()
  w.map = 1436
  return w
end

local function cast(w, id) w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", id) end

local function loot(w, slots)
  w.loot = slots
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
end

-- The origin id was last tallied under in the bags, and whether it is an estimate.
local function origin(w, id)
  local list = w:char().tally.bags[id] or {}
  local e = list[#list] or {}
  return e.o, e.est
end

-- Click an item in the bags that holds loot.
local function open(w, id)
  w:add(id, 1)
  local slot = w:slotOf(id)
  w.bag[slot].hasLoot = true
  w.hooks.UseContainerItem(0, slot)
end

test("pockets: a pickpocket's coin and items are Pickpocketing, and so is the sale", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  loot(w, { { n = 0, guid = MOB }, { id = LINEN, n = 2, guid = MOB } })
  w:pay(37)
  w:fire("LOOT_CLOSED")
  w:add(LINEN, 2)
  eq(w:events("loot")[1].o, "pickpocket")
  eq({ origin(w, LINEN) }, { "pickpocket" })
  eq(w:db().recentPickups[#w:db().recentPickups].o, "pickpocket")
  eq(next(w:db().mobs), nil, "no kill")
  eq(next(w:db().drops), nil, "no drop")
  w:fire("MERCHANT_SHOW")
  w:sell(LINEN)
  w:fire("MERCHANT_CLOSED")
  eq(w:events("vendor")[1].o, "pickpocket")
end)

test("pockets: another cast before the window opens (a macro) is still a pickpocket", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  cast(w, 1833)
  loot(w, { { id = LINEN, n = 1, guid = MOB } })
  w:add(LINEN, 1)
  eq(origin(w, LINEN), "pickpocket")
end)

test("pockets: one cast claims one window: a corpse looted right after it is a mob drop", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  loot(w, { { n = 0, guid = MOB } })
  w:pay(5)
  w:fire("LOOT_CLOSED")
  w:wait(1)
  loot(w, { { n = 0, guid = OTHER }, { id = LINEN, n = 1, guid = OTHER } })
  w:pay(9)
  w:add(LINEN, 1)
  eq(w:events("loot")[1].o, "pickpocket")
  eq(w:events("loot")[2].o, "mob")
  eq(origin(w, LINEN), "mob")
  eq(w:db().mobs[117].n, 1)
end)

test("pockets: an empty first event does not use up the cast", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  w.loot = {}
  w:fire("LOOT_READY", false)
  w.loot = { { id = LINEN, n = 1, guid = MOB } }
  w:fire("LOOT_OPENED", false)
  w:add(LINEN, 1)
  eq(origin(w, LINEN), "pickpocket")
end)

test("pockets: a corpse known to be dead is a mob drop however fresh the cast", function()
  local w = rogue()
  w.units.mouseover = { guid = OTHER, name = "Defias Thug", dead = true }
  cast(w, PICK_POCKET) -- it had no pockets: no window came
  loot(w, { { id = LINEN, n = 1, guid = OTHER } })
  w:add(LINEN, 1)
  eq(origin(w, LINEN), "mob")
  eq(w:db().mobs[117].n, 1)
end)

test("pockets: with a source the client hides, the cast is enough", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  loot(w, { { n = 0 }, { id = LINEN, n = 1 } })
  w:pay(12)
  w:add(LINEN, 1)
  eq(w:events("loot")[1].o, "pickpocket")
  eq({ origin(w, LINEN) }, { "pickpocket" })
end)

test("pockets: a living source is a pickpocket for a rogue, and a plain unrecorded drop for anyone else", function()
  local w = rogue()
  w.units.target = { guid = MOB, name = "Defias Pillager", dead = false }
  loot(w, { { n = 0, guid = MOB } })
  w:pay(3)
  eq(w:events("loot")[1].o, "pickpocket")

  local d = new_world({ money = 0 })
  d:login()
  d.units.target = { guid = MOB, name = "Defias Pillager", dead = false }
  loot(d, { { n = 0, guid = MOB } })
  d:pay(3)
  eq(d:events("loot")[1].o, "mob")
  eq(next(d:db().mobs), nil)
end)

test("pockets: skinning and a chest right after a pickpocket cast keep their own activity", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  cast(w, SKINNING)
  loot(w, { { id = 2318, n = 1, guid = OTHER } })
  w:add(2318, 1)
  eq(origin(w, 2318), "skinning")

  local w2 = rogue()
  cast(w2, PICK_POCKET)
  loot(w2, { { id = LINEN, n = 1, guid = CHEST } })
  w2:add(LINEN, 1)
  eq(origin(w2, LINEN), "container")
end)

test("lockboxes: a box's loot is Lockboxes through its window, coin and items, whoever unlocked it", function()
  for _, guid in ipairs({ BOX, false }) do
    local w = new_world({ money = 0 }) -- a druid: never cast Pick Lock
    w:login()
    open(w, LOCKBOX)
    w:wait(1.5)
    loot(w, { { n = 0, guid = guid or nil }, { id = WOOL, n = 3, guid = guid or nil } })
    w:pay(250)
    w:add(WOOL, 3)
    eq(w:events("loot")[1].o, "lockbox", "coin, source " .. tostring(guid))
    eq({ origin(w, WOOL) }, { "lockbox" }, "item, source " .. tostring(guid))
  end
end)

test("lockboxes: a box's loot that shows in no window is Lockboxes too", function()
  local w = rogue()
  open(w, LOCKBOX)
  w:add(WOOL, 3)
  eq({ origin(w, WOOL) }, { "lockbox" })
end)

test("lockboxes: the box is known from its own GUID when the click was not seen", function()
  local w = rogue()
  w.api.C_Item.GetItemIDByGUID = function(guid) return guid == BOX and JUNKBOX or nil end
  loot(w, { { id = WOOL, n = 1, guid = BOX } })
  w:add(WOOL, 1)
  eq(origin(w, WOOL), "lockbox")
end)

test("lockboxes: any other opened item stays Chests & containers", function()
  local w = rogue()
  open(w, CLAM)
  loot(w, { { id = WOOL, n = 1, guid = BOX } })
  w:add(WOOL, 1)
  eq(origin(w, WOOL), "container")

  local w2 = rogue()
  open(w2, CLAM)
  w2:add(WOOL, 1)
  eq(origin(w2, WOOL), "container")
end)

test("lockboxes: a mob looted right after opening a box is still a mob drop", function()
  local w = rogue()
  open(w, LOCKBOX)
  w:wait(1)
  loot(w, { { id = LINEN, n = 1, guid = MOB } })
  w:add(LINEN, 1)
  eq(origin(w, LINEN), "mob")
end)

test("lockboxes: a chest opened with Pick Lock is Lockboxes, one opened normally is not", function()
  for spell, want in pairs({ [PICK_LOCK] = "lockbox", [OPENING] = "container" }) do
    local w = rogue()
    cast(w, spell)
    w:wait(0.3)
    loot(w, { { n = 0, guid = CHEST }, { id = WOOL, n = 1, guid = CHEST } })
    w:pay(80)
    w:add(WOOL, 1)
    eq(w:events("loot")[1].o, want)
    eq(origin(w, WOOL), want)
  end
end)

test("lockboxes: a junkbox is pickpocket loot, and what is in it Lockboxes", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  loot(w, { { id = JUNKBOX, n = 1, guid = MOB } })
  w:add(JUNKBOX, 1)
  w:fire("LOOT_CLOSED")
  eq(origin(w, JUNKBOX), "pickpocket")
  w:wait(60)
  local slot = w:slotOf(JUNKBOX)
  w.bag[slot].hasLoot = true
  w.hooks.UseContainerItem(0, slot)
  loot(w, { { id = WOOL, n = 2, guid = BOX } })
  w:add(WOOL, 2)
  eq(origin(w, WOOL), "lockbox")
end)

test("pockets: neither activity is timed or ranked on the Board, or shared", function()
  local w = rogue()
  cast(w, PICK_POCKET)
  loot(w, { { n = 0, guid = MOB } })
  w:pay(40)
  w:fire("LOOT_CLOSED")
  open(w, LOCKBOX)
  loot(w, { { n = 0, guid = BOX } })
  w:pay(60)
  for _, o in ipairs({ "pickpocket", "lockbox" }) do
    eq(w.ns.Farm.BOARD[o], nil, o)
    eq(w.ns.Share.CODES[o], nil, o)
    eq(w.ns.Craft.FREE[o], true, o .. " costs a craft nothing")
  end
  for _, days in pairs(w:db().farm) do
    for _, acts in pairs(days) do
      eq(acts.mob, nil, "no mob credit")
      eq(acts.pickpocket, nil)
      eq(acts.lockbox, nil)
    end
  end
end)

test("pockets: both can be picked in the Log", function()
  local has = {}
  for _, o in ipairs(rogue().ns.Log.ACTIVITIES) do has[o] = true end
  truthy(has.pickpocket)
  truthy(has.lockbox)
end)

test("pockets: the notes say what a window looked like and what was chosen", function()
  local w = rogue()
  w.units.target = { guid = MOB, name = "Defias Pillager", dead = false }
  cast(w, PICK_POCKET)
  cast(w, 1833)
  w:wait(0.4)
  loot(w, { { n = 0, guid = MOB }, { id = LINEN, n = 1, guid = MOB } })
  eq(w:db().picks, {
    { t = w.api.time(), k = "Creature", cast = 1833, pick = 921, age = 0.4, live = true, n = 2, o = "pickpocket" },
  })
end)

test("pockets: a window the rule just missed is noted, and an ordinary one is not", function()
  local w = rogue()
  loot(w, { { n = 0, guid = OTHER } })
  w:fire("LOOT_CLOSED")
  eq(w:db().picks, {}, "no pick near it")
  cast(w, PICK_POCKET)
  w:wait(5)
  loot(w, { { n = 0, guid = MOB } })
  w:fire("LOOT_CLOSED")
  eq(#w:db().picks, 1)
  eq(w:db().picks[1].o, "mob")
  eq(w:db().picks[1].age, 5)
  w:wait(6)
  loot(w, { { n = 0, guid = OTHER } })
  eq(#w:db().picks, 1, "11 seconds after the cast")
end)

test("lockboxes: an opened box is noted once, with or without a window", function()
  local w = rogue()
  open(w, LOCKBOX)
  loot(w, { { id = WOOL, n = 1, guid = BOX }, { id = LINEN, n = 1, guid = BOX } })
  w:add(WOOL, 1)
  w:add(LINEN, 1)
  eq(#w:db().picks, 1)
  eq(w:db().picks[1].box, LOCKBOX)
  eq(w:db().picks[1].k, "Item")
  eq(w:db().picks[1].o, "lockbox")

  local w2 = rogue()
  open(w2, LOCKBOX)
  w2:add(WOOL, 1)
  w2:add(LINEN, 1)
  eq(#w2:db().picks, 1)
  eq(w2:db().picks[1].k, "bags")
  eq(w2:db().picks[1].box, LOCKBOX)
end)

test("pockets: the newest 200 notes are kept, and none holds a name", function()
  local w = rogue()
  w.units.target = { guid = MOB, name = "Defias Pillager", dead = false }
  for i = 1, 205 do
    cast(w, PICK_POCKET)
    loot(w, { { n = 0, guid = MOB } })
    w:fire("LOOT_CLOSED")
    w:wait(3)
  end
  local picks = w:db().picks
  eq(#picks, 200)
  truthy(picks[200].t > picks[1].t)
  local WORDS = { Creature = true, pickpocket = true }
  for _, p in ipairs(picks) do
    for k, v in pairs(p) do
      if type(v) == "string" then truthy(WORDS[v], k .. " = " .. v) end
    end
  end
end)

test("pockets: a save from before the notes gets an empty list", function()
  local w = new_world({ db = { v = 2 } })
  w:login()
  eq(w:db().picks, {})
end)
