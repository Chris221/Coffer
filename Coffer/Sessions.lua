-- Sessions and storage: per-login roll-ups, activity credit, event log, compaction.
-- All copper values are integers.
local _, ns = ...
local Sessions = {}
ns.Sessions = Sessions

local IDLE = 300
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

function Sessions.Tick(session, now, isAFK)
  local gap = now - session.last
  if not isAFK and gap > 0 and gap <= IDLE then
    session.active = session.active + gap
  end
  session.last = now
end

local function start(db, charKey, now)
  local id = db.nextSession or 1
  db.nextSession = id + 1
  local s = { id = id, char = charKey, start = now, last = now, active = 0, cash = {}, activity = {} }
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
    Sessions.Tick(open, now, false)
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
    add(session.cash, rec.cat, ch, item, rec.d, n)
    if rec.o then
      local target = activityTarget(db, session, rec.s)
      add(target.activity, rec.est and (rec.o .. "*") or rec.o, ch, item, rec.profit or rec.d, n)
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
    merge3(d.cash, s.cash)
    merge3(d.activity, s.activity)
    d.active = d.active + s.active
    d.chars[s.char] = true
    db.sessionDay[id] = day
    db.sessions[id] = nil
  end
end
