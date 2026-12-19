local _, ns = ...

-- The Log: which entries of db.events a view shows, what each one reads as, and where it could be
-- moved. Pure: no frames, no game API. Labels come from ns.Labels (UI.lua), read at call time.

local Log = {}
ns.Log = Log

Log.ACTIVITIES = { "herbing", "mining", "skinning", "fishing", "mob", "container", "quest", "crafted", "trade", "mail", "unknown" }
Log.SPENT = {
  "vendorbuy", "repair", "ahdeposit", "ahbuy", "postage", "cod", "training", "flight", "trade", "mail",
  "transmog", "barber", "reforge", "token", "craftorder", "other",
}

local INCOME_TEXT = {
  mail = "Mail", trade = "Trade", other = "Other", token = "WoW Token", craftorder = "Crafting order refund",
  ahbuy = "AH refund", ahdeposit = "AH deposit back",
}

-- The entries a view covers, newest first (equal times: the later entry first). Entries whose
-- session is gone are skipped.
function Log.Entries(db, opts)
  local sel = ns.Query.Select(db, opts or {})
  local picked = {}
  for i, ev in ipairs(db.events) do
    if sel.ids[ev.sid] and db.sessions[ev.sid] and sel.include(ns.DayKey(ev.t)) then
      picked[#picked + 1] = { ev = ev, i = i }
    end
  end
  table.sort(picked, function(a, b)
    if a.ev.t ~= b.ev.t then return a.ev.t > b.ev.t end
    return a.i > b.i
  end)
  local out = {}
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

local function sale(label, ev, itemName)
  local text = label
  if ev.item then text = text .. " · " .. itemName(ev.item) end
  if ev.n then text = text .. " ×" .. ev.n end
  if ev.o then text = text .. " · " .. origin(ev.o, ev.est) end
  return text
end

function Log.Text(ev, itemName)
  local Labels = ns.Labels
  local cat = ev.cat
  if cat == "transfer" then
    local where = Labels.transfers[ev.ch]
    return where and ("Transfer · " .. where) or "Transfer"
  end
  if ev.d < 0 then
    local text = Labels.Spent(cat)
    if ev.item then
      text = text .. " · " .. itemName(ev.item)
      if ev.n then text = text .. " ×" .. ev.n end
    elseif ev.ch and ev.ch ~= "-" then
      text = text .. " · " .. ev.ch
    end
    return text
  end
  if cat == "loot" and ev.ch == "coin" then
    local text = "Looted coin"
    if ev.coins then text = text .. " ×" .. ev.coins end
    if ev.o then text = text .. " · " .. origin(ev.o, ev.est) end
    return text
  end
  if cat == "vendor" then return sale("Vendor sale", ev, itemName) end
  if cat == "ah" then return sale("AH sale", ev, itemName) end
  if cat == "quest" then
    return ev.o and ("Quest reward · " .. origin(ev.o, ev.est)) or "Quest reward"
  end
  if cat == "craftorder" and ev.ch == "commission" then
    return ev.o and ("Crafting order commission · " .. origin(ev.o, ev.est)) or "Crafting order commission"
  end
  local base = INCOME_TEXT[Log.Original(ev).cat] or tostring(Log.Original(ev).cat)
  if ev.o then return base .. " · " .. origin(ev.o) end
  return base .. " · Other income"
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
    if ev.s and ev.item and not ns.Sessions.Target(db, nil, ev) then return nil end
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
