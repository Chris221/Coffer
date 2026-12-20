-- Drops: the saved record of which mobs drop each item, its caps and the hover lines.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Drops.lua")
local D = ns.Drops

test("drops: the npc id comes from a creature's GUID only", function()
  eq(D.NpcOf("Creature-0-3767-0-12-1234-0000ABCDEF"), 1234)
  eq(D.NpcOf("Player-4412-0A1B2C3D"), nil)
  eq(D.NpcOf("Pet-0-1-2-3-4-5"), nil)
  eq(D.NpcOf("GameObject-0-1-2-3-4-5"), nil)
  eq(D.NpcOf("Creature-0-1-2-3-x-5"), nil)
  eq(D.NpcOf(nil), nil)
end)

test("drops: corpses, items and places add up, and a name fills in later", function()
  local db = ns.InitDB({})
  D.Corpse(db, 116, nil); D.Corpse(db, 116, nil)
  D.Item(db, 2589, 116, 2, D.Place(1436, "The Molsen Farm"), 100)
  eq(db.mobs[116], { n = 2 })
  eq(db.drops[2589][116], { k = 1, n = 2, t = 100, w = { ["1436:The Molsen Farm"] = 1 } })
  D.Name(db, 116, "Defias Pillager")
  D.Name(db, 999, "Nobody")              -- never looted: no entry made
  eq(db.mobs[116].name, "Defias Pillager")
  eq(db.mobs[999], nil)
end)

test("drops: an empty name leaves a saved name alone", function()
  local db = ns.InitDB({})
  D.Corpse(db, 5, "Boar"); D.Corpse(db, 5, nil); D.Corpse(db, 5, "")
  D.Name(db, 5, "")
  eq(db.mobs[5], { n = 3, name = "Boar" })
end)

test("drops: the rate has one decimal under 10%", function()
  eq(D.Percent(12, 80), "15%")
  eq(D.Percent(1, 250), "0.4%")
  eq(D.Percent(1, 5000), "<0.1%")
  eq(D.Percent(8, 80), "10%")
  eq(D.Percent(3, 0), "100%")             -- n of 0 counts as k, never divides by zero
end)

test("drops: the hover lists the top mobs with rate and place", function()
  local db = ns.InitDB({})
  local names = { [1436] = "Westfall", [-36] = "The Deadmines" }
  local function zoneName(z) return names[z] end
  db.mobs = { [116] = { name = "Defias Pillager", n = 80 }, [117] = { n = 250 },
              [118] = { name = "A", n = 5 }, [119] = { name = "B", n = 5 }, [120] = { name = "C", n = 5 } }
  db.drops[2589] = {
    [116] = { k = 12, n = 15, t = 5, w = { ["1436:The Molsen Farm"] = 9, ["1436:"] = 3 } },
    [117] = { k = 1, n = 1, t = 6, w = { ["1436:Westfall"] = 1 } },
    [118] = { k = 4, n = 4, t = 1, w = { ["-36:Ahn'Qiraj: The Fallen Kingdom"] = 4 } },
    [119] = { k = 1, n = 1, t = 2, w = { ["1436:"] = 1 } },
    [120] = { k = 1, n = 1, t = 3, w = { ["1436:"] = 1 } },
  }
  eq(D.TipLines(db, 2589, zoneName), {
    "Drops from:",
    "  Defias Pillager 15% (12 of 80) · Westfall, The Molsen Farm",
    "  A 80% (4 of 5) · The Deadmines, Ahn'Qiraj: The Fallen Kingdom",
    "  Unknown mob 0.4% (1 of 250) · Westfall",
    "  and 2 more",
  })
  eq(D.TipLines(db, 765, zoneName), {})
end)

test("drops: a mob missing from the mob list reads Unknown mob with n as k", function()
  local db = ns.InitDB({})
  db.drops[1] = { [9] = { k = 2, n = 2, t = 1, w = { ["1436:"] = 2 } } }
  eq(D.TipLines(db, 1, function() return "Westfall" end),
    { "Drops from:", "  Unknown mob 100% (2 of 2) · Westfall" })
end)

test("drops: ties in the hover go to the newest drop, then the lower npc id", function()
  local db = ns.InitDB({})
  db.mobs = { [3] = { name = "C", n = 1 }, [1] = { name = "A", n = 1 }, [2] = { name = "B", n = 1 } }
  db.drops[1] = {
    [3] = { k = 1, n = 1, t = 9, w = { ["1:"] = 1 } },
    [1] = { k = 1, n = 1, t = 5, w = { ["1:"] = 1 } },
    [2] = { k = 1, n = 1, t = 5, w = { ["1:"] = 1 } },
  }
  local lines = D.TipLines(db, 1, function() return "Z" end)
  eq(lines[2]:sub(1, 5), "  C 1")
  eq(lines[3]:sub(1, 5), "  A 1")
  eq(lines[4]:sub(1, 5), "  B 1")
end)

test("drops: a subzone equal to its zone shows just the zone", function()
  local db = ns.InitDB({})
  db.mobs = { [1] = { name = "A", n = 1 } }
  db.drops[1] = { [1] = { k = 1, n = 1, t = 1, w = { [D.Place(1436, "Westfall")] = 1 } } }
  eq(D.TipLines(db, 1, function() return "Westfall" end)[2], "  A 100% (1 of 1) · Westfall")
end)

test("drops: a full item makes room for a new mob, and a mob for a new place", function()
  local db = ns.InitDB({})
  for npc = 1, D.MAX_MOBS do
    for _ = 1, npc do D.Item(db, 765, npc, 1, D.Place(1436, ""), npc) end
  end
  D.Item(db, 765, 500, 1, D.Place(1436, ""), 99)
  eq(db.drops[765][1], nil)              -- fewest corpses went
  eq(db.drops[765][500].k, 1)
  local n = 0
  for _ in pairs(db.drops[765]) do n = n + 1 end
  eq(n, D.MAX_MOBS)
  for i = 1, D.MAX_PLACES + 1 do D.Item(db, 2589, 7, 1, D.Place(1436, "Area " .. i), i) end
  n = 0
  for _ in pairs(db.drops[2589][7].w) do n = n + 1 end
  eq(n, D.MAX_PLACES)
  eq(db.drops[2589][7].w["1436:Area 6"], 1)
end)

test("drops: an old save gets the new lists", function()
  local db = ns.InitDB({ v = 2, chars = {} })
  eq(db.mobs, {}); eq(db.drops, {})
end)
