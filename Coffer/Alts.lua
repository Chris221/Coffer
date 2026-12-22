-- Alt list: characters of the player's own, so moves between them are transfers.
-- Keys are "Name-Realm" (realm spaces removed, name first letter uppercased). WoW: Forever characters
-- have surnames, which keys leave out: mail and trades name "Name Surname", and the character's saved
-- surname (db.chars[key].surname, kept at login) tells it from another player's with the same name.
local _, ns = ...
local Alts = {}
ns.Alts = Alts

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Uppercase only an ASCII first letter; leave everything else (UTF-8) untouched.
local function normName(name)
  return (name:gsub("^[a-z]", string.upper))
end

local function normRealm(realm)
  return (realm:gsub("%s+", ""))
end

-- Returns the normalized key, or nil if there is no name.
local function makeKey(input, defaultRealm)
  if type(input) ~= "string" then return nil end
  input = trim(input)
  if input == "" then return nil end
  local name, realm = input:match("^([^-]*)-(.*)$")
  if not name then name = input end
  name = trim(name)
  realm = realm and normRealm(realm) or ""
  if realm == "" then realm = normRealm(defaultRealm or "") end
  if name == "" or realm == "" then return nil end
  return normName(name) .. "-" .. realm
end

-- The normalized "Name-Realm" key, or nil. Does not touch the alt list.
function Alts.Key(name, defaultRealm) return makeKey(name, defaultRealm) end

function Alts.Learn(db, name, realm)
  local key = makeKey(name, realm)
  if key then db.alts[key] = true end
  return key
end

function Alts.Add(db, input, defaultRealm)
  local key = makeKey(input, defaultRealm)
  if not key then return nil, "empty" end
  db.alts[key] = true
  return key
end

function Alts.Remove(db, input, defaultRealm)
  local key = makeKey(input, defaultRealm)
  if key and db.alts[key] then
    db.alts[key] = nil
    return true
  end
  return false
end

-- The key of the player's own character that mail or a trade names, or nil when it is not theirs. A
-- character with no saved surname yet (not logged in since they are kept) matches by name alone.
function Alts.Find(db, name, realm)
  local key = makeKey(name, realm)
  if not key then return nil end
  local first, surname, rest = key:match("^([^%s%-]+)%s+([^%-]+)(%-.+)$")
  if first and db.alts[first .. rest] then
    local char = db.chars and db.chars[first .. rest]
    local known = char and char.surname
    if not known or known:lower() == surname:lower() then return first .. rest end
  end
  return db.alts[key] and key or nil
end

function Alts.Is(db, name, realm) return Alts.Find(db, name, realm) ~= nil end
