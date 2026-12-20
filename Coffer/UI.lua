local _, ns = ...

-- The Coffer window: labels and display lines (pure, tested), then the frame (built on first
-- open, never at load). Reads saved data only through ns.Query. No pcall around Coffer's own code:
-- errors reach the game's error handler (and Snag).

local UI = {}
ns.UI = UI
local Labels = {}
ns.Labels = Labels

Labels.origins = {
  herbing = "Herbing", mining = "Mining", skinning = "Skinning", fishing = "Fishing",
  mob = "Mob drops", container = "Chests & containers", quest = "Quests", bought = "Flipping",
  crafted = "Crafted", trade = "Trades", mail = "Mail", loot = "Looted coin", unknown = "Already owned",
  income = "Other income", gear = "Gear resold",
}
Labels.spent = {
  vendorbuy = "Vendor purchases", repair = "Repairs", ahdeposit = "AH deposits", ahbuy = "AH purchases",
  postage = "Postage", cod = "COD paid", training = "Training", flight = "Flights", trade = "Trades",
  mail = "Mail", other = "Other", transmog = "Transmog", barber = "Barber", reforge = "Reforging",
  token = "WoW Token", craftorder = "Crafting orders",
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
  mob = I .. "INV_Sword_04", container = I .. "INV_Box_01", quest = I .. "INV_Scroll_03",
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
  ["spent:other"] = FALLBACK_ICON,
}
-- Bar colour per activity ({r, g, b}); spending bars share one muted red.
Labels.colors = {
  herbing = { 0.28, 0.62, 0.28 }, mining = { 0.55, 0.45, 0.35 }, skinning = { 0.62, 0.42, 0.24 },
  fishing = { 0.24, 0.48, 0.72 }, mob = { 0.70, 0.24, 0.20 }, container = { 0.60, 0.50, 0.25 },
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
  local text = Labels.origins[origin] or tostring(origin)
  if estimated then text = text .. " (estimated)" end
  return text
end

function Labels.Spent(cat) return Labels.spent[cat] or tostring(cat) end
function Labels.Channel(ch) return Labels.channels[ch] or tostring(ch) end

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
  local text = (row.unsold or 0) .. " unsold"
  if (row.unsoldValue or 0) > 0 then text = text .. " ~" .. Money(row.unsoldValue) end
  return text
end

-- Earned column. One line per activity: { kind = "origin", key = origin, text, indent = 0, copper,
-- note = "(AH 8g 10s, vendor 2g 15s) · 4 unsold" or nil, expanded, hasItems }. When the key is in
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
      text = text .. (row.hasTallied and " (some est.)" or " (est.)")
    end
    local parts = {}
    for _, c in ipairs(row.channels) do
      -- "-" is a record with no channel (older saved data): never shown.
      if c.ch ~= "-" then parts[#parts + 1] = Labels.Channel(c.ch) .. " " .. Money(c.copper) end
    end
    local note = #parts > 0 and "(" .. table.concat(parts, ", ") .. ")" or nil
    if row.unsold > 0 then
      local u = UI.UnsoldText(row)
      if row.unpriced > 0 and (row.unsoldValue or 0) > 0 then u = u .. " (" .. row.unpriced .. " unpriced)" end
      note = (note and note .. " · " or "") .. u
    end
    local open = expanded[key] == true
    lines[#lines + 1] = { kind = "origin", key = key, text = text, indent = 0, copper = row.copper,
                          note = note, expanded = open, hasItems = #row.items > 0,
                          unsold = row.unsold, unsoldValue = row.unsoldValue }
    if open then
      for _, it in ipairs(row.items) do
        lines[#lines + 1] = { kind = "item", itemID = it.itemID, n = it.n, text = "item:" .. it.itemID,
                              indent = 1, copper = it.copper, held = it.held, listed = it.listed,
                              costed = it.costed, cost = it.cost, costGross = it.costGross, costEst = it.costEst,
                              prices = it.prices }
        local cost = UI.CostText(it)
        if cost then lines[#lines + 1] = { kind = "detail", indent = 2, text = cost } end
      end
    end
  end
  return lines
end

-- Spent column: { kind = "spent", cat, key = "spent:<cat>", text, indent = 0, copper, hasItems,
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
  local text = "each: sold " .. Money(sold) .. " · cost " .. (it.costEst and "~" or "")
    .. Money(cost) .. " · profit " .. UI.Signed(sold - cost)
  local unknown = (it.n or 0) - k
  if unknown > 0 then text = text .. " · cost unknown for " .. unknown end
  return text
end

local HOW = { bought = "bought", crafted = "crafted", free = "free", market = "~market", unpriced = "unpriced",
              mixed = "mixed" }

-- Lines for an item's tooltip after the game's own: each price it sold for, what its last craft
-- used (db.crafts), cost and profit, what is still listed (char's tally; nil: not shown), and the
-- mobs it drops from (Drops.TipLines). nameOf(itemID) gives a material's name; zoneName(z) a
-- zone's name (default UI.ZoneName). Returns { { text, r, g, b } }.
function UI.ItemTip(line, db, char, nameOf, zoneName)
  local out = {}
  local function add(text, r, g, b) out[#out + 1] = { text = text, r = r or 0.8, g = g or 0.8, b = b or 0.8 } end
  local units = {}
  for unit in pairs(line.prices or {}) do units[#units + 1] = unit end
  table.sort(units, function(a, b) return a > b end)
  if #units > 0 then
    local parts = {}
    for i, unit in ipairs(units) do
      local n = line.prices[unit]
      parts[i] = Money(unit) .. (n > 1 and (" ×" .. n) or "")
    end
    add("Sold for: " .. table.concat(parts, ", "))
  end
  local craft = db and db.crafts and db.crafts[line.itemID]
  if craft and #(craft.mats or {}) > 0 then
    local about = {}
    if (craft.n or 1) > 1 then about[#about + 1] = "made " .. craft.n end
    local others = craft.others or 0  -- other kinds of item the same craft made (Craft.Split)
    if others > 0 then
      about[#about + 1] = "along with " .. others .. (others == 1 and " other item" or " other items")
    end
    add("One craft" .. (#about > 0 and (" (" .. table.concat(about, ", ") .. ")") or "") .. " used:", 1, 0.82, 0)
    for _, m in ipairs(craft.mats) do
      add("  " .. m.n .. "× " .. (nameOf(m.id) or ("item:" .. m.id)) .. " "
        .. Money(each(m.copper, math.max(m.n, 1))) .. " each (" .. (HOW[m.how] or tostring(m.how)) .. ")")
    end
  end
  local k = line.costed or 0
  if k > 0 then
    add("Cost each " .. (line.costEst and "~" or "") .. Money(each(line.cost, k)) .. " · profit "
      .. UI.Signed(each(line.costGross, k) - each(line.cost, k))
      .. " each, " .. UI.Signed(line.costGross - line.cost) .. " total", 1, 1, 1)
  end
  if char and (line.listed or 0) > 0 and ns.Tally then
    local lo, hi = ns.Tally.ListedPrice(char, line.itemID)
    if lo then
      add("Still listed: " .. line.listed .. " at " .. Money(lo) .. (hi ~= lo and (" to " .. Money(hi)) or ""))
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
  if not text then return "|cff999999(no detail)|r" end
  if line.itemID and (line.n or 0) > 0 then
    text = text .. " |cffaaaaaa×" .. line.n
    if line.n > 1 then text = text .. " · each " .. Money(math.floor(line.copper / line.n)) end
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
  if m < 60 then return m .. "m" end
  return string.format("%dh %02dm", math.floor(m / 60), m % 60)
end

local function signed(copper)
  if copper > 0 then return "+" .. Money(copper) end
  return Money(copper)
end
UI.Signed = signed

-- Footer line (active time, cash in, net, gold per hour), and the transfers line (nil when both
-- sides are zero).
function UI.Footer(view)
  local line = "Active " .. UI.Duration(view.active) .. " · Cash in " .. Money(view.cashIn or 0)
    .. " · Cash net " .. signed(view.net or 0)
  if view.perHour then line = line .. " · " .. Money(view.perHour) .. " / hour" end
  local tin, tout = view.transfersIn or 0, view.transfersOut or 0
  local transfers
  if tin ~= 0 or tout ~= 0 then
    transfers = "Transfers: in " .. Money(tin) .. " / out " .. Money(tout)
    for _, ch in ipairs({ "warband", "guild" }) do
      local x = view.transfersBy and view.transfersBy[ch]
      if x then
        transfers = transfers .. " · " .. Labels.transfers[ch] .. " in " .. Money(x[1])
          .. " / out " .. Money(x[2])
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
  return { kind = "header", text = "Started", cols = { "Length", "Earned", "Cash net", "Per hour" } }
end

-- One past session (from Query.Sessions) as a History row: its start, name and character (All
-- characters only) on the left, then length, earned (the Earned card's figure), cash net and gold per
-- hour in columns. The whole line in words is its tip.
function UI.HistoryLine(s, showChar, fmt)
  local extra = {}
  if s.name then extra[#extra + 1] = s.name end
  if showChar then extra[#extra + 1] = s.char end
  local text = s.start and fmt(s.start) or s.startLabel
  if #extra > 0 then text = text .. "  |cff999999" .. table.concat(extra, " · ") .. "|r" end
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
  if s.perHour then parts[#parts + 1] = Money(s.perHour) .. "/h" end
  return table.concat(parts, " · ")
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

-- The four cards along the top: earned, spent (both positive), net, per hour (nil when too short).
function UI.Cards(view)
  local earned, spent = UI.Totals(view)
  return { earned = earned, spent = spent, net = view.net or 0, perHour = view.perHour }
end

-- The dim line under the cards: active time, cash in, and transfers when there were any.
function UI.SubLine(view)
  local line = "Active " .. UI.Duration(view.active) .. " · Cash in " .. Money(view.cashIn or 0)
  local tin, tout = view.transfersIn or 0, view.transfersOut or 0
  if tin ~= 0 or tout ~= 0 then
    line = line .. " · Transfers in " .. Money(tin) .. " / out " .. Money(tout)
  end
  if (view.unsoldValue or 0) > 0 then line = line .. " · Unsold ~" .. Money(view.unsoldValue) end
  return line
end

-- Coin-coloured money for the frame: "1g 05s" with gold/silver/copper letters coloured.
function UI.Coin(copper)
  local text = Money(copper)
  -- Copper first, gold last, so no pass matches a digit inside a colour code added before it.
  text = text:gsub("(%d)c", "%1|cffeda55fc|r"):gsub("(%d)s", "%1|cffc7c7cfs|r"):gsub("(%d)g", "%1|cffffd700g|r")
  return text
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
local RANGES = { { "session", "Session" }, { "today", "Today" }, { "week", "Week" }, { "all", "All time" } }
-- The window's tabs, left to right. The built-in three have no lines function (Refresh draws them);
-- UI.AddTab appends one whose lines(ctx) returns list lines, so another file can add a tab.
local TABS = {
  { key = "earned", label = "Earned" }, { key = "spent", label = "Spent" }, { key = "history", label = "History" },
}

-- def = { key, label, lines = function(ctx) -> lines, empty = text shown for no lines }, called at
-- load, before the window is built. ctx = { db, char, range, now, sessionID, view, state }: now is set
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
local cur = { range = "session", who = "me", tab = "earned", expanded = {} }
UI.state = cur

local function db() return ns.Events and ns.Events.db() end
local function me() return ns.state and ns.state.charKey end

local function uiSaved()
  local d = db()
  if not d then return nil end
  d.ui = d.ui or {}
  return d.ui
end

local function charFilter()
  if cur.who == "all" then return nil end
  if cur.who == "me" then return me() end
  return cur.who
end

local function whoLabel(who)
  if who == "me" then return "This character" end
  if who == "all" then return "All characters" end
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
        tip:AddLine("Click to inspect the full session.", 0.5, 0.8, 1)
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
          local of = line.kind == "spent" and "spent" or "earned"
          tip:AddLine(UI.Coin(line.copper) .. "  |cffaaaaaa(" .. (line.pct or 0) .. "% of " .. of .. ")|r", 1, 1, 1)
        end
        if line.note then tip:AddLine(line.note, 0.7, 0.7, 0.7, true) end
        if line.hasItems then
          tip:AddLine(line.expanded and "Click to hide the items." or "Click to show the items.", 0.5, 0.8, 1)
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

  -- lines: from UI.Lines / SpentLines (after UI.Bars), history lines { kind = "history", text, cols }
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
        if line.n > 0 then counts[#counts + 1] = line.n .. " sold" end
        if (line.held or 0) > 0 then counts[#counts + 1] = line.held .. " held" end
        if (line.listed or 0) > 0 then counts[#counts + 1] = line.listed .. " listed" end
        text = label .. " |cffaaaaaa" .. table.concat(counts, " · ") .. "|r"
        icon = itemIcon
      elseif kind == "row" then
        icon = line.icon
      end
      r:SetValue(bar and (line.frac or 0) or 0)
      if bar then
        r.bg:SetColorTexture(0.10, 0.09, 0.07, 0.75)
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
      if kind == nil or kind == "detail" or kind == "header" then r.label:SetTextColor(0.6, 0.6, 0.6) else r.label:SetTextColor(1, 1, 1) end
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

-- Opens a past session on the Earned tab; Back returns to the tab it was opened from.
function UI.OpenSession(id, from)
  cur.sessionID, cur.at, cur.tab, cur.expanded, cur.logLimit, cur.from = id, nil, "earned", {}, nil, from
  UI.frame.list.scroll:SetVerticalScroll(0)
  UI.Refresh()
end

-- Opens dates on the Earned tab, the way a session opens: range "today" (one date) or "week" (the
-- seven dates) ending at `now` (the last date's end), titled `label`. Every tab but History and
-- Records shows those dates; Back returns to the tab it was opened from.
function UI.OpenDates(range, now, label, from)
  cur.sessionID, cur.at = nil, { range = range, now = now, label = label }
  cur.tab, cur.expanded, cur.logLimit, cur.from = "earned", {}, nil, from
  UI.frame.list.scroll:SetVerticalScroll(0)
  UI.Refresh()
end

-- A zone's name from the game: an instance's saved name for a negative zone (E.Zone), else the
-- map's; Unknown zone for zone 0 or a place it can't name. `names` is another player's { [instance] = name }:
-- the name that player sent, when this save has none.
function UI.ZoneName(z, names)
  if type(z) == "number" and z < 0 then
    local own = ns.Events.InstanceName(-z)
    if own then return own end
    local theirs = type(names) == "table" and names[-z]
    if type(theirs) == "string" and theirs ~= "" then return theirs end
    return "Unknown zone"
  end
  local cmap = ns.Events.api.C_Map
  if z == 0 or type(cmap) ~= "table" then return "Unknown zone" end
  local info = ns.Events.ask(cmap.GetMapInfo, z)
  local name = type(info) == "table" and info.name
  if type(name) == "string" and name ~= "" then return name end
  return "Unknown zone"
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

-- A row of plain buttons; the current one stays lit.
local function buttonRow(parent, items, x, y, w, field)
  local out = {}
  for i, it in ipairs(items) do
    local b = _G.CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetPoint("TOPLEFT", x + (i - 1) * (w + 4), y)
    b:SetText(it[2])
    b:SetScript("OnClick", function() saveChoice(field, it[1]) end)
    b.value = it[1]
    out[i] = b
  end
  return out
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
    b:SetText(t.label)
    if plain then
      b:SetSize(90, 22)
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

-- The window's narrowest width: SIZE.minW, or wider where its tabs need it.
local function minWidth(f)
  return math.max(SIZE.minW, f.tabMinW or 0)
end

-- Measures a templated client's tabs, sets the narrowest width a drag stops at, and widens a window
-- already narrower than that (a saved size, a reset), the screen still winning. Called when the
-- window is built and each time it shows, never from OnSizeChanged (a width set there resizes the
-- window again). Returns true when it widened the window.
local function holdTabs(f)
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
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    saveFrame(self)
  end)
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
    _G.GameTooltip:SetText("Settings")
    _G.GameTooltip:Show()
  end)
  gear:SetScript("OnLeave", function() _G.GameTooltip:Hide() end)
  f.gear = gear

  -- Range buttons and the character picker along the top.
  f.tabs = buttonRow(f, RANGES, 12, -28, 78, "range")
  local who = _G.CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  who:SetSize(160, 22)
  who:SetPoint("TOPRIGHT", -14, -28)
  who:SetScript("OnClick", function(self) openWhoMenu(self) end)
  f.who = who

  f.runLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.runLabel:SetPoint("TOPLEFT", 92, -33)
  f.runLabel:SetText("Run name")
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
  save:SetText("Save name")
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
  f.back:SetText("< Back")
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
  for _, c in ipairs({ { "earned", "EARNED" }, { "spent", "SPENT" }, { "net", "CASH NET" }, { "perHour", "PER HOUR" } }) do
    f.cards[c[1]] = makeCard(body, c[1], c[2], 0, -58, 1, 46)
  end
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
  report:SetText("Report a problem")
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
  return ns.Date("%b %d %H:%M", t)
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
  if not tabIndex(cur.tab) then cur.tab = "earned" end  -- a saved tab no tab has
  local run = d.sessions[cur.sessionID]
  local def = TABS[tabIndex(cur.tab)]
  -- Dates opened from Records, else a tab spanning all time (Records), else the range picked.
  local at = not run and cur.at or nil
  local range = (at and at.range) or (def.allTime and not run and "all") or cur.range
  local now = at and at.now
  local v = ns.Query.View(d, { range = range, char = char, sessionID = cur.sessionID, now = now,
                               price = ns.Prices and ns.Prices.Value })
  if at then
    setTitle(f, "Coffer · " .. at.label .. " · " .. (char and (char:match("^[^-]+") or char) or "All characters"))
    f.runLabel:Hide()
    f.runName:ClearFocus()
    f.runName:Hide()
    f.saveName:Hide()
    f.back:Show()
    f.who:Hide()
  elseif run then
    setTitle(f, "Coffer · " .. ns.StartText(run) .. " · " .. run.char)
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
  if c.perHour then setCard(f.cards.perHour, UI.Coin(c.perHour)) else setCard(f.cards.perHour, "n/a", 0.5, 0.5, 0.5) end
  f.sub:SetText(v.sharedArchive and "Older shared days appear only under All characters." or UI.SubLine(v))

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
      panel.emptyText = def.empty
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
    if #lines == 0 then lines = { { text = def.empty or "" } } end
  elseif cur.tab == "spent" then
    lines = UI.Bars(UI.SpentLines(v, cur.expanded))
    if #lines == 0 then lines = { { text = "Nothing spent." } } end
  elseif cur.tab == "history" then
    lines = {}
    for _, s in ipairs(ns.Query.Sessions(d, char, PAST, range, now)) do
      local run = d.sessions[s.id]
      s.name, s.startLabel = run.name, run.startLabel
      lines[#lines + 1] = UI.HistoryLine(s, char == nil, dateText)
    end
    if #lines == 0 then lines = { { text = "No sessions yet." } } else table.insert(lines, 1, UI.HistoryHeader()) end
  else
    lines = UI.Bars(UI.Lines(v, cur.expanded))
    if #lines == 0 then lines = { { text = "Nothing earned yet." } } end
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
  cur.range, cur.who, cur.tab, cur.expanded = "session", "me", "earned", {}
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
    { "Earned", UI.Coin(c.earned) },
    { "Cash net", (c.net > 0 and "+" or c.net < 0 and "-" or "") .. UI.Coin(math.abs(c.net)) },
    { "Per hour", c.perHour and UI.Coin(c.perHour) or "n/a" },
  }
  local top = mergeRows(view.earned)[1]
  if top and top.copper > 0 then out[#out + 1] = { "Best: " .. Labels.Origin(top.origin), UI.Coin(top.copper) } end
  if (view.unsoldValue or 0) > 0 then out[#out + 1] = { "Unsold (est.)", "~" .. UI.Coin(view.unsoldValue) } end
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
        tip:AddLine("This session", 1, 0.82, 0)
        local v = ns.Query.View(data, { range = "session", char = me(), price = ns.Prices and ns.Prices.Value })
        for _, l in ipairs(UI.ButtonLines(v)) do tip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1) end
      end
      tip:AddLine(settingsAvailable() and "Click to open or close the window. Right-click for settings."
                  or "Click to open or close the window.", 0.5, 0.8, 1)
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
