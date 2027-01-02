local _, ns = ...

-- Bag snapshots, pickups and in-transit items. The bag diff decides where each new item came
-- from; decreases are left to the sale/post/send paths and to Reconcile. Uses the helpers that
-- Events.lua puts on ns.Events (loaded after this file, used only at call time).
local Bags = {}
ns.Bags = Bags

Bags.LOOT_WINDOW = 3   -- s: loot window entry -> bag increase
Bags.LATE_WINDOW = 180 -- s: the same for an item nothing else explains (a group roll, a window left open)
Bags.BACK_WINDOW = 5   -- s: a vendor buyback clicked -> its item in the bags
Bags.WIN_WINDOW = 10   -- s: an item in the bags -> its roll reported as won
Bags.CAST_WINDOW = 1   -- s: own tradeskill cast or container use -> bag increase
Bags.CRAFT_LATE = 5    -- s: own recipe cast -> its item, when nothing else explains it (a slow server)
Bags.SPEND_WINDOW = 2  -- s: AH spend -> bag increase
Bags.TAKE_WINDOW = 3   -- s: inbox take (of an item that can't be read) / finished trade -> bag increase
Bags.MAIL_WINDOW = 30  -- s: inbox take -> that item in the bags (many mails taken at once land one by one)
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

-- Probe: each container read as carried, bank and warband, with its slot count, and how many
-- items the carried bags hold (units, when the caller has just counted them).
function Bags.ProbeContainers(when, units)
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
  if not units then
    units = 0
    for _, n in pairs(Bags.Count(Bags.BagIDs(api)) or {}) do units = units + n end
  end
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

-- The settling window. A loading screen rebuilds the world, and until the bags load again a read
-- can miss items in any way: bags with no slots, slots with no items, or only some items. Taken
-- as the bags as last seen (char.bagCounts), such a read makes the next one pick every missing
-- item up again. So from PLAYER_LEAVING_WORLD until SETTLE seconds after PLAYER_ENTERING_WORLD
-- (state.settleUntil) a read never lowers the bags as last seen: each item keeps the larger
-- count, worn gear included. What a bag update shows above that is still picked up, and nothing
-- is reconciled. PLAYER_ENTERING_WORLD picks nothing up: what changed while Coffer was off is
-- left to the reconcile after the window, which guesses it. The first read after the window,
-- which PLAYER_ENTERING_WORLD forces with a timer, is diffed against those counts as usual and
-- then becomes the bags as last seen, so a real loss inside the window counts there. Items that
-- leave and come back inside the window are not picked up again.
function Bags.Settling()
  local ends = ns.Events.state.settleUntil
  return ends ~= nil and ns.Events.now() <= ends
end

-- Every carried read. Inside the window: how many items read fewer than before (nil outside it).
-- Before is the bags as last seen, or what the bank passes (base). With the probe on, says what
-- each read inside the window had and whether it is held (it read fewer) or taken; outside it, a
-- read that loses bag slots or every item is named as taken as real (a loading screen that did
-- not open the window would show there).
local function look(char, counts, slots, units, base, where)
  local E = ns.Events
  local st = E.state
  local prev = st.bagsRead
  st.bagsRead = { slots = slots, units = units }
  if not Bags.Settling() then
    if st.probe and prev and (slots < prev.slots or (units == 0 and prev.units > 0)) then
      E.probe(string.format("bags: %d slots, %d items (was %d slots, %d items): taken as real",
        slots, units, prev.slots, prev.units))
    end
    return nil
  end
  local fewer = 0
  for id, n in pairs(base or char.bagCounts or {}) do
    if (counts[id] or 0) < n then fewer = fewer + 1 end
  end
  if st.probe then
    E.probe(string.format("%s: settling, %d slots, %d items, %d fewer than last seen: %s",
      where or "bags", slots, units, fewer, fewer > 0 and "held" or "taken"))
  end
  return fewer
end

-- A carried read (Bags.Update with pickup, PLAYER_ENTERING_WORLD without). Inside the window:
-- pick up what is above the bags as last seen and keep the larger count of each item; returns
-- true. False outside it.
function Bags.Settle(char, counts, slots, units, pickup)
  if not look(char, counts, slots, units) then return false end
  local base = char.bagCounts
  if not base then
    char.bagCounts = counts
    return true
  end
  if pickup then
    for id, n in pairs(Bags.Increases(base, counts)) do Bags.Pickup(char, id, n) end
  end
  local top = Bags.Merge(base, nil)
  for id, n in pairs(counts) do
    if n > (top[id] or 0) then top[id] = n end
  end
  char.bagCounts = top
  return true
end

-- Bought or crafted gear seen worn: as many units as are worn are marked, newest first (sales take
-- the oldest), so selling one later reads "Gear resold" and the rest still sell as what they are.
-- A crafted entry whose cost is still pending (mp) has no cost to mark.
local function costed(e) return e.cost or (e.mc and not e.mp) end
function Bags.MarkWorn(char, worn)
  local tally = char.tally and char.tally.bags
  if not tally then return end
  for id, count in pairs(worn or {}) do
    local list = tally[id]
    local need = list and count or 0
    for _, e in ipairs(list or {}) do
      if e.worn then need = need - e.n end
    end
    for i = #(list or {}), 1, -1 do
      if need <= 0 then break end
      local e = list[i]
      if not e.worn and costed(e) then
        if e.n <= need then
          e.worn, need = true, need - e.n
        else
          local part = {}
          for k, v in pairs(e) do part[k] = v end
          part.n, part.worn = need, true
          e.n = e.n - need
          table.insert(list, i + 1, part)
          need = 0
        end
      end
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

-- One side of a move in the warband bank (w) and the other in this character's bags and bank
-- (o): the smaller of the two moves, into the pool or out of it, and is noted in done. Returns
-- what is left of each side.
local function pair(char, pool, id, w, o, done)
  if w > 0 and o < 0 then
    local n = math.min(w, -o)
    done[#done + 1] = move(char, pool, id, n) .. " to the pool"
    return w - n, o + n
  elseif w < 0 and o > 0 then
    local n = math.min(-w, o)
    done[#done + 1] = move(pool, char, id, n) .. " from the pool"
    return w + n, o - n
  end
  return w, o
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
-- The client can show one move in two updates, the bags' side and the warband's side. Each read
-- first moves what its own two sides match. After the visit's first read (which compares with the
-- visit before, so what it leaves unmatched is not half a move), the rest of either side waits in
-- state.bankMoves ({ [itemID] = { w = warband change, o = own change, at } }) for MOVE_WINDOW
-- seconds, nets with what later reads leave, and moves when the other side shows. While a half
-- waits the pool holds for it: items on their way out of the warband bank stay in the pool, and
-- items on their way in are not guessed (the other side brings their origin). Once a half
-- expires, the reconcile decides; Bags.BankClosed does the same for halves left at the close.
-- Inside the settling window, a read with less of some item across the bags, the character bank
-- and the warband bank (when readable) than before may be the bags still loading: it is skipped
-- whole (no snapshot, no move). Before leaves out the halves still waiting, which the snapshot
-- already holds. So a move between them keeps every total and runs as usual, also when its two
-- sides show in separate reads: a losing side shown first is skipped and the read that completes
-- the move takes both sides; a gaining side shown first is taken and waits, and the read that
-- completes the move pairs it.
function Bags.AtBank(char)
  local E = ns.Events
  local st = E.state
  local say = st.probe and E.probe or nil
  local bags, worn, bagSlots, units = Bags.Carried()
  if not bags then return end
  local bank = Bags.Count(Bags.BankIDs(E.api))
  local db = E.db()
  local warband, slots = Bags.Count(Bags.AccountIDs(E.api))
  if not (db and slots and slots > 0) then warband = nil end
  local t = E.now()
  local carry = st.bankMoves -- nil on the visit's first read
  for id, p in pairs(carry or {}) do
    if t - p.at > Bags.MOVE_WINDOW then carry[id] = nil end
  end
  local all, before = Bags.Merge(bags, bank), Bags.Merge(char.bagCounts, char.bankCounts)
  if warband then all, before = Bags.Merge(all, warband), Bags.Merge(before, db.warbandCounts) end
  for id, p in pairs(carry or {}) do -- a half waiting is in the snapshot already
    before[id] = (before[id] or 0) - p.o - (warband and p.w or 0)
  end
  local fewer = look(char, all, bagSlots, units, before, "bank")
  if fewer and fewer > 0 then return end
  Bags.MarkWorn(char, worn)
  local empty = warband ~= nil and next(warband) == nil
  if say then
    say(warband and string.format("bank: warband %s slots, %s", tostring(slots),
      empty and "empty: pool not reconciled" or "with items") or "bank: warband not readable")
  end
  local seen = warband and db.warbandCounts
  if seen and bank and char.bagCounts and char.bankCounts then
    local pool, pend = warbandPool(db), carry or {}
    local own, was = Bags.Merge(bags, bank), Bags.Merge(char.bagCounts, char.bankCounts)
    -- Every item in the warband bank or this character's bags and bank, then or now.
    for id in pairs(Bags.Merge(Bags.Merge(warband, seen), Bags.Merge(own, was))) do
      local gain = (warband[id] or 0) - (seen[id] or 0)
      local change = (own[id] or 0) - (was[id] or 0)
      local done = {}
      local w, o = pair(char, pool, id, gain, change, done)
      local p = pend[id]
      if w ~= 0 or o ~= 0 then
        p = p or { w = 0, o = 0 }
        p.w, p.o, p.at = p.w + w, p.o + o, t
        p.w, p.o = pair(char, pool, id, p.w, p.o, done)
      end
      pend[id] = p and (p.w ~= 0 or p.o ~= 0) and p or nil
      if say and (gain ~= 0 or change ~= 0) then
        if pend[id] and carry then done[#done + 1] = "waiting" end
        say(string.format("bank: item %s own %s warband %s: %s", tostring(id), signed(change), signed(gain),
          #done > 0 and table.concat(done, ", ") or "no move"))
      end
    end
  end
  char.bagCounts = bags
  if bank then char.bankCounts = bank end
  if warband then
    db.warbandCounts = warband
    if seen and not empty then
      -- What a waiting half holds: out of the warband bank, still the pool's; into it, not guessed.
      local target = warband
      for id, p in pairs(carry or {}) do
        if p.w ~= 0 then
          if target == warband then target = Bags.Merge(warband, nil) end
          local n = (target[id] or 0) - p.w
          if p.w > 0 then n = math.max(held(db.warband and db.warband[id]), n) end
          target[id] = n
        end
      end
      reconcilePool(db, target, say)
    end
  end
  st.bankMoves = carry or {} -- this read is the visit's snapshot: what later reads leave may wait
end

-- The bank closed: a half move still waiting is not seen to complete. As before halves waited,
-- the pool is made to match the warband bank as last read, if that read had items, holding
-- nothing back: a withdrawal whose bags side lands later is a guessed pickup, and the pool keeps
-- no copy of it.
function Bags.BankClosed()
  local E = ns.Events
  local db = E.db()
  local seen = db and db.warbandCounts
  if E.state.bankMoves and seen and next(seen) ~= nil then
    reconcilePool(db, seen, E.state.probe and E.probe or nil)
  end
  E.state.bankMoves = nil
end

-- AH purchases waiting for their items: char.lots[itemID] = { { n, total, t } }, oldest first. n is
-- nil when the purchase did not say how many (a bid on an item): the items that arrive are the lot.
Bags.LOT_AGE = 7 * 86400 -- s: a purchase whose items never came is dropped after this

function Bags.AddLot(char, itemID, n, total, t)
  if not (char and itemID and total and total > 0) then return end
  char.lots = char.lots or {}
  local l = char.lots[itemID]
  if not l then l = {}; char.lots[itemID] = l end
  l[#l + 1] = { n = n, total = total, t = t }
end

-- n items of itemID arrived: the cost per unit from the oldest lots (exact: 601c for 20 is 30.05c)
-- and how many units the lots covered; nil with no lot.
function Bags.TakeLot(char, itemID, n)
  local l = char and char.lots and char.lots[itemID]
  if not l or #l == 0 or not n or n <= 0 then return nil end
  local copper, units = 0, 0
  while units < n and #l > 0 do
    local lot, want = l[1], n - units
    if not lot.n or lot.n <= want then
      copper = copper + lot.total
      units = lot.n and units + lot.n or n
      table.remove(l, 1)
    else
      local part = math.floor(lot.total * want / lot.n)
      copper, units = copper + part, n
      lot.total, lot.n = lot.total - part, lot.n - want
    end
  end
  if #l == 0 then char.lots[itemID] = nil end
  return copper / units, units
end

-- An outbid refund: the bid's lot (the first lot of exactly that total) never brings items.
function Bags.DropLot(char, total)
  for id, l in pairs(char and char.lots or {}) do
    for i, lot in ipairs(l) do
      if lot.total == total then
        table.remove(l, i)
        if #l == 0 then char.lots[id] = nil end
        return
      end
    end
  end
end

function Bags.PruneLots(char, now)
  for id, l in pairs(char and char.lots or {}) do
    for i = #l, 1, -1 do
      if (l[i].t or 0) < now - Bags.LOT_AGE then table.remove(l, i) end
    end
    if #l == 0 then char.lots[id] = nil end
  end
end

function Bags.Decreases(prev, cur)
  local out = {}
  for id, n in pairs(prev or {}) do
    local d = n - (cur[id] or 0)
    if d > 0 then out[id] = d end
  end
  return out
end

-- The last craft of an item: what one batch used, for the window's tooltip (db.crafts).
local function saveCraft(itemID, breakdown, n)
  local E = ns.Events
  local db = E.db()
  if db then
    breakdown.t = tonumber(E.ask(E.api.time))
    db.crafts = db.crafts or {}
    db.crafts[itemID] = breakdown
  end
  if E.state.probe then
    E.probe(string.format("craft: item %d x%d cost %d%s from %d materials", itemID, n, breakdown.cost,
      (breakdown.est or breakdown.unpriced) and " (estimated)" or "", #breakdown.mats))
  end
end

-- Items on their way out by another path whose bag update can come first: a vendor sale waiting
-- for its money, an AH post waiting for its auction, mail attachments. Not craft materials.
function Bags.Busy()
  local E = ns.Events
  local st = E.state
  local ids = {}
  for _, s in ipairs(st.sold or {}) do ids[s[1]] = true end
  for _, p in ipairs(st.pendingPosts or {}) do
    if p.id then ids[p.id] = true end
  end
  if st.legacyPost and st.legacyPost.id then ids[st.legacyPost.id] = true end
  for _, it in ipairs(st.mailStage and st.mailStage.items or {}) do ids[it[1]] = true end
  if st.context.mail then
    for i = 1, tonumber(E.api.ATTACHMENTS_MAX_SEND) or 12 do
      local _, id = E.ask(E.api.GetSendMailItem, i)
      if type(id) == "number" then ids[id] = true end
    end
  end
  return ids
end

-- What went down in the bags within the craft window is what the craft used (less what is busy
-- elsewhere, Bags.Busy; of an item broken down, only that item, when the client said which): taken
-- from the tally (oldest first) into the craft under way. Products already tallied with their cost
-- pending (they showed before their materials) get it now, sharing it with this update's new products, incoming = { { id, n } } (not yet picked up). Returns the
-- new products' shares by item ID when it shared, for Bags.Pickup (state.craftShares).
function Bags.CraftUse(char, decreases, busy, incoming)
  local st = ns.Events.state
  local pool = st.craft
  if not pool then return end
  local price = ns.Prices and ns.Prices.Value
  local used, only = false, st.broke and st.broke.id
  for id, n in pairs(decreases) do
    if not (busy and busy[id]) and (not only or id == only) then
      ns.Craft.Use(pool, id, ns.Tally.Take(char, "bags", id, n), price)
      used = true
    end
  end
  if not used then return end
  local made = st.craftMade
  if not (made and #made > 0) or ns.Craft.Empty(pool) then return end
  st.craftMade = nil
  local all = {}
  for _, m in ipairs(made) do all[#all + 1] = m end
  for _, p in ipairs(incoming or {}) do all[#all + 1] = p end
  local shares
  if #all == 1 then
    local extra, breakdown = ns.Craft.Fill(pool, all[1].n)
    shares = { { extra = extra, breakdown = breakdown } }
  else
    shares = ns.Craft.Split(pool, all, price)
  end
  for i, m in ipairs(made) do
    local extra = shares[i].extra
    for _, e in ipairs(char.tally and char.tally.bags[m.id] or {}) do
      if e.mp then e.mc, e.mest, e.mun, e.mp = extra.mc, extra.mest, extra.mun, nil end
    end
    saveCraft(m.id, shares[i].breakdown, m.n)
  end
  local out = {}
  for i = #made + 1, #all do out[all[i].id] = shares[i] end
  return out
end

-- A new craft starts: products still waiting for their materials never saw them (taken from the
-- bank, say), so their cost is unknown, never 0.
function Bags.CraftSettle(char)
  local E = ns.Events
  local made = E.state.craftMade
  E.state.craftMade = nil
  for _, m in ipairs(made or {}) do
    for _, e in ipairs(char.tally and char.tally.bags and char.tally.bags[m.id] or {}) do
      if e.mp then e.mc, e.mp = nil, nil end
    end
    if E.state.probe then E.probe(string.format("craft: item %d x%d, no materials seen", m.id, m.n)) end
  end
end

-- The item being broken down (state.broke: disenchanted, prospected or milled), from its loot window on: what
-- comes out can wait in that window, and the item itself can leave the bags only after it closed. A window whose
-- closing was never heard is over after LATE_WINDOW.
function Bags.Breaking(t)
  local b = ns.Events.state.broke
  if not (b and b.win) then return nil end
  if b.closedAt then return t - b.closedAt <= Bags.LOOT_WINDOW and b or nil end
  return t - b.at <= Bags.LATE_WINDOW and b or nil
end

-- A loot window that held this item, recently enough to explain an increase of it.
local function lootFor(st, itemID, t)
  local p = st.pendingLoot[itemID]
  if p and p.broke then return p.broke == Bags.Breaking(t) and p or nil end
  if p and t - p.at <= Bags.LOOT_WINDOW then return p end
  return nil
end

-- Whether an increase of this item is what a craft made that lands late, over CAST_WINDOW after the cast: the
-- cast was a recipe and has given nothing yet, this is what it makes (when the client says), and nothing else
-- explains the item.
function Bags.LateCraft(char, itemID, t)
  local E = ns.Events
  local st = E.state
  if not (st.craftSure and st.craftAt and t - st.craftAt <= Bags.CRAFT_LATE) then return false end
  if st.craftGot and st.craftGot ~= t then return false end
  if st.craftMakes and st.craftMakes ~= itemID then return false end
  if st.openedAt and st.openedAt >= st.craftAt then return false end
  for _, e in ipairs(st.lateLoot) do
    if e.id == itemID and e.n > 0 then return false end
  end
  for _, b in ipairs(st.backs) do
    if b.id == itemID and b.n > 0 then return false end
  end
  if st.acceptAt and t - st.acceptAt <= Bags.TAKE_WINDOW then return false end
  local kind = E.contextKind()
  if kind == "merchant" then return not st.buys[itemID] end
  if kind == "auction" then
    local b = st.ahBuy
    return not (char.lots and char.lots[itemID] or st.cancels and st.cancels[itemID] or b and b.id == itemID
      or st.lastSpend and t - st.lastSpend.at <= Bags.SPEND_WINDOW)
  end
  return kind == "none" or kind == "loot" or kind == "tradeskill"
end

-- Whether an increase of this item is what the craft under way made: from the window of an item broken down, or
-- just after an own tradeskill cast (or a while after: LateCraft).
local function made(st, itemID, t, char)
  local p = lootFor(st, itemID, t)
  if p then return p.broke ~= nil end
  if Bags.Breaking(t) or st.craftAt == nil then return false end
  return t - st.craftAt <= Bags.CAST_WINDOW or Bags.LateCraft(char, itemID, t)
end

-- Loot remembered for LATE_WINDOW (state.lateLoot): what each loot window held and has not reached
-- the bags yet, oldest first: { id, src, win, n, o, m, z, at, won } (won: a roll, not a window: Bags.Won). A group roll gives its item long after
-- LOOT_WINDOW. src is the corpse or chest: opened again, it says anew how many are left there.
-- win is the window itself (any table), so two slots of one item in it add up.
function Bags.Remember(itemID, src, win, n, p)
  local st = ns.Events.state
  local late = st.lateLoot
  for i = #late, 1, -1 do
    if p.at - late[i].at > Bags.LATE_WINDOW then table.remove(late, i) end
  end
  for _, e in ipairs(late) do
    if e.id == itemID and e.src == src then
      e.n = e.win == win and e.n + n or n
      e.win, e.at = win, p.at
      -- The same mob can be pickpocketed first and looted dead later.
      e.o, e.m, e.z, e.won = p.o, p.m, p.z, p.won
      return
    end
  end
  late[#late + 1] = { id = itemID, src = src, win = win, n = n, o = p.o, m = p.m, z = p.z, at = p.at,
    won = p.won }
end

-- Takes up to n of itemID out of the remembered loot, oldest first (newest first for loot that came
-- at once: it is the window just opened). Returns { { p = entry, n } } and how many were not there.
local function takeLate(itemID, n, newest)
  local st = ns.Events.state
  local late, t, out = st.lateLoot, ns.Events.now(), {}
  local i = newest and #late or 1
  while n > 0 and late[i] do
    local e = late[i]
    local gone = false
    if e.id == itemID and t - e.at <= Bags.LATE_WINDOW then
      local k = math.min(n, e.n)
      out[#out + 1] = { p = e, n = k }
      e.n, n = e.n - k, n - k
      if e.n <= 0 then table.remove(late, i); gone = true end
    end
    if newest then i = i - 1 elseif not gone then i = i + 1 end
  end
  return out, n
end

-- Keeps what just reached the bags for WIN_WINDOW (state.landed): { id, n, at, o }, o being the guess
-- it was filed under, or nil when a loot window explained it. A roll's win can be reported after it.
local function landed(itemID, n, o)
  local list, t = ns.Events.state.landed, ns.Events.now()
  for i = #list, 1, -1 do
    if t - list[i].at > Bags.WIN_WINDOW then table.remove(list, i) end
  end
  if n > 0 then list[#list + 1] = { id = itemID, n = n, at = t, o = o } end
end

-- Takes one unit of itemID, picked up this session and guessed as o, out of the tally (newest first).
local function takeGuess(char, itemID, o)
  local st = ns.Events.state
  local list = char.tally and char.tally.bags and char.tally.bags[itemID] or {}
  for i = #list, 1, -1 do
    local e = list[i]
    if e.o == o and e.est and not e.fx and st.session and e.s == st.session.id and e.c == st.charKey then
      e.n = e.n - 1
      if e.n <= 0 then table.remove(list, i) end
      if #list == 0 then char.tally.bags[itemID] = nil end
      return true
    end
  end
  return false
end

-- The player won a roll for one itemID (src names the drop). Loot from a corpse someone else opened
-- shows in no loot window here, so the win is all that says it dropped. The item may still be on its
-- way (remember it) or just have come, as a guess (correct it).
function Bags.Won(char, itemID, src)
  local E = ns.Events
  local st, t = E.state, E.now()
  -- A loot window here held it: that knows the mob, and explains it already.
  for _, e in ipairs(st.lateLoot) do
    if e.id == itemID and not e.won and t - e.at <= Bags.LATE_WINDOW then return end
  end
  local p = { o = "mob", at = t, z = E.Zone(), won = true }
  for _, guessed in ipairs({ true, false }) do
    for i = #st.landed, 1, -1 do
      local g = st.landed[i]
      if g.id == itemID and g.n > 0 and (g.o ~= nil) == guessed and t - g.at <= Bags.WIN_WINDOW then
        g.n = g.n - 1
        if guessed and takeGuess(char, itemID, g.o) then Bags.Pickup(char, itemID, 1, p) end
        return
      end
    end
  end
  Bags.Remember(itemID, src, {}, 1, p)
end

-- Put a returned auction back: listed entries first, then a guess for the rest.
local function unlist(char, itemID, n)
  local l = char.tally and char.tally.listed and char.tally.listed[itemID]
  local back = math.min(n, held(l and l.entries))
  if back > 0 then ns.Tally.Unlist(char, itemID, back) end
  return n - back
end

-- Takes up to n of itemID that a buyback brings (state.backs): how many are a known sale's, whose
-- entries come back with its money (Events.lua: undoSale), and how many come from one Coffer never saw.
local function takeBack(itemID, n)
  local st, t = ns.Events.state, ns.Events.now()
  local known, unseen = 0, 0
  for i = #st.backs, 1, -1 do
    if t - st.backs[i].at > Bags.BACK_WINDOW then table.remove(st.backs, i) end
  end
  for _, b in ipairs(st.backs) do
    local k = b.id == itemID and math.min(n - known - unseen, b.n) or 0
    b.n = b.n - k
    if b.lot then known = known + k else unseen = unseen + k end
  end
  return known, unseen
end

-- An item taken from a mail, waiting to land. One just like a take still waiting, from the same place,
-- is a second click or the next of several identical mails: a spare, used only once no other take is left.
function Bags.AddTake(take)
  local E = ns.Events
  local takes = E.state.mailTakes
  for i = #takes, 1, -1 do
    local m = takes[i]
    if take.at - m.at > Bags.MAIL_WINDOW then
      table.remove(takes, i)
    elseif m.key == take.key and m.id == take.id and m.n == take.n and m.buyCost == take.buyCost then
      take.spare = true
    end
  end
  takes[#takes + 1] = take
  if E.state.probe then
    E.probe(string.format("mail take: item %s x%s at %s%s", tostring(take.id), tostring(take.n),
      tostring(take.buyCost), take.spare and " (again)" or ""))
  end
end

-- n of itemID landed: the mail takes of that item they come from, oldest first, as { take, n }, or
-- none. More than the takes said belongs to the last of them.
function Bags.FromMail(itemID, n)
  local E = ns.Events
  local takes, t, parts = E.state.mailTakes, E.now(), {}
  for _, spare in ipairs({ false, true }) do
    local i = 1
    while n > 0 and takes[i] do
      local m = takes[i]
      if t - m.at > Bags.MAIL_WINDOW then
        table.remove(takes, i)
      elseif m.id == itemID and (m.spare or false) == spare then
        local k = math.min(n, m.n or n)
        parts[#parts + 1] = { take = m, n = k }
        n = n - k
        if m.n and m.n > k then m.n = m.n - k else table.remove(takes, i) end
        if E.state.probe then
          E.probe(string.format("mail item in: %d x%d, %.1f s after its take", itemID, k, t - m.at))
        end
      else
        i = i + 1
      end
    end
  end
  if n > 0 and #parts > 0 then parts[#parts].n = parts[#parts].n + n end
  return parts
end

-- The last take, when its item could not be read: it explains whatever lands within TAKE_WINDOW.
local function blindTake(t)
  local takes = ns.Events.state.mailTakes
  local m = takes[#takes]
  return m and not m.id and t - m.at <= Bags.TAKE_WINDOW and m or nil
end

-- How many of n more of itemID are new to the character: an item taken back off a mail being written
-- is still in the tally, so it is not.
local function unheld(char, itemID, n)
  local have = held(char.tally and char.tally.bags and char.tally.bags[itemID] or {})
  local real = (char.bagCounts and char.bagCounts[itemID] or 0) + (char.bankCounts and char.bankCounts[itemID] or 0) + n
  return math.max(0, math.min(n, real - have))
end

-- One bag increase: n more of itemID than before. Returns nothing; adds to char's tally.
-- won: the roll that explains it (Bags.Won), when that is known.
function Bags.Pickup(char, itemID, n, won)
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
    if db then
      ns.Report.Remember(db, { t = tonumber(E.ask(E.api.time)), item = itemID, n = count, o = o,
        est = extra and extra.est or nil })
    end
  end
  local function guess(count) add(E.guess(itemID), count, { est = true }) end
  -- Bought items whose purchase was seen (a lot): returns how many are left.
  local function fromLot(count)
    local cost, covered = Bags.TakeLot(char, itemID, count)
    if not covered then return count end
    add("bought", covered, { cost = cost })
    return count - covered
  end

  -- count of them came from a loot window (p: its entry in pendingLoot or lateLoot).
  local function looted(p, count)
    -- A drop costs a craft nothing (Craft.Value); mark the ones whose origin alone would not say so.
    local drop = (p.est or not ns.Craft.FREE[p.o]) or nil
    local extra = { est = p.est or nil, loot = drop }
    -- A sure pickup is a tick of the farming clock (Farm); one of a farming activity keeps its zone,
    -- so a sale later credits the zone it was picked in.
    if p.est then return add(p.o, count, extra) end
    if ns.Farm.For(p.o) then extra.z = p.z end
    -- The mob it dropped from (a number), or false when the window mixed several (Events).
    if p.m ~= nil then extra.m = p.m end
    add(p.o, count, extra)
    local epoch = tonumber(E.ask(E.api.time))
    if db and epoch then
      local added, why, twice = ns.Farm.Clock(db, base.c, p.o, extra.z, epoch)
      if st.probe then E.ProbeClock(p.o, added, why, extra.z, twice) end
    end
  end

  if won then return looted(won, n) end

  local known, unseen = takeBack(itemID, n)
  guess(unseen)
  n = n - known - unseen
  if n <= 0 then return end

  -- 1. A loot window that held this item.
  local p = lootFor(st, itemID, t)
  if p and not p.broke then
    st.pendingLoot[itemID] = nil
    takeLate(itemID, n, true)
    landed(itemID, n)
    return looted(p, n)
  end
  -- 2. Own tradeskill cast or a container opened from the bags, just now. A craft's product carries
  -- the cost of the materials it used (Bags.CraftUse), or waits for them (mp).
  if made(st, itemID, t, char) then
    if st.probe and st.craftAt and t - st.craftAt > Bags.CAST_WINDOW and not Bags.Breaking(t) then
      E.probe(string.format("late craft: item %d x%d, %.1f s after its cast", itemID, n, t - st.craftAt))
    end
    st.craftGot = t
    -- This update brought several products: their shares were worked out together (Bags.Update).
    local share = st.craftShares and st.craftShares[itemID]
    if share then
      st.craftShares[itemID] = nil
      saveCraft(itemID, share.breakdown, n)
      return add("crafted", n, share.extra)
    end
    local pool = st.craft
    if pool and not ns.Craft.Empty(pool) then
      local extra, breakdown = ns.Craft.Fill(pool, n)
      saveCraft(itemID, breakdown, n)
      return add("crafted", n, extra)
    end
    st.craftMade = st.craftMade or {}
    local waiting
    for _, m in ipairs(st.craftMade) do
      if m.id == itemID then waiting = m end
    end
    if waiting then waiting.n = waiting.n + n else st.craftMade[#st.craftMade + 1] = { id = itemID, n = n } end
    return add("crafted", n, { mc = 0, mp = true })
  end
  if st.openedAt and t - st.openedAt <= Bags.CAST_WINDOW then
    local o = ns.Origin.Opened(st.openedID)
    if o == "lockbox" then E.NoteBox(o) end
    return add(o, n)
  end
  -- 3. The open context.
  local kind = E.contextKind()
  -- count of them came out of a mail (m: its take).
  local function mailed(m, count)
    if m.buyCost then
      Bags.TakeLot(char, itemID, count) -- the invoice has the price; its purchase's lot is used up
      return add("bought", count, { cost = m.buyCost })
    end
    -- An "Auction won" mail with no invoice reads as a return by its sender: what was not listed
    -- may be a purchase.
    if m.ahReturn then return guess(fromLot(unlist(char, itemID, count))) end
    local rest
    if m.alt then rest = Bags.FromTransit(db, char, st.charKey, itemID, count) else rest = fromLot(count) end
    return add("mail", rest)
  end
  if kind == "mail" or kind == "none" then
    local parts = Bags.FromMail(itemID, n)
    for _, part in ipairs(parts) do mailed(part.take, part.n) end
    if #parts > 0 then return end
  end
  -- Bought at the open merchant right after a turn-in: not the quest's.
  if kind == "quest" and st.context.merchant and st.buys[itemID] then kind = "merchant" end
  if kind == "merchant" then
    local b = st.buys[itemID]
    if b then return add("bought", n, { cost = b.cost }) end
  elseif kind == "auction" then
    -- A cancelled auction coming back (Forever may return it straight to the bags).
    local c = st.cancels and st.cancels[itemID]
    if c and t - c.at <= ns.Events.CANCEL_WINDOW then
      local back = math.min(n, c.n)
      c.n = c.n - back
      if c.n <= 0 then st.cancels[itemID] = nil end
      local left = unlist(char, itemID, back)
      if st.probe then
        E.probe(string.format("cancelled auction back: item %d x%d, %d from listed", itemID, back, back - left))
      end
      guess(left)
      n = n - back
      if n <= 0 then return end
    end
    local rest = fromLot(n)
    if rest < n then st.lastSpend = nil end
    if rest <= 0 then return end
    n = rest
    -- Bought items that land before their money: at the price quoted (Hooks.lua: buying).
    local b = st.ahBuy
    if b and b.id == itemID and b.total and b.n and t - b.at <= E.BUY_WINDOW then
      local take = math.min(n, b.n - (b.arrived or 0))
      if take > 0 then
        add("bought", take, { cost = b.total / b.n })
        b.arrived = (b.arrived or 0) + take
        n = n - take
        if n <= 0 then return end
      end
    end
    local s = st.lastSpend
    if s and t - s.at <= Bags.SPEND_WINDOW then
      st.lastSpend = nil
      return add("bought", n, { cost = -s.delta / n })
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
    local m = blindTake(t)
    if m then return mailed(m, n) end
    -- No take explains it: an item attached or taken back off, not a pickup, unless a purchase of it
    -- is waiting and it is new here.
    fromLot(unheld(char, itemID, n))
    return
  end
  -- 4. Nothing open explains it: an earlier loot window that held it (a roll won, say).
  if kind == "none" or kind == "loot" then
    local parts, left = takeLate(itemID, n)
    for _, part in ipairs(parts) do
      if st.probe then
        E.probe(string.format("late loot: item %d x%d, %.0f s after its window -> %s", itemID, part.n,
          t - part.p.at, part.p.o))
      end
      looted(part.p, part.n)
      if not part.p.won then landed(itemID, part.n) end
    end
    n = left
    -- A quest hands over an item as it is accepted: its letter, the first of what it asks for.
    if n > 0 and st.acceptAt and t - st.acceptAt <= Bags.TAKE_WINDOW then
      landed(itemID, n)
      return add("quest", n)
    end
    landed(itemID, n, E.guess(itemID))
  end
  -- 5. Nothing known: guess from the item type.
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
  if not bags then return end
  Bags.MarkWorn(char, worn)
  if Bags.Settle(char, bags, slots, units, true) then return end
  if char.bagCounts then
    local st = E.state
    local increases = Bags.Increases(char.bagCounts, bags)
    local t = E.now()
    local late = false
    for id in pairs(increases) do late = late or made(st, id, t, char) end
    if late or Bags.Breaking(t) or (st.craftAt and t - st.craftAt <= Bags.CAST_WINDOW) then
      -- Several kinds of item from one craft (mass milling, a bonus item) share its cost, with any
      -- product of it still waiting for its materials.
      local products = {}
      for id, n in pairs(increases) do
        if made(st, id, t, char) then products[#products + 1] = { id = id, n = n } end
      end
      table.sort(products, function(a, b) return a.id < b.id end)
      st.craftShares = Bags.CraftUse(char, Bags.Decreases(char.bagCounts, bags), Bags.Busy(), products)
      if not st.craftShares and #products > 1 and st.craft and not ns.Craft.Empty(st.craft) then
        local shares = ns.Craft.Split(st.craft, products, ns.Prices and ns.Prices.Value)
        st.craftShares = {}
        for i, p in ipairs(products) do st.craftShares[p.id] = shares[i] end
      end
    end
    for id, n in pairs(increases) do Bags.Pickup(char, id, n) end
    st.craftShares = nil
  end
  char.bagCounts = bags
  if E.contextKind() == "none" and not E.lootWaiting() then Bags.Reconcile(char, bags) end
end
