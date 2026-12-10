-- Alt list: characters of the player's own, so moves between them are transfers.
-- Keys are "Name-Realm" (realm spaces removed, name first letter uppercased).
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

function Alts.Is(db, name, realm)
  local key = makeKey(name, realm)
  return key ~= nil and db.alts[key] == true
end
