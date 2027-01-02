local _, ns = ...

-- Works out where a loot window came from. Pure logic, no WoW API, so it is testable.
local Origin = {}
ns.Origin = Origin

Origin.SPELL_WINDOW = 0.5 -- seconds from a gathering spell to the loot window it opened

-- Raw fish itemIDs (fishing loot that has no readable source). Filled in as Chris finds them.
Origin.RAW_FISH = {}

-- Every item whose lock Lockpicking opens (junkboxes too), from the game's own Lock and ItemSparse tables:
-- WoW Forever 1.60.1.71542, Classic Era 1.15.9.71313, TBC Anniversary 2.5.6.71321, Mists 5.5.4.71317 and
-- Retail 12.1.7.71586. A box is opened after it was unlocked, maybe by someone else, so no cast says what it is.
local LOCKBOXES = {}
for _, id in ipairs({
  4632, 4633, 4634, 4636, 4637, 4638, 5046, 5758, 5759, 5760, 6354, 6355, 6712, 7209, 7869, 12033, 13875, 13918,
  16882, 16883, 16884, 16885, 24282, 29569, 31952, 43575, 43622, 43624, 45986, 63349, 68729, 88165, 88567, 106895,
  116920, 121331, 169475, 179311, 180522, 180532, 180533, 186160, 186161, 188787, 190954, 198657, 203743, 204307,
  208838, 220376, 227937, 264475,
}) do LOCKBOXES[id] = true end

-- The origin of what comes out of an item opened from the bags.
function Origin.Opened(itemID)
  return itemID and LOCKBOXES[itemID] and "lockbox" or "container"
end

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
add("open", { 3365, 6247, 6477, 6478, 21651 })
add("lock", { 1804 })
-- Disenchant, Prospecting and Milling: an item in the bags broken down into what a loot window then holds.
add("break", { 13262, 31252, 51005 })

local SPELL_NAMES = {
  ["Herb Gathering"] = "herb",
  ["Mining"] = "mine",
  ["Skinning"] = "skin",
  ["Fishing"] = "fish",
  ["Opening"] = "open",
  ["Pick Lock"] = "lock",
  ["Disenchant"] = "break",
  ["Prospecting"] = "break",
  ["Milling"] = "break",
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

-- info = { guidKind, spell, spellAge, isFishing, broke, pocket, opened, itemClass, itemSubClass, quality, itemID }
-- broke: the window holds what an item was broken down into. pocket: it is a pickpocket.
-- opened: the item opened from the bags just now.
-- Returns origin, estimated.
function Origin.FromLoot(info)
  info = info or {}
  if info.isFishing then return "fishing", false end
  if info.broke then return "crafted", false end
  local fresh = info.spell and info.spellAge and info.spellAge <= Origin.SPELL_WINDOW
  if fresh and SPELL_ORIGIN[info.spell] then return SPELL_ORIGIN[info.spell], false end
  if info.pocket then return "pickpocket", false end
  if info.guidKind == "Creature" then return "mob", false end
  -- A player's corpse: only a battleground lets one be looted (Remove Insignia).
  if info.guidKind == "Corpse" then return "battleground", false end
  if info.guidKind == "Item" then return Origin.Opened(info.opened), false end
  if fresh and info.spell == "lock" and (info.guidKind == "GameObject" or info.guidKind == nil) then return "lockbox", false end
  if info.guidKind == "GameObject" then return "container", false end
  if info.guidKind == nil and Origin.Opened(info.opened) == "lockbox" then return "lockbox", false end
  local guess = Origin.Guess(info.itemClass, info.itemSubClass, info.quality, info.itemID)
  return guess, guess ~= "unknown"
end
