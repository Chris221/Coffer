-- Money attribution: turns one gold change plus its context into records.
-- Pure logic apart from an optional time() fallback.
local _, ns = ...
local Money = {}
ns.Money = Money

local SEEN_CAP = 500

local function now(ctx)
  if ctx and ctx.now then return ctx.now end
  if type(time) == "function" then return time() end
  return 0
end

local function isAlt(alts, name)
  return name ~= nil and alts ~= nil and alts(name) and true or false
end

-- Split total into integer parts weighted by weights; remainder on the last part.
local function split(total, weights)
  local sum = 0
  for _, w in ipairs(weights) do sum = sum + w end
  local parts, given = {}, 0
  for i, w in ipairs(weights) do
    if i == #weights then
      parts[i] = total - given
    else
      local p = sum > 0 and math.floor(total * w / sum) or 0
      parts[i] = p
      given = given + p
    end
  end
  return parts
end

-- One record per tally entry, sharing copper by entry count.
local function fromEntries(out, t, copper, itemID, entries, cat)
  local weights = {}
  for i, e in ipairs(entries) do weights[i] = e.n end
  local shares = split(copper, weights)
  for i, e in ipairs(entries) do
    local r = { t = t, d = shares[i], cat = cat, ch = cat, item = itemID, n = e.n, o = e.o, s = e.s }
    if e.est then r.est = true end
    if e.cost then
      r.o = "bought"
      r.profit = shares[i] - e.cost * e.n
    end
    out[#out + 1] = r
  end
end

local function vendorSale(out, t, delta, ctx, char)
  local weights = {}
  for i, line in ipairs(ctx.sold) do weights[i] = line[3] or 0 end
  local lines = split(delta, weights)
  for i, line in ipairs(ctx.sold) do
    local itemID, n = line[1], line[2]
    fromEntries(out, t, lines[i], itemID, ns.Tally.Take(char, "bags", itemID, n), "vendor")
  end
end

local function ahSale(out, t, ctx, char)
  local inv = ctx.invoice
  local net = (inv.gross or 0) - (inv.cut or 0)
  local itemID = ns.Tally.FindListed(char, inv.name)
  if itemID then
    fromEntries(out, t, net, itemID, ns.Tally.Take(char, "listed", itemID, inv.count or 0), "ah")
  else
    out[#out + 1] = { t = t, d = net, cat = "ah", ch = "ah", n = inv.count, o = "unknown" }
  end
  if (inv.deposit or 0) > 0 then
    out[#out + 1] = { t = t, d = inv.deposit, cat = "ahdeposit", ch = "ah" }
  end
end

local function negativeCat(ctx, alts)
  local k = ctx.kind
  if k == "merchant" then return ctx.repair and "repair" or "vendorbuy" end
  if k == "auction" then return ctx.ahAction == "post" and "ahdeposit" or "ahbuy" end
  if k == "mail" then
    if isAlt(alts, ctx.recipient) then return "transfer" end
    return ctx.cod and "cod" or "postage"
  end
  if k == "trade" then return isAlt(alts, ctx.tradePartner) and "transfer" or "trade" end
  if k == "taxi" then return "flight" end
  if k == "trainer" then return "training" end
  return "other"
end

-- Returns a single record for a positive delta, or nil when a multi-record path applies.
local function positive(out, t, delta, ctx, char, alts)
  local k = ctx.kind
  if k == "loot" then
    return { t = t, d = delta, cat = "loot", o = ctx.lootOrigin or "unknown", s = ctx.session }
  elseif k == "quest" then
    return { t = t, d = delta, cat = "quest", o = "quest", s = ctx.session }
  elseif k == "merchant" then
    if ctx.sold and #ctx.sold > 0 then
      vendorSale(out, t, delta, ctx, char)
      return nil
    end
    return { t = t, d = delta, cat = "vendor", ch = "vendor", o = "unknown" }
  elseif k == "mail" then
    if ctx.invoice then
      ahSale(out, t, ctx, char)
      return nil
    end
    return { t = t, d = delta, cat = isAlt(alts, ctx.sender) and "transfer" or "mail" }
  elseif k == "trade" then
    return { t = t, d = delta, cat = isAlt(alts, ctx.tradePartner) and "transfer" or "trade" }
  end
  return { t = t, d = delta, cat = "other" }
end

-- delta: signed copper. ctx: open context (see brief). char: per-character saved table.
-- alts: predicate alts(name) -> bool, or nil. Records' d always sums to delta.
function Money.Attribute(delta, ctx, char, alts)
  local t = now(ctx)
  local out = {}
  if delta == 0 then return out end
  if not ctx or not ctx.kind then
    out[1] = { t = t, d = delta, cat = "other" }
  elseif delta < 0 then
    out[1] = { t = t, d = delta, cat = negativeCat(ctx, alts) }
  else
    local r = positive(out, t, delta, ctx, char or {}, alts)
    if r then out[#out + 1] = r end
  end
  local sum = 0
  for _, r in ipairs(out) do sum = sum + r.d end
  if sum ~= delta then
    out[#out + 1] = { t = t, d = delta - sum, cat = "other" }
  end
  return out
end

local KEY_FIELDS = { "sender", "name", "count", "bid", "buyout", "deposit", "cut" }

function Money.InvoiceKey(inv)
  local parts = {}
  for i, f in ipairs(KEY_FIELDS) do parts[i] = tostring(inv[f] == nil and "" or inv[f]) end
  return table.concat(parts, "\031")
end

-- False the first time a key is seen (and remembers it), true after.
function Money.SeenInvoice(db, key)
  local seen = db.seenInvoices
  if not seen then
    seen = { set = {}, order = {} }
    db.seenInvoices = seen
  end
  if seen.set[key] then return true end
  seen.set[key] = true
  seen.order[#seen.order + 1] = key
  while #seen.order > SEEN_CAP do
    seen.set[table.remove(seen.order, 1)] = nil
  end
  return false
end
