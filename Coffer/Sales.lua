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
