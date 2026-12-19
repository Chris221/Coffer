local _, ns = ...

-- Sales: the permanent list of auction house sales, db.sales, one entry per sale mail. Pure: no
-- frames, no game API. Money builds each sale summary; this stamps the seller and session.

local Sales = {}
ns.Sales = Sales

-- Appends each sale (from Money.Attribute) to db.sales with the seller and session that took it.
function Sales.Add(db, session, sales)
  if not sales or #sales == 0 then return end
  db.sales = db.sales or {}
  for _, s in ipairs(sales) do
    local e = {}
    for k, v in pairs(s) do e[k] = v end
    e.c, e.sid = session.char, session.id
    db.sales[#db.sales + 1] = e
  end
end

-- The seller of a logged sale: its session's character, else the one its folded day names.
local function sellerOf(db, sid)
  local s = db.sessions and db.sessions[sid]
  if s and s.char then return s.char end
  local day = db.sessionDay and db.sessionDay[sid]
  if type(day) == "string" then return day:match("^%d+:(.+)$") end
  return nil
end

-- Once, copies the AH sales already in the log into db.sales: one per time, item and seller, in the
-- order each first appears. Returns true when it seeded, false when it already had.
function Sales.Seed(db)
  if db.salesSeeded then return false end
  db.sales = db.sales or {}
  local byKey, order = {}, {}
  for _, ev in ipairs(db.events or {}) do
    if type(ev) == "table" and ev.cat == "ah" and type(ev.d) == "number" and ev.d >= 0
        and type(ev.t) == "number" then
      local seller = sellerOf(db, ev.sid)
      local key = ev.t .. "\0" .. tostring(ev.item) .. "\0" .. tostring(seller)
      local sale = byKey[key]
      if not sale then
        sale = { t = ev.t, i = ev.item }
        byKey[key] = sale
        order[#order + 1] = sale
        sale.c, sale.sid = seller, ev.sid
      end
      ns.Money.SaleAdd(sale, ev)
    end
  end
  for _, sale in ipairs(order) do db.sales[#db.sales + 1] = sale end
  db.salesSeeded = true
  return true
end

-- How far back the reading stops for the ranges that name days (the margin covers any zone offset).
local BACK = { today = 2 * 86400, week = 8 * 86400 }

local function timeNow()
  if type(_G.time) == "function" then return _G.time() end
  return os.time()
end

-- The dated sales a view covers, newest first (equal times: the later entry first).
local function datedSales(db, opts, sel)
  local range = opts.sessionID and "session" or (opts.range or "all")
  local stop
  if range == "session" then
    for id in pairs(sel.ids) do
      local s = db.sessions[id]
      if s and s.start and (not stop or s.start < stop) then stop = s.start end
    end
  elseif BACK[range] then
    stop = (opts.now or timeNow()) - BACK[range]
  end
  local out, keys = {}, {}
  local list = db.sales or {}
  for i = #list, 1, -1 do
    local sale = list[i]
    if stop and sale.t < stop then break end
    if not opts.char or sale.c == opts.char then
      local ok = true
      if range == "session" then
        ok = sel.ids[sale.sid]
      elseif BACK[range] then
        -- Every zone offset is a multiple of 15 minutes, so a local date holds within a step.
        local step = math.floor(sale.t / 900)
        local day = keys[step]
        if not day then day = ns.DayKey(sale.t); keys[step] = day end
        ok = sel.include(day)
      end
      if ok then out[#out + 1] = sale end
    end
  end
  return out
end

-- One row per item for a range and character: totals from the daily totals, the low-high range and
-- profit from the dated sales. Sorted by net total, highest first; with opts.sort = "date", by the
-- newest dated sale, newest first (items with no dated sale after, by total).
function Sales.View(db, opts)
  opts = opts or {}
  local sel = ns.Query.Select(db, opts)
  local rows, byItem = {}, {}
  local function rowFor(item)
    local row = byItem[item]
    if not row then
      row = { item = item, n = 0, copper = 0, sales = {} }
      byItem[item] = row
      rows[#rows + 1] = row
    end
    return row
  end
  for _, b in ipairs(sel.list) do
    local inc = b.cash and b.cash["in"]
    for _, chans in pairs(inc and inc.ah or {}) do
      for item, cell in pairs(chans) do
        local row = rowFor(item)
        row.n = row.n + (cell[2] or 0)
        row.copper = row.copper + (cell[1] or 0)
      end
    end
  end
  local dated = datedSales(db, opts, sel)
  local sums = {}
  for _, sale in ipairs(dated) do
    local item = sale.i or 0
    local row = byItem[item]
    local fresh = not row
    row = rowFor(item)
    local sum = sums[row]
    if not sum then sum = { n = 0, copper = 0, k = 0, kn = 0, kd = 0 }; sums[row] = sum end
    local n, d = sale.n or 0, sale.d or 0
    sum.n, sum.copper = sum.n + n, sum.copper + d
    row.sales[#row.sales + 1] = sale
    if not row.last or sale.t > row.last then row.last = sale.t end
    if n > 0 then
      local unit = math.floor(d / n)
      if not row.low or unit < row.low then row.low = unit end
      if not row.high or unit > row.high then row.high = unit end
    end
    if sale.kn and sale.kn > 0 then
      sum.k, sum.kn, sum.kd = sum.k + (sale.k or 0), sum.kn + sale.kn, sum.kd + (sale.kd or 0)
      if sale.e then row.profitEst = true end
    end
    row.fresh = row.fresh or fresh
  end
  for _, row in ipairs(rows) do
    local sum = sums[row]
    -- No daily total for the item: its dated sales stand in.
    if row.fresh then row.n, row.copper = sum.n, sum.copper end
    row.fresh = nil
    if row.n > 0 then row.avg = math.floor(row.copper / row.n) end
    if sum and sum.kn > 0 then
      row.profit = math.floor((sum.kd - sum.k) / sum.kn + 0.5)
      row.costed = sum.kn
    end
    row.undated = math.max(0, row.n - (sum and sum.n or 0))
  end
  local byDate = opts.sort == "date"
  table.sort(rows, function(a, b)
    if byDate and a.last ~= b.last then
      if not a.last or not b.last then return a.last ~= nil end
      return a.last > b.last
    end
    if a.copper ~= b.copper then return a.copper > b.copper end
    return a.item < b.item
  end)
  return rows
end
