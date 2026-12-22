local _, ns = ...

-- Farm: a clock per farming activity and zone, and the gold sold loot earns back to the date, zone
-- and activity it was picked up in. Pure: no frames, no game API. The saved table is db.farm:
-- db.farm[char][day][activity][zone] = { seconds, copper }. The clock itself lives in memory for
-- the login only.

local Farm = {}
ns.Farm = Farm

Farm.ORDER = { "herbing", "mining", "skinning", "fishing", "mob" }
Farm.BOARD = {}
for _, o in ipairs(Farm.ORDER) do Farm.BOARD[o] = true end
-- Pickpocketing is part of a mob run: its time and gold count as Mob drops here, and so in what is shared (an
-- older Coffer refuses an update with an activity it doesn't know).
local PART_OF = { pickpocket = "mob" }
-- The Board activity an origin counts for, or nil when it is not on the Board.
function Farm.For(o)
  return PART_OF[o] or (Farm.BOARD[o] and o) or nil
end
Farm.GAP = 300   -- pickups of one activity this close are one stretch; also caps a lead-in
Farm.DAYS = 30   -- the window: today and the 29 dates before
Farm.MIN = 1800  -- seconds of farming a ranking needs

local MICRO = 5 -- the game's map type for a small area inside a zone (a cave, a hold)
local STEPS = 10

-- The zone a map counts as: a small area counts as the zone around it, and the floors of a place
-- (a map group) count as the lowest of them. Zero when there is no map.
function Farm.ZoneOf(mapID, cmap, micro)
  if mapID == nil then return 0 end
  cmap = cmap or {}
  micro = micro or MICRO
  local id = mapID
  if cmap.GetMapInfo then
    for _ = 1, STEPS do
      local info = cmap.GetMapInfo(id)
      if not (info and info.mapType == micro and info.parentMapID) then break end
      id = info.parentMapID
    end
  end
  if cmap.GetMapGroupID and cmap.GetMapGroupMembersInfo then
    local group = cmap.GetMapGroupID(id)
    local members = group and cmap.GetMapGroupMembersInfo(group)
    local low
    for _, m in ipairs(members or {}) do
      if m.mapID and (low == nil or m.mapID < low) then low = m.mapID end
    end
    if low then return low end
  end
  return id
end

local state = {} -- char -> { start, prev, last = { [activity] = t } }

function Farm.Start(char, t)
  state[char] = { start = t, last = {} }
end

local function cell(db, char, day, o, z)
  db.farm = db.farm or {}
  local c = db.farm[char] or {}
  db.farm[char] = c
  local d = c[day] or {}
  c[day] = d
  local a = d[o] or {}
  d[o] = a
  local zc = a[z] or { 0, 0 }
  a[z] = zc
  return zc
end

-- A loot-window pickup of activity o at epoch t, in zone z. Returns the seconds added and why:
-- "same" (this activity's own last pickup was within GAP), "lead" (a lead-in from the previous
-- pickup or the start, capped at GAP) or "first" (nothing before it, so 0). An activity off the
-- board adds 0 whatever the why.
function Farm.Clock(db, char, o, z, t)
  o = Farm.For(o) or o
  local st = state[char]
  if not st then
    st = { last = {} }
    state[char] = st
  end
  local added, why = 0, "first"
  local own = st.last[o]
  if own and t - own <= Farm.GAP then
    added, why = t - own, "same"
  else
    local before = st.prev or st.start
    if before then added, why = math.min(t - before, Farm.GAP), "lead" end
  end
  if added < 0 then added = 0 end
  st.last[o] = t
  st.prev = t
  if not Farm.BOARD[o] then return 0, why end
  local c = cell(db, char, ns.DayKey(t), o, z or 0)
  c[1] = c[1] + added
  return added, why
end

-- The oldest date of the window that ends on today's date.
local function cutoff(now)
  return ns.Records.DayOf(ns.Records.Serial(ns.DayKey(now)) - (Farm.DAYS - 1))
end

-- sign: -1 takes the credit back (a sale undone), else it is added.
function Farm.Credit(db, session, rec, sign)
  local o = Farm.For(rec.o)
  if not (o and not rec.est and rec.z and rec.d and rec.d > 0) then return end
  local char, day
  if rec.item then
    char = rec.c
    day = rec.day
    if not day then
      local s = db.sessions and rec.s and db.sessions[rec.s]
      day = s and s.startDay
    end
  elseif rec.cat == "loot" and rec.ch == "coin" then
    char = session.char
    day = ns.DayKey(rec.t)
  end
  if not (char and day and db.chars and db.chars[char]) then return end
  if day < cutoff(rec.t) then return end
  local c = cell(db, char, day, o, rec.z)
  c[2] = c[2] + (sign or 1) * (rec.profit or rec.d)
end

function Farm.Prune(db, now)
  local from = cutoff(now)
  for char, days in pairs(db.farm or {}) do
    for day in pairs(days) do
      if day < from then days[day] = nil end
    end
    if next(days) == nil then db.farm[char] = nil end
  end
end

-- acts[o] = { sec, cu, zones = { [z] = { sec, cu } } } over the window's dates.
function Farm.Summary(db, char, now)
  local from, to = cutoff(now), ns.DayKey(now)
  local acts = {}
  for day, byAct in pairs((db.farm or {})[char] or {}) do
    if day >= from and day <= to then
      for o, byZone in pairs(byAct) do
        local a = acts[o] or { sec = 0, cu = 0, zones = {} }
        acts[o] = a
        for z, c in pairs(byZone) do
          local zs = a.zones[z] or { sec = 0, cu = 0 }
          a.zones[z] = zs
          zs.sec, zs.cu = zs.sec + c[1], zs.cu + c[2]
          a.sec, a.cu = a.sec + c[1], a.cu + c[2]
        end
      end
    end
  end
  return acts
end
