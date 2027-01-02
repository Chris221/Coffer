local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Origin.lua")
local O = ns.Origin

test("origin: herb spell within 0.5s is herbing", function()
  eq(O.FromLoot({ guidKind = "GameObject", spell = "herb", spellAge = 0.2 }), "herbing")
end)

test("origin: skinning a creature is skinning, not mob", function()
  eq(O.FromLoot({ guidKind = "Creature", spell = "skin", spellAge = 0.3 }), "skinning")
end)

test("origin: stale spell is ignored", function()
  eq(O.FromLoot({ guidKind = "Creature", spell = "skin", spellAge = 0.8 }), "mob")
end)

test("origin: a player's corpse is a battleground, for coin and for any item", function()
  eq({ O.FromLoot({ guidKind = "Corpse" }) }, { "battleground", false })
  eq({ O.FromLoot({ guidKind = "Corpse", itemClass = 7, itemSubClass = 9 }) }, { "battleground", false })
end)

test("origin: GameObject with no spell is container", function()
  eq(O.FromLoot({ guidKind = "GameObject" }), "container")
end)

test("origin: unreadable source falls back to guess, estimated", function()
  local o, est = O.FromLoot({ itemClass = 7, itemSubClass = 9 })
  eq(o, "herbing")
  eq(est, true)
end)

test("origin: fishing loot is fishing", function()
  eq(O.FromLoot({ isFishing = true, guidKind = "GameObject" }), "fishing")
end)

test("origin: mining and opening spells", function()
  eq(O.FromLoot({ guidKind = "GameObject", spell = "mine", spellAge = 0.1 }), "mining")
  eq(O.FromLoot({ guidKind = "GameObject", spell = "open", spellAge = 0.1 }), "container")
  eq(O.FromLoot({ guidKind = "Creature", spell = "open", spellAge = 0.1 }), "mob")
end)

test("origin: Pick Lock makes a chest a lockbox, never a mob or another item", function()
  local function from(kind, age, opened) return O.FromLoot({ guidKind = kind, spell = "lock", spellAge = age, opened = opened }) end
  eq({ from("GameObject", 0.2) }, { "lockbox", false })
  eq({ from(nil, 0.2) }, { "lockbox", false }, "a source the client hides")
  eq({ from("GameObject", 0.8) }, { "container", false }, "stale")
  eq({ from("Creature", 0.2) }, { "mob", false })
  eq({ from("Item", 0.2, 5523) }, { "container", false }, "a clam")
end)

test("origin: a known lockbox, by item ID", function()
  for _, id in ipairs({ 4632, 4638, 5760, 16882, 16885, 29569, 43575, 220376 }) do
    eq(O.Opened(id), "lockbox", id)
  end
  eq(O.Opened(5523), "container")
  eq(O.Opened(nil), "container")
end)

test("origin: readable source is not estimated", function()
  local o, est = O.FromLoot({ guidKind = "Creature" })
  eq(o, "mob")
  eq(est, false)
end)

test("origin: guess by item type", function()
  eq(O.Guess(7, 7, 1), "mining")
  eq(O.Guess(7, 6, 1), "skinning")
  eq(O.Guess(2, 0, 0), "mob")
  eq(O.Guess(2, 0, 2), "unknown")
  eq(O.Guess(nil, nil, nil), "unknown")
end)

test("origin: unreadable and unguessable is unknown", function()
  local o, est = O.FromLoot({ itemClass = 2, itemSubClass = 1, quality = 3 })
  eq(o, "unknown")
  eq(est, false)
end)

test("origin: SpellKind by id and by exact name", function()
  eq(O.SpellKind(2366), "herb")
  eq(O.SpellKind(2575), "mine")
  eq(O.SpellKind(8613), "skin")
  eq(O.SpellKind(7620), "fish")
  eq(O.SpellKind(1804), "lock")
  eq(O.SpellKind(3365), "open")
  eq({ O.SpellKind(13262), O.SpellKind(31252), O.SpellKind(51005) }, { "break", "break", "break" })
  eq(O.SpellKind(999999, "Disenchant"), "break")
  eq(O.SpellKind(999999, "Herb Gathering"), "herb")
  eq(O.SpellKind(999999, "Pick Lock"), "lock")
  eq(O.SpellKind(999999, "Opening"), "open")
  eq(O.SpellKind(999999, "Mining"), "mine")
  eq(O.SpellKind(999999, "Fireball"), nil)
  eq(O.SpellKind(999999, "Mining Pick"), nil)
  eq(O.SpellKind(nil, nil), nil)
end)

test("origin: names learned from known spell IDs", function()
  O.LearnNames(function(id) return id == 2366 and "Kräutersammeln" or nil end)
  eq(O.SpellKind(999001, "Kräutersammeln"), "herb")
  eq(O.SpellKind(999001, "Herb Gathering"), "herb")
end)

-- The mining and fishing IDs GatherMate2 reads names from (unverified in game). The name below is
-- a placeholder for whatever the client answers.
test("origin: the extra mining and fishing spell IDs GatherMate2 reads names from", function()
  eq(O.SpellKind(195122), "mine")
  eq(O.SpellKind(423341), "mine")
  eq(O.SpellKind(471013), "mine")
  eq(O.SpellKind(131476), "fish")
  O.LearnNames(function(id) return id == 471013 and "Name of spell 471013" or nil end)
  eq(O.SpellKind(999002, "Name of spell 471013"), "mine", "any cast with its name")
end)
