local _, ns = ...

-- The Log: which entries of db.events a view shows, what each one reads as, and where it could be
-- moved. Pure: no frames, no game API. Labels come from ns.Labels (UI.lua), read at call time.

local Log = {}
ns.Log = Log

local L = ns.L

Log.ACTIVITIES = { "herbing", "mining", "skinning", "fishing", "mob", "pickpocket", "lockbox", "container", "quest",
                   "battleground", "crafted", "trade", "mail", "unknown" }
Log.SPENT = {
  "vendorbuy", "repair", "ahdeposit", "ahbuy", "postage", "cod", "training", "flight", "trade", "mail",
  "transmog", "barber", "reforge", "token", "craftorder", "questcost", "bankslot", "other",
}

-- What an income entry's own category reads as (looked up when shown).
local function incomeText(cat)
  if cat == "transfer" then return L("Transfer") end
  if cat == "mail" then return L("Mail") end
  if cat == "trade" then return L("Trade") end
  if cat == "other" then return L("Other") end
  if cat == "token" then return L("WoW Token") end
  if cat == "craftorder" then return L("Crafting order refund") end
  if cat == "ahbuy" then return L("AH refund") end
  if cat == "ahdeposit" then return L("AH deposit back") end
  return tostring(cat)
end

-- " ×n" after a name.
local function times(n) return " " .. L("×{n}", { n = n }) end

-- The entries a view covers, newest first (equal times: the later entry first). Entries whose
-- session is gone are skipped.
function Log.Entries(db, opts)
  local sel = ns.Query.Select(db, opts or {})
  -- Every day is included for all time or a chosen session: no day key needed.
  local range = (opts and opts.range) or "all"
  local anyDay = (opts and opts.sessionID) or range == "all" or range == "session"
  local keys, picked = {}, {}
  local sorted, last = true, nil
  for i, ev in ipairs(db.events) do
    if sel.ids[ev.sid] and db.sessions[ev.sid] then
      local ok = anyDay
      if not ok then
        -- Every zone offset is a multiple of 15 minutes, so a local date holds within a step.
        local step = math.floor(ev.t / 900)
        local day = keys[step]
        if not day then day = ns.DayKey(ev.t); keys[step] = day end
        ok = sel.include(day)
      end
      if ok then
        picked[#picked + 1] = { ev = ev, i = i }
        if last and ev.t < last then sorted = false end
        last = ev.t
      end
    end
  end
  local out = {}
  if sorted then
    for i = #picked, 1, -1 do out[#out + 1] = picked[i].ev end
    return out
  end
  table.sort(picked, function(a, b)
    if a.ev.t ~= b.ev.t then return a.ev.t > b.ev.t end
    return a.i > b.i
  end)
  for i, p in ipairs(picked) do out[i] = p.ev end
  return out
end

function Log.Char(db, ev)
  local s = db.sessions[ev.sid]
  return s and s.char
end

-- The classification the entry had when it was logged: its saved original once fixed.
function Log.Original(ev) return ev.fx or ev end

-- The key of a classification c = { o, est, cat } for an entry of sign d.
function Log.Key(c, d)
  if c.cat == "transfer" then return "transfer" end
  if d < 0 then return "spent:" .. c.cat end
  if c.o then return c.o .. (c.est and "*" or "") end
  return "income"
end

function Log.Current(ev) return Log.Key(ev, ev.d) end
function Log.OriginalKey(ev) return Log.Key(Log.Original(ev), ev.d) end

local function origin(o, est) return ns.Labels.Origin(o, est) end

-- A fixed entry with no activity left reads as Other income.
local function where(ev)
  if ev.o then return L(" · ") .. origin(ev.o, ev.est) end
  return ev.fx and (L(" · ") .. L("Other income")) or ""
end

local function sale(label, ev, itemName)
  local text = label
  if ev.item then text = text .. L(" · ") .. itemName(ev.item)
  elseif ev.nm then text = text .. L(" · ") .. ev.nm end
  if ev.n then text = text .. times(ev.n) end
  if ev.o then text = text .. L(" · ") .. origin(ev.o, ev.est) end
  return text
end

function Log.Text(ev, itemName)
  local Labels = ns.Labels
  local cat = ev.cat
  if cat == "transfer" then
    if ev.ch and Labels.transfers[ev.ch] then return L("Transfer") .. L(" · ") .. Labels.Transfer(ev.ch) end
    return L("Transfer")
  end
  if ev.d < 0 then
    local text = Labels.Spent(cat)
    if ev.item then
      text = text .. L(" · ") .. itemName(ev.item)
      if ev.n then text = text .. times(ev.n) end
    elseif ev.ch and ev.ch ~= "-" then
      text = text .. L(" · ") .. ev.ch
    end
    return text
  end
  if cat == "loot" and ev.ch == "coin" then
    local text = L("Looted coin")
    if ev.coins then text = text .. times(ev.coins) end
    return text .. where(ev)
  end
  if cat == "vendor" then return sale(L("Vendor sale"), ev, itemName) end
  if cat == "ah" then return sale(L("AH sale"), ev, itemName) end
  if cat == "quest" then
    return L("Quest reward") .. where(ev)
  end
  if cat == "craftorder" and ev.ch == "commission" then
    return L("Crafting order commission") .. where(ev)
  end
  local base = incomeText(Log.Original(ev).cat)
  if ev.o then return base .. L(" · ") .. origin(ev.o) end
  return base .. L(" · ") .. L("Other income")
end

-- Read-only twins of Sessions.Bucket and Sessions.Target: nil instead of creating a bucket.
local function peekBucket(s, day)
  if day == s.startDay then return s end
  return s.extraDays and s.extraDays[day]
end

local function peekTarget(db, current, ev)
  if not ev.s or not ev.item or ev.h then return current end
  local source = db.sessions[ev.s]
  if source then return peekBucket(source, ev.day or source.startDay) end
  local key = db.sessionDay and db.sessionDay[ev.s]
  if ev.day and ev.c then key = ns.Sessions.ArchiveKey(ev.day, ev.c) end
  return db.days[key] or current
end

-- Where an entry can be moved, by its original classification (so the list stays the same after a
-- fix). Nil when it can't be: its session or a sale's pickup home is gone, or it is a warband or
-- guild transfer, a flipped sale or gear resold.
function Log.Targets(db, ev)
  if not db.sessions[ev.sid] then return nil end
  local orig = Log.Original(ev)
  local d = ev.d
  local keys = {}
  local function add(k) keys[#keys + 1] = k end
  local function activities() for _, a in ipairs(Log.ACTIVITIES) do add(a) end end
  local function spent() for _, c in ipairs(Log.SPENT) do add("spent:" .. c) end end
  local isSale = (orig.cat == "vendor" or orig.cat == "ah") and d > 0
  if orig.cat == "transfer" then
    if orig.ch == "warband" or orig.ch == "guild" then return nil end
    if d > 0 then
      activities(); add("income")
    else
      spent()
    end
    add("transfer")
  elseif d < 0 then
    spent(); add("transfer")
  elseif isSale then
    if ev.cost or orig.o == "bought" or orig.o == "gear" then return nil end
    if ev.s and ev.item and not ev.h and not peekTarget(db, nil, ev) then return nil end
    activities()
  elseif orig.o then
    activities(); add("income")
  else
    activities(); add("income"); add("transfer")
  end
  local own = Log.OriginalKey(ev)
  for _, k in ipairs(keys) do
    if k == own then return keys end
  end
  add(own)
  return keys
end

-- Adds sign x (copper, n) to the cells Sessions.Record put the entry in, reading its current
-- fields. A cell left empty is removed, with any table emptied above it.
local function bare(cell)
  for k in pairs(cell) do
    if k ~= 1 and k ~= 2 then return false end
  end
  return cell[1] == 0 and cell[2] == 0
end

local function bump(root, a, b, c, copper, n, sign)
  local x = root[a]
  if not x then
    if sign < 0 then return end
    x = {}; root[a] = x
  end
  local y = x[b]
  if not y then
    if sign < 0 then return end
    y = {}; x[b] = y
  end
  local e = y[c]
  if not e then
    if sign < 0 then return end
    e = { 0, 0 }; y[c] = e
  end
  e[1] = e[1] + sign * copper
  e[2] = e[2] + sign * n
  if bare(e) then
    y[c] = nil
    if next(y) == nil then
      x[b] = nil
      if next(x) == nil then root[a] = nil end
    end
  end
end

local function place(db, ev, sign)
  local Sessions = ns.Sessions
  local session = db.sessions[ev.sid]
  local bucket = Sessions.Bucket(session, ns.DayKey(math.max(session.start, ev.t)))
  local dir = ev.d < 0 and "out" or "in"
  local n = ev.n or 0
  bucket.cash[dir] = bucket.cash[dir] or {}
  bump(bucket.cash[dir], ev.cat, ev.ch or "-", ev.item or 0, ev.d, n, sign)
  if ev.o then
    local target = Sessions.Target(db, bucket, ev)
    bump(target.activity, ev.o .. (ev.est and "*" or ""), ev.ch or ev.cat, ev.item or 0,
      ev.profit or ev.d, n, sign)
  elseif ev.d > 0 and ev.cat ~= "transfer" then
    bump(bucket.activity, Sessions.INCOME, ev.cat, 0, ev.d, n, sign)
  end
end

local function holds(root, a, b, c, copper, n)
  local x = root and root[a]
  local y = x and x[b]
  local e = y and y[c]
  if not e then return false end
  return e[1] * copper >= 0 and math.abs(e[1]) >= math.abs(copper) and e[2] >= n
end

-- True when every cell the entry sits in is there and holds at least the entry's share. Changes
-- nothing, creates nothing. A sale with a cost counts its profit, and a cell adds profits and
-- losses up, so there only the units say anything.
local function placed(db, ev)
  local Sessions = ns.Sessions
  local session = db.sessions[ev.sid]
  if not session then return false end
  local bucket = peekBucket(session, ns.DayKey(math.max(session.start, ev.t)))
  if not bucket then return false end
  local n = ev.n or 0
  local dir = ev.d < 0 and "out" or "in"
  if not holds(bucket.cash and bucket.cash[dir], ev.cat, ev.ch or "-", ev.item or 0, ev.d, n) then
    return false
  end
  if ev.o then
    local target = peekTarget(db, bucket, ev)
    return target ~= nil and holds(target.activity, ev.o .. (ev.est and "*" or ""),
      ev.ch or ev.cat, ev.item or 0, ev.cost and 0 or ev.profit or ev.d, n)
  elseif ev.d > 0 and ev.cat ~= "transfer" then
    return holds(bucket.activity, Sessions.INCOME, ev.cat, 0, ev.d, n)
  end
  return true
end

-- Whether a logged or held entry belongs with ev's batch by item, current activity and fix.
local function sameKind(e, ev)
  if e.item and e.item ~= ev.item then return false end
  if e.o ~= ev.o or (e.est or false) ~= (ev.est or false) then return false end
  local a, b = e.fx, ev.fx
  if not a or not b then return a == b end
  return a.o == b.o and (a.est or false) == (b.est or false)
end

local function pickupMatch(e, ev)
  if ev.s then return e.s == ev.s and e.day == ev.day and e.c == ev.c end
  return e.s == nil
end

-- The entries that move with ev: { logged sales of the same pickup, ev first }, { held entries }.
-- A sale with no pickup moves with that character's untraced sales and units. Anything that is
-- not an item sale moves alone.
function Log.Batch(db, ev)
  local events, held = { ev }, {}
  local orig = Log.Original(ev)
  if not (ev.item and ev.d > 0 and (orig.cat == "vendor" or orig.cat == "ah")) then
    return events, held
  end
  local seller = Log.Char(db, ev)
  local item = ev.item
  for _, e in ipairs(db.events) do
    local o = Log.Original(e)
    if e ~= ev and e.item == item and e.d > 0 and (o.cat == "vendor" or o.cat == "ah")
        and sameKind(e, ev) and pickupMatch(e, ev) and Log.Targets(db, e)
        and (ev.s or Log.Char(db, e) == seller) then
      events[#events + 1] = e
    end
  end
  -- Held units whose cost Coffer knows keep their activity (same test as costed() in Bags.lua).
  local function scan(list)
    for _, e in ipairs(list or {}) do
      if not (e.cost or (e.mc and not e.mp)) and sameKind(e, ev) and pickupMatch(e, ev) then held[#held + 1] = e end
    end
  end
  local function scanChar(char)
    local t = char and char.tally
    if not t then return end
    scan(t.bags and t.bags[item])
    scan(t.listed and t.listed[item] and t.listed[item].entries)
  end
  if ev.s then
    for _, char in pairs(db.chars or {}) do scanChar(char) end
    for _, items in pairs(db.transit or {}) do scan(items[item]) end
    scan(db.warband and db.warband[item])
  else
    scanChar(seller and db.chars and db.chars[seller])
  end
  return events, held
end

-- Sets the entry's fields for `key`, or back to what it had when logged.
local function retarget(ev, key)
  if key == Log.OriginalKey(ev) then
    local fx = ev.fx
    ev.o, ev.est, ev.cat, ev.ch = fx.o, fx.est, fx.cat, fx.ch
    ev.fx = nil
    return
  end
  if not ev.fx then ev.fx = { o = ev.o, est = ev.est, cat = ev.cat, ch = ev.ch } end
  local fx = ev.fx
  local moved = fx.cat == "transfer"
  local cat, ch = moved and "other" or fx.cat, (not moved) and fx.ch or nil
  if key == "transfer" then
    ev.o, ev.est, ev.cat, ev.ch = nil, nil, "transfer", nil
  elseif key == "income" then
    ev.o, ev.est, ev.cat, ev.ch = nil, nil, cat, ch
  elseif key:sub(1, 6) == "spent:" then
    ev.cat, ev.ch = key:sub(7), ch
  else
    ev.o, ev.est, ev.cat, ev.ch = key, nil, cat, ch
  end
end

-- A held entry's fix is a table of its own, never changed in place (split entries share it).
local function relabel(e, key, undo)
  if undo then
    e.o, e.est, e.fx = e.fx.o, e.fx.est, nil
  else
    if not e.fx then e.fx = { o = e.o, est = e.est } end
    e.o, e.est = key, nil
  end
end

-- Moves one entry, and the rest of its batch, to the activity or category `key` names (see
-- Log.Targets), or back to where it was logged. False, changing nothing, when the entry doesn't
-- offer the key, is already there, or any of the batch's credits is not where it should be.
function Log.Fix(db, ev, key)
  local targets = Log.Targets(db, ev)
  if not targets or key == Log.Current(ev) then return false end
  local ok = false
  for _, k in ipairs(targets) do
    if k == key then ok = true; break end
  end
  if not ok then return false end
  local events, held = Log.Batch(db, ev)
  for i, e in ipairs(events) do
    if not placed(db, e) then
      for j = 1, i - 1 do place(db, events[j], 1) end
      return false
    end
    place(db, e, -1)
  end
  local undo = key == Log.OriginalKey(ev)
  for _, e in ipairs(events) do
    retarget(e, key)
    place(db, e, 1)
  end
  for _, e in ipairs(held) do relabel(e, key, undo) end
  return true
end

-- A sale's activity cell under root, or nil.
local function activityCell(root, ev)
  local x = root[ev.o .. (ev.est and "*" or "")]
  local y = x and x[ev.ch or ev.cat]
  return y and y[ev.item or 0]
end

-- A sale's cost and price, as Sessions.Record keeps them on the activity cell of a sale with a
-- known cost; nil for any other sale.
local function costOf(ev)
  local n = ev.n or 0
  if not ev.cost or n <= 0 then return nil end
  return { k = { n = n, c = ev.cost, g = ev.d, e = ev.costEst }, p = { [math.floor(ev.d / n)] = n } }
end

-- Take a sale's cost and price (costOf) off an activity cell.
local function takeCost(cell, cost)
  local k, n = cell and cell.k, cost.k.n
  if k then
    k.n, k.c, k.g = k.n - n, k.c - cost.k.c, k.g - cost.k.g
    if k.n <= 0 then cell.k = nil end
  end
  local p = cell and cell.p
  for unit in pairs(cost.p) do
    if p and p[unit] then
      p[unit] = p[unit] - n
      if p[unit] <= 0 then p[unit] = nil end
      if next(p) == nil then cell.p = nil end
    end
  end
end

-- Undoes a vendor sale the player bought back: its entries (evs) leave the log and every total they
-- count in. recs are the records they were logged from: the farming board keeps those, whatever the
-- entries were moved to since (Log.Fix). False, changing nothing, when any of it isn't there.
function Log.Unsell(db, evs, recs)
  local at = {}
  for i, ev in ipairs(evs) do
    for k = #db.events, 1, -1 do
      if db.events[k] == ev then at[i] = k; break end
    end
    if not at[i] or not placed(db, ev) then return false end
  end
  for i, ev in ipairs(evs) do
    local session = db.sessions[ev.sid]
    local cost = ev.o and costOf(ev)
    if cost then -- first, so an emptied cell goes
      local bucket = peekBucket(session, ns.DayKey(math.max(session.start, ev.t)))
      takeCost(activityCell(peekTarget(db, bucket, ev).activity, ev), cost)
    end
    place(db, ev, -1)
    if ns.Farm then ns.Farm.Credit(db, session, recs[i], -1) end
  end
  table.sort(at)
  for i = #at, 1, -1 do table.remove(db.events, at[i]) end
  return true
end

-- Sales logged before a sale counted where it was sold still count where their items were picked
-- up. Move each one's credit (with its cost and price) to the session and date it was sold in, and
-- mark it h like a new sale. Once, at load. A sale whose credit isn't where Coffer put it (its
-- pickup's session gone, say) stays as it is. Returns how many moved.
function Log.MoveOldSales(db)
  if db.salesMoved then return 0 end
  local moved = 0
  for _, ev in ipairs(db.events or {}) do
    local cat = Log.Original(ev).cat
    if ev.s and ev.item and not ev.h and (cat == "vendor" or cat == "ah") and db.sessions[ev.sid] then
      if not ev.o then
        ev.h = true  -- filed as income or a transfer: nothing sits where it was picked up
      elseif placed(db, ev) then
        local session = db.sessions[ev.sid]
        local bucket = peekBucket(session, ns.DayKey(math.max(session.start, ev.t)))
        local from = peekTarget(db, bucket, ev)
        if from ~= bucket then
          local key, ch, item, copper, n = ev.o .. (ev.est and "*" or ""), ev.ch or ev.cat, ev.item, ev.profit or ev.d, ev.n or 0
          local cost = costOf(ev)
          if cost then takeCost(activityCell(from.activity, ev), cost) end  -- first, so an emptied cell goes
          bump(from.activity, key, ch, item, copper, n, -1)
          bump(bucket.activity, key, ch, item, copper, n, 1)
          if cost then ns.Sessions.MergeCell(activityCell(bucket.activity, ev), cost) end
          moved = moved + 1
        end
        ev.h = true
      end
    end
  end
  db.salesMoved = true
  return moved
end
