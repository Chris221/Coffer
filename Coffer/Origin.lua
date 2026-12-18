local _, ns = ...

-- Works out where a loot window came from. Pure logic, no WoW API, so it is testable.
local Origin = {}
ns.Origin = Origin

Origin.SPELL_WINDOW = 0.5 -- seconds from a gathering spell to the loot window it opened

-- Raw fish itemIDs (fishing loot that has no readable source). Filled in as Chris finds them.
Origin.RAW_FISH = {}

local SPELL_IDS = {}
local function add(kind, ids) for _, id in ipairs(ids) do SPELL_IDS[id] = kind end end
add("herb", { 2366, 2368, 3570, 11993 })
add("mine", { 2575, 2576, 3564, 10248 })
add("skin", { 8613, 8617, 8618, 10768 })
add("fish", { 7620, 7731, 7732, 18248 })
-- More mining and fishing spell IDs, the ones GatherMate2's Collector.lua reads names from.
-- Unverified in game: neither their names nor whether a cast at a node uses them has been seen.
-- LearnNames adds whatever names the client gives them, so every cast with one of those counts.
add("mine", { 195122, 423341, 471013 })
add("fish", { 131476 })
add("open", { 3365, 6247, 6477, 6478, 21651, 1804 })

local SPELL_NAMES = {
  ["Herb Gathering"] = "herb",
  ["Mining"] = "mine",
  ["Skinning"] = "skin",
  ["Fishing"] = "fish",
  ["Opening"] = "open",
  ["Pick Lock"] = "open",
}

function Origin.SpellKind(spellID, spellName)
  if spellID and SPELL_IDS[spellID] then return SPELL_IDS[spellID] end
  if type(spellName) == "string" then return SPELL_NAMES[spellName] end
  return nil
end

-- Adds the client's localized name of every known gathering spell, so a cast with an unknown ID
-- but a translated name is still recognised. nameOf(id) -> string|nil. Idempotent.
function Origin.LearnNames(nameOf)
  for id, kind in pairs(SPELL_IDS) do
    local name = nameOf(id)
    if type(name) == "string" and name ~= "" then SPELL_NAMES[name] = kind end
  end
end

-- Item-type guess, for loot whose source could not be read.
function Origin.Guess(itemClass, itemSubClass, quality, itemID)
  if itemID and Origin.RAW_FISH[itemID] then return "fishing" end
  if itemClass == 7 then
    if itemSubClass == 9 then return "herbing" end
    if itemSubClass == 7 then return "mining" end
    if itemSubClass == 6 then return "skinning" end
  end
  if quality == 0 then return "mob" end
  return "unknown"
end

local SPELL_ORIGIN = { herb = "herbing", mine = "mining", skin = "skinning", fish = "fishing" }

-- info = { guidKind, spell, spellAge, isFishing, itemClass, itemSubClass, quality, itemID }
-- Returns origin, estimated.
function Origin.FromLoot(info)
  info = info or {}
  if info.isFishing then return "fishing", false end
  local fresh = info.spell and info.spellAge and info.spellAge <= Origin.SPELL_WINDOW
  if fresh and SPELL_ORIGIN[info.spell] then return SPELL_ORIGIN[info.spell], false end
  if info.guidKind == "Creature" then return "mob", false end
  if info.guidKind == "GameObject" or info.guidKind == "Item" then return "container", false end
  local guess = Origin.Guess(info.itemClass, info.itemSubClass, info.quality, info.itemID)
  return guess, guess ~= "unknown"
end
