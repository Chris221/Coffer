local _, ns = ...

-- Wealth: the characters' gold by date, worked backward from each one's gold now through the cash
-- Coffer recorded, and the warband bank from its saved readings. Pure: no frames, no game API.

local Wealth = {}
ns.Wealth = Wealth

-- Saves the warband bank's balance for the date of t. Only a number of copper (0 or more) counts; the
-- table is made on the first reading, so clients with no warband bank keep none. A later reading of
-- the same date replaces the earlier one.
function Wealth.Reading(db, copper, t)
  if type(copper) ~= "number" or copper < 0 then return end
  db.warbandGold = db.warbandGold or {}
  db.warbandGold[ns.DayKey(t)] = copper
end

-- The sum of every cash cell of a bucket, and of its warband transfer cells.
local function netOf(cash)
  local net, wb = 0, 0
  for dir, cats in pairs(cash or {}) do
    for cat, chs in pairs(cats) do
      for ch, items in pairs(chs) do
        for _, cell in pairs(items) do
          net = net + (cell[1] or 0)
          if cat == "transfer" and ch == "warband" then wb = wb + (cell[1] or 0) end
        end
      end
    end
  end
  return net, wb
end

-- A date -> net map as sorted dates with running sums from the end: after(day) is the net of every
-- date after day.
local function series(nets)
  local dates = {}
  for d in pairs(nets) do dates[#dates + 1] = d end
  table.sort(dates)
  local n = #dates
  local suffix = {}  -- suffix[i] = net of dates[i..n]; suffix[n + 1] = 0
  suffix[n + 1] = 0
  for i = n, 1, -1 do suffix[i] = suffix[i + 1] + nets[dates[i]] end
  local s = { dates = dates, first = dates[1] }
  -- Index of the first date after day (n + 1 when none).
  local function firstAfter(day)
    local lo, hi = 1, n + 1
    while lo < hi do
      local mid = math.floor((lo + hi) / 2)
      if dates[mid] > day then hi = mid else lo = mid + 1 end
    end
    return lo
  end
  function s.after(day) return suffix[firstAfter(day)] end
  -- Net of every date up to and including day.
  function s.upTo(day) return suffix[1] - suffix[firstAfter(day)] end
  return s
end

function Wealth.Model(db, char)
  local nets, pooled, wnet = {}, {}, {}  -- nets[key][date], pooled[date], wnet[date]

  local function add(key, day, cashT)
    if not day then return end
    local net, wb = netOf(cashT)
    local own = nets[key]
    if not own then own = {}; nets[key] = own end
    own[day] = (own[day] or 0) + net
    wnet[day] = (wnet[day] or 0) + wb
  end

  for _, s in pairs(db.sessions or {}) do
    local key = s.char
    if key then
      add(key, s.startDay or (s.start and ns.DayKey(s.start)), s.cash)
      for day, bucket in pairs(s.extraDays or {}) do add(key, day, bucket.cash) end
    end
  end
  for key, d in pairs(db.days or {}) do
    local day = d.day or key:sub(1, 8)
    local only, count = nil, 0
    for c in pairs(d.chars or {}) do only, count = c, count + 1 end
    if count == 1 then
      add(only, day, d.cash)
    else
      local net, wb = netOf(d.cash)
      pooled[day] = (pooled[day] or 0) + net
      wnet[day] = (wnet[day] or 0) + wb
    end
  end

  -- Only characters with a known gold now count (and only the picked one).
  local counted, order = {}, {}
  for key, own in pairs(nets) do
    local info = db.chars and db.chars[key]
    if type(info) == "table" and type(info.lastMoney) == "number" and (char == nil or char == key) then
      counted[key] = { now = info.lastMoney, s = series(own) }
      order[#order + 1] = key
    end
  end
  local poolS = char == nil and series(pooled) or nil

  local m = {}
  for _, key in ipairs(order) do
    local f = counted[key].s.first
    if f and (not m.first or f < m.first) then m.first = f end
  end

  function m.gold(day)
    if not m.first or day < m.first then return nil end
    local total, by = 0, {}
    for _, key in ipairs(order) do
      local c = counted[key]
      if day >= c.s.first then
        local g = c.now - c.s.after(day)
        if g < 0 then g = 0 end
        by[key] = g
        total = total + g
      end
    end
    if poolS then total = total - poolS.after(day) end
    if total < 0 then total = 0 end
    return total, by
  end

  -- The warband bank: the reading nearest after the day (else the last before it), carried to the day
  -- over the warband transfers in between. W(D) = W(R) + net(<= R) - net(<= D) either way.
  local readings = {}
  for d in pairs(db.warbandGold or {}) do readings[#readings + 1] = d end
  table.sort(readings)
  m.hasWarband = #readings > 0
  local wS = series(wnet)
  function m.warband(day)
    if not m.hasWarband then return nil end
    local r = readings[#readings]
    for _, d in ipairs(readings) do
      if d >= day then r = d; break end
    end
    return db.warbandGold[r] + wS.upTo(r) - wS.upTo(day)
  end

  return m
end
