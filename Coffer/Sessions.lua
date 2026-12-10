-- Sessions and storage: per-login roll-ups, activity credit, event log, compaction.
-- All copper values are integers.
local _, ns = ...
local Sessions = {}
ns.Sessions = Sessions

local IDLE = 300
Sessions.INCOME = "income" -- activity key for positive cash with no origin
local EVENT_CAP = 2000
local COMPACT_AGE = 90 * 86400

local function dayKey(t)
  local f = (type(date) == "function") and date or os.date
  return f("%Y%m%d", t)
end

local function add(tbl, a, b, c, copper, n)
  local x = tbl[a]; if not x then x = {}; tbl[a] = x end
  local y = x[b]; if not y then y = {}; x[b] = y end
  local e = y[c]
  if not e then e = { 0, 0 }; y[c] = e end
  e[1] = e[1] + copper
  e[2] = e[2] + n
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
    if stop > last then session.active = session.active + (stop - last) end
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

-- Activity target: the pickup session, its compacted day bucket, or the current session.
local function activityTarget(db, session, sid)
  if not sid then return session end
  local s = db.sessions[sid]
  if s then return s end
  local day = db.sessionDay and db.sessionDay[sid]
  if day and db.days[day] then return db.days[day] end
  return session
end

function Sessions.Record(db, session, records)
  db.events = db.events or {}
  for _, rec in ipairs(records) do
    local ch, item, n = rec.ch or "-", rec.item or 0, rec.n or 0
    addCash(session.cash, rec.d < 0 and "out" or "in", rec.cat, ch, item, rec.d, n)
    if rec.o then
      local target = activityTarget(db, session, rec.s)
      add(target.activity, rec.est and (rec.o .. "*") or rec.o, ch, item, rec.profit or rec.d, n)
    elseif rec.d > 0 and rec.cat ~= "transfer" then
      -- Income no activity explains (mail from players, trades, refunds, other): its own row,
      -- channel = category, so earned minus spent still matches net.
      add(session.activity, Sessions.INCOME, rec.cat, 0, rec.d, n)
    end
    local copy = {}
    for k, v in pairs(rec) do copy[k] = v end
    copy.sid = session.id
    db.events[#db.events + 1] = copy
  end
  local over = #db.events - EVENT_CAP
  if over > 0 then
    local ev, n = db.events, #db.events
    for i = 1, EVENT_CAP do ev[i] = ev[i + over] end
    for i = n, EVENT_CAP + 1, -1 do ev[i] = nil end
  end
end

local function merge3(dst, src)
  for a, x in pairs(src) do
    for b, y in pairs(x) do
      for c, e in pairs(y) do add(dst, a, b, c, e[1], e[2]) end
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
  for _, id in ipairs(ids) do
    local s = db.sessions[id]
    local day = dayKey(s.start)
    local d = db.days[day]
    if not d then
      d = { cash = {}, activity = {}, active = 0, chars = {} }
      db.days[day] = d
    end
    for dir, cats in pairs(s.cash) do
      d.cash[dir] = d.cash[dir] or {}
      merge3(d.cash[dir], cats)
    end
    merge3(d.activity, s.activity)
    d.active = d.active + s.active
    d.chars[s.char] = true
    db.sessionDay[id] = day
    db.sessions[id] = nil
  end
end
