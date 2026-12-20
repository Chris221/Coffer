local _, ns = ...

-- Board: ranks characters by gold per hour for one farming activity over the last 30 days.
-- Pure: no frames, no game API. Entries are { key, name, class, level, you, current, acts } with
-- acts as Farm.Summary makes it; later versions add other players' entries to the same function.

local Board = {}
ns.Board = Board

local L = ns.L

function Board.Rate(cu, sec)
  if not sec or sec <= 0 then return 0 end
  return math.floor((cu or 0) * 3600 / sec)
end

local function realmOf(key)
  return key and key:match("^[^-]*-(.*)$")
end

-- One entry per saved character that has farm data.
function Board.Own(db, now, currentKey)
  local entries = {}
  local home = realmOf(currentKey)
  for key in pairs(db.farm or {}) do
    local ch = db.chars and db.chars[key]
    if ch then
      local name = key:match("^([^-]*)") or key
      local realm = realmOf(key)
      if realm and home and realm ~= home then name = name .. " (*)" end
      entries[#entries + 1] = {
        key = key, name = name, class = ch.class, level = ch.level,
        you = true, current = key == currentKey,
        acts = ns.Farm.Summary(db, key, now),
      }
    end
  end
  table.sort(entries, function(a, b) return a.name < b.name end)
  return entries
end

local function zoneRows(a)
  local zones = {}
  for z, c in pairs(a.zones or {}) do
    if c.sec > 0 then
      zones[#zones + 1] = { zone = z, perHour = Board.Rate(c.cu, c.sec), sec = c.sec }
    end
  end
  table.sort(zones, function(x, y)
    if x.sec ~= y.sec then return x.sec > y.sec end
    return x.zone < y.zone
  end)
  return zones
end

-- The best zone: highest rate among zones with enough time, else the one with the most time.
local function bestZone(zones)
  local best
  for _, z in ipairs(zones) do
    if z.sec >= ns.Farm.MIN then
      if not best or z.perHour > best.perHour or (z.perHour == best.perHour and z.zone < best.zone) then
        best = z
      end
    end
  end
  if best then return best.zone end
  for _, z in ipairs(zones) do
    if not best or z.sec > best.sec or (z.sec == best.sec and z.zone < best.zone) then best = z end
  end
  return best and best.zone or 0
end

function Board.Rows(entries, o)
  local ranked, under = {}, {}
  for _, e in ipairs(entries) do
    local a = e.acts and e.acts[o]
    if a and a.sec > 0 then
      local zones = zoneRows(a)
      local row = {
        entry = e, perHour = Board.Rate(a.cu, a.sec), sec = a.sec, cu = a.cu,
        zone = bestZone(zones), zones = zones,
      }
      if a.sec >= ns.Farm.MIN then
        ranked[#ranked + 1] = row
      elseif e.you then
        under[#under + 1] = row
      end
    end
  end
  table.sort(ranked, function(x, y)
    if x.perHour ~= y.perHour then return x.perHour > y.perHour end
    if x.sec ~= y.sec then return x.sec > y.sec end
    return x.entry.name < y.entry.name
  end)
  table.sort(under, function(x, y)
    if x.sec ~= y.sec then return x.sec > y.sec end
    return x.entry.name < y.entry.name
  end)
  return ranked, under
end

-- One entry per character of each other player, saved ones (unless hidden) then those in `extra`
-- (a list of { id, name, heard, chars, names, mark }). Ordered by player id, then character.
local function peerEntries(entries, id, peer, mark)
  local player = peer.name or "?"
  local name = player
  if mark == "echo" then name = L("{name} (echo)", { name = name }) end
  for i, c in ipairs(peer.chars or {}) do
    entries[#entries + 1] = {
      key = id .. "#" .. i, name = c.named and name or L("alt of {name}", { name = name }), player = player,
      class = c.class, level = c.level, you = false, peer = id,
      heard = peer.heard, names = peer.names, mark = mark, acts = c.acts,
    }
  end
end

function Board.Peers(db, extra)
  local entries = {}
  local ids = {}
  for id in pairs(db.peers or {}) do
    if not (db.hidden and db.hidden[id]) then ids[#ids + 1] = id end
  end
  table.sort(ids)
  for _, id in ipairs(ids) do peerEntries(entries, id, db.peers[id], nil) end
  for _, x in ipairs(extra or {}) do
    if not (db.hidden and db.hidden[x.id]) then peerEntries(entries, x.id, x, x.mark) end
  end
  return entries
end
