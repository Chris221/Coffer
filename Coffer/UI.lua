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
  mail = "Mail", other = "Other",
}
-- Channels under an earned row. The other-income row's channels are spending categories seen
-- with positive money: deposits back with an AH sale, outbid refunds.
Labels.channels = {
  vendor = "vendor", ah = "AH", coin = "coin", reward = "reward", mail = "mail", trade = "trade",
  other = "other", ahdeposit = "deposits back", ahbuy = "AH refunds",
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
      m = { origin = row.origin, copper = 0, unsold = 0, hasEst = false, hasTallied = false,
            chs = {}, chOrder = {}, its = {}, items = {}, first = i }
      byOrigin[row.origin] = m
      order[#order + 1] = m
    end
    m.copper = m.copper + (row.copper or 0)
    m.unsold = m.unsold + (row.unsold or 0)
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
      t.copper = t.copper + (it.copper or 0)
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
    if row.unsold > 0 then note = (note and note .. " · " or "") .. row.unsold .. " unsold" end
    local open = expanded[key] == true
    lines[#lines + 1] = { kind = "origin", key = key, text = text, indent = 0, copper = row.copper,
                          note = note, expanded = open, hasItems = #row.items > 0 }
    if open then
      for _, it in ipairs(row.items) do
        lines[#lines + 1] = { kind = "item", itemID = it.itemID, n = it.n, text = "item:" .. it.itemID,
                              indent = 1, copper = it.copper }
      end
    end
  end
  return lines
end

-- Spent column: { kind = "spent", cat, text, indent = 0, copper } per category.
function UI.SpentLines(view)
  local lines = {}
  for _, s in ipairs(view.spent or {}) do
    lines[#lines + 1] = { kind = "spent", cat = s.cat, text = Labels.Spent(s.cat), indent = 0, copper = s.copper }
  end
  return lines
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
    .. " · Net " .. signed(view.net or 0)
  if view.perHour then line = line .. " · " .. Money(view.perHour) .. " / hour" end
  local tin, tout = view.transfersIn or 0, view.transfersOut or 0
  local transfers
  if tin ~= 0 or tout ~= 0 then
    transfers = "Transfers: in " .. Money(tin) .. " / out " .. Money(tout)
  end
  return line, transfers
end

-- One past session (from Query.Sessions). fmt(start) gives the date text.
function UI.SessionLine(s, showChar, fmt)
  local parts = { fmt(s.start) }
  if showChar then parts[#parts + 1] = s.char end
  parts[#parts + 1] = UI.Duration(s.active)
  parts[#parts + 1] = signed(s.net or 0)
  if s.perHour then parts[#parts + 1] = Money(s.perHour) .. "/h" end
  return table.concat(parts, " · ")
end

-- Bar length and share for each line with money (item lines are left alone): frac is copper over
-- the biggest line (the top bar is full), pct its whole-percent share of all lines. Nothing earned
-- gives empty bars, never a division by zero.
function UI.Bars(lines)
  local total, top = 0, 0
  for _, l in ipairs(lines) do
    if l.kind ~= "item" and (l.copper or 0) > 0 then
      total = total + l.copper
      if l.copper > top then top = l.copper end
    end
  end
  for _, l in ipairs(lines) do
    if l.kind ~= "item" then
      local c = l.copper or 0
      if c > 0 and top > 0 then
        l.frac = c / top
        l.pct = math.floor(c * 100 / total + 0.5)
      else
        l.frac, l.pct = 0, 0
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

local W, H = 760, 460
local ROW_H = 16
local RANGES = { { "session", "Session" }, { "today", "Today" }, { "week", "Week" }, { "all", "All time" } }
local REFRESH_DELAY = 0.5
local PAST = 20

local cur = { range = "session", who = "me", expanded = {} }  -- who: "me", "all" or a char key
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

-- A scrolling list whose rows are buttons with label / money / note font strings, reused.
local function makeList(parent, name, x, y, w, h, cols)
  local scroll = _G.CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", x, y)
  scroll:SetSize(w, h)
  local content = _G.CreateFrame("Frame", nil, scroll)
  content:SetSize(w, h)
  scroll:SetScrollChild(content)
  local list = { scroll = scroll, content = content, rows = {}, w = w, cols = cols }

  function list:Row(i)
    local r = self.rows[i]
    if r then return r end
    r = _G.CreateFrame("Button", nil, self.content)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT", self.content, "RIGHT")
    r:RegisterForClicks("LeftButtonUp")
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW_H - 2, ROW_H - 2)
    r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r.money = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.money:SetJustifyH("RIGHT")
    r.money:SetPoint("RIGHT", r, "LEFT", self.cols.money, 0)
    r.money:SetWidth(80)
    if self.cols.note then
      r.note = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      r.note:SetJustifyH("LEFT")
      r.note:SetWordWrap(false)
      r.note:SetPoint("LEFT", r, "LEFT", self.cols.money + 6, 0)
      r.note:SetPoint("RIGHT", r, "RIGHT")
    end
    r:SetScript("OnClick", function(btn)
      local line = btn.line
      if line and line.kind == "origin" and line.hasItems then
        cur.expanded[line.key] = not cur.expanded[line.key] or nil
        UI.Refresh()
      end
    end)
    r:SetScript("OnEnter", function(btn)
      local line = btn.line
      if not (line and (line.kind == "item" or line.kind == "origin")) then return end
      local tip = _G.GameTooltip
      tip:SetOwner(btn, "ANCHOR_RIGHT")
      if line.kind == "item" then
        if tip.SetItemByID then tip:SetItemByID(line.itemID) else tip:SetHyperlink("item:" .. line.itemID) end
      else
        -- The whole activity line, in case the row is too narrow for it.
        tip:SetText(line.text)
        if line.copper and line.copper ~= 0 then tip:AddLine(UI.Coin(line.copper), 1, 1, 1) end
        if line.note then tip:AddLine(line.note, 0.7, 0.7, 0.7, true) end
        if line.hasItems then tip:AddLine("Click to show the items.", 0.5, 0.8, 1) end
      end
      tip:Show()
    end)
    r:SetScript("OnLeave", function() _G.GameTooltip:Hide() end)
    self.rows[i] = r
    return r
  end

  -- lines: { text, indent, copper, kind, ... } as from UI.Lines / SpentLines, or { text } only.
  function list:Show(lines)
    for i, line in ipairs(lines) do
      local r = self:Row(i)
      r.line = line
      local indent = 4 + (line.indent or 0) * 14
      local text = line.text
      r.icon:Hide()
      if line.kind == "item" then
        local label, icon = itemText(line.itemID)
        text = label .. " ×" .. tostring(line.n or 0)
        if icon then
          r.icon:SetTexture(icon)
          r.icon:SetPoint("LEFT", r, "LEFT", indent, 0)
          r.icon:Show()
          indent = indent + ROW_H
        end
      elseif line.kind == "origin" then
        text = (line.hasItems and (line.expanded and "- " or "+ ") or "   ") .. text
      end
      r.label:ClearAllPoints()
      r.label:SetPoint("LEFT", r, "LEFT", indent, 0)
      if line.copper then
        r.label:SetPoint("RIGHT", r, "LEFT", self.cols.money - 82, 0)
        r.money:SetText((line.copper ~= 0 or line.kind ~= "origin") and UI.Coin(line.copper) or "")
      else
        r.label:SetPoint("RIGHT", r, "RIGHT")
        r.money:SetText("")
      end
      r.label:SetText(text)
      if r.note then r.note:SetText(line.note or "") end
      r:Show()
    end
    for i = #lines + 1, #self.rows do
      self.rows[i].line = nil
      self.rows[i]:Hide()
    end
    self.content:SetHeight(math.max(1, #lines * ROW_H))
  end

  return list
end

local function chooseWho(who)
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

local function build()
  local tpl = _G.ButtonFrameTemplate_HidePortrait and "ButtonFrameTemplate" or "BasicFrameTemplateWithInset"
  local f = _G.CreateFrame("Frame", "CofferFrame", _G.UIParent, tpl)
  UI.frame = f
  if tpl == "ButtonFrameTemplate" then
    _G.ButtonFrameTemplate_HidePortrait(f)
    if _G.ButtonFrameTemplate_HideButtonBar then _G.ButtonFrameTemplate_HideButtonBar(f) end
  end
  f:SetSize(W, H)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    local u = uiSaved()
    if u then u.point, u.relPoint, u.x, u.y = point, relPoint, x, y end
  end)
  setTitle(f, "Coffer")
  placeFrame(f)
  table.insert(_G.UISpecialFrames, "CofferFrame")
  -- The template's close button hides through HideUIPanel, which does nothing for addon frames in
  -- combat. Hide the frame directly so the X works at any time (Escape already does).
  local close = f.CloseButton or _G.CofferFrameCloseButton
  if close then close:SetScript("OnClick", function() f:Hide() end) end

  -- Range buttons along the top.
  f.tabs = {}
  for i, r in ipairs(RANGES) do
    local b = _G.CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(88, 22)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 92, -28)
    b:SetText(r[2])
    b:SetScript("OnClick", function()
      cur.range = r[1]
      local u = uiSaved()
      if u then u.range = r[1] end
      UI.Refresh()
    end)
    b.range = r[1]
    f.tabs[i] = b
  end

  local who = _G.CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  who:SetSize(170, 22)
  who:SetPoint("TOPRIGHT", -14, -28)
  who:SetScript("OnClick", function(self) openWhoMenu(self) end)
  f.who = who

  -- Content sits on its own frame above the template's Inset: a child frame (the Inset) draws over
  -- every region of its parent, so text created on f itself would be hidden behind the Inset's Bg.
  local body = _G.CreateFrame("Frame", nil, f)
  body:SetAllPoints(f)
  body:SetFrameLevel((f.Inset or f):GetFrameLevel() + 1)
  f.body = body

  -- Column headers and lists.
  f.earnedHead = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.earnedHead:SetPoint("TOPLEFT", 16, -60)
  f.spentHead = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.spentHead:SetPoint("TOPLEFT", 534, -60)
  f.earned = makeList(body, "CofferEarnedScroll", 12, -78, 484, 214, { money = 270, note = true })
  f.spent = makeList(body, "CofferSpentScroll", 530, -78, 194, 214, { money = 190 })

  f.footer = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.footer:SetPoint("TOPLEFT", 16, -300)
  f.transfers = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.transfers:SetPoint("TOPLEFT", 16, -318)

  f.pastHead = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.pastHead:SetPoint("TOPLEFT", 16, -336)
  f.pastHead:SetText("Past sessions")
  f.past = makeList(body, "CofferPastScroll", 12, -352, 712, 92, { money = 0 })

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
  f:SetScript("OnShow", function() UI.Refresh() end)
  return f
end

local function dateText(t)
  local fn = _G.date or os.date
  return fn("%b %d %H:%M", t)
end

function UI.Refresh()
  local f = UI.frame
  if not (f and f:IsShown()) then return end
  local d = db()
  if not d then return end
  local char = charFilter()
  local v = ns.Query.View(d, { range = cur.range, char = char })

  for _, b in ipairs(f.tabs) do
    if b.range == cur.range then b:Disable() else b:Enable() end  -- disabled = the current tab
  end
  f.who:SetText(whoLabel(cur.who))

  local earned, spent = UI.Totals(v)
  f.earnedHead:SetText("EARNED  " .. UI.Coin(earned))
  f.spentHead:SetText("SPENT  " .. UI.Coin(spent))
  local earnedLines = UI.Lines(v, cur.expanded)
  if #earnedLines == 0 then earnedLines = { { text = "Nothing earned yet." } } end
  f.earned:Show(earnedLines)
  local spentLines = UI.SpentLines(v)
  if #spentLines == 0 then spentLines = { { text = "Nothing spent." } } end
  f.spent:Show(spentLines)

  local line, transfers = UI.Footer(v)
  f.footer:SetText(line)
  f.transfers:SetText(transfers or "")

  local past = {}
  for _, s in ipairs(ns.Query.Sessions(d, char, PAST)) do
    past[#past + 1] = { text = UI.SessionLine(s, char == nil, dateText) }
  end
  if #past == 0 then past[1] = { text = "No sessions yet." } end
  f.past:Show(past)
end

function UI.Toggle()
  if not db() then return end
  local f = UI.frame
  if not f then
    local u = uiSaved()
    cur.range = u and u.range or cur.range
    cur.who = u and u.who or cur.who
    f = build()
    f:Show()
    UI.Refresh()
    return
  end
  if f:IsShown() then f:Hide() else f:Show() end
end

-- /coffer reset ui: the saved table is already cleared; put the window back.
function UI.Reset()
  cur.range, cur.who, cur.expanded = "session", "me", {}
  if UI.frame then
    placeFrame(UI.frame)
    UI.Refresh()
  end
end

-- Addon compartment (TOC: AddonCompartmentFunc).
function _G.Coffer_OnCompartmentClick() UI.Toggle() end
