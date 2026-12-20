local _, ns = ...

-- The Log tab (every gold change of the last 30 days) and the chooser that files an entry under
-- another activity or category. The chooser is also UI.OpenMenu, which other tabs use for a list of
-- choices. The window's own code stays in UI.lua; this file adds a tab to it.

local UI, Labels, Log = ns.UI, ns.Labels, ns.Log
local L = ns.L

local PAGE = 200
local WHITE = "|cffffffff"
local GREY, GOLD, BLUE, GREEN, RED = "|cff999999", "|cffffd100", "|cff66ccff", "|cff66ff80", "|cffff7366"

local function dateOf(fmt, t)
  return ns.Date(fmt, t)  -- the clock chosen in settings
end

-- A date with no time of day, on this computer's calendar: never moved by the realm clock.
local function localDate(fmt, t)
  local realm = ns.clock.realm
  ns.clock.realm = false
  local ok, text = pcall(ns.Date, fmt, t)
  ns.clock.realm = realm
  if not ok then error(text, 0) end
  return text
end

local function itemName(id)
  return (UI.ItemText(id))
end

-- What a key of Log.Targets reads as.
local function keyLabel(key)
  if key == "transfer" then return L("Transfer") end
  if key == "income" then return L("Other income") end
  if key:sub(1, 6) == "spent:" then return Labels.Spent(key:sub(7)) end
  if key:sub(-1) == "*" then return Labels.Origin(key:sub(1, -2), true) end
  return Labels.Origin(key)
end

local function icon(ev)
  if ev.item then return (select(2, UI.ItemText(ev.item))) end
  if ev.cat == "transfer" or not ev.o and ev.d > 0 then return Labels.Icon("income") end
  if ev.d < 0 then return Labels.Icon(ev.cat, true) end
  return Labels.Icon(ev.o)
end

local function right(ev)
  if ev.cat == "transfer" then
    return GREY .. (ev.d < 0 and "-" .. UI.Coin(-ev.d) or "+" .. UI.Coin(ev.d)) .. "|r"
  end
  if ev.d < 0 then return RED .. "-" .. UI.Coin(-ev.d) .. "|r" end
  return GREEN .. "+" .. UI.Coin(ev.d) .. "|r"
end

local function signed(copper)
  return copper < 0 and "-" .. UI.Coin(-copper) or UI.Coin(copper)
end

-- Where a sale's items were picked up: the session's name or start, or the day once it was folded.
local function pickup(db, ev)
  local run = db.sessions[ev.s]
  local where
  if run then
    where = run.name or ns.StartText(run)
  else
    local day = ev.day or (db.sessionDay and db.sessionDay[ev.s] or ""):match("^(%d+):")
    if day and #day == 8 then
      local t = (_G.time or os.time)({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                                       day = tonumber(day:sub(7, 8)), hour = 12 })
      where = localDate(L("%b %d %Y"), t)  -- a local date, not a time: never on the realm clock
    end
  end
  return L("Picked up in {where}", { where = where or L("an earlier session") })
    .. (ev.c and L(" on {character}", { character = ev.c }) or "")
    .. (type(ev.z) == "number" and L(", in {zone}", { zone = UI.ZoneName(ev.z) }) or "")
    .. (type(ev.m) == "number" and db.mobs and db.mobs[ev.m] and db.mobs[ev.m].name
        and L(", from {mob}", { mob = db.mobs[ev.m].name }) or "")
end

local function tip(db, ev, fixable)
  return function(tooltip)
    tooltip:SetText(dateOf(L("%b %d %Y %H:%M"), ev.t))
    if ev.coins then
      tooltip:AddLine(L("{n} coins, {from} - {to}", { n = ev.coins, from = dateOf("%H:%M", ev.t),
        to = dateOf("%H:%M", ev.tLast or ev.t) }), 1, 1, 1)
    end
    if ev.item and ev.d > 0 and (ev.cat == "vendor" or ev.cat == "ah") then
      if ev.s then
        tooltip:AddLine(pickup(db, ev), 1, 1, 1)
      else
        tooltip:AddLine(L("Coffer didn't see where these came from"), 0.7, 0.7, 0.7, true)
      end
    end
    if ev.est then tooltip:AddLine(L("Coffer guessed this activity from the item's type"), 0.7, 0.7, 0.7, true) end
    if ev.cost then
      tooltip:AddLine(L("Cost {cost}, profit {profit}", { cost = UI.Coin(ev.cost),
        profit = signed(ev.profit or (ev.d - ev.cost)) }), 1, 1, 1)
    end
    if ev.fx then
      tooltip:AddLine(L("You moved this from {where}. Pick that again to undo.",
        { where = keyLabel(Log.OriginalKey(ev)) }), 0.4, 0.8, 1, true)
    end
    if fixable then tooltip:AddLine(L("Click to file it elsewhere."), 0.5, 0.8, 1) end
  end
end

-- The chooser: a Coffer-drawn frame, built on first use and shared by every list of choices. Each
-- button holds the item it shows.
local BUTTON_H, MENU_W = 22, 240
local menu

local function pick(button)
  local item = button.item
  menu:Hide()
  if item and item.pick then item.pick() end
  UI.Refresh()
end

local function build()
  local m = _G.CreateFrame("Frame", "CofferFixMenu", _G.UIParent)
  m:SetFrameStrata("DIALOG")
  m:SetWidth(MENU_W)
  m:SetClampedToScreen(true)
  m:EnableMouse(true)
  m.bg = m:CreateTexture(nil, "BACKGROUND")
  m.bg:SetAllPoints()
  m.bg:SetColorTexture(0.05, 0.05, 0.07, 0.96)
  m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  m.title:SetPoint("TOPLEFT", 8, -8)
  m.title:SetPoint("TOPRIGHT", -8, -8)
  m.title:SetJustifyH("LEFT")
  m.title:SetWordWrap(false)
  m.buttons = {}
  -- A click anywhere else closes it: a transparent button over the screen, just below the chooser.
  m.catcher = _G.CreateFrame("Button", nil, _G.UIParent)
  m.catcher:SetFrameStrata("DIALOG")
  m.catcher:SetAllPoints(_G.UIParent)
  m.catcher:RegisterForClicks("AnyUp")
  m.catcher:SetScript("OnClick", function() m:Hide() end)
  m.catcher:Hide()
  m:SetScript("OnShow", function()
    m.catcher:SetFrameLevel(m:GetFrameLevel() - 1)
    m.catcher:Show()
  end)
  m:SetScript("OnHide", function() m.catcher:Hide() end)
  m:Hide()
  -- Escape closes menus before windows, so it closes only the chooser where the client has UIMenus.
  local list = _G.UIMenus or _G.UISpecialFrames
  if list then table.insert(list, "CofferFixMenu") end
  if UI.frame and UI.frame.HookScript then
    UI.frame:HookScript("OnHide", function() m:Hide() end)
  end
  return m
end

local function button(i)
  local b = menu.buttons[i]
  if b then return b end
  b = _G.CreateFrame("Button", nil, menu, "UIPanelButtonTemplate")
  b:SetHeight(BUTTON_H - 2)
  b:SetPoint("TOPLEFT", 6, -(26 + (i - 1) * BUTTON_H))
  b:SetPoint("RIGHT", menu, "RIGHT", -6, 0)
  b:SetScript("OnClick", function() pick(b) end)
  menu.buttons[i] = b
  return b
end

-- A list of choices under a row: items = { { text, current, pick = function() end } }. The current
-- one is gold; a click closes the list, runs that item's pick and refreshes the window. A click
-- anywhere else, Escape or closing the window closes it.
function UI.OpenMenu(row, title, items)
  if not menu then
    menu = build()
    UI.FixMenu = menu
  end
  menu.title:SetText(title)
  for i, item in ipairs(items) do
    local b = button(i)
    b.item = item
    b:SetText((item.current and GOLD or WHITE) .. item.text .. "|r")
    b:Show()
  end
  for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
  menu:SetHeight(34 + #items * BUTTON_H)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, 0)
  menu:SetFrameLevel(math.max(UI.frame:GetFrameLevel(), 510) + 100)  -- over everything in the window
  menu:Show()
end

-- The Log's chooser for one entry: where it can be filed, Coffer's own choice marked.
function UI.OpenFixMenu(ev, row)
  local db = ns.Events.db()
  local keys = db and Log.Targets(db, ev)
  if not keys then return end
  local current, original = Log.Current(ev), Log.OriginalKey(ev)
  local items = {}
  for i, key in ipairs(keys) do
    local text = keyLabel(key)
    if key == original then text = L("{label} (Coffer's)", { label = text }) end
    items[i] = { text = text, current = key == current, pick = function() Log.Fix(ns.Events.db(), ev, key) end }
  end
  UI.OpenMenu(row, Log.Text(ev, itemName), items)
end

local function lines(ctx)
  local db, state = ctx.db, ctx.state
  local day = ctx.range == "session" or ctx.range == "today"
  local entries = Log.Entries(db, { range = ctx.range, char = ctx.char, sessionID = ctx.sessionID, now = ctx.now })
  local limit = state.logLimit or PAGE
  local out = {}
  for i = 1, math.min(#entries, limit) do
    local ev = entries[i]
    local text = GREY .. (day and dateOf("%H:%M", ev.t) or dateOf(L("%b %d %H:%M"), ev.t)) .. "|r"
    if ev.fx then text = text .. " " .. BLUE .. "*|r" end
    text = text .. "  " .. Log.Text(ev, itemName)
    if ctx.char == nil then
      local who = Log.Char(db, ev)
      if who then text = text .. "  " .. GREY .. who:match("^[^-]+") .. "|r" end
    end
    local line = { kind = "row", text = text, icon = icon(ev), right = right(ev) }
    if Log.Targets(db, ev) then
      line.click = function(_, row) UI.OpenFixMenu(ev, row) end
    end
    line.tip = tip(db, ev, line.click ~= nil)
    out[#out + 1] = line
  end
  if #entries > limit then
    out[#out + 1] = { kind = "row", text = L("Show {n} more", { n = PAGE }), click = function()
      state.logLimit = limit + PAGE
      UI.Refresh()
    end }
  end
  return out
end

UI.AddTab({ key = "log", label = function() return L("Log") end,
            empty = function() return L("No gold changes in this range.") end, lines = lines })
