-- Money attribution: turns one gold change plus its context into records.
-- Pure logic apart from an optional time() fallback.
local _, ns = ...
local Money = {}
ns.Money = Money
local unpack = unpack or table.unpack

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
    -- h: counts in the session it is sold in (Sessions.Target). s still says where it was picked up.
    if e.s then r.h = true end
    r.day, r.c = e.day, e.c
    if e.est then r.est = true end
    if e.z then r.z = e.z end -- the zone it was picked up in (a farming activity's loot)
    if type(e.m) == "number" then r.m = e.m end -- the mob it dropped from (false: several)
    if e.worn and (e.cost or e.mc) then
      -- Bought or crafted gear you wore: money back on what it cost, not a flip or a craft. Full
      -- price, no profit.
      r.o = "gear"
    elseif e.cost then
      r.o = "bought"
      r.cost = math.floor(e.cost * e.n + 0.5)  -- a unit cost can be a fraction: round the total once
      r.profit = shares[i] - r.cost
    elseif e.o == "crafted" and e.mc and not e.mp then
      -- Crafted: the profit over what its materials cost (Craft.lua). A cost still pending is unknown.
      r.cost = math.floor(e.mc * e.n + 0.5)
      r.profit = shares[i] - r.cost
      if e.mest or e.mun then r.costEst = true end
    end
    if e.p then r.p = e.p end
    -- A sale that keeps the entry's activity carries its fix, so it can be undone later.
    if e.fx and r.o == e.o and not r.cost then
      r.fx = { o = e.fx.o, est = e.fx.est, cat = r.cat, ch = r.ch }
    end
    out[#out + 1] = r
  end
end

-- lots: one per line sold, with the tally entries it took and its records (one per entry), so a
-- buyback can undo it (Events.lua: boughtBack).
local function vendorSale(out, lots, t, delta, ctx, char)
  local weights = {}
  for i, line in ipairs(ctx.sold) do weights[i] = line[3] or 0 end
  local lines = split(delta, weights)
  for i, line in ipairs(ctx.sold) do
    local itemID, n = line[1], line[2]
    local entries, first = ns.Tally.Take(char, "bags", itemID, n), #out + 1
    fromEntries(out, t, lines[i], itemID, entries, "vendor")
    lots[#lots + 1] = { id = itemID, n = n, d = lines[i], entries = entries, first = first,
      recs = { unpack(out, first) } }
  end
end

-- Add one AH sale record (or a logged AH sale entry) into a sale summary.
function Money.SaleAdd(sale, rec)
  sale.n = (sale.n or 0) + (rec.n or 0)
  sale.d = (sale.d or 0) + rec.d
  -- Old saved records have a profit but no cost; live records with a profit always carry both.
  local cost = rec.cost
  if not cost and rec.profit then cost = rec.d - rec.profit end
  if cost then
    sale.k = (sale.k or 0) + cost
    sale.kn = (sale.kn or 0) + (rec.n or 0)
    sale.kd = (sale.kd or 0) + rec.d
    if rec.costEst then sale.e = true end
  end
end

-- One AH sale mail: its records go to out, and one sale summary to sales.
local function ahSale(out, sales, t, ctx, char)
  local inv = ctx.invoice
  local net = (inv.gross or 0) - (inv.cut or 0)
  local itemID = ns.Tally.FindListed(char, inv.name)
  local first = #out + 1
  local sale = { t = t }
  if itemID then
    sale.i = itemID
    fromEntries(out, t, net, itemID, ns.Tally.Take(char, "listed", itemID, inv.count or 0), "ah")
  else
    out[#out + 1] = { t = t, d = net, cat = "ah", ch = "ah", n = inv.count, o = "unknown", nm = inv.name }
    sale.nm = inv.name
  end
  for i = first, #out do Money.SaleAdd(sale, out[i]) end
  if sale.d then sales[#sales + 1] = sale end
  if (inv.deposit or 0) > 0 then
    out[#out + 1] = { t = t, d = inv.deposit, cat = "ahdeposit", ch = "ah" }
  end
end

local function negativeCat(ctx, alts)
  local k = ctx.kind
  if k == "merchant" then return ctx.repair and "repair" or "vendorbuy" end
  if k == "auction" then return ctx.ahAction == "post" and "ahdeposit" or "ahbuy" end
  if k == "mail" then
    if ctx.cod then return "cod" end
    -- Gold sent to a player who is not an alt (a gift or payment), postage included.
    if (ctx.sendMoney or 0) > 0 then return "mail" end
    return "postage"
  end
  if k == "trade" then return isAlt(alts, ctx.tradePartner) and "transfer" or "trade" end
  if k == "taxi" then return "flight" end
  if k == "quest" then return "questcost" end
  if k == "bankslot" then return "bankslot" end
  if k == "token" then return "token" end
  if k == "craftorder" then return "craftorder" end
  if k == "trainer" then return "training" end
  if k == "transmog" then return "transmog" end
  if k == "barber" then return "barber" end
  if k == "reforge" then return "reforge" end
  if k == "blackmarket" then return "ahbuy" end
  return "other"
end

-- One record for a loss: its category, and what it paid for when that is known: an item (item, n)
-- or a label (ch: the skill trained, the flight's destination, the mail's recipient or COD sender,
-- the trade partner).
local function negative(t, delta, ctx, alts)
  local r = { t = t, d = delta, cat = negativeCat(ctx, alts) }
  local cat = r.cat
  if cat == "ahdeposit" and ctx.depositItem then
    r.item, r.n = ctx.depositItem, 1
  elseif cat == "ahbuy" and ctx.buy then
    r.item, r.n = ctx.buy.id, ctx.buy.n
  elseif cat == "vendorbuy" and ctx.vendorBuy then
    local b = ctx.vendorBuy
    r.item = b.id
    if b.n then
      r.n = b.n
    elseif (b.cost or 0) > 0 then
      r.n = math.floor(-delta / b.cost + 0.5)
    end
  elseif cat == "training" then
    r.ch = ctx.trainerBuy
  elseif cat == "flight" then
    r.ch = ctx.taxiTo
  elseif cat == "questcost" then
    r.ch = ctx.questTitle
  elseif cat == "postage" or cat == "mail" then
    r.ch = ctx.recipient
  elseif cat == "cod" then
    r.ch = ctx.codFrom
  elseif cat == "trade" then
    r.ch = ctx.tradePartner
  end
  return r
end

-- Money from one mail that is not an auction sale.
local function mailRecord(t, copper, mail, alts)
  if mail.token then return { t = t, d = copper, cat = "token" } end
  if mail.craft == "commission" then return { t = t, d = copper, cat = "craftorder", ch = "commission", o = "crafted" } end
  if mail.craft == "refund" then return { t = t, d = copper, cat = "craftorder" } end
  -- Auction house money with no sale behind it: an outbid (or cancelled bid) refund.
  if mail.ahRefund then return { t = t, d = copper, cat = "ahbuy" } end
  return { t = t, d = copper, cat = isAlt(alts, mail.sender) and "transfer" or "mail" }
end

-- Returns a single record for a positive delta, or nil when a multi-record path applies.
local function positive(out, sales, lots, t, delta, ctx, char, alts)
  local k = ctx.kind
  if k == "loot" then
    -- zone: where coin of a farming activity was looted (nil for any other).
    return { t = t, d = delta, cat = "loot", ch = "coin", o = ctx.lootOrigin or "unknown", s = ctx.session,
             z = ctx.zone }
  elseif k == "quest" then
    return { t = t, d = delta, cat = "quest", ch = "reward", o = "quest", s = ctx.session }
  elseif k == "merchant" then
    if ctx.sold and #ctx.sold > 0 then
      vendorSale(out, lots, t, delta, ctx, char)
      return nil
    end
    return { t = t, d = delta, cat = "vendor", ch = "vendor", o = "unknown" }
  elseif k == "mail" then
    if ctx.mails then -- several mails paid at once; each entry carries its own money
      for _, m in ipairs(ctx.mails) do
        if m.invoice then ahSale(out, sales, t, m, char) else out[#out + 1] = mailRecord(t, m.money, m, alts) end
      end
      return nil
    end
    if ctx.invoice then
      ahSale(out, sales, t, ctx, char)
      return nil
    end
    return mailRecord(t, delta, ctx, alts)
  elseif k == "trade" then
    return { t = t, d = delta, cat = isAlt(alts, ctx.tradePartner) and "transfer" or "trade" }
  end
  return { t = t, d = delta, cat = "other" }
end

-- delta: signed copper. ctx: open context (see brief). char: per-character saved table.
-- alts: predicate alts(name) -> bool, or nil. Records' d always sums to delta. Returns the records,
-- the AH sale summaries and the vendor lots sold (vendorSale).
function Money.Attribute(delta, ctx, char, alts)
  local t = now(ctx)
  local out, sales, lots = {}, {}, {}
  if delta == 0 then return out, sales, lots end
  if not ctx or not ctx.kind then
    out[1] = { t = t, d = delta, cat = "other" }
  elseif ctx.kind == "bankmoney" then
    out[1] = { t = t, d = delta, cat = "transfer", ch = ctx.bankCh }
  elseif delta < 0 and ctx.kind == "mail" and isAlt(alts, ctx.recipient) then
    local attached = math.min(-delta, math.max(0, ctx.sendMoney or 0))
    if attached > 0 then out[#out + 1] = { t = t, d = -attached, cat = "transfer" } end
    local fee = -delta - attached
    if fee > 0 then out[#out + 1] = { t = t, d = -fee, cat = "postage", ch = ctx.recipient } end
  elseif ctx.kind == "merchant" and ctx.repairPaid then
    -- A repair charged in the same money change as sales: each at its own amount.
    vendorSale(out, lots, t, delta + ctx.repairPaid, ctx, char or {})
    out[#out + 1] = { t = t, d = -ctx.repairPaid, cat = "repair" }
  elseif delta < 0 and ctx.vendorParts and negativeCat(ctx, alts) == "vendorbuy" then
    -- One money change paid for several vendor items: a record each, at what its clicks charged.
    for _, p in ipairs(ctx.vendorParts) do
      out[#out + 1] = { t = t, d = -p.paid, cat = "vendorbuy", item = p.id, n = p.n }
    end
  elseif delta < 0 and ctx.trainerParts and negativeCat(ctx, alts) == "training" then
    -- One money change paid for several trainer skills: a record each, at its cost.
    for _, p in ipairs(ctx.trainerParts) do
      out[#out + 1] = { t = t, d = -p.paid, cat = "training", ch = p.name }
    end
  elseif delta < 0 then
    out[1] = negative(t, delta, ctx, alts)
  else
    local r = positive(out, sales, lots, t, delta, ctx, char or {}, alts)
    if r then out[#out + 1] = r end
  end
  local sum = 0
  for _, r in ipairs(out) do sum = sum + r.d end
  if sum ~= delta then
    out[#out + 1] = { t = t, d = delta - sum, cat = "other" }
  end
  return out, sales, lots
end
