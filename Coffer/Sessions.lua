-- Sessions and storage: per-login roll-ups, activity credit, event log, compaction.
-- All copper values are integers.
local _, ns = ...
local Sessions = {}
ns.Sessions = Sessions

local IDLE = 300
Sessions.INCOME = "income" -- activity key for positive cash with no origin
Sessions.EVENT_CAP = 20000 -- safety cap; the log is kept by age first
Sessions.LOG_AGE = 30 * 86400
local COIN_GAP = 300      -- seconds between coins that still fold into one log entry
local COIN_LOOKBACK = 50  -- entries searched for the coin entry to fold into
local COMPACT_AGE = 90 * 86400

-- Keep the first date in the original fields. Only overnight runs need extra buckets.
function Sessions.Bucket(s, day)
  if day == s.startDay then return s end
  s.extraDays = s.extraDays or {}
  local bucket = s.extraDays[day]
  if not bucket then
    bucket = { cash = {}, activity = {}, active = 0 }
    s.extraDays[day] = bucket
  end
  return bucket
end

local function addTime(s, day, seconds)
  local b = Sessions.Bucket(s, day)
  b.active = b.active + seconds
end

local function add(tbl, a, b, c, copper, n)
  local x = tbl[a]; if not x then x = {}; tbl[a] = x end
  local y = x[b]; if not y then y = {}; x[b] = y end
  local e = y[c]
  if not e then e = { 0, 0 }; y[c] = e end
  e[1] = e[1] + copper
  e[2] = e[2] + n
  return e
end

-- Sales of items with a cost (crafted or bought) keep, on their activity cell: k = { n, c, g, e }
-- (units sold with a known cost, that cost, what they sold for, whether any cost was estimated)
-- and p = { [copper per unit] = units } (each price they sold for, up to MAX_PRICES of them).
local MAX_PRICES = 12
local function addPrice(cell, unit, n)
  local p = cell.p
  if p and p[unit] then p[unit] = p[unit] + n return end
  local count = 0
  for _ in pairs(p or {}) do count = count + 1 end
  if count >= MAX_PRICES then return end
  p = p or {}
  p[unit] = n
  cell.p = p
end

local function addCost(cell, n, cost, gross, est)
  local k = cell.k
  if not k then k = { n = 0, c = 0, g = 0 }; cell.k = k end
  k.n, k.c, k.g = k.n + n, k.c + cost, k.g + gross
  if est then k.e = true end
end

-- Add one cell's cost and prices into another (compaction).
function Sessions.MergeCell(dst, src)
  if src.k then addCost(dst, src.k.n, src.k.c, src.k.g, src.k.e) end
  for unit, n in pairs(src.p or {}) do addPrice(dst, unit, n) end
end

-- cash[direction][category][channel][itemID]: direction "in" or "out" by the record's sign.
local function addCash(cash, dir, cat, ch, item, copper, n)
  local x = cash[dir]; if not x then x = {}; cash[dir] = x end
  add(x, cat, ch, item, copper, n)
end

-- Active time: from session.last to now, but only up to IDLE seconds after the last activity
-- (money, loot, own casts; see Touch), and none while AFK. The 30s ticker only calls Tick, so it
-- cannot keep an idle session counting.
function Sessions.Tick(session, now, isAFK)
  local last = session.last
  if not isAFK and now > last then
    local stop = math.min(now, (session.lastActivity or last) + IDLE)
    if stop > last then
      local first, final = ns.DayKey(last), ns.DayKey(stop)
      if first ~= final then
        -- The idle cap bounds the interval to five minutes. Find the actual local
        -- date boundary even where a clock change skips midnight.
        local lo, hi = last, stop
        while hi - lo > 1 do
          local mid = math.floor((lo + hi) / 2)
          if ns.DayKey(mid) == first then lo = mid else hi = mid end
        end
        addTime(session, first, hi - last)
        last = hi
      end
      if stop > last then addTime(session, final, stop - last) end
    end
  end
  session.last = now
end

-- Something the player did: count the time up to now, then restart the idle clock.
function Sessions.Touch(session, now, isAFK)
  Sessions.Tick(session, now, isAFK)
  session.lastActivity = now
end

local function start(db, charKey, now)
  local id = db.nextSession or 1
  db.nextSession = id + 1
  local s = { id = id, char = charKey, start = now, last = now, lastActivity = now, active = 0,
              cash = {}, activity = {} }
  ns.StampSession(s)
  db.sessions[id] = s
  db.open = db.open or {}
  db.open[charKey] = id
  return s
end

function Sessions.Begin(db, charKey, now, isInitialLogin, isReload)
  db.open = db.open or {}
  local open = db.open[charKey] and db.sessions[db.open[charKey]]
  if open and isInitialLogin and not isReload then
    open["end"] = open.last
    db.open[charKey] = nil
    open = nil
  end
  if open then
    Sessions.Touch(open, now, false) -- a reload or zone change is the player acting
    return open
  end
  return start(db, charKey, now)
end

function Sessions.ArchiveKey(day, char)
  return day .. ":" .. char
end

-- The bucket a record's activity counts in. A sale counts where it is sold (h, from 2026-12-19 on);
-- an older one, logged with only its pickup (s), counts where the items were picked up. Direct
-- rewards follow the wallet event.
function Sessions.Target(db, current, rec)
  if not rec.s or not rec.item or rec.h then return current end
  local source = db.sessions[rec.s]
  if source then return Sessions.Bucket(source, rec.day or source.startDay) end
  local key = db.sessionDay and db.sessionDay[rec.s]
  if rec.day and rec.c then key = Sessions.ArchiveKey(rec.day, rec.c) end
  return db.days[key] or current
end

-- The coin entry a new coin folds into: the newest of the last few entries, same session, activity, zone
-- and guess flag, never a fixed one, within COIN_GAP of its latest coin and in the same local hour.
local function coinRun(db, session, rec)
  local ev = db.events
  local fmt = date or os.date
  for i = #ev, math.max(1, #ev - COIN_LOOKBACK + 1), -1 do
    local e = ev[i]
    if e.cat == "loot" and e.ch == "coin" then
      if e.sid == session.id and e.o == rec.o and (e.est or false) == (rec.est or false) and not e.fx
        and e.z == rec.z
        and rec.t - (e.tLast or e.t) <= COIN_GAP
        and fmt("%Y%m%d%H", rec.t) == fmt("%Y%m%d%H", e.t) then
        return e
      end
      return nil
    end
  end
end

-- Returns the log entry each record went to, in order.
function Sessions.Record(db, session, records)
  db.events = db.events or {}
  local logged = {}
  for _, rec in ipairs(records) do
    local ch, item, n = rec.ch or "-", rec.item or 0, rec.n or 0
    local day = ns.DayKey(math.max(session.start, rec.t or session.last))
    local bucket = Sessions.Bucket(session, day)
    addCash(bucket.cash, rec.d < 0 and "out" or "in", rec.cat, ch, item, rec.d, n)
    if rec.o then
      local target = Sessions.Target(db, bucket, rec)
      local cell = add(target.activity, rec.est and (rec.o .. "*") or rec.o, rec.ch or rec.cat, item, rec.profit or rec.d, n)
      if rec.cost and n > 0 then
        addCost(cell, n, rec.cost, rec.d, rec.costEst)
        addPrice(cell, math.floor(rec.d / n), n)
      end
    elseif rec.d > 0 and rec.cat ~= "transfer" then
      -- Income no activity explains (mail from players, trades, refunds, other): its own row,
      -- channel = category, so earned minus spent still matches net.
      add(bucket.activity, Sessions.INCOME, rec.cat, 0, rec.d, n)
    end
    if ns.Farm then ns.Farm.Credit(db, session, rec) end
    local into = rec.cat == "loot" and ch == "coin" and coinRun(db, session, rec)
    if into then
      into.d = into.d + rec.d
      into.coins = (into.coins or 1) + 1
      into.tLast = rec.t
      logged[#logged + 1] = into
    else
      local copy = {}
      for k, v in pairs(rec) do copy[k] = v end
      copy.sid = session.id
      db.events[#db.events + 1] = copy
      logged[#logged + 1] = copy
    end
  end
  local cap = Sessions.EVENT_CAP
  local over = #db.events - cap
  if over > 0 then
    local ev, n = db.events, #db.events
    for i = 1, cap do ev[i] = ev[i + over] end
    for i = n, cap + 1, -1 do ev[i] = nil end
  end
  return logged
end

-- Drop log entries older than the log's age, keeping the order of the rest.
function Sessions.PruneLog(db, now)
  local ev = db.events
  if not ev then return end
  local cutoff, n = now - Sessions.LOG_AGE, #ev
  local keep = 0
  for i = 1, n do
    local e = ev[i]
    if (tonumber(e.t) or 0) >= cutoff then
      keep = keep + 1
      ev[keep] = e
    end
  end
  for i = n, keep + 1, -1 do ev[i] = nil end
end

local function merge3(dst, src)
  for a, x in pairs(src) do
    for b, y in pairs(x) do
      for c, e in pairs(y) do Sessions.MergeCell(add(dst, a, b, c, e[1], e[2]), e) end
    end
  end
end

local function isOpen(db, id)
  if not db.open then return false end
  for _, oid in pairs(db.open) do
    if oid == id then return true end
  end
  return false
end

function Sessions.Compact(db, now)
  db.days = db.days or {}
  db.sessionDay = db.sessionDay or {}
  local ids = {}
  for id, s in pairs(db.sessions) do
    if s["end"] and s["end"] < now - COMPACT_AGE and not isOpen(db, id) then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids) -- oldest first, so a tie for a saved best keeps the earlier session
  local function archive(day, char, bucket)
    local key = Sessions.ArchiveKey(day, char)
    local d = db.days[key]
    if not d then
      d = { cash = {}, activity = {}, active = 0, chars = { [char] = true }, day = day }
      db.days[key] = d
    end
    for dir, cats in pairs(bucket.cash) do
      d.cash[dir] = d.cash[dir] or {}
      merge3(d.cash[dir], cats)
    end
    merge3(d.activity, bucket.activity)
    d.active = d.active + bucket.active
    return key
  end
  for _, id in ipairs(ids) do
    local s = db.sessions[id]
    if ns.Records then ns.Records.Keep(db, s) end
    db.sessionDay[id] = archive(s.startDay, s.char, s)
    for day, bucket in pairs(s.extraDays or {}) do archive(day, s.char, bucket) end
    db.sessions[id] = nil
  end
end
