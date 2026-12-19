-- Character list: lists the characters Coffer holds and removes one character's records,
-- for the settings page.
local _, ns = ...
local Chars = {}
ns.Chars = Chars

-- One entry per saved character, sorted by key; `current` marks the logged-in one.
function Chars.List(db, currentKey)
  local list = {}
  for key in pairs(db.chars or {}) do
    list[#list + 1] = { key = key, current = key == currentKey }
  end
  table.sort(list, function(a, b) return a.key < b.key end)
  return list
end

-- Does this archived day hold only `key`?
local function ownDay(day, key)
  local only
  for k in pairs(day.chars or {}) do
    if only ~= nil then return false end
    only = k
  end
  return only == key
end

-- Removes everything that belongs to `key` alone. Returns false, changing nothing, for the
-- logged-in or an unknown character. Pooled days (two or more characters) stay as they are.
function Chars.Delete(db, key, currentKey)
  if key == currentKey or db.chars[key] == nil then return false end
  local gone = {}
  for id, s in pairs(db.sessions or {}) do
    if s.char == key then
      gone[id] = true
      db.sessions[id] = nil
    end
  end
  local days = {}
  for dayKey, day in pairs(db.days or {}) do
    if ownDay(day, key) then days[dayKey] = true end
  end
  for dayKey in pairs(days) do db.days[dayKey] = nil end
  for id, dayKey in pairs(db.sessionDay or {}) do
    if days[dayKey] then
      gone[id] = true
      db.sessionDay[id] = nil
    end
  end
  local kept = {}
  for _, ev in ipairs(db.events or {}) do
    if not gone[ev.sid] then kept[#kept + 1] = ev end
  end
  db.events = kept
  if db.sales then
    local keptSales = {}
    for _, s in ipairs(db.sales) do
      if s.c ~= key then keptSales[#keptSales + 1] = s end
    end
    db.sales = keptSales
  end
  db.chars[key] = nil
  if db.alts then db.alts[key] = nil end
  if db.records then db.records[key] = nil end
  if db.farm then db.farm[key] = nil end
  if db.open then db.open[key] = nil end
  if db.transit then db.transit[key] = nil end
  if db.transitAt then db.transitAt[key] = nil end
  return true
end
