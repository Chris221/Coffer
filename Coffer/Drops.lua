local _, ns = ...

-- Drops: which mobs each looted item dropped from, how often, and where. Pure: no frames, no game
-- API. The saved tables are db.mobs[npcID] = { n = corpses looted, name } and
-- db.drops[itemID][npcID] = { k = corpses that dropped it, n = how many came, t = when last,
-- w = { ["<zone>:<area>"] = { k = corpses, t = when last } } }. A full list makes room for a new
-- entry by dropping one last seen over GRACE ago (fewest corpses), else the oldest.

local Drops = {}
ns.Drops = Drops

Drops.MAX_MOBS = 10   -- mobs kept per item
Drops.MAX_PLACES = 5  -- places kept per mob per item
Drops.TIP_MOBS = 3    -- mob lines in the hover
Drops.GRACE = 3600    -- s: an entry newer than this is not evicted while an older one exists

local L = ns.L

-- The npc id inside a creature's GUID (its 6th field), or nil for anything else.
function Drops.NpcOf(guid)
  if type(guid) ~= "string" then return nil end
  local kind, rest = guid:match("^(%a+)%-(.*)$")
  if kind ~= "Creature" then return nil end
  local field = rest:match("^[^%-]*%-[^%-]*%-[^%-]*%-[^%-]*%-([^%-]*)")
  return tonumber(field)
end

-- Counts one more looted corpse of this mob, and remembers its name when given.
function Drops.Corpse(db, npcID, name)
  local m = db.mobs[npcID]
  if not m then m = { n = 0 }; db.mobs[npcID] = m end
  m.n = m.n + 1
  if type(name) == "string" and name ~= "" then m.name = name end
end

-- Fills in the name of a mob already looted. Never makes an entry.
function Drops.Name(db, npcID, name)
  local m = db.mobs[npcID]
  if m and type(name) == "string" and name ~= "" then m.name = name end
end

-- The key a place is saved under: the zone number (negative inside an instance) and the area.
function Drops.Place(zone, area)
  return zone .. ":" .. (area or "")
end

-- True when entry a (key ka) should go before entry b (key kb): fewest corpses first, then the
-- oldest, then the key that sorts first. oldFirst puts the oldest ahead of the fewest corpses.
local function goesFirst(ka, a, kb, b, oldFirst)
  if oldFirst then
    if a.t ~= b.t then return a.t < b.t end
    if a.k ~= b.k then return a.k < b.k end
  else
    if a.k ~= b.k then return a.k < b.k end
    if a.t ~= b.t then return a.t < b.t end
  end
  return ka < kb
end

-- Drops one entry of t ({ k, t } each) to make room for a new one at epoch. Entries last seen more
-- than GRACE before epoch are the victims first (fewest corpses), so two new kinds farmed together
-- don't evict each other; with none that old, the oldest goes.
local function evict(t, epoch)
  local old, any
  for key, v in pairs(t) do
    if epoch - v.t > Drops.GRACE and (old == nil or goesFirst(key, v, old, t[old])) then old = key end
    if any == nil or goesFirst(key, v, any, t[any], true) then any = key end
  end
  local victim = old
  if victim == nil then victim = any end
  if victim ~= nil then t[victim] = nil end
end

local function size(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- Records one corpse of npcID that dropped qty of itemID at place, at epoch, within the caps.
function Drops.Item(db, itemID, npcID, qty, place, epoch)
  local item = db.drops[itemID]
  if not item then item = {}; db.drops[itemID] = item end
  local d = item[npcID]
  if not d then
    if size(item) >= Drops.MAX_MOBS then evict(item, epoch) end
    d = { k = 0, n = 0, w = {} }
    item[npcID] = d
  end
  d.k = d.k + 1
  d.n = d.n + qty
  d.t = epoch
  local p = d.w[place]
  if not p then
    if size(d.w) >= Drops.MAX_PLACES then evict(d.w, epoch) end
    p = { k = 0 }
    d.w[place] = p
  end
  p.k = p.k + 1
  p.t = epoch
end

-- The drop rate of k in n corpses: one decimal under 10%, whole from 10%.
function Drops.Percent(k, n)
  if not n or n <= 0 then n = k end
  if n <= 0 then return "0.0%" end
  local x = 100 * k / n
  local tenth = math.floor(x * 10 + 0.5) / 10
  if k > 0 and tenth == 0 then return "<0.1%" end
  if tenth < 10 then return string.format("%.1f%%", tenth) end
  return string.format("%d%%", math.floor(x + 0.5))
end

-- The place a mob drops this item most, as "Zone, Area" (just "Zone" when the area is empty or the
-- zone's own name).
local function placeText(w, zoneName)
  local bestKey, bestN
  for key, p in pairs(w) do
    local c = p.k
    if bestKey == nil or c > bestN or (c == bestN and key < bestKey) then bestKey, bestN = key, c end
  end
  if bestKey == nil then return "" end
  local zone, area = bestKey:match("^(%-?%d+):(.*)$")
  if not zone then return bestKey end
  local zname = zoneName(tonumber(zone)) or ""
  if area == "" or area == zname then return zname end
  if zname == "" then return area end
  return L("{zone}, {area}", { zone = zname, area = area })
end

-- The hover lines for an item: a heading, the top mobs and "and N more". Empty with no record.
-- zoneName(z) turns a zone number into its name.
function Drops.TipLines(db, itemID, zoneName)
  local item = db.drops[itemID]
  if not item then return {} end
  local list = {}
  for npcID, d in pairs(item) do list[#list + 1] = { id = npcID, d = d } end
  if #list == 0 then return {} end
  table.sort(list, function(a, b)
    if a.d.k ~= b.d.k then return a.d.k > b.d.k end
    if a.d.t ~= b.d.t then return a.d.t > b.d.t end
    return a.id < b.id
  end)
  local lines = { L("Drops from:") }
  for i = 1, math.min(#list, Drops.TIP_MOBS) do
    local e = list[i]
    local m = db.mobs[e.id]
    local n = m and m.n or e.d.k
    if n < e.d.k then n = e.d.k end
    lines[#lines + 1] = "  " .. L("{mob} {percent} ({k} of {n}) · {place}", {
      mob = (m and m.name) or L("Unknown mob"), percent = Drops.Percent(e.d.k, n), k = e.d.k, n = n,
      place = placeText(e.d.w, zoneName) })
  end
  if #list > Drops.TIP_MOBS then
    lines[#lines + 1] = "  " .. L("and {n} more", { n = #list - Drops.TIP_MOBS })
  end
  return lines
end
