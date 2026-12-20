-- Share: what a leaderboard update holds, the wire it travels on, and the checks on what arrives.
require("fake_wow")

local T = os.time({ year = 2026, month = 12, day = 15, hour = 6 })
local NOW = T + 2 * 86400
local ID = "AbCdEfGh12"

local function newns()
  local ns = load_addon({}, "Coffer/Core.lua")
  for _, f in ipairs({ "Sessions", "Query", "Sales", "Wealth", "Chars", "Records", "Farm", "Board", "Share" }) do
    load_addon(ns, "Coffer/" .. f .. ".lua")
  end
  return ns
end

local ns = newns()
local F, Share = ns.Farm, ns.Share

local function newdb(keys)
  local chars = {}
  for _, k in ipairs(keys) do chars[k] = {} end
  return ns.InitDB({ chars = chars })
end

-- Farms `sec` seconds of activity o in zone z for char, earning `cu` copper, through Farm's writers.
local function farm(db, char, o, z, sec, cu, base)
  base = base or T
  F.Start(char, base)
  local t, left = base, sec
  while left > 0 do
    local step = math.min(left, 300)
    t, left = t + step, left - step
    F.Clock(db, char, o, z, t)
  end
  if cu and cu > 0 then
    F.Credit(db, { char = char }, { o = o, ch = "coin", cat = "loot", z = z, d = cu, t = base })
  end
end

local function payload(db, current) return Share.Payload(db, NOW, current) end

-- Fake-world helpers, as test_farm drives the game.
local function loot(w, slots)
  w.loot = slots
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
end

local function herb(w, n)
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  w:wait(0.3)
  loot(w, { { id = 765, n = n, guid = "GameObject-0-1-2-3-4-5" } })
  w:wait(0.2)
  w:add(765, n)
  w:fire("LOOT_CLOSED")
end

local function kill(w, coin)
  loot(w, { { n = 0, guid = "Creature-0-1-2-3-4-5" } })
  w:pay(coin)
  w:fire("LOOT_CLOSED")
end

local DEADMINES = { name = "The Deadmines", type = "party", id = 36 }

test("share: an update round-trips", function()
  local w = new_world({ money = 10 })
  w:login()
  w:wait(400)
  herb(w, 3)
  w:wait(120)
  herb(w, 3)
  w.map = 1437
  w:wait(100)
  herb(w, 2)
  w.map = nil
  w.instance = DEADMINES
  w:wait(60)
  kill(w, 37)
  w:wait(20)
  kill(w, 5)
  local alty = new_world({ name = "Alty", db = w:db() })
  alty:login()
  farm(w:db(), "Alty-Realm", "mining", 1448, 600, 90, w.api.time() - 3600)
  w:db().chars["Mainy-Realm"].class = "DRUID"
  w:db().chars["Mainy-Realm"].level = 70

  local p = w.ns.Share.Payload(w:db(), w.api.time(), "Mainy-Realm")
  eq(#p.chars, 2)
  eq(p.chars[1].named, true)
  eq(p.chars[2].named, false)
  eq(p.chars[1].class, "DRUID")
  eq(p.chars[1].level, 70)
  eq(p.names[36], "The Deadmines")
  truthy(p.chars[1].acts.herbing.zones[1448], "herbs in the first zone")
  truthy(p.chars[1].acts.herbing.zones[1437], "herbs in the second zone")
  truthy(p.chars[1].acts.mob.zones[-36], "kills in the Deadmines")
  eq(p.chars[2].acts.mining.sec, 600)
  eq(p.chars[2].acts.mining.cu, 90)
  eq(w.ns.Share.Decode(w.ns.Share.Encode(p)), p)
end)

test("share: an update without the character being played", function()
  local db = newdb({ "Ann-R", "Bob-R" })
  farm(db, "Ann-R", "herbing", 1448, 600, 10)
  farm(db, "Bob-R", "mining", 1448, 900, 20)
  local p = payload(db, "Cid-R")
  local text = Share.Encode(p)
  truthy(not text:find("N"), "no N record")
  local back = Share.Decode(text)
  eq(#back.chars, 2)
  for _, ch in ipairs(back.chars) do eq(ch.named, false) end
  eq(back, p)
end)

test("share: the sender stays inside the receiver's limits", function()
  local db = newdb({ "Ann-R" })
  db.instances = {}
  for i = 1, 35 do
    farm(db, "Ann-R", "mob", -i, 300 + i * 10, 5)
    db.instances[i] = "Dungeon " .. i .. " " .. string.rep("x", 70)
  end
  db.chars["Ann-R"].class = "MADEUP"
  db.chars["Ann-R"].level = 300
  local p = payload(db, "Ann-R")
  eq(p.chars[1].class, "MADEUP")
  local back = Share.Decode(Share.Encode(p))
  truthy(back, "the update decodes")
  eq(back.chars[1].class, nil)
  eq(back.chars[1].level, nil)
  local n = 0
  for id, name in pairs(back.names) do
    n = n + 1
    truthy(#name <= 64, "a name over 64 bytes")
    truthy(id >= 6, "the 30 with the most seconds are kept, not " .. id)
  end
  eq(n, 30)
  local zones = 0
  for _ in pairs(back.chars[1].acts.mob.zones) do zones = zones + 1 end
  eq(zones, 30)
end)

test("share: of more than 30 instances the 30 with the most seconds keep their names", function()
  local db = newdb({ "Ann-R", "Bob-R" })
  db.instances = {}
  for i = 1, 35 do
    -- 18 dungeons on one character and 17 on the other: no activity holds more than 30 zones.
    farm(db, i <= 18 and "Ann-R" or "Bob-R", "mob", -i, 300 + i * 10, 5)
    db.instances[i] = "Dungeon " .. i .. " " .. string.rep("x", 70)
  end
  local back = Share.Decode(Share.Encode(payload(db, "Ann-R")))
  local zones = 0
  for _, ch in ipairs(back.chars) do
    for _ in pairs(ch.acts.mob.zones) do zones = zones + 1 end
  end
  eq(zones, 35, "every zone goes; only the names are capped")
  local ids = {}
  for id, name in pairs(back.names) do
    ids[#ids + 1] = id
    truthy(#name <= 64, "a name over 64 bytes")
  end
  table.sort(ids)
  local want = {}
  for i = 6, 35 do want[#want + 1] = i end
  eq(ids, want)
end)

test("share: an update holds no names, realms or gold", function()
  local db = newdb({ "Mainy-Realm", "Alty-Realm" })
  db.instances = { [36] = "The Deadmines" }
  db.gold = 123456789
  farm(db, "Mainy-Realm", "herbing", 1448, 600, 10)
  farm(db, "Alty-Realm", "mob", -36, 600, 10)
  local text = Share.Encode(payload(db, "Mainy-Realm"))
  truthy(not text:find("Alty"), "an alt's name")
  truthy(not text:find("Mainy"), "the character's name")
  truthy(not text:find("Realm"), "a realm")
  for _, ch in ipairs(Share.Decode(text).chars) do
    local keys = {}
    for k in pairs(ch) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do truthy(({ named = 1, class = 1, level = 1, acts = 1 })[k], "field " .. k) end
  end
end)

test("share: characters and zones are trimmed to the limits", function()
  local keys, db = {}, nil
  for i = 1, 25 do keys[i] = string.format("Char%02d-R", i) end
  db = newdb(keys)
  for i, key in ipairs(keys) do farm(db, key, "mining", 1448, 300 * i, 10) end
  for z = 1, 40 do farm(db, "Char01-R", "herbing", z, 300 + z * 3, 7) end
  local untrimmed = payload(db, "Char03-R")
  local back = Share.Decode(Share.Encode(untrimmed))
  eq(#back.chars, 20)
  eq(back.chars[1].named, true)
  local named = 0
  for _, ch in ipairs(back.chars) do if ch.named then named = named + 1 end end
  eq(named, 1)
  -- Char01 mined least, but 40 zones of herbing put it second; then the most mining seconds.
  eq(back.chars[2].acts.herbing ~= nil, true)
  eq(back.chars[3].acts.mining.sec, 7500)
  local herb
  for _, ch in ipairs(back.chars) do if ch.acts.herbing then herb = ch.acts.herbing end end
  truthy(herb, "the herbing character is kept")
  local zones = 0
  for _ in pairs(herb.zones) do zones = zones + 1 end
  eq(zones, 30)
  local want
  for _, ch in ipairs(untrimmed.chars) do if ch.acts.herbing then want = ch.acts.herbing end end
  eq({ herb.sec, herb.cu }, { want.sec, want.cu })
  for z = 11, 40 do truthy(herb.zones[z], "zone " .. z .. " has the most seconds") end
  for z = 1, 10 do eq(herb.zones[z], nil) end
end)

test("share: a long update fits in MAX_PARTS", function()
  local keys = {}
  for i = 1, 20 do keys[i] = string.format("Char%02d-R", i) end
  local db = newdb(keys)
  db.instances = {}
  local totals = {}
  for i, key in ipairs(keys) do
    totals[key] = {}
    for _, o in ipairs(ns.Farm.ORDER) do
      for z = 1, 30 do
        farm(db, key, o, -(1000000 + i * 1000 + z), 300 + z, 9)
        db.instances[1000000 + i * 1000 + z] = "Instance " .. i .. " " .. z
      end
    end
  end
  local p = payload(db, keys[1])
  local text = Share.Encode(p)
  local parts = Share.Parts(text, "f", ID, 7)
  truthy(#parts <= 20, "parts: " .. #parts)
  for _, m in ipairs(parts) do truthy(#m <= 255, "a part of " .. #m .. " bytes") end
  local back = Share.Decode(text)
  eq(#back.chars, 20)
  for i, ch in ipairs(back.chars) do
    for _, o in ipairs(ns.Farm.ORDER) do
      eq({ ch.acts[o].sec, ch.acts[o].cu }, { p.chars[i].acts[o].sec, p.chars[i].acts[o].cu }, "totals of " .. o)
    end
  end
end)

test("share: instance names are escaped and cleaned", function()
  local db = newdb({ "Ann-R" })
  db.instances = { [5] = "Hellfire Citadel: Ramparts;|cffff0000x", [6] = string.rep("\208\144", 40) }
  farm(db, "Ann-R", "mob", -5, 600, 10)
  farm(db, "Ann-R", "mob", -6, 300, 10)
  local text = Share.Encode(payload(db, "Ann-R"))
  local rec = text:match("I5=([^;]*)")
  truthy(rec and not rec:find("[;:|]"), "specials are escaped: " .. tostring(rec))
  local back = Share.Decode(text)
  eq(back.names[5], "Hellfire Citadel: Ramparts;cffff0000x")
  truthy(#back.names[6] <= 64, "cut to 64 bytes")
  eq(#back.names[6] % 2, 0, "no broken character")
  eq(back.names[6], string.rep("\208\144", 32))
  -- Another sender's raw bytes: control characters and bars come out, an empty name is dropped.
  local from = Share.Decode("A,/b600:10,-7:600:10,-8:100:1;I7=a%01b%7Cc%00;I8=%01%7C")
  eq(from.names[7], "abc")
  eq(from.names[8], nil)
  eq(Share.Decode("A,;I7=x/y"), nil)
  eq(Share.Decode("A,;I7=100%"), nil)
  eq(Share.Decode("A,;I7=%4"), nil)
end)

test("share: messages parse", function()
  eq(Share.Parse(Share.Message("hello", "f", ID)), { kind = "hello", client = "f", id = ID })
  eq(Share.Parse(Share.Message("stop", "r", ID)), { kind = "stop", client = "r", id = ID })
  eq(Share.Parse(Share.Message("check", "e", 123456789)), { kind = "check", client = "e", nonce = 123456789 })
  eq(Share.Message("hello", "f", ID), "1HfAbCdEfGh12")
  local text = Share.Encode(Share.Decode("N,/h600:10,1448:600:10"))
  local parts = Share.Parts(text, "m", ID, 4242)
  eq(#parts, 1)
  eq(parts[1], "1UmAbCdEfGh12,4242,1,1:" .. text)
  eq(Share.Parse(parts[1]), { kind = "part", client = "m", id = ID, mid = 4242, i = 1, n = 1, chunk = text })
  local long = string.rep("a", 500)
  local many = Share.Parts(long, "t", ID, 1)
  eq(#many, 3)
  local joined = {}
  for i, m in ipairs(many) do
    local parsed = Share.Parse(m)
    eq({ parsed.i, parsed.n }, { i, 3 })
    joined[i] = parsed.chunk
  end
  eq(table.concat(joined), long)
  local empty = Share.Parts("", "f", ID, 9)
  eq(#empty, 1)
  eq(Share.Parse(empty[1]).chunk, "")
  eq(Share.Parse(empty[1]).n, 1)
  -- A chunk may hold the separators themselves.
  eq(Share.Parse("1UfAbCdEfGh12,1,2,2:a:b,c").chunk, "a:b,c")
end)

local function part(from, mid, i, n, chunk)
  return { kind = "part", client = "f", id = from, mid = mid, i = i, n = n, chunk = chunk }
end

test("share: parts join in any order, never with one missing, and expire", function()
  local bufs = {}
  eq(Share.Join(bufs, "Ann", part(ID, 1, 2, 3, "bb"), 100), nil)
  eq(Share.Join(bufs, "Ann", part(ID, 1, 1, 3, "aa"), 101), nil)
  eq(Share.Join(bufs, "Ann", part(ID, 1, 3, 3, "cc"), 102), "aabbcc")
  eq(next(bufs), nil, "a joined buffer is removed")

  eq(Share.Join(bufs, "Ann", part(ID, 2, 1, 3, "aa"), 200), nil)
  eq(Share.Join(bufs, "Ann", part(ID, 2, 3, 3, "cc"), 201), nil)
  truthy(next(bufs), "waiting for part 2")
  Share.Expire(bufs, 201 + Share.JOIN_TIMEOUT - 1)
  truthy(next(bufs), "not yet")
  Share.Expire(bufs, 201 + Share.JOIN_TIMEOUT)
  eq(next(bufs), nil, "dropped after the timeout")

  -- Two senders, interleaved, even with the same update number.
  eq(Share.Join(bufs, "Ann", part(ID, 1, 1, 2, "A1"), 300), nil)
  eq(Share.Join(bufs, "Bob", part("ZzZzZzZz99", 1, 1, 2, "B1"), 300), nil)
  eq(Share.Join(bufs, "Bob", part("ZzZzZzZz99", 1, 2, 2, "B2"), 301), "B1B2")
  eq(Share.Join(bufs, "Ann", part(ID, 1, 2, 2, "A2"), 302), "A1A2")
  eq(next(bufs), nil)

  -- The 301st buffer drops the one whose last part came longest ago.
  for k = 1, 300 do Share.Join(bufs, "P" .. k, part(ID, 1, 1, 2, "x"), 1000 + k) end
  local count = function() local c = 0 for _ in pairs(bufs) do c = c + 1 end return c end
  eq(count(), 300)
  eq(Share.Join(bufs, "P301", part(ID, 1, 1, 2, "x"), 2000), nil)
  eq(count(), 300)
  eq(bufs["P1:" .. ID .. ":1"], nil, "the oldest went")
  truthy(bufs["P2:" .. ID .. ":1"], "the next oldest stays")
  truthy(bufs["P301:" .. ID .. ":1"], "the new one stays")

  -- A one-part update returns at once and leaves the buffers as they were.
  local before = count()
  eq(Share.Join(bufs, "Cid", part(ID, 5, 1, 1, "whole"), 3000), "whole")
  eq(count(), before)
  eq(bufs["Cid:" .. ID .. ":5"], nil)
end)

test("share: a new id is ten letters or digits from the generator", function()
  local picks = {}
  local id = Share.NewID(function(a, b)
    eq({ a, b }, { 1, 62 })
    picks[#picks + 1] = 1
    return #picks
  end)
  eq(#id, 10)
  eq(id, "ABCDEFGHIJ")
  eq(Share.NewID(function() return 62 end), "9999999999")
  truthy(Share.NewID(math.random):find("^[A-Za-z0-9]+$"))
end)

local function chars(n)
  local out = {}
  for i = 1, n do out[i] = "A,/h60:1" end
  return table.concat(out, ";")
end

local function zones(n, dup)
  local out = { "A,/h9999:1" }
  for z = 1, n do out[#out + 1] = (dup and 1 or z) .. ":1:0" end
  return table.concat(out, ",")
end

test("share: bad updates are dropped", function()
  truthy(Share.Decode("N,/h60:1"), "the control: a good update decodes")
  truthy(Share.Decode(""), "an empty update decodes")
  eq(#Share.Decode("").chars, 0)
  local bad = {
    "X", "N", "N,/x60:1", "N,/h60:1;", ";N,/h60:1",
    "A,/h60:1,1448:61:0", -- zone seconds above the total
    "A,201/h60:1", "A,0/h60:1", "AKNIGHT,70/h60:1", "Adruid,70",
    "A,/h-1:1", "A,/h1.5:1", "A,/h0x1F:1", "A,/h1e999:1", "A,/h2592001:1", "A,/h 5:1",
    "A,/h60:1234567890123", "A,/h1234567890123:1",
    "A,/h60:1,1:1:1234567890123",
    "A,/h60:1,-12345678:1:0",
    "A,/h60:1,1.5:1:0", "A,/h60:1,0x1:1:0", "A,/h60:1,1:1", "A,/h60:1,1:1:0:0",
    chars(21), "N,/h60:1;N,/h60:1", "A,/h60:1/h60:1", "A,/h60:1/z60:1",
    zones(31), zones(2, true),
    "A,/h60:1/", "A,70", -- a level but no class is fine; the trailing slash is not
    "A,/h60", "A,/h:1",
    "A,;I1", "A,;I=x", "A,;Ix=y", "A,;I5=a;I5=b",
  }
  -- "A,70" is fine (a level, no activities); only the others must fail.
  for _, s in ipairs(bad) do
    if s == "A,70" then
      truthy(Share.Decode(s), s)
    else
      eq(Share.Decode(s), nil, "update " .. string.format("%q", s))
    end
  end
  truthy(Share.Decode(zones(30)), "30 zones are fine")
  truthy(Share.Decode(chars(20)), "20 characters are fine")
  local names = {}
  for i = 1, 31 do names[i] = "I" .. i .. "=n" .. i end
  eq(Share.Decode(table.concat(names, ";")), nil, "31 names")
  local thirty = Share.Decode(table.concat(names, ";", 1, 30)).names
  eq(thirty[30], "n30")
  eq(Share.Decode(string.rep("a", 6000)), nil)
  eq(Share.Decode(nil), nil)
  eq(Share.Decode(12), nil)
end)

test("share: bad messages are dropped", function()
  local ok = "1UfAbCdEfGh12,7,1,2:x"
  truthy(Share.Parse(ok), "the control")
  local bad = {
    "2HfAbCdEfGh12", "1XfAbCdEfGh12", "", "1", "1H", "1Hf",
    "1HfAbCdEfGh1", "1HfAbCdEfGh123", "1HfAbCdEfGh-2", "1UfAbCdEfG-12,7,1,2:x",
    "1UfAbCdEfGh12,7,0,2:x", "1UfAbCdEfGh12,7,3,2:x", "1UfAbCdEfGh12,7,1,21:x",
    "1UfAbCdEfGh12,7,1,2", "1UfAbCdEfGh12,,1,2:x", "1UfAbCdEfGh12,12345,1,2:x",
    "1UfAbCdEfGh12,7,001,2:x", "1UfAbCdEfGh12,7,1,2x:x", "1UfAbCdEfGh12,0x7,1,2:x",
    "1Cf", "1Cf1234567890", "1Cfabc", "1Cf-1", "1Cf1e5", "1CfAbCdEfGh12", "1H1AbCdEfGh12",
    "1UfAbCdEfGh12,7,1,2:" .. string.rep("x", 236), -- 256 bytes
    "1HfAbCdEfGh12 ", "1SfAbCdEfGh12x",
  }
  for _, s in ipairs(bad) do eq(Share.Parse(s), nil, "message " .. string.format("%q", s)) end
  eq(Share.Parse("1UfAbCdEfGh12,7,1,2:" .. string.rep("x", 235)).n, 2, "255 bytes is the most")
  eq(Share.Parse("1UfAbCdEfGh12,7,1,20:x").n, 20)
  eq(Share.Parse(nil), nil)
  eq(Share.Parse(5), nil)
end)

test("share: no input raises an error", function()
  math.randomseed(1)
  local function randomBytes(n)
    local t = {}
    for i = 1, n do t[i] = string.char(math.random(0, 255)) end
    return table.concat(t)
  end
  local seeds = {
    Share.Message("hello", "f", ID), Share.Message("stop", "f", ID), Share.Message("check", "f", 42),
    Share.Parts("N,/h600:10,1448:600:10;A,/b300:5,-36:300:5;I36=The Deadmines", "f", ID, 3)[1],
    "N" .. "DRUID,70/h600:10,1448:600:10/m60:1", "A,/h1:1;I9=%41%4",
  }
  local inputs = {}
  for _ = 1, 2000 do inputs[#inputs + 1] = randomBytes(math.random(0, 300)) end
  for _, s in ipairs(seeds) do
    for _ = 1, 60 do
      local c = { s:byte(1, -1) }
      for _ = 1, math.random(1, 4) do
        if #c > 0 then c[math.random(1, #c)] = math.random(0, 255) end
      end
      local m = {}
      for i, b in ipairs(c) do m[i] = string.char(b) end
      local mutated = table.concat(m)
      inputs[#inputs + 1] = mutated
      inputs[#inputs + 1] = s:sub(1, math.random(0, #s))
      inputs[#inputs + 1] = s:sub(math.random(1, #s))
      inputs[#inputs + 1] = s .. s
      inputs[#inputs + 1] = (mutated .. ";"):rep(math.random(1, 8))
    end
  end
  local bufs = {}
  for _, s in ipairs(inputs) do
    local ok, m = pcall(Share.Parse, s)
    truthy(ok, "Parse raised: " .. tostring(m))
    local okj, joined = pcall(Share.Join, bufs, "X", m, 100)
    truthy(okj, "Join raised: " .. tostring(joined))
    local okd, p = pcall(Share.Decode, joined or s)
    truthy(okd, "Decode raised: " .. tostring(p))
    truthy(p == nil or type(p) == "table", "Decode gave a " .. type(p))
    local okc, q = pcall(Share.Decode, m and m.chunk or s:sub(2))
    truthy(okc, "Decode of a chunk raised: " .. tostring(q))
  end
  local okx, err = pcall(Share.Expire, bufs, 1000)
  truthy(okx, tostring(err))
  eq(next(bufs), nil)
end)

-- Another player's decoded update, made with Coffer's own encoder in a world of its own.
local function otherUpdate(keys)
  local odb = newdb(keys)
  for i, k in ipairs(keys) do farm(odb, k, "herbing", 1448, 3600 * i, 1000 * i, T + i * 7200) end
  return Share.Decode(Share.Encode(Share.Payload(odb, NOW, keys[1])))
end

test("share: an update replaces all of a player's lines", function()
  local db = newdb({})
  local p3 = otherUpdate({ "Bob-R", "Bobtwo-R", "Bobthree-R" })
  Share.Apply(db, ID, "Bob", p3, NOW)
  eq(#db.peers[ID].chars, 3)
  eq(db.peers[ID].name, "Bob")
  eq(db.peers[ID].heard, NOW)
  local p2 = otherUpdate({ "Bobalt-R", "Bobx-R" })
  Share.Apply(db, ID, "Bobalt", p2, NOW + 10)
  eq(#db.peers[ID].chars, 2)
  eq(db.peers[ID].name, "Bobalt")
  eq(db.peers[ID].heard, NOW + 10)
  eq(db.peers[ID].names, p2.names)
end)

local function size(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- Comm passes its SameName with the home realm; here names match when equal.
local function same(a, b) return a == b end

test("share: a sender's new id replaces their old ones, and who sent it is saved", function()
  local db = newdb({})
  local p = otherUpdate({ "Ccc-R" })
  for i = 1, 500 do Share.Apply(db, string.format("Qq%08d", i), "Ccc", p, NOW + i, "Ccc-Realm", same) end
  eq(size(db.peers), 1, "one character is one player")
  truthy(db.peers.Qq00000500, "the newest id stays")
  eq(db.peers.Qq00000500.from, "Ccc-Realm")
  -- Another sender's lines stay, and the same id again replaces only its own.
  Share.Apply(db, "Ddd0000001", "Ddd", p, NOW, "Ddd-Realm", same)
  Share.Apply(db, "Qq00000500", "Ccc", p, NOW + 600, "Ccc-Realm", same)
  eq(size(db.peers), 2)
  -- The comparison decides, so a name with the realm left off can match.
  Share.Apply(db, "Ccc0000002", "Ccc", p, NOW + 700, "Ccc", function(a, b) return a:match("^[^-]*") == b:match("^[^-]*") end)
  eq(db.peers.Qq00000500, nil)
  truthy(db.peers.Ccc0000002)
  truthy(db.peers.Ddd0000001, "another sender's stay")
  Share.Apply(db, "Cc00000003", "Cc", p, NOW, "Cc-Realm", same)
  Share.Apply(db, "Cccc000004", "Cccc", p, NOW, "Cccc-Realm", same)
  truthy(db.peers.Ccc0000002, "a shorter or longer name with the same start is someone else")
  -- With no comparison, equal names match.
  Share.Apply(db, "Ddd0000002", "Ddd", p, NOW, "Ddd-Realm")
  eq(db.peers.Ddd0000001, nil)
end)

test("share: at most MAX_PEERS players are kept, the oldest heard going first", function()
  eq(Share.MAX_PEERS, 1000)
  local db = newdb({})
  local p = otherUpdate({ "Ccc-R" })
  for i = 1, 1001 do
    -- Heard in a shuffled order: number 7 is heard first of all.
    local heard = i == 7 and NOW - 100 or NOW + i
    Share.Apply(db, string.format("Pp%08d", i), "P" .. i, p, heard, "P" .. i .. "-Realm", same)
  end
  eq(size(db.peers), 1000)
  eq(db.peers.Pp00000007, nil, "the oldest heard is gone")
  truthy(db.peers.Pp00000001 and db.peers.Pp00001001)
  -- The one just heard always stays, whatever its clock says.
  Share.Apply(db, "Late000001", "Late", p, NOW - 999, "Late-Realm", same)
  eq(size(db.peers), 1000)
  truthy(db.peers.Late000001)
  eq(db.peers.Pp00000001, nil, "the next oldest went instead")
end)

test("share: a peer saved without who sent it shows, ages out and is capped like the others", function()
  local db = newdb({})
  local p = otherUpdate({ "Old-R" })
  db.peers.OldSave001 = { name = "Old", heard = NOW - 10, chars = p.chars, names = p.names }
  eq(#ns.Board.Peers(db), 1, "it shows")
  Share.Apply(db, "New0000001", "Old", p, NOW, "Old-Realm", same)
  truthy(db.peers.OldSave001, "a sender's new id can't tell it is theirs")
  for i = 2, 999 do Share.Apply(db, string.format("New%07d", i), "N" .. i, p, NOW + i, "N" .. i .. "-Realm", same) end
  eq(size(db.peers), 1000)
  truthy(db.peers.OldSave001)
  Share.Apply(db, "New0001000", "N1000", p, NOW + 1000, "N1000-Realm", same)
  eq(size(db.peers), 1000)
  eq(db.peers.OldSave001, nil, "capped: it was the oldest heard")
  db.peers.OldSave002 = { name = "Older", heard = NOW - Share.AGE - 1, chars = p.chars, names = p.names }
  db.peers.OldSave003 = { name = "Recent", heard = NOW, chars = p.chars, names = p.names }
  Share.PrunePeers(db, NOW)
  eq(db.peers.OldSave002, nil, "aged out")
  truthy(db.peers.OldSave003)
end)

test("share: stop removes a player's lines", function()
  local db = newdb({})
  Share.Apply(db, ID, "Bob", otherUpdate({ "Bob-R" }), NOW)
  Share.Apply(db, "ZzZzZzZz99", "Cy", otherUpdate({ "Cy-R" }), NOW)
  Share.Stop(db, ID)
  eq(db.peers[ID], nil)
  truthy(db.peers["ZzZzZzZz99"] ~= nil)
  Share.Stop(db, "nobody")
end)

test("share: players not heard from for 30 days go at initial login only", function()
  local w = new_world({ money = 1000 })
  w:login()
  local d, t = w:db(), w.api.time()
  d.peers.OldOldOld1 = { name = "Old", heard = t - Share.AGE - 1, chars = {}, names = {} }
  d.peers.NewNewNew1 = { name = "New", heard = t - 29 * 86400, chars = {}, names = {} }
  w:fire("PLAYER_ENTERING_WORLD", false, true)
  truthy(w:db().peers.OldOldOld1 ~= nil)
  truthy(w:db().peers.NewNewNew1 ~= nil)
  w:login()
  eq(w:db().peers.OldOldOld1, nil)
  truthy(w:db().peers.NewNewNew1 ~= nil)
  local db = newdb({})
  db.peers.A = { heard = NOW - Share.AGE }
  db.peers.B = { heard = NOW - Share.AGE - 1 }
  Share.PrunePeers(db, NOW)
  truthy(db.peers.A ~= nil)
  eq(db.peers.B, nil)
end)

test("share: Hide hides every line of a player, and Show them again brings them back", function()
  local db = newdb({})
  Share.Apply(db, ID, "Bob", otherUpdate({ "Bob-R", "Bobtwo-R" }), NOW)
  eq(#ns.Board.Peers(db), 2)
  eq(Share.HiddenCount(db), 0)
  Share.Hide(db, ID, "Bob")
  eq(db.hidden[ID], "Bob")
  eq(#ns.Board.Peers(db), 0)
  eq(Share.HiddenCount(db), 1)
  truthy(db.peers[ID] ~= nil, "hiding keeps the saved lines")
  Share.ShowHidden(db)
  eq(Share.HiddenCount(db), 0)
  eq(#ns.Board.Peers(db), 2)
end)

test("share: an old save gains peers and hidden", function()
  local db = ns.InitDB({ chars = {} })
  eq(db.peers, {})
  eq(db.hidden, {})
  local kept = ns.InitDB({ peers = { A = { name = "A" } }, hidden = { B = "B" } })
  eq(kept.peers.A.name, "A")
  eq(kept.hidden.B, "B")
end)
