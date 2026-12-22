-- Read-only views over saved data: earned by activity, spent by category, session list.
-- All copper values are integers.
local _, ns = ...
local Query = {}
ns.Query = Query
local Format = {}
ns.Format = Format

local MIN_ACTIVE = 60
local INCOME = "income" -- Sessions.INCOME: positive cash with no origin
local GEAR = "gear"     -- bought gear you wore, sold: money back on a purchase, not farming

-- Whether an activity key (a trailing "*" marks an estimate) counts as earned: other income and gear
-- resold are left out.
local function countsAsEarned(key)
  if key:sub(-1) == "*" then key = key:sub(1, -2) end
  return key ~= INCOME and key ~= GEAR
end

local separator = ""

-- Set what groups the gold digits in threes. nil or "" means none. Handed in; never read from saved data.
function Format.SetSeparator(sep)
  separator = sep or ""
end

-- "1234567" -> "1,234,567", grouped from the right. Slices, not gsub: a separator may hold a "%".
local function group(digits)
  if separator == "" then return digits end
  local head = #digits % 3
  local out = digits:sub(1, head)
  for i = head + 1, #digits, 3 do
    if out ~= "" then out = out .. separator end
    out = out .. digits:sub(i, i + 2)
  end
  return out
end

-- The client's own coin letters (g, s, c in English), looked up at call time.
function Format.CoinLetters()
  local function letter(v, fallback) return (type(v) == "string" and v ~= "") and v or fallback end
  return letter(GOLD_AMOUNT_SYMBOL, "g"), letter(SILVER_AMOUNT_SYMBOL, "s"), letter(COPPER_AMOUNT_SYMBOL, "c")
end

-- 10520 -> "1g 05s 20c". Negative gets a leading "-". Zero parts are dropped except a lone "0c".
function Format.Money(copper)
  copper = math.floor(copper or 0)
  local sign = ""
  if copper < 0 then sign = "-"; copper = -copper end
  local g = math.floor(copper / 10000)
  local s = math.floor(copper / 100) % 100
  local c = copper % 100
  local gl, sl, cl = Format.CoinLetters()
  local parts = {}
  if g > 0 then parts[#parts + 1] = group(string.format("%d", g)) .. gl end
  if s > 0 then parts[#parts + 1] = (g > 0 and string.format("%02d", s) or tostring(s)) .. sl end
  if c > 0 then parts[#parts + 1] = ((g > 0 or s > 0) and string.format("%02d", c) or tostring(c)) .. cl end
  if #parts == 0 then return "0" .. cl end
  return sign .. table.concat(parts, " ")
end

-- The game's time/date (tests have only os.*), looked up at call time.
local function dateFn()
  return (type(date) == "function") and date or os.date
end

local function timeFn()
  return (type(time) == "function") and time or os.time
end

-- Compare recorded calendar dates, even if the computer has since changed zones.
local function dateRange(range, now)
  if range ~= "today" and range ~= "week" then return function() return true end end
  now = now or timeFn()()
  local today = ns.DayKey(now)
  local first = today
  if range == "week" then
    local t = dateFn()("*t", now)
    first = ns.DayKey(timeFn()({ year = t.year, month = t.month, day = t.day - 6, hour = 12 }))
  end
  return function(day) return day >= first and day <= today end
end

local function selectDays(list, s, include)
  if include(s.startDay or ns.DayKey(s.start)) then list[#list + 1] = s end
  for day, bucket in pairs(s.extraDays or {}) do
    if include(day) then list[#list + 1] = bucket end
  end
end

-- Latest session of a character: the open one, else the highest id.
local function latestFor(db, char)
  local open = db.open and db.open[char]
  if open and db.sessions[open] then return db.sessions[open] end
  local best
  for _, s in pairs(db.sessions) do
    if s.char == char and (not best or s.id > best.id) then best = s end
  end
  return best
end

local function pick(db, opts)
  local range, char = opts.range or "all", opts.char
  if opts.sessionID then range = "session" end
  local sel = { list = {}, ids = {}, days = {}, include = dateRange(range, opts.now) }
  local function take(s)
    if not s or (char and s.char ~= char) then return end
    sel.ids[s.id] = s.startDay or ns.DayKey(s.start)
    selectDays(sel.list, s, sel.include)
  end
  if opts.sessionID then
    take(db.sessions[opts.sessionID])
  elseif range == "session" then
    if char then
      take(latestFor(db, char))
    else
      local chars = {}
      for _, s in pairs(db.sessions) do chars[s.char] = true end
      for ch in pairs(chars) do take(latestFor(db, ch)) end
    end
  else
    for _, s in pairs(db.sessions) do take(s) end
    for key, d in pairs(db.days or {}) do
      if sel.include(d.day or key) and (not char or (d.chars and d.chars[char])) then
        -- Legacy days may pool several characters. Only the account total is known.
        local firstChar = d.chars and next(d.chars)
        if char and next(d.chars, firstChar) then
          sel.shared = true
        else
          sel.list[#sel.list + 1] = d
          sel.days[key] = true
        end
      end
    end
  end
  return sel
end

-- The sessions and day filter a view reads from; the Log shares them.
Query.Select = pick

local function byCopper(a, b)
  if a.copper ~= b.copper then return a.copper > b.copper end
  return tostring(a.origin or a.cat or a.ch or a.itemID) < tostring(b.origin or b.cat or b.ch or b.itemID)
end

-- Spending detail: per category, one cell per (label, item); "-" and 0 mean none (older data).
local function addDetail(details, cat, ch, item, copper, n)
  local d = details[cat]
  if not d then d = {}; details[cat] = d end
  local key = tostring(ch) .. "\0" .. tostring(item)
  local x = d[key]
  if not x then
    x = { copper = 0, n = 0 }
    if item ~= 0 then x.item = item end
    if ch ~= "-" then x.ch = ch end
    d[key] = x
  end
  x.copper = x.copper + copper
  x.n = x.n + n
end

local function byDetail(a, b)
  if a.copper ~= b.copper then return a.copper > b.copper end
  return tostring(a.item or a.ch or "") < tostring(b.item or b.ch or "")
end

local function cashTotals(buckets)
  local cashIn, spent, spentBy, tin, tout, by, details = 0, 0, {}, 0, 0, {}, {}
  for _, b in ipairs(buckets) do
    for dir, cats in pairs(b.cash or {}) do
      local inward = dir == "in"
      for cat, chans in pairs(cats) do
        for ch, items in pairs(chans) do
          for item, e in pairs(items) do
            local c = e[1]
            if cat == "transfer" then
              local x = by[ch] or { 0, 0 }
              by[ch] = x
              if inward then tin = tin + c; x[1] = x[1] + c else tout = tout - c; x[2] = x[2] - c end
            elseif inward then
              cashIn = cashIn + c
            else
              spent = spent - c
              spentBy[cat] = (spentBy[cat] or 0) - c
              addDetail(details, cat, ch, item, -c, e[2] or 0)
            end
          end
        end
      end
    end
  end
  return cashIn, spent, spentBy, tin, tout, by, details
end

-- Adds n units of an Already owned item, picked up in session s (nil: Coffer never saw them arrive),
-- to picked = { [s or "none"] = { n, day = "YYYYMMDD", start, name } }. A compacted session leaves only
-- its date; one with not even that is left out.
local function addPicked(db, picked, s, day, n)
  local key = s or "none"
  local p = picked[key]
  if not p then
    p = { n = 0 }
    if s then
      local run = db.sessions[s]
      p.day = day or run and (run.startDay or ns.DayKey(run.start))
        or (db.sessionDay and db.sessionDay[s] or ""):match("^(%d+):")
      if not p.day then return end
      if run then p.start, p.name = run.start, run.name end
    end
    picked[key] = p
  end
  p.n = p.n + n
end

-- When the Already owned items sold in the selection were picked up, from the log (the activity
-- cells don't say): { [activity key] = { [itemID] = picked } }.
local function soldPickups(db, sel)
  local out = { ["unknown"] = {}, ["unknown*"] = {} }
  for _, ev in ipairs(db.events or {}) do
    if ev.o == "unknown" and ev.item and (ev.d or 0) > 0 then
      local run = db.sessions[ev.sid]
      local archive = db.sessionDay and db.sessionDay[ev.sid]
      local shown = run and sel.ids[ev.sid] and sel.include(ns.DayKey(math.max(run.start, ev.t)))
      if shown or (archive and sel.days[archive]) then
        local items = out[ev.est and "unknown*" or "unknown"]
        items[ev.item] = items[ev.item] or {}
        addPicked(db, items[ev.item], ev.s, ev.day, ev.n or 0)
      end
    end
  end
  return out
end

-- Gives each item of the Already owned rows its pickups: sold (the log), held and listed (unsold).
local function addPickups(db, sel, rows, unsold)
  local sold
  for _, row in ipairs(rows) do
    if row.origin == "unknown" then
      local key = row.origin .. (row.estimated and "*" or "")
      sold = sold or soldPickups(db, sel)
      local stock = unsold[key]
      for _, it in ipairs(row.items) do
        local picked = sold[key][it.itemID] or {}
        for _, h in ipairs(stock and stock.pickups[it.itemID] or {}) do addPicked(db, picked, h.s, h.day, h.n) end
        if next(picked) then it.picked = picked end
      end
    end
  end
end

-- Unsold stock per origin key: { [key] = { n = units, items = { [itemID] = units } } }.
local function unsoldCounts(db, sel)
  local counts = {}
  local function visit(itemID, entries, listed)
    for _, e in ipairs(entries or {}) do
      local s = e.s
      local archive = db.sessionDay and db.sessionDay[s]
      if archive and e.day and e.c then archive = ns.Sessions.ArchiveKey(e.day, e.c) end
      if (sel.ids[s] and sel.include(e.day or sel.ids[s])) or sel.days[archive] then
        local key = (e.o or "unknown") .. (e.est and "*" or "")
        local c = counts[key]
        if not c then c = { n = 0, items = {}, listed = {}, pickups = {} }; counts[key] = c end
        c.n = c.n + (e.n or 0)
        c.items[itemID] = (c.items[itemID] or 0) + (e.n or 0)
        if listed then c.listed[itemID] = (c.listed[itemID] or 0) + e.n end
        if e.o == nil or e.o == "unknown" then
          local held = c.pickups[itemID] or {}
          c.pickups[itemID] = held
          held[#held + 1] = { s = s, day = e.day, n = e.n or 0 }
        end
      end
    end
  end
  for _, char in pairs(db.chars or {}) do
    local t = char.tally
    if t then
      for id, list in pairs(t.bags or {}) do visit(id, list) end
      for id, l in pairs(t.listed or {}) do visit(id, l.entries, true) end
    end
  end
  return counts
end

-- With a price source, each row's unsold stock gets unsoldValue (copper, priced units only) and
-- unpriced (units with no price). Returns the value of all activities' unsold stock, or nil.
local function priceUnsold(rows, unsold, price)
  if type(price) ~= "function" then return nil end
  local total = 0
  for _, row in ipairs(rows) do
    local value, unpriced = 0, 0
    local c = unsold[row.origin .. (row.estimated and "*" or "")]
    for id, n in pairs(c and c.items or {}) do
      local p = price(id)
      if type(p) == "number" and p > 0 then value = value + p * n else unpriced = unpriced + n end
    end
    row.unsoldValue, row.unpriced = value, unpriced
    if countsAsEarned(row.origin .. (row.estimated and "*" or "")) then total = total + value end
  end
  return total > 0 and total or nil
end

local function earnedRows(sel, unsold)
  local rows, byKey = {}, {}
  for _, b in ipairs(sel.list) do
    for key, chans in pairs(b.activity or {}) do
      local row = byKey[key]
      if not row then
        local est = key:sub(-1) == "*"
        row = { origin = est and key:sub(1, -2) or key, copper = 0, estimated = est,
                chs = {}, its = {}, unsold = unsold[key] and unsold[key].n or 0 }
        byKey[key] = row
        rows[#rows + 1] = row
      end
      for ch, items in pairs(chans) do
        for item, e in pairs(items) do
          row.copper = row.copper + e[1]
          row.chs[ch] = (row.chs[ch] or 0) + e[1]
          if item ~= 0 then
            local it = row.its[item]
            if not it then it = { itemID = item, n = 0, copper = 0 }; row.its[item] = it end
            it.n = it.n + e[2]
            it.copper = it.copper + e[1]
            if e.k then
              it.costed = (it.costed or 0) + e.k.n
              it.cost = (it.cost or 0) + e.k.c
              it.costGross = (it.costGross or 0) + e.k.g
              if e.k.e then it.costEst = true end
            end
            for unit, units in pairs(e.p or {}) do
              it.prices = it.prices or {}
              it.prices[unit] = (it.prices[unit] or 0) + units
            end
          end
        end
      end
    end
  end
  for key, c in pairs(unsold) do
    local n = c.n
    if n > 0 and not byKey[key] then
      local est = key:sub(-1) == "*"
      rows[#rows + 1] = { origin = est and key:sub(1, -2) or key, copper = 0, estimated = est,
                          chs = {}, its = {}, unsold = n }
    end
  end
  -- Total is what the activities earned (gold per hour); other income and gear resold are left out.
  local total = 0
  for _, row in ipairs(rows) do
    if countsAsEarned(row.origin .. (row.estimated and "*" or "")) then total = total + row.copper end
    row.channels = {}
    for ch, c in pairs(row.chs) do row.channels[#row.channels + 1] = { ch = ch, copper = c } end
    table.sort(row.channels, function(a, b)
      if a.copper ~= b.copper then return a.copper > b.copper end
      return a.ch < b.ch
    end)
    local stock = unsold[row.origin .. (row.estimated and "*" or "")]
    for id, count in pairs(stock and stock.items or {}) do
      local it = row.its[id] or { itemID = id, n = 0, copper = 0 }
      it.listed = stock.listed[id] or 0
      it.held = count - it.listed
      row.its[id] = it
    end
    row.items = {}
    for _, it in pairs(row.its) do row.items[#row.items + 1] = it end
    table.sort(row.items, byCopper)
    row.chs, row.its = nil, nil
  end
  table.sort(rows, byCopper)
  return rows, total
end

local function perHour(earned, active)
  if not active or active < MIN_ACTIVE then return nil end
  return math.floor(earned * 3600 / active)
end

-- What a bucket (a session, an extraDays bucket or a daily total) earned. First its activity cells less
-- other income and gear resold, the figure Per hour divides; then every activity cell, the Earned
-- card's figure. Cash net is every cash cell but transfers, as View's net does. The Records tab and
-- the Earned and Spent tabs share these.
function Query.Earned(bucket)
  local total, all = 0, 0
  for key, chans in pairs(bucket.activity or {}) do
    local counts = countsAsEarned(key)
    for _, items in pairs(chans) do
      for _, e in pairs(items) do
        all = all + e[1]
        if counts then total = total + e[1] end
      end
    end
  end
  return total, all
end

-- In cells are positive and out cells negative, so the sum is cash in minus spent. Gold moved
-- between your own characters (transfer) is left out. The second value is whether any money
-- moved at all, transfers aside.
function Query.CashNet(bucket)
  local net, moved = 0, false
  for _, cats in pairs(bucket.cash or {}) do
    for cat, chans in pairs(cats) do
      if cat ~= "transfer" then
        for _, items in pairs(chans) do
          for _, e in pairs(items) do
            net = net + e[1]
            moved = true
          end
        end
      end
    end
  end
  return net, moved
end

function Query.View(db, opts)
  opts = opts or {}
  local sel = pick(db, opts)
  local active = 0
  for _, b in ipairs(sel.list) do active = active + (b.active or 0) end
  local unsold = unsoldCounts(db, sel)
  local earned, earnedTotal = earnedRows(sel, unsold)
  addPickups(db, sel, earned, unsold)
  local unsoldValue = priceUnsold(earned, unsold, opts.price)
  local cashIn, spentTotal, spentBy, tin, tout, tby, details = cashTotals(sel.list)
  local spent = {}
  for cat, c in pairs(spentBy) do
    local list = {}
    for _, x in pairs(details[cat] or {}) do list[#list + 1] = x end
    table.sort(list, byDetail)
    spent[#spent + 1] = { cat = cat, copper = c, details = list }
  end
  table.sort(spent, byCopper)
  return {
    earned = earned,
    spent = spent,
    cashIn = cashIn,
    net = cashIn - spentTotal,
    active = active,
    perHour = perHour(earnedTotal, active),
    sharedArchive = sel.shared,
    transfersIn = tin,
    transfersOut = tout,
    transfersBy = tby,
    unsoldValue = unsoldValue, -- market value of loot still held (opts.price), never in the cash figures
  }
end

function Query.Sessions(db, char, limit, range, now)
  local include = dateRange(range, now)
  local list = {}
  for _, s in pairs(db.sessions) do
    if not char or s.char == char then
      local match = include(s.startDay or ns.DayKey(s.start))
      for day in pairs(s.extraDays or {}) do
        if include(day) then match = true break end
      end
      if match then list[#list + 1] = s end
    end
  end
  table.sort(list, function(a, b)
    if a.start ~= b.start then return a.start > b.start end
    return a.id > b.id
  end)
  local out = {}
  for i, s in ipairs(list) do
    if limit and i > limit then break end
    local buckets = { s }
    local active = s.active
    for _, b in pairs(s.extraDays or {}) do
      buckets[#buckets + 1] = b
      active = active + b.active
    end
    local cashIn, spent = cashTotals(buckets)
    local rows, activity = earnedRows({ list = buckets }, {})
    local earned = 0
    for _, row in ipairs(rows) do earned = earned + row.copper end
    -- earned: the Earned card's figure; activity: less other income and gear resold, for Per hour
    out[#out + 1] = { id = s.id, char = s.char, start = s.start, active = active, net = cashIn - spent,
                      earned = earned, activity = activity, perHour = perHour(activity, active) }
  end
  return out
end
