local _, ns = ...

-- Bag snapshots, pickups and in-transit items. The bag diff decides where each new item came
-- from; decreases are left to the sale/post/send paths and to Reconcile. Uses the helpers that
-- Events.lua puts on ns.Events (loaded after this file, used only at call time).
local Bags = {}
ns.Bags = Bags

Bags.BAGS = { 0, 1, 2, 3, 4, 5 } -- backpack, four bags, reagent bag
Bags.LOOT_WINDOW = 3   -- s: loot window entry -> bag increase
Bags.CAST_WINDOW = 1   -- s: own tradeskill cast or container use -> bag increase
Bags.SPEND_WINDOW = 2  -- s: AH spend -> bag increase
Bags.TAKE_WINDOW = 3   -- s: inbox take / finished trade -> bag increase
Bags.TRANSIT_AGE = 30 * 86400 -- s: items mailed to an alt and never picked up are dropped after this

-- Bank containers: the classic bank, its bag slots, the reagent bank and the character bank tabs,
-- whichever this client's Enum.BagIndex names; the pre-Enum numbers otherwise.
function Bags.BankIDs(api)
  local e = api.Enum and api.Enum.BagIndex
  if type(e) ~= "table" then return { -1, 6, 7, 8, 9, 10, 11, 12, -3 } end
  local ids, seen = {}, {}
  local function add(v) if type(v) == "number" and not seen[v] then seen[v] = true; ids[#ids + 1] = v end end
  add(e.Bank)
  for i = 1, 7 do add(e["BankBag_" .. i]) end
  add(e.Reagentbank)
  for i = 1, 6 do add(e["CharacterBankTab_" .. i]) end
  return ids
end

-- The warband bank's tabs (Retail, Forever), whichever this client's Enum.BagIndex names; none on
-- a client without one.
function Bags.AccountIDs(api)
  local e = api.Enum and api.Enum.BagIndex
  local ids = {}
  if type(e) ~= "table" then return ids end
  for i = 1, 5 do
    local v = e["AccountBankTab_" .. i]
    if type(v) == "number" then ids[#ids + 1] = v end
  end
  return ids
end

-- { [itemID] = count } over the given containers and how many slots they reported, or nil when
-- the client cannot be asked.
function Bags.Count(ids)
  local E = ns.Events
  local c = E.api.C_Container
  if type(c) ~= "table" or type(c.GetContainerNumSlots) ~= "function"
      or type(c.GetContainerItemInfo) ~= "function" then
    return nil
  end
  local counts, total = {}, 0
  for _, bag in ipairs(ids) do
    local slots = tonumber(E.ask(c.GetContainerNumSlots, bag)) or 0
    total = total + slots
    for slot = 1, slots do
      local info = E.ask(c.GetContainerItemInfo, bag, slot)
      if type(info) == "table" then
        local id, n = E.plain(info.itemID), E.plain(info.stackCount)
        if type(id) == "number" and type(n) == "number" and n > 0 then
          counts[id] = (counts[id] or 0) + n
        end
      end
    end
  end
  return counts, total
end

function Bags.Merge(a, b)
  local out = {}
  for id, n in pairs(a or {}) do out[id] = n end
  for id, n in pairs(b or {}) do out[id] = (out[id] or 0) + n end
  return out
end

Bags.WORN_SLOTS = 19 -- equipment slots 1 (head) .. 19 (tabard)

-- { [itemID] = count } of what the player is wearing; {} when the client cannot be asked.
function Bags.Worn()
  local E = ns.Events
  local worn = {}
  for slot = 1, Bags.WORN_SLOTS do
    local id = E.ask(E.api.GetInventoryItemID, "player", slot)
    if type(id) == "number" then worn[id] = (worn[id] or 0) + 1 end
  end
  return worn
end

-- What the character carries: bags plus worn gear, so putting gear on or taking it off is neither
-- a loss nor a pickup. Bought gear seen worn is marked, so selling it later reads "Gear resold".
-- Returns the counts and the worn part; nil when the bags cannot be counted.
function Bags.Carried()
  local bags = Bags.Count(Bags.BAGS)
  if not bags then return nil end
  local worn = Bags.Worn()
  return Bags.Merge(bags, worn), worn
end

function Bags.MarkWorn(char, worn)
  local tally = char.tally and char.tally.bags
  if not tally then return end
  for id in pairs(worn or {}) do
    for _, e in ipairs(tally[id] or {}) do
      if e.cost then e.worn = true end
    end
  end
end

function Bags.Increases(prev, cur)
  local out = {}
  for id, n in pairs(cur) do
    local d = n - (prev[id] or 0)
    if d > 0 then out[id] = d end
  end
  return out
end

local function held(list)
  local n = 0
  for _, e in ipairs(list or {}) do n = n + e.n end
  return n
end

-- Transit is db.transit[altKey][itemID] = entries, shaped like a tally's bags so Tally does the work.
-- db.transitAt[altKey][itemID] is when items of that id last went into it (epoch seconds).
local function transitChar(db, key)
  db.transit = db.transit or {}
  db.transit[key] = db.transit[key] or {}
  return { tally = { bags = db.transit[key], listed = {} } }
end

-- Move n of itemID from char's bags into transit for altKey.
function Bags.ToTransit(db, char, altKey, itemID, n)
  if not (altKey and itemID and n and n > 0) then return end
  ns.Tally.Give(char, transitChar(db, altKey), itemID, n)
  db.transitAt = db.transitAt or {}
  db.transitAt[altKey] = db.transitAt[altKey] or {}
  db.transitAt[altKey][itemID] = tonumber(ns.Events.ask(ns.Events.api.time)) or 0
end

-- At login: drop transit nobody picked up within TRANSIT_AGE (sent to a deleted character, or to
-- an alt on another account). Entries with no date (older data) are dated now.
function Bags.PruneTransit(db, now)
  if not db.transit then return end
  db.transitAt = db.transitAt or {}
  for key, items in pairs(db.transit) do
    local at = db.transitAt[key] or {}
    db.transitAt[key] = at
    for id in pairs(items) do
      if not at[id] then at[id] = now
      elseif now - at[id] > Bags.TRANSIT_AGE then items[id], at[id] = nil, nil end
    end
    for id in pairs(at) do
      if not items[id] then at[id] = nil end
    end
    if next(items) == nil then db.transit[key] = nil end
    if next(at) == nil then db.transitAt[key] = nil end
  end
end

-- Add up to n of itemID from transit for key into char; returns how many were not in transit.
function Bags.FromTransit(db, char, key, itemID, n)
  local t = transitChar(db, key)
  local have = math.min(n, held(t.tally.bags[itemID]))
  if have > 0 then ns.Tally.Give(t, char, itemID, have) end
  local at = db.transitAt and db.transitAt[key]
  if at and not db.transit[key][itemID] then at[itemID] = nil end
  if at and next(at) == nil then db.transitAt[key] = nil end
  if next(db.transit[key]) == nil then db.transit[key] = nil end
  return n - have
end

-- The warband bank's pool: db.warband[itemID] = entries, shaped like a tally's bags (as transit
-- is), for whichever of the account's characters takes them out. db.warbandCounts is the warband
-- bank as last seen.
local function warbandPool(db)
  db.warband = db.warband or {}
  return { tally = { bags = db.warband, listed = {} } }
end

-- Give up to n of itemID from one tally to another, no more than the giver holds: the rest is
-- left to a reconcile, which guesses it from the item's type.
local function move(from, to, itemID, n)
  n = math.min(n, held(from.tally and from.tally.bags and from.tally.bags[itemID]))
  if n > 0 then ns.Tally.Give(from, to, itemID, n) end
end

-- The bank is open (bank events and bag updates there). Moving items between the bags, the
-- character bank and the warband bank is not a pickup. What this character puts in the warband
-- bank goes into the pool with its origin and session, and what it takes out comes back with
-- theirs: per item, the smaller of its own loss and the warband's gain (or the other way round).
-- Then the pool is made to match the warband bank. Moves need every count seen before (a first
-- visit only takes snapshots), and the pool is only reconciled against a warband bank seen before.
-- A warband bank that cannot be read (none on this client, or no tab reports a slot) leaves the
-- pool and its snapshot alone.
function Bags.AtBank(char)
  local E = ns.Events
  local bags, worn = Bags.Carried()
  if not bags then return end
  Bags.MarkWorn(char, worn)
  local bank = Bags.Count(Bags.BankIDs(E.api))
  local db = E.db()
  local warband, slots = Bags.Count(Bags.AccountIDs(E.api))
  if not (db and slots and slots > 0) then warband = nil end
  local seen = warband and db.warbandCounts
  if seen and bank and char.bagCounts and char.bankCounts then
    local pool = warbandPool(db)
    local own, was = Bags.Merge(bags, bank), Bags.Merge(char.bagCounts, char.bankCounts)
    for id in pairs(Bags.Merge(warband, seen)) do -- every item in the warband bank, then or now
      local gain, change = (warband[id] or 0) - (seen[id] or 0), (own[id] or 0) - (was[id] or 0)
      if gain > 0 and change < 0 then
        move(char, pool, id, math.min(gain, -change))
      elseif gain < 0 and change > 0 then
        move(pool, char, id, math.min(-gain, change))
      end
    end
  end
  char.bagCounts = bags
  if bank then char.bankCounts = bank end
  if warband then
    db.warbandCounts = warband
    if seen then ns.Tally.Reconcile(warbandPool(db), warband, E.guess) end
  end
end

-- Put a returned auction back: listed entries first, then a guess for the rest.
local function unlist(char, itemID, n)
  local l = char.tally and char.tally.listed and char.tally.listed[itemID]
  local back = math.min(n, held(l and l.entries))
  if back > 0 then ns.Tally.Unlist(char, itemID, back) end
  return n - back
end

-- One bag increase: n more of itemID than before. Returns nothing; adds to char's tally.
function Bags.Pickup(char, itemID, n)
  local E = ns.Events
  local st, db = E.state, E.db()
  local t = E.now()
  local base = { s = st.session and st.session.id, c = st.charKey }
  local function add(o, count, extra)
    if count <= 0 then return end
    local e = { o = o, n = count, s = base.s, c = base.c }
    if st.session then
      local day = ns.DayKey(tonumber(E.ask(E.api.time)) or st.session.last)
      if day ~= st.session.startDay then
        e.day = day
        ns.Sessions.Bucket(st.session, day)
      end
    end
    for k, v in pairs(extra or {}) do e[k] = v end
    ns.Tally.Add(char, itemID, e)
  end
  local function guess(count) add(E.guess(itemID), count, { est = true }) end

  -- 1. A loot window that held this item.
  local p = st.pendingLoot[itemID]
  if p and t - p.at <= Bags.LOOT_WINDOW then
    st.pendingLoot[itemID] = nil
    return add(p.o, n, { est = p.est or nil })
  end
  -- 2. Own tradeskill cast or a container opened from the bags, just now.
  if st.craftAt and t - st.craftAt <= Bags.CAST_WINDOW then return add("crafted", n) end
  if st.openedAt and t - st.openedAt <= Bags.CAST_WINDOW then return add("container", n) end
  -- 3. The open context.
  local kind = E.contextKind()
  if kind == "merchant" then
    local b = st.buys[itemID]
    if b then return add("bought", n, { cost = b.cost }) end
  elseif kind == "auction" then
    local s = st.lastSpend
    if s and t - s.at <= Bags.SPEND_WINDOW then
      st.lastSpend = nil
      return add("bought", n, { cost = math.floor(-s.delta / n) })
    end
  elseif kind == "quest" then
    return add("quest", n)
  elseif kind == "trade" then
    -- Both accepted (items may land before TRADE_CLOSED) or just closed after that. Never from
    -- transit: a trade partner is on another account (see Hooks.lua).
    local done = st.tradeSnap or (st.tradeDoneAt and t - st.tradeDoneAt <= Bags.TAKE_WINDOW)
    if not done then return end -- items moving in and out of the trade window
    return add("trade", n)
  elseif kind == "mail" then
    local m = st.mailTake
    if not (m and t - m.at <= Bags.TAKE_WINDOW) then return end -- attach/detach, not a pickup
    if m.ahReturn then return guess(unlist(char, itemID, n)) end
    if m.buyCost then return add("bought", n, { cost = m.buyCost }) end
    local rest = n
    if m.alt then rest = Bags.FromTransit(db, char, st.charKey, itemID, n) end
    return add("mail", rest)
  end
  -- 4. Nothing known: guess from the item type.
  guess(n)
end

-- Tally.Reconcile against bags plus the last seen bank. With the bank never seen, only raise.
function Bags.Reconcile(char, bags)
  local counts
  if char.bankCounts then
    counts = Bags.Merge(bags, char.bankCounts)
  else
    counts = Bags.Merge(bags, nil)
    for id, list in pairs(char.tally and char.tally.bags or {}) do
      local h = held(list)
      if (counts[id] or 0) < h then counts[id] = h end
    end
  end
  ns.Tally.Reconcile(char, counts, ns.Events.guess)
end

-- BAG_UPDATE_DELAYED (and bank changes): diff, pick up, snapshot, reconcile when quiet.
function Bags.Update(char)
  local E = ns.Events
  -- Nothing arrives from outside at the bank.
  if E.state.context.bank then return Bags.AtBank(char) end
  local bags, worn = Bags.Carried()
  if not bags then return end
  Bags.MarkWorn(char, worn)
  if char.bagCounts then
    for id, n in pairs(Bags.Increases(char.bagCounts, bags)) do Bags.Pickup(char, id, n) end
  end
  char.bagCounts = bags
  if E.contextKind() == "none" and not E.lootWaiting() then Bags.Reconcile(char, bags) end
end
