local _, ns = ...

-- Bag snapshots, pickups and in-transit items. The bag diff decides where each new item came
-- from; decreases are left to the sale/post/send paths and to Reconcile. Uses the helpers that
-- Events.lua puts on ns.Events (loaded after this file, used only at call time).
local Bags = {}
ns.Bags = Bags

Bags.LOOT_WINDOW = 3   -- s: loot window entry -> bag increase
Bags.CAST_WINDOW = 1   -- s: own tradeskill cast or container use -> bag increase
Bags.SPEND_WINDOW = 2  -- s: AH spend -> bag increase
Bags.TAKE_WINDOW = 3   -- s: inbox take / finished trade -> bag increase
Bags.TRANSIT_AGE = 30 * 86400 -- s: items mailed to an alt and never picked up are dropped after this
Bags.SETTLE = 10       -- s: after a loading screen, a read missing items may be bags not loaded yet
Bags.MOVE_WINDOW = 3   -- s: one side of a bank move -> the other side showing it

-- Containers. Retail and Forever name the character bank tabs (CharacterBankTab_*) and warband
-- tabs (AccountBankTab_*) in Enum.BagIndex. The classic clients (Era, TBC Anniversary, Mists) have
-- a generated Enum.BagIndex too, but its bank numbers (BankBag_1 = 6, ReagentBag = 5) are not the
-- ones their own bank frame uses (BankFrame.lua: NUM_BAG_SLOTS + 1 .. NUM_BAG_SLOTS +
-- NUM_BANKBAGSLOTS, after BANK_CONTAINER), so there the client's globals decide.
local function bagIndex(api)
  local e = api.Enum and api.Enum.BagIndex
  return type(e) == "table" and e or nil
end
local function modern(api)
  local e = bagIndex(api)
  return e ~= nil and e.CharacterBankTab_1 ~= nil
end

local function idList()
  local ids, seen = {}, {}
  return ids, function(v)
    if type(v) == "number" and not seen[v] then seen[v] = true; ids[#ids + 1] = v end
  end
end

-- Every <prefix>N the Enum names: 1 to 9, and on while there are more.
local function tabs(e, prefix, add)
  local i = 1
  while i <= 9 or e[prefix .. i] ~= nil do
    add(e[prefix .. i])
    i = i + 1
  end
end

-- Classic: the carried bags' count and the bank's bag slots, from the client's globals.
local function classicSlots(api)
  local carried = tonumber(api.NUM_BAG_SLOTS) or 4
  return carried, carried + 1, carried + (tonumber(api.NUM_BANKBAGSLOTS) or 7)
end

-- The bags the character carries: backpack, four bags, reagent bag (Retail, Forever); backpack and
-- NUM_BAG_SLOTS bags, plus a reagent bag the Enum names outside the bank's bags (classic).
function Bags.BagIDs(api)
  if modern(api) then return { 0, 1, 2, 3, 4, 5 } end
  local ids, add = idList()
  local carried, first, last = classicSlots(api)
  for i = 0, carried do add(i) end
  local e = bagIndex(api)
  local reagent = e and e.ReagentBag
  if type(reagent) == "number" and (reagent < first or reagent > last) then add(reagent) end
  return ids
end

-- Bank containers: the character bank tabs (and any older bank the Enum still names) on Retail and
-- Forever; BANK_CONTAINER and the bank's bags on the classic clients.
function Bags.BankIDs(api)
  local ids, add = idList()
  if modern(api) then
    local e = bagIndex(api)
    add(e.Bank)
    for i = 1, 7 do add(e["BankBag_" .. i]) end
    add(e.Reagentbank)
    tabs(e, "CharacterBankTab_", add)
    return ids
  end
  add(tonumber(api.BANK_CONTAINER) or -1)
  local _, first, last = classicSlots(api)
  for i = first, last do add(i) end
  return ids
end

-- The warband bank's tabs (Retail, Forever). None on the classic clients, whose generated Enum
-- names AccountBankTab_* that they do not have.
function Bags.AccountIDs(api)
  local ids, add = idList()
  if modern(api) then tabs(bagIndex(api), "AccountBankTab_", add) end
  return ids
end

-- Probe: each container read as carried, bank and warband, with its slot count.
function Bags.ProbeContainers(when)
  local E = ns.Events
  if not E.state.probe then return end
  local api = E.api
  local c = api.C_Container
  local function list(ids)
    local parts = {}
    for _, bag in ipairs(ids) do
      local slots = type(c) == "table" and E.ask(c.GetContainerNumSlots, bag)
      parts[#parts + 1] = tostring(bag) .. ":" .. tostring(slots or "?")
    end
    return #parts > 0 and table.concat(parts, " ") or "none"
  end
  local units = 0
  for _, n in pairs(Bags.Count(Bags.BagIDs(api)) or {}) do units = units + n end
  E.probe(string.format("%s: carried %s | bank %s | warband %s | items %d", when, list(Bags.BagIDs(api)),
    list(Bags.BankIDs(api)), list(Bags.AccountIDs(api)), units))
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
-- Returns the counts, the worn part, the bags' slots and how many items the bags hold; nil when
-- the bags cannot be counted.
function Bags.Carried()
  local bags, slots = Bags.Count(Bags.BagIDs(ns.Events.api))
  if not bags then return nil end
  local units = 0
  for _, n in pairs(bags) do units = units + n end
  local worn = Bags.Worn()
  return Bags.Merge(bags, worn), worn, slots, units
end

-- The bags as last seen, which the next read is diffed against.
function Bags.SetBaseline(char, counts, slots)
  char.bagCounts = counts
  char.bagSlots = slots
end

-- A loading screen rebuilds the world, and the bags can read with their items missing before they
-- load again. While it lasts, and for SETTLE seconds after, a read that has fewer of anything than
-- the bags as last seen, and either fewer slots or no items at all, is the bags not loaded yet: not
-- a loss, and no baseline for the next read (which would pick every item up again). With the
-- probe on, says so.
function Bags.Loading(char, counts, slots, units)
  local E = ns.Events
  local settle = E.state.settleUntil
  if not (settle and E.now() <= settle and char.bagCounts) then return false end
  local fewer = false
  for id, n in pairs(char.bagCounts) do
    if (counts[id] or 0) < n then fewer = true; break end
  end
  if not fewer then return false end
  if units > 0 and not (char.bagSlots and slots < char.bagSlots) then return false end
  if E.state.probe then
    E.probe(string.format("bags: still loading (%d slots, %d items), read ignored", slots, units))
  end
  return true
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
-- left to a reconcile, which guesses it from the item's type. Returns how many moved.
local function move(from, to, itemID, n)
  n = math.min(n, held(from.tally and from.tally.bags and from.tally.bags[itemID]))
  if n > 0 then ns.Tally.Give(from, to, itemID, n) end
  return n
end

local function signed(n) return (n >= 0 and "+" or "") .. tostring(n) end

-- Make the pool match the warband bank; with the probe on, say what that dropped or guessed.
local function reconcilePool(db, warband, say)
  local before = {}
  if say then for id, list in pairs(db.warband or {}) do before[id] = held(list) end end
  ns.Tally.Reconcile(warbandPool(db), warband, ns.Events.guess)
  if not say then return end
  for id, n in pairs(before) do
    local left = held(db.warband[id])
    if left < n then say(string.format("bank: reconcile dropped %s of item %s", tostring(n - left), tostring(id))) end
  end
  for id, list in pairs(db.warband) do
    local n = held(list) - (before[id] or 0)
    if n > 0 then say(string.format("bank: reconcile guessed %s of item %s", tostring(n), tostring(id))) end
  end
end

-- The bank is open (bank events and bag updates there). Moving items between the bags, the
-- character bank and the warband bank is not a pickup. What this character puts in the warband
-- bank goes into the pool with its origin and session, and what it takes out comes back with
-- theirs: per item, the smaller of its own loss (bags plus character bank) and the warband's gain
-- (or the other way round). Then the pool is made to match the warband bank. Moves need every
-- count seen before (a first visit only takes snapshots), and the pool is only reconciled against
-- a warband bank seen before. A warband bank that cannot be read (none on this client, or no tab
-- reports a slot) leaves the pool and its snapshot alone. One that reads with no items at all may
-- not have loaded them yet: its moves are made and it is kept as last seen, but the pool is not
-- reconciled against it (pool entries for items really gone stay until a read with items).
--
-- The client can show one move in two updates, the bags' side and the warband's side. After the
-- visit's first read (which compares with the visit before), what one update leaves unmatched
-- waits in state.bankMoves ({ [itemID] = { w = warband change, o = own change, at } }) for
-- MOVE_WINDOW seconds; changes net out, so an empty read before the items load and the read
-- after it cancel. Items on their way out of the warband bank stay in the pool meanwhile. Items
-- on their way in are guessed by the reconcile, and the real ones that follow replace the guess
-- (the reconcile trims the oldest entries).
function Bags.AtBank(char)
  local E = ns.Events
  local say = E.state.probe and E.probe or nil
  local bags, worn, bagSlots = Bags.Carried()
  if not bags then return end
  Bags.MarkWorn(char, worn)
  local bank = Bags.Count(Bags.BankIDs(E.api))
  local db = E.db()
  local warband, slots = Bags.Count(Bags.AccountIDs(E.api))
  if not (db and slots and slots > 0) then warband = nil end
  local empty = warband ~= nil and next(warband) == nil
  if say then
    say(warband and string.format("bank: warband %s slots, %s", tostring(slots),
      empty and "empty: pool not reconciled" or "with items") or "bank: warband not readable")
  end
  local t = E.now()
  local carry = E.state.bankMoves -- nil on the visit's first read
  for id, p in pairs(carry or {}) do
    if t - p.at > Bags.MOVE_WINDOW then carry[id] = nil end
  end
  local seen = warband and db.warbandCounts
  if seen and bank and char.bagCounts and char.bankCounts then
    local pool, pend = warbandPool(db), carry or {}
    local own, was = Bags.Merge(bags, bank), Bags.Merge(char.bagCounts, char.bankCounts)
    -- Every item in the warband bank or this character's bags and bank, then or now.
    for id in pairs(Bags.Merge(Bags.Merge(warband, seen), Bags.Merge(own, was))) do
      local gain = (warband[id] or 0) - (seen[id] or 0)
      local change = (own[id] or 0) - (was[id] or 0)
      local p = pend[id]
      if gain ~= 0 or change ~= 0 then
        p = p or { w = 0, o = 0 }
        p.w, p.o, p.at = p.w + gain, p.o + change, t
      end
      local moved
      if p and p.w > 0 and p.o < 0 then
        local n = math.min(p.w, -p.o)
        moved = move(char, pool, id, n) .. " to the pool"
        p.w, p.o = p.w - n, p.o + n
      elseif p and p.w < 0 and p.o > 0 then
        local n = math.min(-p.w, p.o)
        moved = move(pool, char, id, n) .. " from the pool"
        p.w, p.o = p.w + n, p.o - n
      end
      pend[id] = p and (p.w ~= 0 or p.o ~= 0) and p or nil
      if say and (gain ~= 0 or change ~= 0) then
        say(string.format("bank: item %s own %s warband %s: %s", tostring(id), signed(change), signed(gain),
          moved or (pend[id] and carry and "waiting" or "no move")))
      end
    end
  end
  Bags.SetBaseline(char, bags, bagSlots)
  if bank then char.bankCounts = bank end
  if warband then
    db.warbandCounts = warband
    if seen and not empty then
      -- Items on their way out of the warband bank are still the pool's until they arrive.
      local target = warband
      for id, p in pairs(carry or {}) do
        if p.w < 0 then
          if target == warband then
            target = {}
            for k, n in pairs(warband) do target[k] = n end
          end
          target[id] = (target[id] or 0) - p.w
        end
      end
      reconcilePool(db, target, say)
    end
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

-- BAG_UPDATE_DELAYED: diff, pick up, snapshot, reconcile when quiet. With the bank open,
-- Bags.AtBank instead (the bank's own events call it directly).
function Bags.Update(char)
  local E = ns.Events
  -- Nothing arrives from outside at the bank.
  if E.state.context.bank then return Bags.AtBank(char) end
  local bags, worn, slots, units = Bags.Carried()
  if not bags or Bags.Loading(char, bags, slots, units) then return end
  Bags.MarkWorn(char, worn)
  if char.bagCounts then
    for id, n in pairs(Bags.Increases(char.bagCounts, bags)) do Bags.Pickup(char, id, n) end
  end
  Bags.SetBaseline(char, bags, slots)
  if E.contextKind() == "none" and not E.lootWaiting() then Bags.Reconcile(char, bags) end
end
