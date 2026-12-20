-- Per-character item origin tally. Pure logic, no WoW API calls.
local _, ns = ...
local Tally = {}
ns.Tally = Tally

local function copy(e)
  local c = {}
  for k, v in pairs(e) do c[k] = v end
  return c
end

local function state(char)
  local t = char.tally
  if not t then
    t = { bags = {}, listed = {} }
    char.tally = t
  end
  t.bags = t.bags or {}
  t.listed = t.listed or {}
  return t
end

-- Returns the entries list for place/itemID, or nil.
local function listFor(char, place, itemID)
  local t = state(char)
  if place == "listed" then
    local l = t.listed[itemID]
    return l and l.entries
  end
  return t.bags[itemID]
end

local function clearIfEmpty(char, place, itemID)
  local t = state(char)
  if place == "listed" then
    local l = t.listed[itemID]
    if l and #l.entries == 0 then t.listed[itemID] = nil end
  elseif t.bags[itemID] and #t.bags[itemID] == 0 then
    t.bags[itemID] = nil
  end
end

-- Remove up to n from the oldest entries; returns copied entries and the shortfall.
local function pull(list, n)
  local out = {}
  while n > 0 and list and #list > 0 do
    local e = list[1]
    if e.n <= n then
      out[#out + 1] = copy(e)
      n = n - e.n
      table.remove(list, 1)
    else
      local part = copy(e)
      part.n = n
      out[#out + 1] = part
      e.n = e.n - n
      n = 0
    end
  end
  return out, n
end

local function unknown(n)
  return { o = "unknown", n = n, est = true }
end

local function sameFix(a, b)
  if not a or not b then return a == b end
  return a.o == b.o and a.est == b.est
end

function Tally.Add(char, itemID, entry)
  if not entry or (entry.n or 0) <= 0 then return end
  local t = state(char)
  local l = t.bags[itemID]
  if not l then l = {}; t.bags[itemID] = l end
  local last = l[#l]
  -- A crafted entry whose cost is still pending (mp) stays on its own, so the cost can be filled in.
  -- Pickups from different zones (z) stay apart, so each sale credits the zone it was picked in.
  -- The mob (m) is not a key: pickups from different mobs merge, and the kept entry's m becomes false.
  if last and last.o == entry.o and last.s == entry.s and last.c == entry.c and last.day == entry.day
      and last.z == entry.z
      and last.cost == entry.cost and last.est == entry.est and last.worn == entry.worn
      and last.mc == entry.mc and last.mest == entry.mest and last.mun == entry.mun
      and last.loot == entry.loot and sameFix(last.fx, entry.fx) and not last.mp and not entry.mp then
    last.n = last.n + entry.n
    if last.m ~= entry.m then last.m = false end
  else
    l[#l + 1] = copy(entry)
  end
end

function Tally.Take(char, place, itemID, n)
  local out, short = pull(listFor(char, place, itemID), n)
  clearIfEmpty(char, place, itemID)
  if short > 0 then out[#out + 1] = unknown(short) end
  return out
end

-- price: the copper asked for one item, kept on each listed entry as p (nil when unknown).
function Tally.List(char, itemID, name, n, price)
  local t = state(char)
  local taken, short = pull(t.bags[itemID], n)
  clearIfEmpty(char, "bags", itemID)
  if short > 0 then taken[#taken + 1] = unknown(short) end
  if #taken == 0 then return end
  local l = t.listed[itemID]
  if not l then l = { name = name, entries = {} }; t.listed[itemID] = l end
  l.name = name or l.name
  for _, e in ipairs(taken) do
    e.p = price
    l.entries[#l.entries + 1] = e
  end
end

function Tally.Unlist(char, itemID, n)
  local t = state(char)
  local l = t.listed[itemID]
  if not l then return end
  local taken = pull(l.entries, n)
  clearIfEmpty(char, "listed", itemID)
  for _, e in ipairs(taken) do
    e.p = nil
    Tally.Add(char, itemID, e)
  end
end

-- The asking prices of an item still listed: lowest, highest (nil when none is known) and
-- whether any listing holds more than one.
function Tally.ListedPrice(char, itemID)
  local l = state(char).listed[itemID]
  local lo, hi, many
  for _, e in ipairs(l and l.entries or {}) do
    if e.p then
      lo = (lo and lo < e.p) and lo or e.p
      hi = (hi and hi > e.p) and hi or e.p
      if e.n > 1 then many = true end
    end
  end
  return lo, hi, many
end

function Tally.FindListed(char, name)
  for id, l in pairs(state(char).listed) do
    if l.name == name then return id end
  end
  return nil
end

function Tally.Give(fromChar, toChar, itemID, n)
  for _, e in ipairs(Tally.Take(fromChar, "bags", itemID, n)) do
    Tally.Add(toChar, itemID, e)
  end
end

local function held(list)
  local n = 0
  for _, e in ipairs(list) do n = n + e.n end
  return n
end

function Tally.Reconcile(char, counts, guess)
  local t = state(char)
  for id in pairs(t.bags) do
    if not counts[id] or counts[id] <= 0 then t.bags[id] = nil end
  end
  for id, real in pairs(counts) do
    if real > 0 then
      local l = t.bags[id]
      local have = l and held(l) or 0
      if have > real then
        pull(l, have - real)
        clearIfEmpty(char, "bags", id)
      elseif have < real then
        Tally.Add(char, id, { o = guess(id), n = real - have, est = true })
      end
    end
  end
end
