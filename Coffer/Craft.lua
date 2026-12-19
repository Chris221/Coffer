-- What a craft's materials cost, and so what the crafted item cost. Pure logic, no WoW API.
-- Chris's rule: what was paid for a bought material; a crafted material's own material cost; a drop
-- is free; anything else Coffer cannot place is worth its market price (estimated), or nothing
-- when no price is known (unpriced).
local _, ns = ...
local Craft = {}
ns.Craft = Craft

-- Origins that cost nothing when Coffer saw them happen (not guessed).
Craft.FREE = { mob = true, herbing = true, mining = true, skinning = true, fishing = true,
               container = true, quest = true }

-- The copper an entry's n units are worth to a craft, and how that was decided: "bought",
-- "crafted", "free", "market" or "unpriced". price(itemID) -> copper|nil, or nil for no prices.
function Craft.Value(entry, itemID, price)
  local n = entry.n or 0
  if entry.cost then return entry.cost * n, "bought" end
  if entry.o == "crafted" and entry.mc and not entry.mp then return entry.mc * n, "crafted" end
  -- From a loot window: a drop, even when its activity was guessed from the item's type.
  if entry.loot or (not entry.est and Craft.FREE[entry.o]) then return 0, "free" end
  local p = type(price) == "function" and price(itemID) or nil
  if type(p) == "number" and p > 0 then return math.floor(p) * n, "market" end
  return 0, "unpriced"
end

-- The materials taken so far by the craft under way.
function Craft.New(at)
  return { at = at, cost = 0, est = false, unpriced = false, mats = {} }
end

function Craft.Empty(pool)
  return next(pool.mats) == nil
end

-- Entries (from Tally.Take) of one material leave the bags for the craft.
function Craft.Use(pool, itemID, entries, price)
  for _, e in ipairs(entries) do
    local copper, how = Craft.Value(e, itemID, price)
    pool.cost = pool.cost + copper
    if how == "market" or (how == "crafted" and e.mest) then pool.est = true end
    if how == "unpriced" or (how == "crafted" and e.mun) then pool.unpriced = true end
    local m = pool.mats[itemID]
    if not m then
      m = { id = itemID, n = 0, copper = 0, how = how }
      pool.mats[itemID] = m
    elseif m.how ~= how then
      m.how = "mixed"
    end
    m.n = m.n + (e.n or 0)
    m.copper = m.copper + copper
  end
end

-- The product arrived, n units: the fields its tally entry carries (mc: material cost per unit,
-- mest: some of it estimated, mun: some material had no price) and the craft's breakdown
-- { n, cost, est, unpriced, mats = { { id, n, copper, how } } } (biggest first). Empties the pool.
function Craft.Fill(pool, n)
  local list = {}
  for _, m in pairs(pool.mats) do list[#list + 1] = m end
  table.sort(list, function(a, b)
    if a.copper ~= b.copper then return a.copper > b.copper end
    return a.id < b.id
  end)
  local extra = { mc = math.floor(pool.cost / math.max(n, 1)), mest = pool.est or nil, mun = pool.unpriced or nil }
  local breakdown = { n = n, cost = pool.cost, est = pool.est, unpriced = pool.unpriced, mats = list }
  pool.cost, pool.est, pool.unpriced, pool.mats = 0, false, false, {}
  return extra, breakdown
end
