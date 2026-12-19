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
  if day then return day:match("^%d+:(.+)$") end
  return nil
end

-- Once, copies the AH sales already in the log into db.sales: one per time, item and seller, in the
-- order each first appears. Returns true when it seeded, false when it already had.
function Sales.Seed(db)
  if db.salesSeeded then return false end
  db.sales = db.sales or {}
  local byKey, order = {}, {}
  for _, ev in ipairs(db.events or {}) do
    if ev.cat == "ah" and ev.d >= 0 then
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
