local _, ns = ...

-- The Coffer window: labels and display lines (pure, tested), then the frame (built on first
-- open, never at load). Reads saved data only through ns.Query. No pcall around Coffer's own code:
-- errors reach the game's error handler (and Snag).

local UI = {}
ns.UI = UI
local Labels = {}
ns.Labels = Labels
local L, Ln = ns.L, ns.Ln

-- The English names, kept as data: the keys say which names exist. What a player reads comes from
-- Labels.Origin, Spent, Channel and Transfer below, which look the text up each time it is shown.
Labels.origins = {
  herbing = "Herbing", mining = "Mining", skinning = "Skinning", fishing = "Fishing",
  mob = "Mob drops", pickpocket = "Pickpocketing", lockbox = "Lockboxes", battleground = "Battlegrounds",
  container = "Chests & containers", quest = "Quests", bought = "Flipping",
  crafted = "Crafted", trade = "Trades", mail = "Mail", loot = "Looted coin", unknown = "Already owned",
  income = "Other income", gear = "Gear resold",
}
Labels.spent = {
  vendorbuy = "Vendor purchases", repair = "Repairs", ahdeposit = "AH deposits", ahbuy = "AH purchases",
  postage = "Postage", cod = "COD paid", training = "Training", flight = "Flights", trade = "Trades",
  mail = "Mail", other = "Other", transmog = "Transmog", barber = "Barber", reforge = "Reforging",
  token = "WoW Token", craftorder = "Crafting orders", questcost = "Quest costs", bankslot = "Bank slots",
}
Labels.transfers = { warband = "Warband bank", guild = "Guild bank" }
-- Channels under an earned row. The other-income row's channels are spending categories seen
-- with positive money: deposits back with an AH sale, outbid refunds.
Labels.channels = {
  vendor = "vendor", ah = "AH", coin = "coin", reward = "reward", mail = "mail", trade = "trade",
  other = "other", ahdeposit = "deposits back", ahbuy = "AH refunds",
  token = "WoW Token", commission = "crafting orders", craftorder = "crafting order refunds",
  loot = "looted coin", quest = "quest reward",
}

-- Bar icon per activity, and per spending category under "spent:<cat>".
local I = "Interface\\Icons\\"
local FALLBACK_ICON = I .. "INV_Misc_QuestionMark"
Labels.icons = {
  herbing = I .. "INV_Misc_Herb_07", mining = I .. "INV_Ore_Copper_01",
  skinning = I .. "INV_Misc_LeatherScrap_02", fishing = I .. "Trade_Fishing",
  mob = I .. "INV_Sword_04", pickpocket = I .. "INV_Misc_Bag_11", lockbox = I .. "INV_Misc_Key_03",
  battleground = I .. "INV_BannerPVP_02",
  container = I .. "INV_Box_01", quest = I .. "INV_Scroll_03",
  bought = I .. "INV_Misc_Coin_04", crafted = I .. "Trade_BlackSmithing", trade = I .. "INV_Misc_Bag_07",
  mail = I .. "INV_Letter_15", loot = I .. "INV_Misc_Coin_01", unknown = FALLBACK_ICON,
  income = I .. "INV_Misc_Coin_17", gear = I .. "INV_Chest_Chain_05",
  ["spent:vendorbuy"] = I .. "INV_Misc_Bag_08", ["spent:repair"] = I .. "INV_Hammer_20",
  ["spent:ahdeposit"] = I .. "INV_Misc_Note_02", ["spent:ahbuy"] = I .. "INV_Misc_Coin_03",
  ["spent:postage"] = I .. "INV_Letter_15", ["spent:cod"] = I .. "INV_Letter_08",
  ["spent:training"] = I .. "INV_Misc_Book_09", ["spent:flight"] = I .. "Ability_Mount_Gryphon_01",
  ["spent:trade"] = I .. "INV_Misc_Bag_07", ["spent:mail"] = I .. "INV_Letter_15",
  ["spent:transmog"] = I .. "INV_Chest_Cloth_17", ["spent:barber"] = I .. "INV_Misc_Comb_02",
  ["spent:reforge"] = I .. "INV_Misc_Gem_01", ["spent:token"] = I .. "WoW_Token01", ["spent:craftorder"] = I .. "INV_Misc_Note_01",
  ["spent:questcost"] = I .. "INV_Scroll_03", ["spent:bankslot"] = I .. "INV_Box_02",
  ["spent:other"] = FALLBACK_ICON,
}
-- Bar colour per activity ({r, g, b}); spending bars share one muted red, which no activity comes near:
-- the two lists sit on one tab.
Labels.colors = {
  herbing = { 0.28, 0.62, 0.28 }, mining = { 0.55, 0.45, 0.35 }, skinning = { 0.62, 0.42, 0.24 },
  fishing = { 0.24, 0.48, 0.72 }, mob = { 0.82, 0.42, 0.10 },
  pickpocket = { 0.62, 0.30, 0.52 }, lockbox = { 0.50, 0.54, 0.62 }, container = { 0.60, 0.50, 0.25 },
  battleground = { 0.16, 0.56, 0.50 },
  quest = { 0.85, 0.68, 0.12 }, bought = { 0.52, 0.34, 0.68 }, crafted = { 0.30, 0.55, 0.62 },
  trade = { 0.40, 0.55, 0.40 }, mail = { 0.45, 0.45, 0.60 }, loot = { 0.80, 0.62, 0.20 },
  unknown = { 0.45, 0.45, 0.45 }, income = { 0.55, 0.55, 0.35 }, gear = { 0.35, 0.50, 0.70 },
}
local FALLBACK_COLOR = { 0.45, 0.45, 0.45 }
Labels.SPENT_COLOR = { 0.62, 0.22, 0.20 }

function Labels.Icon(key, spent)
  return Labels.icons[(spent and "spent:" or "") .. tostring(key)] or FALLBACK_ICON
end
function Labels.Color(key) return Labels.colors[key] or FALLBACK_COLOR end

function Labels.Origin(origin, estimated)
  local names = {
    herbing = L("Herbing"), mining = L("Mining"), skinning = L("Skinning"), fishing = L("Fishing"),
    mob = L("Mob drops"), pickpocket = L("Pickpocketing"), lockbox = L("Lockboxes"),
    battleground = L("Battlegrounds"),
    container = L("Chests & containers"), quest = L("Quests"), bought = L("Flipping"),
    crafted = L("Crafted"), trade = L("Trades"), mail = L("Mail"), loot = L("Looted coin"),
    unknown = L("Already owned"), income = L("Other income"), gear = L("Gear resold"),
    all = L("All farming"), -- the Board's five activities as one (Farm.ALL)
  }
  local text = names[origin] or tostring(origin)
  if estimated then text = L("{origin} (estimated)", { origin = text }) end
  return text
end

function Labels.Spent(cat)
  local names = {
    vendorbuy = L("Vendor purchases"), repair = L("Repairs"), ahdeposit = L("AH deposits"),
    ahbuy = L("AH purchases"), postage = L("Postage"), cod = L("COD paid"), training = L("Training"),
    flight = L("Flights"), trade = L("Trades"), mail = L("Mail"), other = L("Other"),
    transmog = L("Transmog"), barber = L("Barber"), reforge = L("Reforging"), token = L("WoW Token"),
    craftorder = L("Crafting orders"), questcost = L("Quest costs"), bankslot = L("Bank slots"),
  }
  return names[cat] or tostring(cat)
end

function Labels.Channel(ch)
  local names = {
    vendor = L("vendor"), ah = L("AH"), coin = L("coin"), reward = L("reward"), mail = L("mail"),
    trade = L("trade"), other = L("other"), ahdeposit = L("deposits back"), ahbuy = L("AH refunds"),
    token = L("WoW Token"), commission = L("crafting orders"), craftorder = L("crafting order refunds"),
    loot = L("looted coin"), quest = L("quest reward"),
  }
  return names[ch] or tostring(ch)
end

function Labels.Transfer(ch)
  local names = { warband = L("Warband bank"), guild = L("Guild bank") }
  return names[ch] or tostring(ch)
end

local Money = function(c) return ns.Format.Money(c) end

-- Query keeps an activity's tallied and estimated (guessed origin) money apart; the window shows
-- one row per activity, summing channels, items and unsold stock, and says whether any was guessed.
local function mergeRows(earned)
  local byOrigin, order = {}, {}
  for i, row in ipairs(earned or {}) do
    local m = byOrigin[row.origin]
    if not m then
      m = { origin = row.origin, copper = 0, unsold = 0, unsoldValue = nil, unpriced = 0,
            hasEst = false, hasTallied = false,
            chs = {}, chOrder = {}, its = {}, items = {}, first = i }
      byOrigin[row.origin] = m
      order[#order + 1] = m
    end
    m.copper = m.copper + (row.copper or 0)
    m.unsold = m.unsold + (row.unsold or 0)
    if row.unsoldValue then m.unsoldValue = (m.unsoldValue or 0) + row.unsoldValue end
    m.unpriced = m.unpriced + (row.unpriced or 0)
    if row.estimated then m.hasEst = true else m.hasTallied = true end
    for _, c in ipairs(row.channels or {}) do
      if not m.chs[c.ch] then m.chs[c.ch] = 0; m.chOrder[#m.chOrder + 1] = c.ch end
      m.chs[c.ch] = m.chs[c.ch] + c.copper
    end
    for _, it in ipairs(row.items or {}) do
      local t = m.its[it.itemID]
      if not t then
        t = { itemID = it.itemID, n = 0, copper = 0 }
        m.its[it.itemID] = t
        m.items[#m.items + 1] = t
      end
      t.n = t.n + (it.n or 0)
      if it.held then
        t.held = (t.held or 0) + it.held
        t.listed = (t.listed or 0) + it.listed
      end
      t.copper = t.copper + (it.copper or 0)
      if it.costed then
        t.costed = (t.costed or 0) + it.costed
        t.cost = (t.cost or 0) + it.cost
        t.costGross = (t.costGross or 0) + it.costGross
        if it.costEst then t.costEst = true end
      end
      for s, p in pairs(it.picked or {}) do
        t.picked = t.picked or {}
        local q = t.picked[s]
        if not q then q = { n = 0, day = p.day, start = p.start, name = p.name }; t.picked[s] = q end
        q.n = q.n + p.n
      end
      for unit, n in pairs(it.prices or {}) do
        t.prices = t.prices or {}
        t.prices[unit] = (t.prices[unit] or 0) + n
      end
    end
  end
  for _, m in ipairs(order) do
    m.channels = {}
    for _, ch in ipairs(m.chOrder) do m.channels[#m.channels + 1] = { ch = ch, copper = m.chs[ch] } end
    table.sort(m.channels, function(a, b)
      if a.copper ~= b.copper then return a.copper > b.copper end
      return a.ch < b.ch
    end)
    table.sort(m.items, function(a, b)
      if a.copper ~= b.copper then return a.copper > b.copper end
      return a.itemID < b.itemID
    end)
  end
  -- Most money first, rows with only unsold stock last; ties keep Query's order.
  table.sort(order, function(a, b)
    if a.copper ~= b.copper then return a.copper > b.copper end
    return a.first < b.first
  end)
  return order
end

-- "6 unsold", plus "~1g 20s" when the stock has a market value (Prices: GoldCap, Auctionator, TSM or Auctioneer).
function UI.UnsoldText(row)
  local n = row.unsold or 0
  if (row.unsoldValue or 0) > 0 then return L("{n} unsold ~{value}", { n = n, value = Money(row.unsoldValue) }) end
  return L("{n} unsold", { n = n })
end

-- The Earned section. One line per activity: { kind = "origin", key = origin, text, indent = 0, copper,
-- channels = { { ch, copper } }, unsold, unsoldValue, unpriced, expanded, hasItems }. When the key is in
-- `expanded`, its items follow: { kind = "item", itemID, n, text = "item:ID", indent = 1, copper }.
-- Item names and links are left to the frame (the client may not have them cached).
function UI.Lines(view, expanded)
  expanded = expanded or {}
  local lines = {}
  for _, row in ipairs(mergeRows(view.earned)) do
    local key = row.origin
    local text = Labels.Origin(row.origin)
    -- "Already owned" is a guess by definition; any other row says when some or all was guessed.
    if row.hasEst and row.origin ~= "unknown" then
      if row.hasTallied then
        text = L("{origin} (some est.)", { origin = text })
      else
        text = L("{origin} (est.)", { origin = text })
      end
    end
    local open = expanded[key] == true
    lines[#lines + 1] = { kind = "origin", key = key, text = text, indent = 0, copper = row.copper,
                          channels = row.channels, expanded = open, hasItems = #row.items > 0,
                          unsold = row.unsold, unsoldValue = row.unsoldValue, unpriced = row.unpriced }
    if open then
      for _, it in ipairs(row.items) do
        lines[#lines + 1] = { kind = "item", itemID = it.itemID, n = it.n, text = "item:" .. it.itemID,
                              indent = 1, copper = it.copper, held = it.held, listed = it.listed,
                              costed = it.costed, cost = it.cost, costGross = it.costGross, costEst = it.costEst,
                              prices = it.prices, picked = it.picked }
        local cost = UI.CostText(it)
        if cost then lines[#lines + 1] = { kind = "detail", indent = 2, text = cost } end
      end
    end
  end
  return lines
end

-- The Spent section: { kind = "spent", cat, key = "spent:<cat>", text, indent = 0, copper, hasItems,
-- expanded } per category. hasItems: some of its spending says what it paid for. When the key is in
-- `expanded`, its details follow: { kind = "spentitem", itemID or label (neither: older spending
-- with no detail), n, copper, indent = 1 }.
function UI.SpentLines(view, expanded)
  expanded = expanded or {}
  local lines = {}
  for _, s in ipairs(view.spent or {}) do
    local key, real = "spent:" .. s.cat, false
    for _, d in ipairs(s.details or {}) do
      if d.item or d.ch then real = true end
    end
    local open = real and expanded[key] == true
    lines[#lines + 1] = { kind = "spent", cat = s.cat, key = key, text = Labels.Spent(s.cat), indent = 0,
                          copper = s.copper, hasItems = real, expanded = open }
    if open then
      for _, d in ipairs(s.details) do
        lines[#lines + 1] = { kind = "spentitem", itemID = d.item, label = d.ch, n = d.n, copper = d.copper,
                              indent = 1 }
      end
    end
  end
  return lines
end

-- The line under an item sold with a known cost (crafted or bought): what one sold for, what one
-- cost ("~" when part of it was estimated) and the profit on one; nil when no sale had a cost. Sold
-- and cost are the totals' shares, rounded, and profit the difference of the two, so 5 sold for 5c
-- that cost 23c read 1c, 5c and -4c.
local function each(copper, k) return math.floor(copper / k + 0.5) end

function UI.CostText(it)
  local k = it.costed or 0
  if k <= 0 then return nil end
  local sold, cost = each(it.costGross, k), each(it.cost, k)
  local values = { sold = Money(sold), cost = Money(cost), profit = UI.Signed(sold - cost) }
  local text
  if it.costEst then
    text = L("each: sold {sold} · cost ~{cost} · profit {profit}", values)
  else
    text = L("each: sold {sold} · cost {cost} · profit {profit}", values)
  end
  local unknown = (it.n or 0) - k
  if unknown > 0 then text = text .. L(" · ") .. L("cost unknown for {n}", { n = unknown }) end
  return text
end

-- A "YYYYMMDD" date as shown (noon, so a clock change can't move the date).
local function dayText(fmt, day)
  return ns.Date(fmt, (_G.time or os.time)({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
    day = tonumber(day:sub(7, 8)), hour = 12 }), true)
end

-- When an Already owned item was picked up, for its row: a date or the first and last one, or that
-- Coffer never saw it arrive. picked is Query's { [session or "none"] = { n, day, start, name } }.
function UI.PickedText(picked)
  local from, to
  for s, p in pairs(picked or {}) do
    if s ~= "none" then
      if not from or p.day < from then from = p.day end
      if not to or p.day > to then to = p.day end
    end
  end
  if not from then return picked and picked.none and L("pickup not seen") or nil end
  if from == to then return L("picked up {date}", { date = dayText(L("%b %d"), from) }) end
  return L("picked up {from} to {to}", { from = dayText(L("%b %d"), from), to = dayText(L("%b %d"), to) })
end

local PICKED_LINES = 5 -- sessions the hover names

-- The same for the hover: each session it was picked up in, newest first, as the Log names them.
local function pickedLines(picked, add)
  local list = {}
  for s, p in pairs(picked or {}) do
    if s ~= "none" then list[#list + 1] = { s = s, p = p } end
  end
  table.sort(list, function(a, b) return a.s > b.s end)
  local function line(text, n) add(n > 1 and text .. " " .. L("×{n}", { n = n }) or text) end
  for i = 1, math.min(#list, PICKED_LINES) do
    local p = list[i].p
    local where = p.name or p.start and ns.StartText(p) or dayText(L("%b %d %Y"), p.day)
    line(L("Picked up in {where}", { where = where }), p.n)
  end
  local more = #list - PICKED_LINES
  if more > 0 then add(Ln("and {n} more session", "and {n} more sessions", more)) end
  if picked and picked.none then line(L("Coffer didn't see this arrive"), picked.none.n) end
end

-- How a craft's material was priced.
local function howText(how)
  local names = { bought = L("bought"), crafted = L("crafted"), free = L("free"), market = L("~market"),
                  unpriced = L("unpriced"), mixed = L("mixed") }
  return names[how] or tostring(how)
end

-- Lines for an item's tooltip after the game's own: when an Already owned item was picked up, each
-- price it sold for, what its last craft
-- used (db.crafts), cost and profit, what is still listed (char's tally; nil: not shown), and the
-- mobs it drops from (Drops.TipLines). nameOf(itemID) gives a material's name; zoneName(z) a
-- zone's name (default UI.ZoneName). Returns { { text, r, g, b } }.
function UI.ItemTip(line, db, char, nameOf, zoneName)
  local out = {}
  local function add(text, r, g, b) out[#out + 1] = { text = text, r = r or 0.8, g = g or 0.8, b = b or 0.8 } end
  pickedLines(line.picked, add)
  local units = {}
  for unit in pairs(line.prices or {}) do units[#units + 1] = unit end
  table.sort(units, function(a, b) return a > b end)
  if #units > 0 then
    local parts = {}
    for i, unit in ipairs(units) do
      local n = line.prices[unit]
      parts[i] = n > 1 and L("{price} ×{n}", { price = Money(unit), n = n }) or Money(unit)
    end
    add(L("Sold for: {list}", { list = table.concat(parts, L(", ")) }))
  end
  local craft = db and db.crafts and db.crafts[line.itemID]
  if craft and #(craft.mats or {}) > 0 then
    local about = {}
    if (craft.n or 1) > 1 then about[#about + 1] = L("made {n}", { n = craft.n }) end
    local others = craft.others or 0  -- other kinds of item the same craft made (Craft.Split)
    if others > 0 then
      about[#about + 1] = Ln("along with {n} other item", "along with {n} other items", others)
    end
    if #about > 0 then
      add(L("One craft ({about}) used:", { about = table.concat(about, L(", ")) }), 1, 0.82, 0)
    else
      add(L("One craft used:"), 1, 0.82, 0)
    end
    for _, m in ipairs(craft.mats) do
      add("  " .. L("{n}× {item} {price} each ({how})", { n = m.n, item = nameOf(m.id) or ("item:" .. m.id),
        price = Money(each(m.copper, math.max(m.n, 1))), how = howText(m.how) }))
    end
  end
  local k = line.costed or 0
  if k > 0 then
    local values = { cost = Money(each(line.cost, k)),
      profit = UI.Signed(each(line.costGross, k) - each(line.cost, k)),
      total = UI.Signed(line.costGross - line.cost) }
    if line.costEst then
      add(L("Cost each ~{cost} · profit {profit} each, {total} total", values), 1, 1, 1)
    else
      add(L("Cost each {cost} · profit {profit} each, {total} total", values), 1, 1, 1)
    end
  end
  if char and (line.listed or 0) > 0 and ns.Tally then
    local lo, hi = ns.Tally.ListedPrice(char, line.itemID)
    if lo then
      if hi ~= lo then
        add(L("Still listed: {n} at {low} to {high}", { n = line.listed, low = Money(lo), high = Money(hi) }))
      else
        add(L("Still listed: {n} at {low}", { n = line.listed, low = Money(lo) }))
      end
    end
  end
  if db and db.drops and ns.Drops then
    for i, text in ipairs(ns.Drops.TipLines(db, line.itemID, zoneName or UI.ZoneName)) do
      if i == 1 then add(text, 1, 0.82, 0) else add(text) end
    end
  end
  return out
end

-- A spending detail line's text: the item (its link, given by the frame) or the label, then
-- "×n · each X" for items with a count. Neither: older spending that recorded no detail.
function UI.SpentItemText(line, itemLabel)
  local text = itemLabel or line.label
  if not text then return "|cff999999" .. L("(no detail)") .. "|r" end
  if line.itemID and (line.n or 0) > 0 then
    if line.n > 1 then
      text = text .. " |cffaaaaaa" .. L("×{n} · each {price}", { n = line.n, price = Money(math.floor(line.copper / line.n)) })
    else
      text = text .. " |cffaaaaaa" .. L("×{n}", { n = line.n })
    end
    text = text .. "|r"
  end
  return text
end

-- Earned total and spent total (both positive copper).
function UI.Totals(view)
  local earned, spent = 0, 0
  for _, r in ipairs(view.earned or {}) do earned = earned + r.copper end
  for _, s in ipairs(view.spent or {}) do spent = spent + s.copper end
  return earned, spent
end

-- 6720 -> "1h 52m"; under an hour -> "5m".
function UI.Duration(sec)
  local m = math.floor((tonumber(sec) or 0) / 60)
  if m < 60 then return L("{n}m", { n = m }) end
  return L("{h}h {m}m", { h = math.floor(m / 60), m = string.format("%02d", m % 60) })
end

local function signed(copper)
  if copper > 0 then return "+" .. Money(copper) end
  return Money(copper)
end
UI.Signed = signed

-- Footer line (active time, cash in, net, gold per hour), and the transfers line (nil when both
-- sides are zero).
function UI.Footer(view)
  local parts = { L("Active {time}", { time = UI.Duration(view.active) }),
                  L("Cash in {cash}", { cash = Money(view.cashIn or 0) }),
                  L("Cash net {net}", { net = signed(view.net or 0) }) }
  if view.perHour then parts[#parts + 1] = L("{rate} / hour", { rate = Money(view.perHour) }) end
  local line = table.concat(parts, L(" · "))
  local tin, tout = view.transfersIn or 0, view.transfersOut or 0
  local transfers
  if tin ~= 0 or tout ~= 0 then
    transfers = L("Transfers: in {tin} / out {tout}", { tin = Money(tin), tout = Money(tout) })
    for _, ch in ipairs({ "warband", "guild" }) do
      local x = view.transfersBy and view.transfersBy[ch]
      if x then
        transfers = transfers .. L(" · ") .. L("{where} in {tin} / out {tout}",
          { where = Labels.Transfer(ch), tin = Money(x[1]), tout = Money(x[2]) })
      end
    end
  end
  return line, transfers
end

-- Cash net with its sign and colour: green above 0, red below.
local function netText(copper)
  if copper > 0 then return "|cff66ff80+" .. Money(copper) .. "|r" end
  if copper < 0 then return "|cffff7366-" .. Money(-copper) .. "|r" end
  return Money(0)
end

-- History's column titles, over the rows UI.HistoryLine makes.
function UI.HistoryHeader()
  return { kind = "header", text = L("Started"), cols = { L("Length"), L("Earned"), L("Cash net"), L("Per hour") } }
end

-- One past session (from Query.Sessions) as a History row: its start, name and character (All
-- characters only) on the left, then length, earned (the Earned card's figure), cash net and gold per
-- hour in columns. The whole line in words is its tip.
function UI.HistoryLine(s, showChar, fmt)
  local extra = {}
  if s.name then extra[#extra + 1] = s.name end
  if showChar then extra[#extra + 1] = s.char end
  local text = s.start and fmt(s.start) or s.startLabel
  if #extra > 0 then text = text .. "  |cff999999" .. table.concat(extra, L(" · ")) .. "|r" end
  return { kind = "history", id = s.id, text = text, tip = UI.SessionLine(s, showChar, fmt),
           cols = { UI.Duration(s.active), UI.Coin(s.earned or 0), netText(s.net or 0),
                    s.perHour and UI.Coin(s.perHour) or "-" } }
end

-- One past session (from Query.Sessions) in words. fmt(start) gives the date text.
function UI.SessionLine(s, showChar, fmt)
  local parts = { s.start and fmt(s.start) or s.startLabel }
  if s.name then parts[#parts + 1] = s.name end
  if showChar then parts[#parts + 1] = s.char end
  parts[#parts + 1] = UI.Duration(s.active)
  parts[#parts + 1] = signed(s.net or 0)
  if s.perHour then parts[#parts + 1] = L("{price}/h", { price = Money(s.perHour) }) end
  return table.concat(parts, L(" · "))
end

-- Lines under a row (items, spending detail, cost lines) never get a bar.
local SUB = { item = true, spentitem = true, detail = true }

-- Bar length and share for each line with money (sub-lines are left alone): frac is copper over
-- the biggest line (the top bar is full), pct its whole-percent share of all lines. Nothing earned
-- gives empty bars, never a division by zero.
function UI.Bars(lines)
  local total, top = 0, 0
  for _, l in ipairs(lines) do
    if not SUB[l.kind] and (l.copper or 0) > 0 then
      total = total + l.copper
      if l.copper > top then top = l.copper end
    end
  end
  for _, l in ipairs(lines) do
    if not SUB[l.kind] then
      local c = l.copper or 0
      if c > 0 and top > 0 then
        l.frac = c / top
        l.pct = math.floor(c * 100 / total + 0.5)
        l.pctText = l.pct > 0 and (l.pct .. "%") or "<1%"
      else
        l.frac, l.pct, l.pctText = 0, 0, ""
      end
    end
  end
  return lines
end

-- The Summary tab's list: Earned and its activities, then Spent and its categories. Each section starts
-- with { kind = "section", key = "earned" or "spent", text, copper = its card's figure, closed }; one
-- whose key is in `closed` shows only that line. Bars and shares are each section's own.
function UI.SummaryLines(view, expanded, closed)
  local out = {}
  local function section(key, text, copper, lines, empty)
    local shut = closed ~= nil and closed[key] == true
    out[#out + 1] = { kind = "section", key = key, text = text, copper = copper, closed = shut }
    if shut then return end
    if #lines == 0 then lines = { { text = empty } } end
    for _, l in ipairs(UI.Bars(lines)) do out[#out + 1] = l end
  end
  local earned, spent = UI.Totals(view)
  section("earned", L("Earned"), earned, UI.Lines(view, expanded), L("Nothing earned yet."))
  section("spent", L("Spent"), spent, UI.SpentLines(view, expanded), L("Nothing spent."))
  return out
end

-- The four cards along the top: earned, spent (both positive), net, per hour (nil when too short).
function UI.Cards(view)
  local earned, spent = UI.Totals(view)
  return { earned = earned, spent = spent, net = view.net or 0, perHour = view.perHour }
end

-- The dim line under the cards: active time, cash in (white: Cash net starts from it, not from
-- Earned), and transfers when there were any.
function UI.SubLine(view)
  local parts = { L("Active {time}", { time = UI.Duration(view.active) }),
                  "|cffffffff" .. L("Cash in {cash}", { cash = Money(view.cashIn or 0) }) .. "|r" }
  local tin, tout = view.transfersIn or 0, view.transfersOut or 0
  if tin ~= 0 or tout ~= 0 then
    parts[#parts + 1] = L("Transfers in {tin} / out {tout}", { tin = Money(tin), tout = Money(tout) })
  end
  if (view.unsoldValue or 0) > 0 then parts[#parts + 1] = L("Unsold ~{value}", { value = Money(view.unsoldValue) }) end
  return table.concat(parts, L(" · "))
end

-- Coin-coloured money for the frame: "1g 05s" with gold/silver/copper letters coloured.
function UI.Coin(copper)
  local text = Money(copper)
  -- The client's own letters (g, s, c in English), each marked first with a control character so no
  -- pass matches a digit or letter inside a colour code added before it; then each is coloured.
  local gold, silver, cop = ns.Format.CoinLetters()
  local function plain(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
  local function mark(letter, code) text = text:gsub("(%d)" .. plain(letter), "%1" .. code) end
  mark(cop, "\1"); mark(silver, "\2"); mark(gold, "\3")
  return (text:gsub("[\1\2\3]", function(code)
    if code == "\1" then return "|cffeda55f" .. cop .. "|r" end
    if code == "\2" then return "|cffc7c7cf" .. silver .. "|r" end
    return "|cffffd700" .. gold .. "|r"
  end))
end

-- Text with a capital first letter, for a channel's name at the start of a row. string.upper only
-- knows ASCII, so the accented Latin and Cyrillic letters the translations use are shifted by hand;
-- a script without capitals is left as it is.
function UI.Capital(text)
  local a, b = text:byte(1, 2)
  if not a then return text end
  if a >= 97 and a <= 122 then return string.char(a - 32) .. text:sub(2) end
  if not b then return text end
  if a == 0xC3 and b >= 0xA0 and b <= 0xBE and b ~= 0xB7 then return "\195" .. string.char(b - 32) .. text:sub(3) end
  if a == 0xD0 and b >= 0xB0 and b <= 0xBF then return "\208" .. string.char(b - 32) .. text:sub(3) end
  if a == 0xD1 and b >= 0x80 and b <= 0x8F then return "\208" .. string.char(b + 32) .. text:sub(3) end
  return text
end

-- An activity's tooltip under its total, as { left, right } rows: where the gold came in, a gap ({}),
-- then what is still unsold with its value, and how much of that has no price.
function UI.OriginTip(line)
  local rows = {}
  for _, c in ipairs(line.channels or {}) do
    -- "-" is a record with no channel (older saved data): never shown.
    if c.ch ~= "-" then rows[#rows + 1] = { UI.Capital(Labels.Channel(c.ch)), UI.Coin(c.copper) } end
  end
  if (line.unsold or 0) > 0 then
    if #rows > 0 then rows[#rows + 1] = {} end
    local priced = (line.unsoldValue or 0) > 0
    rows[#rows + 1] = { L("{n} unsold", { n = line.unsold }), priced and "~" .. UI.Coin(line.unsoldValue) or nil }
    if priced and (line.unpriced or 0) > 0 then rows[#rows + 1] = { L("{n} unpriced", { n = line.unpriced }) } end
  end
  return rows
end

-- The Cash net card's tooltip: the sum as { left, right } pairs, then why Earned less Spent can differ.
function UI.NetTip(view)
  local _, spent = UI.Totals(view)
  local net = view.net or 0
  return {
    { L("Cash in"), UI.Coin(view.cashIn or 0) },
    { L("Spent"), (spent > 0 and "-" or "") .. UI.Coin(spent) },
    { L("Cash net"), (net > 0 and "+" or net < 0 and "-" or "") .. UI.Coin(math.abs(net)) },
  }, L("Cash in is the gold you received, not counting transfers. Earned can be lower: when you sell something you bought or crafted, it counts only the profit. What it cost you counted as Spent when you paid for it.")
end

---------------------------------------------------------------------------------------------------
-- Frame. Everything below runs only after the first /coffer (or compartment click).

UI.SIZE = { w = 560, h = 440, minW = 520, minH = 360 }
local SIZE = UI.SIZE

-- A saved (or missing) window size, kept between the minimum and the screen. When the screen is
-- smaller than the minimum, the screen wins: a window off the edge is worse than a cramped one.
-- minW: a wider minimum width than SIZE.minW (the one the window's tabs need), when known.
function UI.FitSize(w, h, maxW, maxH, minW)
  w, h = math.max(w or SIZE.w, SIZE.minW, minW or 0), math.max(h or SIZE.h, SIZE.minH)
  if maxW then w = math.min(w, maxW) end
  if maxH then h = math.min(h, maxH) end
  return w, h
end

-- Four cards share the width: 12px margins and three 6px gaps.
function UI.CardWidth(width) return math.floor((width - 24 - 18) / 4) end

local ROW_H = 20
local RANGES = { "session", "today", "week", "all" }
local RANGE_W, RANGE_GAP = 78, 4  -- a range button's least width, and the gap after each

local function rangeLabel(key)
  local names = { session = L("Session"), today = L("Today"), week = L("Week"), all = L("All time") }
  return names[key] or tostring(key)
end

-- A tab's label or empty text is a string or a function that returns one: looked up when the window
-- is built, never while the files load.
local function tabText(v)
  if type(v) == "function" then return v() end
  return v
end

-- The window's tabs, left to right. The built-in two have no lines function (Refresh draws them);
-- UI.AddTab appends one whose lines(ctx) returns list lines, so another file can add a tab.
local TABS = {
  { key = "summary", label = function() return L("Summary") end },
  { key = "history", label = function() return L("History") end },
}

-- def = { key, label, lines = function(ctx) -> lines, empty = text shown for no lines }, called at
-- load, before the window is built. label and empty are each a string or a function returning one
-- (a function is called when the window is built, so the text follows the game's language). ctx = { db, char, range, now, sessionID, view, state }: now is set
-- for dates opened from Records (the end of the last date), and a tab passes it on with the range.
-- allTime = true: the tab spans all time, so the cards show All time and the other ranges grey out.
-- A tab may instead carry draw(ctx, panel): the window then hides the list and shows a panel of
-- the tab's own (built the first time the tab shows, on the window's body, where the list sits),
-- and draw returns the text for the line under the cards, or nil to keep the usual one. The
-- panel's FallbackSize() gives its width and height for a layout before the client has sized it.
function UI.AddTab(def)
  TABS[#TABS + 1] = def
end

local function tabIndex(key)
  for i, t in ipairs(TABS) do
    if t.key == key then return i end
  end
end
local REFRESH_DELAY = 0.5
local PAST = 20
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local PCT_W = 38
local COL_GAP = 14  -- between History's columns

-- who: "me", "all" or a char key; tab: the key of one of TABS
local cur = { range = "session", who = "me", tab = "summary", expanded = {} }
UI.state = cur

local function db() return ns.Events and ns.Events.db() end
local function me() return ns.state and ns.state.charKey end

local function uiSaved()
  local d = db()
  if not d then return nil end
  d.ui = d.ui or {}
  return d.ui
end

-- Hides or shows a section of the Summary tab; saved, so it stays that way.
local function toggleSection(key)
  local u = uiSaved()
  if not u then return end
  u.closed = u.closed or {}
  u.closed[key] = not u.closed[key] or nil
end

local function charFilter()
  if cur.who == "all" then return nil end
  if cur.who == "me" then return me() end
  return cur.who
end

local function whoLabel(who)
  if who == "me" then return L("This character") end
  if who == "all" then return L("All characters") end
  return who
end
UI.WhoLabel = whoLabel

local requested = {}  -- itemIDs asked for once; GET_ITEM_INFO_RECEIVED then refreshes the window

local function itemText(id)
  local GetItemInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
  local name, link
  if GetItemInfo then name, link = GetItemInfo(id) end
  if not link and not requested[id] and _G.C_Item and _G.C_Item.RequestLoadItemDataByID then
    requested[id] = true
    _G.C_Item.RequestLoadItemDataByID(id)
  end
  local icon = (_G.C_Item and _G.C_Item.GetItemIconByID and _G.C_Item.GetItemIconByID(id))
    or (_G.GetItemIcon and _G.GetItemIcon(id))
  return link or name or ("item:" .. id), icon
end
UI.ItemText = itemText

local function setTitle(f, text)
  if f.SetTitle then f:SetTitle(text)
  elseif f.TitleText then f.TitleText:SetText(text)
  elseif f.TitleContainer and f.TitleContainer.TitleText then f.TitleContainer.TitleText:SetText(text) end
end

local function placeFrame(f)
  f:ClearAllPoints()
  local u = db() and db().ui
  if u and u.point then
    f:SetPoint(u.point, _G.UIParent, u.relPoint or u.point, u.x or 0, u.y or 0)
  else
    f:SetPoint("CENTER")
  end
end

-- A scrolling list of reused rows. Each row is a status bar (empty for item, history and plain
-- lines) carrying its icon, label, money and percent, so the text always draws over the bar.
local function makeList(parent, name, x, y, right, bottom)
  local scroll = _G.CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", x, y)
  scroll:SetPoint("BOTTOMRIGHT", right, bottom)
  local content = _G.CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)  -- the width follows the scroll frame (Relayout)
  scroll:SetScrollChild(content)
  -- Blizzard's scroll range handler hides the bar (arrows too) while everything fits.
  scroll.scrollBarHideable = true
  local list = { scroll = scroll, content = content, rows = {} }
  -- The scroll frame says its own width once it is laid out; the rows follow it.
  local function follow(_, width)
    if width and width > 0 then
      content:SetWidth(width)
      if list.lines then list:Show(list.lines) end
    end
  end
  if scroll.HookScript then scroll:HookScript("OnSizeChanged", follow) else scroll:SetScript("OnSizeChanged", follow) end

  function list:Row(i)
    local r = self.rows[i]
    if r then return r end
    r = _G.CreateFrame("StatusBar", nil, self.content)
    r:SetHeight(ROW_H - 2)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT", self.content, "RIGHT")
    r:SetStatusBarTexture(BAR_TEXTURE)
    r:SetMinMaxValues(0, 1)
    r:EnableMouse(true)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.hl = r:CreateTexture(nil, "OVERLAY")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r.hl:Hide()
    r.icon = r:CreateTexture(nil, "OVERLAY")
    r.icon:SetSize(ROW_H - 4, ROW_H - 4)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.pct = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.pct:SetJustifyH("RIGHT")
    r.pct:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.pct:SetWidth(PCT_W)
    r.money = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.money:SetJustifyH("RIGHT")
    r.money:SetPoint("RIGHT", r.pct, "LEFT", -4, 0)
    r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r.cols = {}  -- History's columns, made when a line first has them
    r:SetScript("OnMouseUp", function(row, button)
      local line = row.line
      if line and button == "RightButton" and line.menu then
        line.menu(line, row)
      elseif line and line.kind == "history" then
        UI.OpenSession(line.id, "history")
      elseif line and line.kind == "section" then
        toggleSection(line.key)
        UI.Refresh()
      elseif line and (line.kind == "origin" or line.kind == "spent") and line.hasItems then
        cur.expanded[line.key] = not cur.expanded[line.key] or nil
        UI.Refresh()
      elseif line and line.kind == "row" and line.click then
        line.click(line, row)
      end
    end)
    r:SetScript("OnEnter", function(row)
      local line = row.line
      if not line then return end
      if line.kind == "header" then return end
      if line.kind and (line.kind ~= "row" or line.click) then row.hl:Show() end
      if line.kind == "row" or (not line.kind and type(line.tip) == "function") then
        if line.tip then
          local tip = _G.GameTooltip
          tip:SetOwner(row, "ANCHOR_RIGHT")
          line.tip(tip, line)
          tip:Show()
        end
        return
      end
      if line.kind == "history" then
        local tip = _G.GameTooltip
        tip:SetOwner(row, "ANCHOR_RIGHT")
        tip:SetText(line.tip or line.text)
        tip:AddLine(L("Click to inspect the full session."), 0.5, 0.8, 1)
        tip:Show()
        return
      end
      if line.kind == "section" then
        local tip = _G.GameTooltip
        tip:SetOwner(row, "ANCHOR_RIGHT")
        tip:SetText(line.text)
        tip:AddLine(line.closed and L("Click to show this list.") or L("Click to hide this list."), 0.5, 0.8, 1)
        tip:Show()
        return
      end
      local isItem = (line.kind == "item" or line.kind == "spentitem") and line.itemID
      if not (isItem or line.kind == "origin" or line.kind == "spent") then return end
      local tip = _G.GameTooltip
      tip:SetOwner(row, "ANCHOR_RIGHT")
      if isItem then
        if tip.SetItemByID then tip:SetItemByID(line.itemID) else tip:SetHyperlink("item:" .. line.itemID) end
        if line.kind == "item" then
          local d, key = db(), charFilter()
          local char = d and key and d.chars[key]
          for _, l in ipairs(UI.ItemTip(line, d, char, function(id) return (itemText(id)) end)) do
            tip:AddLine(l.text, l.r, l.g, l.b)
          end
        end
      else
        tip:SetText(line.text)
        if line.copper and line.copper ~= 0 then
          local share
          if line.kind == "spent" then
            share = L("({pct}% of spent)", { pct = line.pct or 0 })
          else
            share = L("({pct}% of earned)", { pct = line.pct or 0 })
          end
          tip:AddLine(UI.Coin(line.copper) .. "  |cffaaaaaa" .. share .. "|r", 1, 1, 1)
        end
        local rows = line.kind == "origin" and UI.OriginTip(line) or {}
        if #rows > 0 then tip:AddLine(" ") end
        for _, l in ipairs(rows) do
          if l[2] then
            tip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1)
          else
            tip:AddLine(l[1] or " ", 0.6, 0.6, 0.6)
          end
        end
        if line.hasItems then
          if #rows > 0 then tip:AddLine(" ") end
          tip:AddLine(line.expanded and L("Click to hide the items.") or L("Click to show the items."), 0.5, 0.8, 1)
        end
      end
      tip:Show()
    end)
    r:SetScript("OnLeave", function(row) row.hl:Hide(); _G.GameTooltip:Hide() end)
    self.rows[i] = r
    return r
  end

  -- The columns of a row (History's), made the first time a line has them.
  local function columns(r, n)
    for i = #r.cols + 1, n do
      local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      fs:SetJustifyH("RIGHT")
      fs:SetWordWrap(false)
      r.cols[i] = fs
    end
    return r.cols
  end

  local function textWidth(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    return tonumber(w) or 0
  end

  -- lines: from UI.SummaryLines, history lines { kind = "history", text, cols }
  -- under a { kind = "header", text, cols }: each column as wide as its widest text,
  -- generic rows { kind = "row", text, icon, right, click, tip, sub (indented, small font) } from a
  -- registered tab, or { text } only for an empty list.
  function list:Show(lines)
    self.lines = lines
    local stripe = 0
    local widths, ncols = {}, 0
    for i, line in ipairs(lines) do
      local r = self:Row(i)
      r.line = line
      local kind = line.kind
      local sub = kind == "item" or kind == "spentitem" or kind == "detail" or (kind == "row" and line.sub)
      local left = 4 + (kind == "detail" and 44 or sub and 22 or 0)
      local text, icon = line.text, nil
      local bar = kind == "origin" or kind == "spent"
      r.icon:Hide()
      r.pct:SetText("")
      r.money:SetText("")
      r.label:SetFontObject(sub and "GameFontHighlightSmall" or "GameFontHighlight")
      r.money:SetFontObject(sub and "GameFontHighlightSmall" or "GameFontHighlight")
      if kind == "origin" then
        icon = Labels.Icon(line.key)
        local c = Labels.Color(line.key)
        r:SetStatusBarColor(c[1], c[2], c[3], 0.85)
        if line.hasItems then text = text .. (line.expanded and "  |cff999999-|r" or "  |cff999999+|r") end
      elseif kind == "spent" then
        icon = Labels.Icon(line.cat, true)
        local c = Labels.SPENT_COLOR
        r:SetStatusBarColor(c[1], c[2], c[3], 0.85)
        if line.hasItems then text = text .. (line.expanded and "  |cff999999-|r" or "  |cff999999+|r") end
      elseif kind == "spentitem" then
        local label, itemIcon
        if line.itemID then label, itemIcon = itemText(line.itemID) end
        text, icon = UI.SpentItemText(line, label), itemIcon
      elseif kind == "item" then
        local label, itemIcon = itemText(line.itemID)
        local counts = {}
        if line.n > 0 then counts[#counts + 1] = L("{n} sold", { n = line.n }) end
        if (line.held or 0) > 0 then counts[#counts + 1] = L("{n} held", { n = line.held }) end
        if (line.listed or 0) > 0 then counts[#counts + 1] = L("{n} listed", { n = line.listed }) end
        counts[#counts + 1] = UI.PickedText(line.picked)
        text = label .. " |cffaaaaaa" .. table.concat(counts, L(" · ")) .. "|r"
        icon = itemIcon
      elseif kind == "row" then
        icon = line.icon
      elseif kind == "section" then
        text = text .. (line.closed and "  |cff999999+|r" or "  |cff999999-|r")
      end
      r:SetValue(bar and (line.frac or 0) or 0)
      if bar then
        r.bg:SetColorTexture(0.10, 0.09, 0.07, 0.75)
      elseif kind == "section" then
        r.bg:SetColorTexture(1, 0.82, 0, 0.12)
      elseif kind == "history" or kind == "row" then
        stripe = stripe + 1
        r.bg:SetColorTexture(1, 1, 1, stripe % 2 == 1 and 0.05 or 0)
      else
        r.bg:SetColorTexture(0, 0, 0, 0)
      end
      if icon then
        r.icon:SetTexture(icon)
        r.icon:SetPoint("LEFT", r, "LEFT", left, 0)
        r.icon:Show()
        left = left + ROW_H
      end
      if line.copper then
        if line.copper == 0 and kind == "origin" then
          -- Nothing sold yet: say what is still waiting instead of a bare 0c.
          r.money:SetText((line.unsold or 0) > 0 and ("|cff999999" .. UI.UnsoldText(line) .. "|r") or "")
        else
          r.money:SetText(UI.Coin(line.copper))
        end
        if bar then r.pct:SetText(line.pctText or "") end
      end
      if kind == "row" and line.right then r.money:SetText(line.right) end
      r.label:ClearAllPoints()
      r.label:SetPoint("LEFT", r, "LEFT", left, 0)
      if line.copper or (kind == "row" and line.right) then
        r.label:SetPoint("RIGHT", r.money, "LEFT", -8, 0)
      else
        r.label:SetPoint("RIGHT", r, "RIGHT", -4, 0)
      end
      for _, fs in ipairs(r.cols) do fs:SetText(""); fs:Hide() end
      if line.cols then
        local cols = columns(r, #line.cols)
        local grey = kind == "header"
        for c, t in ipairs(line.cols) do
          cols[c]:SetWidth(0)  -- measured unsized: a set width can cap what some clients report
          cols[c]:SetText(t)
          if grey then cols[c]:SetTextColor(0.6, 0.6, 0.6) else cols[c]:SetTextColor(1, 1, 1) end
          cols[c]:Show()
          widths[c] = math.max(widths[c] or 0, textWidth(cols[c]))
        end
        ncols = math.max(ncols, #line.cols)
        r.label:SetPoint("RIGHT", cols[1], "LEFT", -COL_GAP, 0)
      end
      if kind == nil or kind == "detail" or kind == "header" then r.label:SetTextColor(0.6, 0.6, 0.6)
      elseif kind == "section" then r.label:SetTextColor(1, 0.82, 0)
      else r.label:SetTextColor(1, 1, 1) end
      r.label:SetText(text)
      r:Show()
    end
    -- Columns right to left, each as wide as its widest text, the same on every row.
    for i, line in ipairs(lines) do
      local cols = line.cols and self.rows[i].cols
      if cols then
        for c = ncols, 1, -1 do
          local fs = cols[c]
          if fs then
            fs:ClearAllPoints()
            local width = math.ceil(widths[c] or 0)
            fs:SetWidth(width > 0 and width + 2 or 0)  -- 0: a font not ready yet; unsized, never hidden
            if c == ncols then fs:SetPoint("RIGHT", self.rows[i], "RIGHT", -8, 0)
            else fs:SetPoint("RIGHT", cols[c + 1], "LEFT", -COL_GAP, 0) end
          end
        end
      end
    end
    for i = #lines + 1, #self.rows do
      self.rows[i].line = nil
      self.rows[i]:Hide()
    end
    self.content:SetHeight(math.max(1, #lines * ROW_H))
    -- Also hide the bar ourselves, in case this client's template ignores scrollBarHideable.
    local bar = self.scroll.ScrollBar or _G[(self.scroll:GetName() or "") .. "ScrollBar"]
    if bar then
      if #lines * ROW_H <= self.scroll:GetHeight() then
        bar:Hide()
        self.scroll:SetVerticalScroll(0)
      else
        bar:Show()
      end
    end
  end

  -- After a resize: the rows hang off the content's width, so match it to the scroll frame (the
  -- fallback is the window width less the list's margins, for a frame not laid out yet), then draw
  -- the lines already given again.
  function list:Relayout(fallbackWidth)
    local width = self.scroll:GetWidth()
    if not width or width <= 0 then width = fallbackWidth end
    if width and width > 0 then self.content:SetWidth(width) end
    if self.lines then self:Show(self.lines) end
  end

  return list
end

local function chooseWho(who)
  cur.sessionID, cur.at = nil, nil
  cur.logLimit = nil
  cur.who = who
  local u = uiSaved()
  if u then u.who = who end
  UI.Refresh()
end

local function knownChars()
  local list = {}
  local d = db()
  for key in pairs(d and d.chars or {}) do list[#list + 1] = key end
  table.sort(list)
  return list
end

local function whoChoices()
  local out = { "me", "all" }
  for _, key in ipairs(knownChars()) do out[#out + 1] = key end
  return out
end

local function openWhoMenu(button)
  local MenuUtil = _G.MenuUtil
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(button, function(_, root)
      for _, who in ipairs(whoChoices()) do
        root:CreateRadio(whoLabel(who), function() return cur.who == who end, function() chooseWho(who) end)
      end
    end)
    return
  end
  local choices = whoChoices()
  local nextIdx = 1
  for i, who in ipairs(choices) do
    if who == cur.who then nextIdx = i % #choices + 1 end
  end
  chooseWho(choices[nextIdx])
end

local CARD_ACCENT = {
  earned = { 1, 0.82, 0 }, spent = { 0.85, 0.30, 0.25 }, net = { 0.25, 0.80, 0.40 }, perHour = { 1, 0.82, 0 },
}

-- One summary card: a dark tile with a coloured strip on top, a small label and a big value.
local function makeCard(parent, key, label, x, y, w, h)
  local c = _G.CreateFrame("Frame", nil, parent)
  c:SetPoint("TOPLEFT", x, y)
  c:SetSize(w, h)
  local bg = c:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.06, 0.05, 0.04, 0.85)
  c.strip = c:CreateTexture(nil, "BORDER")
  c.strip:SetPoint("TOPLEFT")
  c.strip:SetPoint("TOPRIGHT")
  c.strip:SetHeight(2)
  local a = CARD_ACCENT[key]
  c.strip:SetColorTexture(a[1], a[2], a[3], 0.9)
  c.label = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  c.label:SetPoint("TOPLEFT", 8, -7)
  c.label:SetText(label)
  c.value = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  c.value:SetPoint("BOTTOMLEFT", 8, 7)
  c.value:SetPoint("RIGHT", -6, 0)
  c.value:SetJustifyH("LEFT")
  c.value:SetWordWrap(false)
  return c
end

-- Opens a past session on the Summary tab; Back returns to the tab it was opened from.
function UI.OpenSession(id, from)
  cur.sessionID, cur.at, cur.tab, cur.expanded, cur.logLimit, cur.from = id, nil, "summary", {}, nil, from
  UI.frame.list.scroll:SetVerticalScroll(0)
  UI.Refresh()
end

-- Opens dates on the Summary tab, the way a session opens: range "today" (one date) or "week" (the
-- seven dates) ending at `now` (the last date's end), titled `label`. Every tab but History and
-- Records shows those dates; Back returns to the tab it was opened from.
function UI.OpenDates(range, now, label, from)
  cur.sessionID, cur.at = nil, { range = range, now = now, label = label }
  cur.tab, cur.expanded, cur.logLimit, cur.from = "summary", {}, nil, from
  UI.frame.list.scroll:SetVerticalScroll(0)
  UI.Refresh()
end

-- A zone's name from the game: an instance's saved name for a negative zone (E.Zone), else the
-- map's; Unknown zone for zone 0 or a place it can't name. `names` is another player's { [instance] = name }:
-- the name that player sent, when this save has none. `fallback` is the text for an unknown zone when
-- it must not be looked up (the probe's lines stay English).
function UI.ZoneName(z, names, fallback)
  local function unknown() return fallback or L("Unknown zone") end
  if type(z) == "number" and z < 0 then
    local own = ns.Events.InstanceName(-z)
    if own then return own end
    local theirs = type(names) == "table" and names[-z]
    if type(theirs) == "string" and theirs ~= "" then return theirs end
    return unknown()
  end
  local cmap = ns.Events.api.C_Map
  if z == 0 or type(cmap) ~= "table" then return unknown() end
  local info = ns.Events.ask(cmap.GetMapInfo, z)
  local name = type(info) == "table" and info.name
  if type(name) == "string" and name ~= "" then return name end
  return unknown()
end

-- A range, a tab or a who choice. History and every all-time tab (Records, Board) ignore an open
-- session or dates, so choosing one closes it, and so does a new range.
local function saveChoice(field, value)
  if field == "range" then
    local def = TABS[tabIndex(cur.tab)]
    if def and def.allTime and not cur.sessionID and not cur.at then return end
  end
  cur.logLimit = nil
  local chosen = field == "tab" and TABS[tabIndex(value)]
  if field == "range" or value == "history" or (chosen and chosen.allTime)
    or (field == "tab" and cur.at and cur.at.tab and cur.at.tab ~= value) then
    cur.sessionID, cur.at = nil, nil
    UI.frame.list.scroll:SetVerticalScroll(0)
  end
  cur[field] = value
  local u = uiSaved()
  if u and not cur.sessionID and not cur.at then u[field] = value end
  UI.Refresh()
end

-- Opens one tab on a range for a look, as Records' Most gold and Biggest AH sale do: like opened dates
-- the picked range stays as it was and Back returns to Records; another tab closes it (it is that
-- tab's look only).
function UI.ShowTab(tab, range, label)
  cur.sessionID, cur.at = nil, { range = range, label = label, tab = tab }
  cur.tab, cur.expanded, cur.logLimit, cur.from = tab, {}, nil, "records"
  UI.frame.list.scroll:SetVerticalScroll(0)
  UI.Refresh()
end

-- A row of plain buttons; the current one stays lit. Their widths and places come from placeRanges.
local function buttonRow(parent, keys, labelOf, field)
  local out = {}
  for i, key in ipairs(keys) do
    local b = _G.CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(RANGE_W, 22)
    b:SetText(labelOf(key))
    b:SetScript("OnClick", function() saveChoice(field, key) end)
    b.value = key
    out[i] = b
  end
  return out
end

-- A button no narrower than minWidth and wide enough for its label, with pad px (24 unless given)
-- around the text. A client that cannot say how wide the label is keeps minWidth.
function UI.FitWidth(button, minWidth, pad)
  local text = button.GetTextWidth and button:GetTextWidth()
  button:SetWidth(math.max(minWidth, (tonumber(text) or 0) + (pad or 24)))
end

-- The bottom tab bar's template, by client (a missing template makes CreateFrame error, so no
-- guessing). Without a known client, plain buttons.
local MAINLINE_TAB, CLASSIC_TAB = "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate"
local function tabTemplate()
  local interface = _G.GetBuildInfo and select(4, _G.GetBuildInfo())
  local client = interface and ns.Report and ns.Report.Client and ns.Report.Client(interface)
  if client == "retail" or client == "forever" then return MAINLINE_TAB end
  if client == "era" or client == "tbc" or client == "mists" then return CLASSIC_TAB end
  return "UIPanelButtonTemplate"
end

-- The classic tab's own OnShow sizes it with padding 0, a floor of 36 on its label part and a cap of
-- its parent's maxTabWidth, else 88 (Era and TBC: Classic/CharacterFrameTemplates.xml; Mists:
-- Cata/CharacterFrameTemplates.xml).
local CLASSIC_FLOOR, CLASSIC_CAP = 36, 88
-- How far the last tab's art reaches past its right edge: the selected tab's end cap sits 8 px out on
-- Retail and Forever; classic art ends at the edge, so 8 covers both.
local TAB_OVERHANG = 8
local TAB_MARGIN = 24

-- Tabs hanging below the frame's bottom edge, named CofferFrameTab<i> so PanelTemplates_* find them.
local function buildTabBar(f)
  local template = tabTemplate()
  local plain = template == "UIPanelButtonTemplate"
  local inset = plain and 12 or 8
  -- On Retail and Forever, PanelTemplates_SetNumTabs anchors each tab after the first TOPLEFT to the
  -- one before's TOPRIGHT, 3 px on; Coffer sets that same anchor, so a tab has one and no conflict.
  local gap = plain and 4 or (template == MAINLINE_TAB and 3 or -16)
  local out = {}
  for i, t in ipairs(TABS) do
    local b = _G.CreateFrame("Button", "CofferFrameTab" .. i, f, template)
    b:SetID(i)
    b:SetText(tabText(t.label))
    if plain then
      b:SetSize(90, 22)
      UI.FitWidth(b, 90)
      b.natural = b:GetWidth()
    end
    if i == 1 then
      b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", inset, plain and -2 or 2)
    elseif template == MAINLINE_TAB then
      b:SetPoint("TOPLEFT", out[i - 1], "TOPRIGHT", gap, 0)
    else
      b:SetPoint("LEFT", out[i - 1], "RIGHT", gap, 0)
    end
    b:SetScript("OnClick", function() saveChoice("tab", t.key) end)
    b.value = t.key
    out[i] = b
  end
  -- The PanelTemplates_* functions work on the tab templates' textures; plain buttons have none.
  f.tabTemplate, f.tabTemplated = template, not plain
  f.tabGap, f.tabInset = gap, inset
  f.tabMinW = 0  -- the width the tabs need; set by sizeTabs on a templated client
  if not plain and _G.PanelTemplates_SetNumTabs then _G.PanelTemplates_SetNumTabs(f, #out) end
  -- The Mainline template sizes a tab again each time it shows, with its parent's tabPadding,
  -- minTabWidth and maxTabWidth: padding 0 and no limits, as sizeTabs sizes it.
  if not plain then f.tabPadding = 0 end
  -- Keep the tabs on screen with the window.
  if f.SetClampRectInsets then f:SetClampRectInsets(0, 0, 0, plain and -22 or -32) end
  return out
end

-- How wide a tab's label is drawn, 0 when the client can't say.
local function labelWidth(b)
  local label = b.GetFontString and b:GetFontString()
  local kind = type(label)
  if kind ~= "table" and kind ~= "userdata" then
    label = b.Text
    kind = type(label)
  end
  local w = (kind == "table" or kind == "userdata") and label.GetStringWidth and label:GetStringWidth()
  return type(w) == "number" and w or 0
end

-- A templated client's tabs never shrink: each is sized at its own width, its label whole, with the
-- arguments the template's own OnShow uses, so the next open (or a display change) sizes it the same.
-- On Retail and Forever that is padding 0 and no limits. A classic tab always gets the 36 floor and
-- a cap of maxTabWidth or 88, so the cap is raised over a label wider than 88. Then f.tabMinW is the
-- width the window needs to hold them: the first tab's inset, the tabs and the gaps (or overlaps)
-- between them, the art past the last one and the margin.
local function sizeTabs(f)
  local tabs, resize = f.tabBar, _G.PanelTemplates_TabResize
  local classic = f.tabTemplate == CLASSIC_TAB
  local cap
  if classic then
    local widest = 0
    for _, b in ipairs(tabs) do widest = math.max(widest, labelWidth(b)) end
    if widest > CLASSIC_CAP then cap = math.ceil(widest) + 2 end
  else
    f.minTabWidth = nil
  end
  f.maxTabWidth = cap
  local need = f.tabInset + f.tabGap * (#tabs - 1) + TAB_OVERHANG + TAB_MARGIN
  for _, b in ipairs(tabs) do
    if resize and classic then
      resize(b, 0, nil, CLASSIC_FLOOR, cap or CLASSIC_CAP)
    elseif resize then
      resize(b, 0)
    end
    need = need + b:GetWidth()
  end
  f.tabMinW = math.ceil(need)
end

-- Plain buttons (a client without a tab template) share the width when they don't fit within the
-- window less 24 px: each is capped at an equal share, and goes back to its own size where they fit
-- again. A templated client's tabs keep their size; the window's minimum width holds them instead.
local function fitTabs(f, width)
  if f.tabTemplated then return end
  local tabs, gap = f.tabBar, f.tabGap
  local n = #tabs
  local natural = gap * (n - 1)
  for _, b in ipairs(tabs) do natural = natural + b.natural end
  local available = width - TAB_MARGIN
  local share = natural > available and math.floor((available - gap * (n - 1)) / n) or nil
  for _, b in ipairs(tabs) do b:SetWidth(share or b.natural) end
end

local function placeCards(f, width)
  local cardW = UI.CardWidth(width)
  local order = { "earned", "spent", "net", "perHour" }
  for i, key in ipairs(order) do
    local c = f.cards[key]
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", 12 + (i - 1) * (cardW + 6), -58)
    c:SetWidth(cardW)
  end
end

-- The window may grow to the screen; where the client cannot say, there is no maximum.
local function screenSize()
  local p = _G.UIParent
  if p and p.GetWidth and p.GetHeight then return p:GetWidth(), p:GetHeight() end
end

local function setBounds(f, minW, maxW, maxH)
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(minW, SIZE.minH, maxW, maxH)
    return
  end
  if f.SetMinResize then f:SetMinResize(minW, SIZE.minH) end
  if f.SetMaxResize and maxW and maxH then f:SetMaxResize(maxW, maxH) end
end

-- The window's narrowest width: SIZE.minW, or wider where its tabs or the buttons along its top need it.
local function minWidth(f)
  return math.max(SIZE.minW, f.tabMinW or 0, f.topMinW or 0)
end
UI.MinWidth = minWidth

-- Sizes the buttons to their labels (never under today's widths) and lays out the top row: the range
-- buttons side by side, or the Back button, the run name's label and box and the Save name button.
-- f.topMinW is the width that row needs for both. Called when the window is built and each time it
-- shows (a label may not have been measurable before).
local function fitButtons(f)
  local x = 12
  for _, b in ipairs(f.tabs) do
    UI.FitWidth(b, RANGE_W)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", x, -28)
    x = x + b:GetWidth() + RANGE_GAP
  end
  -- The character picker is as wide as the wider of its two fixed labels.
  local whoW = 160
  for _, who in ipairs({ "me", "all" }) do
    f.who:SetText(whoLabel(who))
    UI.FitWidth(f.who, 160)
    whoW = math.max(whoW, f.who:GetWidth())
  end
  f.whoW = whoW  -- the button keeps this width whatever character is picked
  f.who:SetText(whoLabel(cur.who))
  f.who:SetWidth(whoW)
  local rangesNeed = x - RANGE_GAP + 8 + whoW + 14
  UI.FitWidth(f.back, 72)
  local labelX = 12 + f.back:GetWidth() + 8
  f.runLabel:ClearAllPoints()
  f.runLabel:SetPoint("TOPLEFT", labelX, -33)
  local nameX = math.max(172, labelX + (tonumber(f.runLabel:GetStringWidth()) or 0) + 8)
  f.runName:ClearAllPoints()
  f.runName:SetPoint("TOPLEFT", nameX, -28)
  UI.FitWidth(f.saveName, 104)
  f.saveName:ClearAllPoints()
  f.saveName:SetPoint("LEFT", f.runName, "RIGHT", 8, 0)
  if rawget(f, "report") then UI.FitWidth(f.report, 110, 12) end  -- made after the first call
  f.topMinW = math.ceil(math.max(rangesNeed, nameX + 190 + 8 + f.saveName:GetWidth() + 14))
end

-- Measures a templated client's tabs, sets the narrowest width a drag stops at, and widens a window
-- already narrower than that (a saved size, a reset), the screen still winning. Called when the
-- window is built and each time it shows, never from OnSizeChanged (a width set there resizes the
-- window again). Returns true when it widened the window.
local function holdTabs(f)
  fitButtons(f)
  if f.tabTemplated then sizeTabs(f) end
  local minW = minWidth(f)
  local maxW, maxH = screenSize()
  setBounds(f, minW, maxW, maxH)
  local width = f:GetWidth()
  if width >= minW then return false end
  local fit = UI.FitSize(width, f:GetHeight(), maxW, maxH, minW)
  if fit <= width then return false end
  f:SetWidth(fit)
  return true
end

local function settingsAvailable()
  return ns.Options ~= nil and ns.Options.Available() == true
end

-- A click on the minimap button or the addon compartment: right-click opens settings where there
-- is a page, anything else toggles the window.
function UI.Click(button)
  if button == "RightButton" and settingsAvailable() then ns.Options.Open() else UI.Toggle() end
end

local function saveFrame(f)
  local point, _, relPoint, x, y = f:GetPoint()
  local u = uiSaved()
  if u then u.point, u.relPoint, u.x, u.y = point, relPoint, x, y end
  return u
end

local function build()
  local tpl = _G.ButtonFrameTemplate_HidePortrait and "ButtonFrameTemplate" or "BasicFrameTemplateWithInset"
  local f = _G.CreateFrame("Frame", "CofferFrame", _G.UIParent, tpl)
  UI.frame = f
  if tpl == "ButtonFrameTemplate" then
    _G.ButtonFrameTemplate_HidePortrait(f)
    if _G.ButtonFrameTemplate_HideButtonBar then _G.ButtonFrameTemplate_HideButtonBar(f) end
  end
  local maxW, maxH = screenSize()
  local u = uiSaved()
  f:SetSize(UI.FitSize(u and u.w, u and u.h, maxW, maxH))
  setBounds(f, SIZE.minW, maxW, maxH)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  local function drop()
    f:StopMovingOrSizing()
    saveFrame(f)
  end
  f:SetScript("OnDragStop", drop)
  setTitle(f, "Coffer")
  placeFrame(f)
  table.insert(_G.UISpecialFrames, "CofferFrame")
  -- The template's close button hides through HideUIPanel, which does nothing for addon frames in
  -- combat. Hide the frame directly so the X works at any time (Escape already does).
  local close = f.CloseButton or _G.CofferFrameCloseButton
  if close then close:SetScript("OnClick", function() f:Hide() end) end

  -- The gear opens the settings page; Refresh hides it where there is no page.
  local gear = _G.CreateFrame("Button", nil, f)
  gear:SetSize(20, 20)
  if close then gear:SetPoint("RIGHT", close, "LEFT", -2, 0) else gear:SetPoint("TOPRIGHT", -28, -4) end
  gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
  gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  gear:SetScript("OnClick", function() if ns.Options then ns.Options.Open() end end)
  gear:SetScript("OnEnter", function(self)
    _G.GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    _G.GameTooltip:SetText(L("Settings"))
    _G.GameTooltip:Show()
  end)
  gear:SetScript("OnLeave", function() _G.GameTooltip:Hide() end)
  f.gear = gear

  -- Range buttons and the character picker along the top.
  f.tabs = buttonRow(f, RANGES, rangeLabel, "range")
  local who = _G.CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  who:SetSize(160, 22)
  who:SetPoint("TOPRIGHT", -14, -28)
  who:SetScript("OnClick", function(self) openWhoMenu(self) end)
  f.who = who

  f.runLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.runLabel:SetPoint("TOPLEFT", 92, -33)
  f.runLabel:SetText(L("Run name"))
  local name = _G.CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  name:SetSize(190, 22)
  name:SetPoint("TOPLEFT", 172, -28)
  name:SetAutoFocus(false)
  name:SetMaxLetters(24)
  name:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    UI.Refresh()
  end)
  local save = _G.CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  save:SetSize(104, 22)
  save:SetPoint("LEFT", name, "RIGHT", 8, 0)
  save:SetText(L("Save name"))
  local function saveName()
    local run = db().sessions[cur.sessionID]
    if not run then return end
    local label = name:GetText():gsub("[|%c]", ""):match("^%s*(.-)%s*$")
    run.name = label ~= "" and label or nil
    name:ClearFocus()
    UI.Refresh()
  end
  save:SetScript("OnClick", saveName)
  name:SetScript("OnEnterPressed", saveName)
  f.runName, f.saveName = name, save
  -- Leaves an open session for the history list.
  f.back = _G.CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.back:SetSize(72, 22)
  f.back:SetPoint("TOPLEFT", 12, -28)
  f.back:SetText(L("< Back"))
  f.back:SetScript("OnClick", function()
    local from = cur.from or "history"
    cur.from = nil
    saveChoice("tab", from)
  end)

  -- Content sits on its own frame above the template's Inset: a child frame (the Inset) draws over
  -- every region of its parent, so text created on f itself would be hidden behind the Inset's Bg.
  local body = _G.CreateFrame("Frame", nil, f)
  body:SetAllPoints(f)
  body:SetFrameLevel((f.Inset or f):GetFrameLevel() + 1)
  f.body = body
  -- The gear and the resize grip go above the template's border and title bar too. Those sit far
  -- above the body (level 4 in game, under a close button at 510), so take the close button's level.
  local top = body:GetFrameLevel() + 2
  if close and close.GetFrameLevel and close:GetFrameLevel() > top then top = close:GetFrameLevel() end
  gear:SetFrameLevel(top)

  -- Summary cards.
  f.cards = {}
  for _, c in ipairs({ { "earned", L("EARNED") }, { "spent", L("SPENT") }, { "net", L("CASH NET") }, { "perHour", L("PER HOUR") } }) do
    f.cards[c[1]] = makeCard(body, c[1], c[2], 0, -58, 1, 46)
  end
  -- Hover Cash net for its sum. A frame that takes the mouse keeps the drag too, so pass it on.
  local net = f.cards.net
  net:EnableMouse(true)
  net:RegisterForDrag("LeftButton")
  net:SetScript("OnDragStart", function() f:StartMoving() end)
  net:SetScript("OnDragStop", drop)
  net:SetScript("OnEnter", function(self)
    if not f.view then return end
    local tip = _G.GameTooltip
    local sums, why = UI.NetTip(f.view)
    tip:SetOwner(self, "ANCHOR_BOTTOM")
    tip:SetText(L("Cash net"))
    for _, l in ipairs(sums) do tip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1) end
    tip:AddLine(why, 0.7, 0.7, 0.7, true)
    tip:Show()
  end)
  net:SetScript("OnLeave", function() _G.GameTooltip:Hide() end)
  f.sub = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.sub:SetPoint("TOPLEFT", 14, -110)
  f.sub:SetPoint("RIGHT", -14, 0)
  f.sub:SetJustifyH("LEFT")

  -- The tabs sit along the bottom edge; they all share the one list. Templated tabs set the window's
  -- narrowest width, which may widen it, so the cards are placed after.
  f.tabBar = buildTabBar(f)
  holdTabs(f)
  fitTabs(f, f:GetWidth())
  placeCards(f, f:GetWidth())
  local line = body:CreateTexture(nil, "ARTWORK")
  line:SetPoint("TOPLEFT", 12, -122)
  line:SetPoint("TOPRIGHT", -12, -122)
  line:SetHeight(1)
  line:SetColorTexture(1, 0.82, 0, 0.25)
  f.list = makeList(body, "CofferListScroll", 12, -128, -36, 32)
  f.panels = {}  -- a tab with its own panel (def.draw) keeps it here, by key
  local report = _G.CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
  report:SetSize(110, 18)
  report:SetPoint("BOTTOMRIGHT", -24, 12)
  report:SetText(L("Report a problem"))
  UI.FitWidth(report, 110, 12)  -- an 18-px-high button, so less padding than the others
  report:SetScript("OnClick", function() ns.Events.ReportProblem() end)
  f.report = report

  -- Resize from the bottom-right corner; the size is saved with the position when the mouse is let go.
  local grip = _G.CreateFrame("Button", nil, f)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetFrameLevel(top)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    f:StopMovingOrSizing()
    local saved = saveFrame(f)
    if saved then saved.w, saved.h = f:GetWidth(), f:GetHeight() end
  end)
  f.grip = grip
  local function layout(width)
    placeCards(f, width)
    fitTabs(f, width)
    f.list:Relayout(width - 48)
  end
  f:SetScript("OnSizeChanged", function(_, width) layout(width) end)
  f.list:Relayout(f:GetWidth() - 48)

  -- Refresh while shown, throttled.
  local pending = false
  local function schedule()
    if pending or not f:IsShown() then return end
    pending = true
    _G.C_Timer.After(REFRESH_DELAY, function()
      pending = false
      if f:IsShown() then UI.Refresh() end
    end)
  end
  f:RegisterEvent("PLAYER_MONEY")
  f:RegisterEvent("BAG_UPDATE_DELAYED")
  f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  f:SetScript("OnEvent", schedule)
  -- Each open measures the tabs again (their labels may not have been drawn when they were built),
  -- widening the window where they need it.
  f:SetScript("OnShow", function()
    if holdTabs(f) then layout(f:GetWidth()) end
    UI.Refresh()
  end)
  -- The window is built shown, so its OnShow first runs at the next open: measure once more a frame
  -- from now, after it has been drawn.
  if _G.C_Timer and _G.C_Timer.After then
    _G.C_Timer.After(0, function()
      if f:IsShown() and holdTabs(f) then layout(f:GetWidth()) end
    end)
  end
  return f
end

local function dateText(t)
  return ns.Date(L("%b %d %H:%M"), t)
end

local function setCard(card, text, r, g, b)
  card.value:SetText(text)
  card.value:SetTextColor(r or 1, g or 1, b or 1)
end

function UI.Refresh()
  local f = UI.frame
  if not (f and f:IsShown()) then return end
  local d = db()
  if not d then return end
  if settingsAvailable() then f.gear:Show() else f.gear:Hide() end
  local char = charFilter()
  if not tabIndex(cur.tab) then cur.tab = "summary" end  -- a saved tab no tab has (Earned and Spent)
  local run = d.sessions[cur.sessionID]
  local def = TABS[tabIndex(cur.tab)]
  -- Dates opened from Records, else a tab spanning all time (Records), else the range picked.
  local at = not run and cur.at or nil
  local range = (at and at.range) or (def.allTime and not run and "all") or cur.range
  local now = at and at.now
  local v = ns.Query.View(d, { range = range, char = char, sessionID = cur.sessionID, now = now,
                               price = ns.Prices and ns.Prices.Value })
  if at then
    setTitle(f, L("Coffer · {label} · {who}",
      { label = at.label, who = char and (char:match("^[^-]+") or char) or whoLabel("all") }))
    f.runLabel:Hide()
    f.runName:ClearFocus()
    f.runName:Hide()
    f.saveName:Hide()
    f.back:Show()
    f.who:Hide()
  elseif run then
    setTitle(f, L("Coffer · {label} · {who}", { label = ns.StartText(run), who = run.char }))
    f.runLabel:Show()
    if not f.runName:HasFocus() then f.runName:SetText(run.name or "") end
    f.runName:Show()
    f.saveName:Show()
    f.back:Show()
    f.who:Hide()
  else
    setTitle(f, "Coffer")
    f.runLabel:Hide()
    f.runName:ClearFocus()
    f.runName:Hide()
    f.saveName:Hide()
    f.back:Hide()
    f.who:Show()
  end

  for _, b in ipairs(f.tabs) do
    if run or at then b:Hide() else b:Show() end
    if b.value == range then b:LockHighlight() else b:UnlockHighlight() end  -- lit = the range shown
    -- A tab spanning all time (Records): the other ranges don't apply, so they are greyed.
    if def.allTime and b.value ~= "all" then b:Disable() else b:Enable() end
  end
  if f.tabTemplated and _G.PanelTemplates_SetTab then
    _G.PanelTemplates_SetTab(f, tabIndex(cur.tab))
  else
    for _, b in ipairs(f.tabBar) do
      if b.value == cur.tab then b:LockHighlight() else b:UnlockHighlight() end
    end
  end
  f.who:SetText(whoLabel(cur.who))
  f.who:SetWidth(f.whoW or 160)

  f.view = v
  local c = UI.Cards(v)
  setCard(f.cards.earned, UI.Coin(c.earned))
  setCard(f.cards.spent, UI.Coin(c.spent), 1, 0.6, 0.55)
  local net = f.cards.net
  if c.net > 0 then
    setCard(net, "+" .. UI.Coin(c.net), 0.4, 1, 0.5)
    net.strip:SetColorTexture(0.25, 0.80, 0.40, 0.9)
  elseif c.net < 0 then
    setCard(net, "-" .. UI.Coin(-c.net), 1, 0.45, 0.4)
    net.strip:SetColorTexture(0.85, 0.30, 0.25, 0.9)
  else
    setCard(net, UI.Coin(0))
    net.strip:SetColorTexture(0.5, 0.5, 0.5, 0.9)
  end
  if c.perHour then setCard(f.cards.perHour, UI.Coin(c.perHour)) else setCard(f.cards.perHour, L("n/a"), 0.5, 0.5, 0.5) end
  f.sub:SetText(v.sharedArchive and L("Older shared days appear only under All characters.") or UI.SubLine(v))

  local lines
  local ctx = { db = d, char = char, range = range, now = now, sessionID = cur.sessionID, view = v, state = cur }

  for key, p in pairs(f.panels) do
    if key ~= def.key then p:Hide() end
  end
  if def.draw then
    local panel = f.panels[def.key]
    if not panel then
      panel = _G.CreateFrame("Frame", nil, f.body)
      panel:SetPoint("TOPLEFT", 12, -128)
      panel:SetPoint("BOTTOMRIGHT", -12, 32)
      panel.emptyText = tabText(def.empty)
      -- Its width and height before the first layout, when a client can report 0: the window's
      -- (which the body fills, and which has a size of its own) less the insets above.
      panel.FallbackSize = function() return f:GetWidth() - 24, f:GetHeight() - 160 end
      f.panels[def.key] = panel
    end
    f.list.scroll:Hide()
    panel:Show()
    local text = def.draw(ctx, panel)
    if text ~= nil then f.sub:SetText(text) end
    return
  end
  f.list.scroll:Show()
  if def.lines then
    lines = def.lines(ctx)
    if #lines == 0 then lines = { { text = tabText(def.empty) or "" } } end
  elseif cur.tab == "history" then
    lines = {}
    for _, s in ipairs(ns.Query.Sessions(d, char, PAST, range, now)) do
      local run = d.sessions[s.id]
      s.name, s.startLabel = run.name, run.startLabel
      lines[#lines + 1] = UI.HistoryLine(s, char == nil, dateText)
    end
    if #lines == 0 then lines = { { text = L("No sessions yet.") } } else table.insert(lines, 1, UI.HistoryHeader()) end
  else
    lines = UI.SummaryLines(v, cur.expanded, d.ui and d.ui.closed)
  end
  f.list:Show(lines)
end

function UI.Toggle()
  if not db() then return end
  local f = UI.frame
  if not f then
    local u = uiSaved()
    cur.range = u and u.range or cur.range
    cur.who = u and u.who or cur.who
    cur.tab = u and u.tab or cur.tab
    f = build()
    f:Show()
    UI.Refresh()
    return
  end
  if f:IsShown() then f:Hide() else f:Show() end
end

-- /coffer reset ui: the saved table is already cleared; put the window back.
function UI.Reset()
  cur.sessionID, cur.at = nil, nil
  cur.range, cur.who, cur.tab, cur.expanded = "session", "me", "summary", {}
  if UI.frame then
    local maxW, maxH = screenSize()
    UI.frame:SetSize(UI.FitSize(nil, nil, maxW, maxH, minWidth(UI.frame)))
    placeFrame(UI.frame)
    UI.Refresh()
  end
end

-- Addon compartment (TOC: AddonCompartmentFunc).
function _G.Coffer_OnCompartmentClick(_, button) UI.Click(button) end

-- Minimap button tooltip for a view: { left, right } pairs, the best-paying activity last.
function UI.ButtonLines(view)
  local c = UI.Cards(view)
  local out = {
    { L("Earned"), UI.Coin(c.earned) },
    { L("Cash net"), (c.net > 0 and "+" or c.net < 0 and "-" or "") .. UI.Coin(math.abs(c.net)) },
    { L("Per hour"), c.perHour and UI.Coin(c.perHour) or L("n/a") },
  }
  local top = mergeRows(view.earned)[1]
  if top and top.copper > 0 then
    out[#out + 1] = { L("Best: {origin}", { origin = Labels.Origin(top.origin) }), UI.Coin(top.copper) }
  end
  if (view.unsoldValue or 0) > 0 then out[#out + 1] = { L("Unsold (est.)"), "~" .. UI.Coin(view.unsoldValue) } end
  return out
end

local BUTTON_ICON = "Interface\\AddOns\\Coffer\\Media\\icon"

-- The minimap button, through LibDataBroker + LibDBIcon (embedded), so it sits with the other
-- addon buttons and in any broker display (Titan Panel). Its position and hidden flag live in
-- CofferDB.minimap. Called once the saved variables are loaded.
function UI.SetupMinimap()
  local LibStub = _G.LibStub
  local d = db()
  if not (LibStub and d) or UI.broker then return end
  local LDB, Icon = LibStub("LibDataBroker-1.1", true), LibStub("LibDBIcon-1.0", true)
  if not (LDB and Icon) then return end
  d.minimap = d.minimap or {}
  UI.broker = LDB:NewDataObject("Coffer", {
    type = "launcher",
    label = "Coffer",
    icon = BUTTON_ICON,
    OnClick = function(_, button) UI.Click(button) end,
    OnTooltipShow = function(tip)
      tip:AddLine("Coffer")
      local data = db()
      if data and ns.Query then
        tip:AddLine(L("This session"), 1, 0.82, 0)
        local v = ns.Query.View(data, { range = "session", char = me(), price = ns.Prices and ns.Prices.Value })
        for _, l in ipairs(UI.ButtonLines(v)) do tip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1) end
      end
      tip:AddLine(settingsAvailable() and L("Click to open or close the window. Right-click for settings.")
                  or L("Click to open or close the window."), 0.5, 0.8, 1)
    end,
  })
  Icon:Register("Coffer", UI.broker, d.minimap)
  UI.icon = Icon
end

-- /coffer minimap: show or hide the button. Returns true when it is now shown, nil when there is
-- no button (libraries missing).
function UI.ToggleMinimapButton()
  local shown = UI.MinimapShown()
  if shown == nil then return nil end
  return UI.SetMinimapShown(not shown)
end

-- true when the button is shown, false when hidden, nil when there is no button.
function UI.MinimapShown()
  local d = db()
  if not (d and d.minimap and UI.icon) then return nil end
  return not d.minimap.hide
end

-- Show or hide the button and save the choice. Returns the new state (nil with no button).
function UI.SetMinimapShown(shown)
  local d = db()
  if not (d and d.minimap and UI.icon) then return nil end
  d.minimap.hide = (not shown) or nil
  if d.minimap.hide then UI.icon:Hide("Coffer") else UI.icon:Show("Coffer") end
  return UI.MinimapShown()
end

-- A character's records were deleted: if the window shows it, go back to "This character",
-- and leave a session that no longer exists.
function UI.ForgetCharacter(key)
  local d = db()
  if cur.who == key then cur.who, cur.at = "me", nil end
  if d and d.ui and d.ui.who == key then d.ui.who = "me" end
  if cur.sessionID and not (d and d.sessions[cur.sessionID]) then cur.sessionID = nil end
  UI.Refresh()
end
