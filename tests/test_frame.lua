-- Smoke test for the window: builds the frame against a stub frame API and refreshes every tab,
-- so a nil call or a misspelt field in the frame code fails here instead of in the game.
require("fake_wow")

local S = require("frame_stub")
local withFrameApi, texts = S.withFrameApi, S.texts

test("frame: builds and shows every tab without errors", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    w:add(2589, 5)
    w.merchant[1] = { id = 159, price = 25, stack = 5 }
    w:fire("MERCHANT_SHOW")
    w:sell(2589)
    w:buy(1)
    w:fire("MERCHANT_CLOSED")
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    local UI = w.ns.UI
    UI.Toggle()
    truthy(UI.frame and UI.frame:IsShown(), "window shown")
    local all = texts()
    truthy(all:find("EARNED", 1, true), "earned card")
    truthy(all:find("Already owned", 1, true) or all:find("Looted", 1, true) or all:find("Vendor", 1, true)
      or all:find("Nothing earned", 1, true), "an earned row")
    truthy(all:find("Vendor purchases", 1, true), "spent row on the same tab")
    local at
    for i, r in ipairs(UI.frame.list.rows) do if rawget(r, "line") and r.line.kind == "spent" then at = i end end
    local spentRow = UI.frame.list.rows[at]
    eq(spentRow.line.hasItems, true)
    spentRow.scripts.OnMouseUp(spentRow)
    local detail = UI.frame.list.rows[at + 1]
    eq(detail.line.kind, "spentitem")
    eq(detail.line.itemID, 159)
    truthy(detail.label:GetText():find("×5", 1, true), "item count on the detail line")
    detail.scripts.OnEnter(detail)
    spentRow.scripts.OnMouseUp(spentRow)
    eq(rawget(UI.frame.list.rows[at + 1], "line"), nil, "collapsed again")
    UI.state.tab = "history"
    UI.Refresh()
    local old = w:session()
    w:wait(60)
    w:login()
    UI.Refresh()
    local f = UI.frame
    eq(f.list.rows[1].line.kind, "header", "History's column titles come first")
    local row = f.list.rows[3]
    row.scripts.OnMouseUp(row)
    eq(UI.state.sessionID, old.id)
    eq(UI.state.tab, "summary")
    eq(f.cards.earned.value:GetText(), UI.Coin(65))
    eq(f.who:IsShown(), false)
    f.runName:SetText("  Herb loop  ")
    f.saveName.scripts.OnClick()
    eq(old.name, "Herb loop")
    local cats = {}
    for _, r in ipairs(f.list.rows) do
      local l = rawget(r, "line")
      if l and l.kind == "spent" then cats[#cats + 1] = l.cat end
    end
    eq(cats, { "vendorbuy" }, "the session's spending is on the same tab")
    f.back.scripts.OnClick()
    eq(UI.state.tab, "history")
    eq(UI.state.sessionID, nil)
    truthy(f.list.rows[3].line.text:find("Herb loop", 1, true))
    truthy(f.who:IsShown())
    UI.Reset()
    UI.Toggle()
    truthy(not UI.frame:IsShown(), "toggled closed")
  end)
end)

test("frame: a crafted item shows its cost line and its tooltip lists the craft", function()
  withFrameApi(function()
    local w = new_world({ money = 100000, client = "forever" })
    w:login()
    w:wait(11)
    w.merchant[1] = { id = 2320, price = 100, stack = 1 }
    w:fire("MERCHANT_SHOW"); w:buy(1); w:fire("MERCHANT_CLOSED")
    w:fire("TRADE_SKILL_SHOW")
    w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2963)
    w:remove(2320, 1, false); w:add(4313, 1)
    w:fire("TRADE_SKILL_CLOSE")
    w:wait(5)
    w:fire("MERCHANT_SHOW"); w:sell(4313); w:fire("MERCHANT_CLOSED")
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    local UI = w.ns.UI
    UI.Toggle()
    local function find(test)
      for _, r in ipairs(UI.frame.list.rows) do
        local l = rawget(r, "line")
        if l and test(l) then return r end
      end
    end
    local crafted = find(function(l) return l.key == "crafted" end)
    truthy(crafted, "a Crafted row")
    crafted.scripts.OnMouseUp(crafted)
    local detail = find(function(l) return l.kind == "detail" end)
    truthy(detail and detail.label:GetText():find("each: sold 2s 20c · cost 1s · profit +1s 20c", 1, true),
      "the cost line under the item")
    local added = {}
    _G.GameTooltip = setmetatable({ AddLine = function(_, t) added[#added + 1] = t end },
      { __index = function() return function() end end })
    local item = find(function(l) return l.kind == "item" end)
    item.scripts.OnEnter(item)
    truthy(table.concat(added, "\n"):find("One craft used:", 1, true), "the tooltip lists the craft")
  end)
end)

test("frame: the Report a problem link opens Snag's box", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    local asked
    w.api.SnagAPI = { API = 1, ReportProblem = function(folder) asked = folder end, SetContext = function() end }
    w:login()
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    w.ns.UI.Toggle()
    truthy(texts():find("Report a problem", 1, true), "link text")
    local link
    for _, o in ipairs(S.made) do
      if rawget(o, "text") == "Report a problem" and o.scripts.OnClick then link = o end
    end
    truthy(link, "link button")
    link.scripts.OnClick()
    eq(asked, "Coffer")
  end)
end)

-- A world with the window built and shown; extra is passed on to withFrameApi.
local function openWindow(extra, setup, wrap)
  local opened
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    if setup then setup(w) end
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    w.ns.UI.Toggle()
    opened = { w = w, UI = w.ns.UI, f = w.ns.UI.frame }
    wrap(opened)
  end, extra)
end

local function screen(w, h)
  return { UIParent = { GetWidth = function() return w end, GetHeight = function() return h end } }
end

test("frame: resizable within bounds on clients with SetResizeBounds", function()
  openWindow(screen(1920, 1080), nil, function(o)
    eq(o.f.calls.SetResizeBounds, { 520, 360, 1920, 1080 })
  end)
end)

test("frame: older clients get SetMinResize and SetMaxResize", function()
  local gf = S.GLOBALS.CreateFrame
  local extra = screen(1920, 1080)
  extra.CreateFrame = function(...)
    local f = gf(...)
    f.SetResizeBounds = false
    return f
  end
  openWindow(extra, nil, function(o)
    eq(o.f.calls.SetMinResize, { 520, 360 })
    eq(o.f.calls.SetMaxResize, { 1920, 1080 })
  end)
end)

test("frame: no resize API at all raises nothing and sets no maximum without a screen size", function()
  local gf = S.GLOBALS.CreateFrame
  openWindow({ CreateFrame = function(...)
    local f = gf(...)
    f.SetResizeBounds, f.SetMinResize, f.SetMaxResize = false, false, false
    return f
  end }, nil, function(o)
    truthy(o.f:IsShown())
  end)
  openWindow(nil, nil, function(o)  -- UIParent without GetWidth: bounds with no maximum
    eq(o.f.calls.SetResizeBounds, { 520, 360 })
  end)
end)

test("frame: a size change reflows the cards", function()
  openWindow(nil, nil, function(o)
    local f = o.f
    f:GetScript("OnSizeChanged")(f, 760, 500)
    for _, key in ipairs({ "earned", "spent", "net", "perHour" }) do
      eq(f.cards[key].width, 179)
    end
    eq(f.list.content.width, f.list.scroll:GetWidth())
  end)
end)

test("frame: the grip saves the size; reset restores 560x440", function()
  openWindow(nil, nil, function(o)
    local f, db = o.f, o.w.ns.Events.db()
    local grip = f.grip
    truthy(grip, "grip")
    grip.scripts.OnMouseDown(grip)
    f:SetSize(700, 520)
    grip.scripts.OnMouseUp(grip)
    eq(db.ui.w, 700)
    eq(db.ui.h, 520)
    o.w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    o.w.ns.Events.Slash("reset ui")
    eq({ f:GetWidth(), f:GetHeight() }, { 560, 440 })
    eq(db.ui, nil)
  end)
end)

test("frame: the gear opens settings, and hides without them", function()
  local available, opened = true, 0
  openWindow(nil, function(w)
    w.ns.Options = {
      Available = function() return available end,
      Open = function() opened = opened + 1 end,
    }
  end, function(o)
    local gear = o.f.gear
    truthy(gear, "gear")
    truthy(gear:IsShown())
    gear.scripts.OnClick(gear)
    eq(opened, 1)
    available = false
    o.UI.Refresh()
    eq(gear:IsShown(), false)
    available = true
    o.UI.Refresh()
    truthy(gear:IsShown())
    o.w.ns.Options = nil
    o.UI.Refresh()
    eq(gear:IsShown(), false)
  end)
end)

test("frame: a saved size bigger than the screen opens shrunk", function()
  local last
  local gf = S.GLOBALS.CreateFrame
  local extra = screen(1024, 700)
  extra.CreateFrame = function(...)
    local f = gf(...)
    if select(2, ...) == "CofferFrame" then
      f.SetSize = function(self, w, h) self.width, self.height = w, h; last = { w, h } end
    end
    return f
  end
  openWindow(extra, function(w) w.ns.Events.db().ui = { w = 1600, h = 1000 } end, function(o)
    eq(last, { 1024, 700 })
  end)
end)

test("frame: reset on a screen smaller than the default fits the screen", function()
  openWindow(screen(500, 400), nil, function(o)
    o.f:SetSize(500, 400)
    o.UI.Reset()
    eq({ o.f:GetWidth(), o.f:GetHeight() }, { 500, 400 })
  end)
end)

test("frame: the list's content width follows its scroll frame's own size change", function()
  openWindow(nil, nil, function(o)
    local scroll, content = o.f.list.scroll, o.f.list.content
    truthy(scroll.scripts.OnSizeChanged, "scroll frame hook")
    scroll.scripts.OnSizeChanged(scroll, 433, 200)
    eq(content.width, 433)
  end)
end)

test("frame: the grip and the gear draw and click above the body", function()
  openWindow(nil, nil, function(o)
    local f = o.f
    truthy(f.grip:GetFrameLevel() > f.body:GetFrameLevel(), "grip above body")
    truthy(f.gear:GetFrameLevel() > f.body:GetFrameLevel(), "gear above body")
  end)
end)

-- In game (Forever, ButtonFrameTemplate) the close button sits at level 510, above the template's
-- border and title bar; the gear at body + 2 (level 4) drew underneath them and could not be seen.
test("frame: the gear and the grip draw at the close button's level, above the template's border", function()
  local gf = S.GLOBALS.CreateFrame
  openWindow({ CreateFrame = function(kind, name, ...)
    local f = gf(kind, name, ...)
    if name == "CofferFrame" then f.CloseButton:SetFrameLevel(510) end
    return f
  end }, nil, function(o)
    local f = o.f
    truthy(f.gear:GetFrameLevel() >= 510, "gear level " .. f.gear:GetFrameLevel())
    truthy(f.grip:GetFrameLevel() >= 510, "grip level " .. f.grip:GetFrameLevel())
  end)
end)

test("frame: the tab bar uses the client's tab template", function()
  local cases = {
    { 120107, "PanelTabButtonTemplate" }, { 16001, "PanelTabButtonTemplate" },
    { 50504, "CharacterFrameTabButtonTemplate" }, { 11509, "CharacterFrameTabButtonTemplate" },
    { 20506, "CharacterFrameTabButtonTemplate" }, { 30400, "UIPanelButtonTemplate" },
    { nil, "UIPanelButtonTemplate" },
  }
  for _, c in ipairs(cases) do
    local interface, want = c[1], c[2]
    local templates = {}
    local gf = S.GLOBALS.CreateFrame
    local extra = { CreateFrame = function(kind, name, parent, template)
      if name then templates[name] = template end
      return gf(kind, name, parent, template)
    end }
    if interface then extra.GetBuildInfo = function() return "x", "1", "d", interface end end
    openWindow(extra, nil, function(o)
      eq(templates.CofferFrameTab1, want, tostring(interface))
      eq(#o.f.tabBar, 2)
      eq(o.f.tabBar[1].value, "summary")
      eq(o.f.tabBar[2].value, "history")
      o.f.tabBar[2].scripts.OnClick()
      eq(o.UI.state.tab, "history")
    end)
  end
end)

test("frame: PanelTemplates select the current tab where the client has them", function()
  local sets = {}
  local extra = {
    PanelTemplates_SetNumTabs = function(f, n) f.numTabs = n end,
    PanelTemplates_SetTab = function(f, i) sets[#sets + 1] = { f, i } end,
    PanelTemplates_TabResize = function() end,
    GetBuildInfo = function() return "x", "1", "d", 120107 end,
  }
  openWindow(extra, nil, function(o)
    eq(sets[#sets][1], o.UI.frame)
    eq(sets[#sets][2], 1)
    eq(o.UI.frame.numTabs, 2)
    o.f.tabBar[2].scripts.OnClick()
    eq(sets[#sets][1], o.UI.frame)
    eq(sets[#sets][2], 2)
  end)
end)

test("frame: a registered tab shows its lines and runs their click and tooltip", function()
  local clicked, tipped, seen
  local mode = "rows"
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    local UI = w.ns.UI
    UI.AddTab({ key = "t", label = "T", empty = "Nothing here.", lines = function(ctx)
      seen = ctx
      if mode == "empty" then return {} end
      return { { kind = "row", text = "hello", right = "1g", click = function() clicked = true end,
                 tip = function() tipped = true end } }
    end })
    UI.Toggle()
    local f = UI.frame
    eq(#f.tabBar, 3)
    f.tabBar[3].scripts.OnClick()
    eq(UI.state.tab, "t")
    local row = f.list.rows[1]
    eq(row.label:GetText(), "hello")
    eq(row.money:GetText(), "1g")
    eq(seen.state, UI.state)
    eq(seen.db, w.ns.Events.db())
    truthy(seen.view, "ctx.view")
    eq(seen.range, UI.state.range)
    row.scripts.OnMouseUp(row)
    eq(clicked, true)
    row.scripts.OnEnter(row)
    eq(tipped, true)
    mode = "empty"
    UI.Refresh()
    eq(f.list.rows[1].label:GetText(), "Nothing here.")
  end)
end)

test("frame: an unknown saved tab, or the old Earned and Spent, opens Summary", function()
  for _, tab in ipairs({ "wealth", "earned", "spent" }) do
    withFrameApi(function()
      local w = new_world({ money = 1000 })
      w:login()
      w:db().ui = { tab = tab }
      load_addon(w.ns, "Coffer/Query.lua")
      load_addon(w.ns, "Coffer/UI.lua")
      w.ns.UI.Toggle()
      eq(w.ns.UI.state.tab, "summary", tab)
      truthy(texts():find("Nothing earned yet.", 1, true), tab)
    end)
  end
end)

-- The first row of the list whose line passes test.
local function rowWhere(f, test)
  for _, r in ipairs(f.list.rows) do
    local l = rawget(r, "line")
    if l and test(l) then return r end
  end
end

test("frame: a click on Earned or Spent hides its list, and that is remembered", function()
  openWindow(nil, nil, function(o)
    local UI, f, d = o.UI, o.f, o.w.ns.Events.db()
    local function section(key) return rowWhere(f, function(l) return l.kind == "section" and l.key == key end) end
    local function nothing(text) return rowWhere(f, function(l) return l.text == text end) end
    truthy(section("earned") and section("spent"), "both sections")
    truthy(nothing("Nothing earned yet."), "Earned is open")
    section("earned").scripts.OnEnter(section("earned"))
    section("earned").scripts.OnMouseUp(section("earned"))
    eq(nothing("Nothing earned yet."), nil, "Earned is hidden")
    truthy(nothing("Nothing spent."), "Spent stays")
    truthy(section("earned").money:GetText(), "a hidden list still shows its total")
    eq(d.ui.closed, { earned = true })
    UI.OpenDates("today", o.w.api.time(), "Today", "history")
    eq(nothing("Nothing earned yet."), nil, "kept when other dates open")
    section("earned").scripts.OnMouseUp(section("earned"))
    truthy(nothing("Nothing earned yet."), "shown again")
    eq(d.ui.closed, {})
  end)
end)

test("frame: the Cash net card says how it is worked out and still drags the window", function()
  local moved, lines = 0, {}
  local tip = { SetText = function(_, t) lines[#lines + 1] = t end, AddLine = function(_, t) lines[#lines + 1] = t end,
                AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. "=" .. b end }
  setmetatable(tip, { __index = function() return function() end end })
  openWindow({ GameTooltip = tip }, nil, function(o)
    local net = o.f.cards.net
    net.scripts.OnEnter(net)
    local all = table.concat(lines, "\n")
    truthy(all:find("Cash in=", 1, true) and all:find("Spent=", 1, true) and all:find("Cash net=", 1, true), all)
    o.f.StartMoving = function() moved = moved + 1 end
    net.scripts.OnDragStart(net)
    eq(moved, 1)
    o.f.StopMovingOrSizing = function() moved = moved + 1 end
    net.scripts.OnDragStop(net)
    eq(moved, 2)
    eq(o.w.ns.Events.db().ui.point, "CENTER", "the new place is saved")
  end)
end)

test("frame: hovering an activity lists where its gold came from, one row each", function()
  local lines = {}
  local function add(_, t) lines[#lines + 1] = (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local tip = { SetText = add, AddLine = add, AddDoubleLine = function(_, a, b) add(nil, a .. "=" .. b) end }
  setmetatable(tip, { __index = function() return function() end end })
  openWindow({ GameTooltip = tip }, nil, function(o)
    local row = o.f.list.rows[1]
    row.line = { kind = "origin", key = "mob", text = "Mob drops", copper = 471897, pct = 55, hasItems = true,
                 channels = { { ch = "vendor", copper = 191372 }, { ch = "coin", copper = 135246 } },
                 unsold = 140, unsoldValue = 90138, unpriced = 17 }
    row.scripts.OnEnter(row)
    eq(lines, { "Mob drops", "47g 18s 97c  (55% of earned)", " ", "Vendor=19g 13s 72c", "Coin=13g 52s 46c", " ",
                "140 unsold=~9g 01s 38c", "17 unpriced", " ", "Click to show the items." })
    lines = {}
    row.line = { kind = "origin", key = "mob", text = "Mob drops", copper = 5, pct = 1, hasItems = true }
    row.scripts.OnEnter(row)
    eq(lines, { "Mob drops", "5c  (1% of earned)", "Click to show the items." }, "no gaps with nothing between them")
  end)
end)

test("frame: the clamp includes the tabs where the client can", function()
  local insets
  local gf = S.GLOBALS.CreateFrame
  local extra = { CreateFrame = function(...)
    local f = gf(...)
    f.SetClampRectInsets = function(_, ...) insets = { ... } end
    return f
  end }
  openWindow(extra, nil, function()
    truthy(insets and insets[4] < 0, "negative bottom inset")
  end)
end)

test("frame: plain tab buttons never get the PanelTemplates calls", function()
  local calls = 0
  local function count() calls = calls + 1 end
  local extra = { PanelTemplates_SetNumTabs = count, PanelTemplates_SetTab = count, PanelTemplates_TabResize = count }
  openWindow(extra, nil, function(o)
    eq(calls, 0)
    o.f.tabBar[2].scripts.OnClick()
    eq(calls, 0)
    local lit = {}
    for _, b in ipairs(o.f.tabBar) do
      b.LockHighlight = function() lit[b.value] = true end
    end
    o.UI.Refresh()
    eq(lit, { history = true })
  end)
end)

-- The Log tab and its fix chooser.
local function loadLog(w)
  load_addon(w.ns, "Coffer/Query.lua")
  load_addon(w.ns, "Coffer/UI.lua")
  load_addon(w.ns, "Coffer/LogTab.lua")
  return w.ns.UI
end

local function logRows(UI)
  local out = {}
  for _, r in ipairs(UI.frame.list.rows) do
    if rawget(r, "line") and r.shown ~= false then out[#out + 1] = r end
  end
  return out
end

local function pickButton(UI, text)
  for _, b in ipairs(UI.FixMenu.buttons) do
    if b:IsShown() and (b:GetText() or ""):find(text, 1, true) then return b end
  end
end

local function shownButtons(UI)
  local n = 0
  for _, b in ipairs(UI.FixMenu.buttons) do
    if b:IsShown() then n = n + 1 end
  end
  return n
end

-- A world with a guessed vendor sale (Silverleaf was in the bags at login) and the Log tab open.
local function guessedSale(fn, extra)
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w.bag[1] = { id = 765, n = 5 }
    w:login()
    local UI = loadLog(w)
    w:fire("MERCHANT_SHOW")
    w:sell(765)
    w:fire("MERCHANT_CLOSED")
    local sale = w:events("vendor")[1]
    UI.Toggle()
    UI.state.tab = "log"
    UI.Refresh()
    fn(w, UI, sale)
  end, extra)
end

test("frame: the Log tab lists gold changes newest first", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadLog(w)
    local function loot(guid)
      w.loot = { { n = 0, guid = guid } }
      w:fire("LOOT_READY", false)
      w:fire("LOOT_OPENED", false)
      w:pay(37)
      w:fire("LOOT_CLOSED")
    end
    loot("Creature-0-1-2-3-4-5")
    w:wait(20)
    loot("Creature-0-1-2-3-4-6")
    w:add(2589, 5)
    w:fire("MERCHANT_SHOW")
    w:sell(2589)
    w.hooks.RepairAllItems()
    w:pay(-120)
    w:fire("MERCHANT_CLOSED")
    UI.Toggle()
    UI.state.tab = "log"
    UI.Refresh()
    local rows = logRows(UI)
    eq(#rows, 3)
    truthy(rows[1].label:GetText():find("Repairs", 1, true), rows[1].label:GetText())
    truthy(rows[3].label:GetText():find("Looted coin ×2 · Mob drops", 1, true), rows[3].label:GetText())
    truthy(rows[1].money:GetText():find(UI.Coin(120), 1, true), rows[1].money:GetText())
    truthy(rows[2].money:GetText():find(UI.Coin(65), 1, true), rows[2].money:GetText())
    truthy(rows[3].money:GetText():find(UI.Coin(74), 1, true), rows[3].money:GetText())
    rows[3].scripts.OnEnter(rows[3])
  end)
end)

test("frame: clicking a sale opens the chooser and a pick files it elsewhere", function()
  guessedSale(function(w, UI, sale)
    truthy(sale.est, "the sale is a guess")
    local row = logRows(UI)[1]
    row.scripts.OnMouseUp(row)
    truthy(UI.FixMenu:IsShown(), "chooser open")
    eq(shownButtons(UI), 15)
    local own = pickButton(UI, "(Coffer's)")
    for _, b in ipairs(UI.FixMenu.buttons) do
      if b ~= own then truthy(b:GetText() ~= own:GetText():gsub(" %(Coffer's%)", ""), "differs") end
    end
    local gold = 0
    for _, b in ipairs(UI.FixMenu.buttons) do
      if b:IsShown() and b:GetText():find("|cffffd100", 1, true) then gold = gold + 1 end
    end
    eq(gold, 1, "only the current choice is gold")
    truthy(UI.FixMenu.buttons[15]:GetText():find("(Coffer's)", 1, true), UI.FixMenu.buttons[15]:GetText())
    pickButton(UI, "Quests").scripts.OnClick()
    eq(sale.o, "quest")
    eq(UI.FixMenu:IsShown(), false)
    truthy(logRows(UI)[1].label:GetText():find("*", 1, true), "the marker")
    local shown = logRows(UI)[1].label:GetText()
    truthy(shown:find("*", 1, true) < shown:find("Vendor sale", 1, true), "the marker comes before the entry text")
    UI.state.tab = "summary"
    UI.Refresh()
    local found
    for _, r in ipairs(logRows(UI)) do
      if r.line.key == "quest" then found = r.line end
    end
    truthy(found, "a Quests row")
    eq(found.copper, sale.d)
    UI.state.tab = "log"
    UI.Refresh()
    row = logRows(UI)[1]
    row.scripts.OnMouseUp(row)
    pickButton(UI, "(Coffer's)").scripts.OnClick()
    eq(sale.fx, nil)
    eq(sale.o, "herbing")
    eq(logRows(UI)[1].label:GetText():find("*", 1, true), nil, "the marker is gone")
    UI.state.tab = "summary"
    UI.Refresh()
    local still
    for _, r in ipairs(logRows(UI)) do
      if r.line.key == "quest" then still = r.line end
    end
    eq(still, nil, "no Quests row any more")
  end)
end)

test("frame: a refresh while the chooser is open doesn't change the pick", function()
  guessedSale(function(w, UI, sale)
    local row = logRows(UI)[1]
    row.scripts.OnMouseUp(row)
    w:pay(-10)
    UI.Refresh()
    truthy(UI.FixMenu:IsShown(), "still open")
    pickButton(UI, "Mob drops").scripts.OnClick()
    eq(sale.o, "mob")
    local last = w:db().events[#w:db().events]
    eq(last.d, -10)
    eq(last.fx, nil)
    eq(last.o, nil)
  end)
end)

test("frame: the chooser closes with the window, a refused pick and Escape", function()
  guessedSale(function(w, UI, sale)
    local function open()
      local row = logRows(UI)[1]
      row.scripts.OnMouseUp(row)
      truthy(UI.FixMenu:IsShown())
    end
    local before = #_G.UISpecialFrames
    open()
    eq(_G.UISpecialFrames[#_G.UISpecialFrames], "CofferFixMenu")
    eq(#_G.UISpecialFrames, before + 1)
    UI.frame.scripts.OnHide()
    eq(UI.FixMenu:IsShown(), false, "hides with the window")
    open()
    pickButton(UI, "(Coffer's)").scripts.OnClick()  -- the entry's current one: refused
    eq(UI.FixMenu:IsShown(), false)
    eq(sale.fx, nil)
    open()
    UI.FixMenu.catcher.scripts.OnClick()
    eq(UI.FixMenu:IsShown(), false, "a click elsewhere closes it")
    open()
    eq(#_G.UISpecialFrames, before + 1, "registered once")
  end)
end)

test("frame: Show 200 more", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadLog(w)
    local db = w:db()
    local now = w.api.time()
    for i = 1, 250 do
      w.ns.Sessions.Record(db, w:session(), { { t = now - i, d = -1, cat = "other", ch = "-" } })
    end
    UI.Toggle()
    UI.state.tab = "log"
    UI.state.range = "all"
    UI.Refresh()
    eq(#logRows(UI), 201)
    local more = logRows(UI)[201]
    truthy(more.label:GetText():find("Show 200 more", 1, true))
    more.scripts.OnMouseUp(more)
    eq(#logRows(UI), 250)
    UI.frame.tabs[2].scripts.OnClick()
    eq(UI.state.logLimit, nil)
    UI.state.range = "all"
    UI.Refresh()
    eq(#logRows(UI), 201)
  end)
end)

test("frame: a warband transfer row has no click", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadLog(w)
    w.ns.Sessions.Record(w:db(), w:session(), { { t = w.api.time(), d = 500, cat = "transfer", ch = "warband" } })
    UI.Toggle()
    UI.state.tab = "log"
    UI.Refresh()
    local rows = logRows(UI)
    eq(#rows, 1)
    eq(rows[1].line.click, nil)
    eq(rows[1].line.kind, "row")
    rows[1].scripts.OnEnter(rows[1])
  end)
end)

test("frame: the chooser registers with UIMenus where the client has it, once", function()
  local menus = {}
  guessedSale(function(w, UI)
    local special = #_G.UISpecialFrames
    for _ = 1, 2 do
      local row = logRows(UI)[1]
      row.scripts.OnMouseUp(row)
    end
    eq(menus, { "CofferFixMenu" })
    eq(#_G.UISpecialFrames, special, "not also in UISpecialFrames")
  end, { UIMenus = menus })
end)

test("frame: a sale's tooltip dates a pickup whose session was folded", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadLog(w)
    local db = w:db()
    db.sessionDay = { [77] = "20261201:Mainy-Realm" }
    db.events[#db.events + 1] = { sid = w:session().id, t = w.api.time(), d = 40, cat = "vendor", ch = "vendor",
      item = 765, n = 2, o = "herbing", s = 77, c = "Mainy-Realm" }
    UI.Toggle()
    UI.state.tab = "log"
    UI.Refresh()
    local lines = {}
    local tip = setmetatable({}, { __index = function(_, k)
      return function(_, text) if k == "AddLine" or k == "SetText" then lines[#lines + 1] = text end end
    end })
    logRows(UI)[1].line.tip(tip)
    local all = table.concat(lines, "\n")
    truthy(all:find("Picked up in Dec 01 2026 on Mainy-Realm", 1, true), all)
  end)
end)

test("frame: a sale's tooltip names the mob it came from", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadLog(w)
    local db = w:db()
    db.mobs = { [116] = { name = "Defias Pillager", n = 3 } }
    local sid = w:session().id
    local t = w.api.time()
    db.events[#db.events + 1] = { sid = sid, t = t, d = 40, cat = "vendor", ch = "vendor",
      item = 765, n = 2, o = "mob", s = sid, c = "Mainy-Realm", m = 116 }
    db.events[#db.events + 1] = { sid = sid, t = t - 1, d = 40, cat = "vendor", ch = "vendor",
      item = 766, n = 2, o = "mob", s = sid, c = "Mainy-Realm", m = 999 }
    UI.Toggle()
    UI.state.tab = "log"
    UI.Refresh()
    local function text(row)
      local lines = {}
      local tip = setmetatable({}, { __index = function(_, k)
        return function(_, text) if k == "AddLine" or k == "SetText" then lines[#lines + 1] = text end end
      end })
      row.line.tip(tip)
      return table.concat(lines, "\n")
    end
    local rows = logRows(UI)
    local all = text(rows[1]) .. "\n" .. text(rows[2])
    truthy(all:find(", from Defias Pillager", 1, true), all)
    eq(select(2, all:gsub(", from ", "")), 1, all)
  end)
end)

-- The AH Sales tab.
local function loadSales(w)
  local UI = loadLog(w)
  load_addon(w.ns, "Coffer/SalesTab.lua")
  return UI
end

-- A world with 10 Silverleaf sold for 950 net (a dated sale) and the AH Sales tab open.
local function salesWorld(fn)
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadSales(w)
    -- The window reads names through GetItemInfo; give it one for Silverleaf, as the game has.
    local had = _G.GetItemInfo
    _G.GetItemInfo = function(id) if id == 765 then return "Silverleaf", "[Silverleaf]" end end
    local d, s = w.ns.Events.db(), w.ns.state.session
    local rec = { t = s.start + 60, d = 950, cat = "ah", ch = "ah", item = 765, n = 10, o = "herbing" }
    w.ns.Sessions.Record(d, s, { rec })
    w.ns.Sales.Add(d, s, { { t = s.start + 60, i = 765, n = 10, d = 950 } })
    UI.Toggle()
    UI.state.tab = "sales"
    UI.Refresh()
    fn(w, UI, d, s)
    _G.GetItemInfo = had
  end)
end

test("frame: the AH Sales tab lists one line per item", function()
  salesWorld(function(w, UI)
    local rows = logRows(UI)
    eq(#rows, 1)
    local text = rows[1].label:GetText()
    truthy(text:find("Silverleaf", 1, true), text)
    truthy(text:find("sold 10", 1, true), text)
    truthy(text:find("avg " .. UI.Coin(95), 1, true), text)
    truthy(text:find("(" .. UI.Coin(95) .. ")", 1, true), text)
    eq(rows[1].money:GetText(), UI.Coin(950))
    rows[1].scripts.OnMouseUp(rows[1])
    rows = logRows(UI)
    eq(#rows, 2)
    eq(rows[2].line.sub, true)
    local sub = rows[2].label:GetText()
    truthy(sub:find("×10", 1, true), sub)
    truthy(sub:find(UI.Coin(95) .. " each", 1, true), sub)
    rows[1].scripts.OnMouseUp(rows[1])
    eq(#logRows(UI), 1)
  end)
end)

test("frame: AH Sales shows Unknown item and undated units", function()
  salesWorld(function(w, UI, d, s)
    w.ns.Sessions.Record(d, s, { { t = s.start + 90, d = 95, cat = "ah", ch = "ah", n = 2, o = "unknown" } })
    UI.Refresh()
    local unknown
    for _, r in ipairs(logRows(UI)) do
      if r.label:GetText():find("Unknown item", 1, true) then unknown = r end
    end
    truthy(unknown, "an Unknown item row")
    truthy(unknown.label:GetText():find("sold 2", 1, true), unknown.label:GetText())
    unknown.scripts.OnMouseUp(unknown)
    local rows, at = logRows(UI), nil
    for i, r in ipairs(rows) do
      if r == unknown or r.label:GetText():find("Unknown item", 1, true) then at = i end
    end
    eq(#rows, 4)  -- the sort line, two items, and the open item's undated line
    truthy(rows[at + 1].label:GetText():find("+ 2 earlier units sold, no dates", 1, true), rows[at + 1].label:GetText())
    eq(rows[at + 1].line.sub, true)
  end)
end)

test("frame: AH Sales sorts by gold or by newest sale, a click on the top line, and keeps it", function()
  salesWorld(function(w, UI, d, s)
    eq(logRows(UI)[1].label:GetText():find("Most gold first", 1, true), nil, "one item: no sort line")
    w.ns.Sales.Add(d, s, { { t = s.start + 120, i = 2589, n = 1, d = 10 } })
    UI.Refresh()
    local rows = logRows(UI)
    eq(#rows, 3)
    truthy(rows[1].label:GetText():find("Most gold first", 1, true), rows[1].label:GetText())
    truthy(rows[2].label:GetText():find("Silverleaf", 1, true), "950 before 10")
    rows[1].scripts.OnMouseUp(rows[1])
    eq(d.ui.salesSort, "date")
    rows = logRows(UI)
    truthy(rows[1].label:GetText():find("Newest sale first", 1, true), rows[1].label:GetText())
    truthy(rows[3].label:GetText():find("Silverleaf", 1, true), "the newer sale first")
    rows[1].scripts.OnMouseUp(rows[1])
    eq(d.ui.salesSort, nil)
    truthy(logRows(UI)[2].label:GetText():find("Silverleaf", 1, true))
  end)
end)

test("frame: AH Sales with no sales says so", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadSales(w)
    UI.Toggle()
    UI.state.tab = "sales"
    UI.Refresh()
    local rows = logRows(UI)
    eq(#rows, 1)
    truthy(rows[1].label:GetText():find("No auction sales yet.", 1, true), rows[1].label:GetText())
  end)
end)

test("frame: the tab bar has AH Sales after Log", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    local UI = loadSales(w)
    UI.Toggle()
    eq(UI.frame.tabBar[3]:GetText(), "Log")
    eq(UI.frame.tabBar[4]:GetText(), "AH Sales")
  end)
end)

-- An opened item's dated sales come 50 at a time.
local function manySales(w, d, s, count)
  local sales = {}
  for i = 1, count do sales[i] = { t = s.start + 100 + i, i = 765, n = 1, d = 95 } end
  w.ns.Sales.Add(d, s, sales)
end

-- The sub-lines of the open item: how many are sales, whether a "Show" row, and the last line.
local function openLines(UI)
  local rows = logRows(UI)
  local sales, more, undated = 0, nil, nil
  for i = 2, #rows do
    local text = rows[i].label:GetText()
    if text:find("Show 50 more", 1, true) then more = rows[i]
    elseif text:find("earlier units sold", 1, true) then undated = rows[i]
    elseif rows[i].line.sub then sales = sales + 1 end
  end
  return sales, more, rows[#rows], undated
end

test("frame: AH Sales pages an opened item's dated sales 50 at a time", function()
  salesWorld(function(w, UI, d, s)
    manySales(w, d, s, 119)
    UI.Refresh()
    local rows = logRows(UI)
    rows[1].scripts.OnMouseUp(rows[1])
    local sales, more = openLines(UI)
    eq(sales, 50)
    truthy(more, "a Show 50 more row")
    eq(more.line.sub, true)
    more.scripts.OnMouseUp(more)
    sales, more = openLines(UI)
    eq(sales, 100)
    truthy(more, "a Show 50 more row")
    more.scripts.OnMouseUp(more)
    sales, more = openLines(UI)
    eq(sales, 120)
    eq(more, nil)
    -- close and reopen: back to 50
    rows = logRows(UI)
    rows[1].scripts.OnMouseUp(rows[1])
    eq(#logRows(UI), 1)
    rows[1] = logRows(UI)[1]
    rows[1].scripts.OnMouseUp(rows[1])
    sales, more = openLines(UI)
    eq(sales, 50)
    truthy(more, "a Show 50 more row after reopening")
  end)
end)

test("frame: AH Sales keeps the undated-units line last through every page", function()
  salesWorld(function(w, UI, d, s)
    manySales(w, d, s, 119)
    w.ns.Sessions.Record(d, s, { { t = s.start + 90, d = 1, cat = "ah", ch = "ah", item = 765, n = 130, o = "herbing" } })
    UI.Refresh()
    local rows = logRows(UI)
    rows[1].scripts.OnMouseUp(rows[1])
    for _, want in ipairs({ 50, 100, 120 }) do
      local sales, more, last, undated = openLines(UI)
      eq(sales, want)
      truthy(undated, "an undated line")
      truthy(last == undated, "the undated line is last")
      truthy(last.label:GetText():find("earlier units sold, no dates", 1, true), last.label:GetText())
      if more then more.scripts.OnMouseUp(more) end
    end
  end)
end)

-- The Wealth tab.
local function loadWealth(w)
  local UI = loadSales(w)
  load_addon(w.ns, "Coffer/WealthTab.lua")
  return UI
end

-- The game's time() with the fake world's clock, so Wealth's "now" is the world's now.
local function worldTime(get)
  return function(t)
    if t then return os.time(t) end
    return get().api.time()
  end
end

-- A world with this character (today's session), Bob (an older session) and one warband reading
-- today, all written the way Coffer writes them, and the Wealth tab open on Week.
local function wealthWorld(fn)
  local w
  withFrameApi(function()
    w = new_world({ money = 5000 })
    w:login()
    local UI = loadWealth(w)
    local ns = w.ns
    local d, s = ns.Events.db(), ns.state.session
    ns.Sessions.Record(d, s, { { t = s.start + 60, d = 800, cat = "loot", ch = "coin", o = "mining" } })
    d.chars["Bob-Realm"] = { lastMoney = 3000 }
    local b = ns.Sessions.Begin(d, "Bob-Realm", s.start - 2 * 86400, true)
    ns.Sessions.Record(d, b, { { t = b.start + 60, d = 200, cat = "loot", ch = "coin", o = "mining" } })
    ns.Sessions.Touch(b, b.start + 3600)
    ns.Wealth.Reading(d, 20000, s.start)
    UI.Toggle()
    UI.state.tab, UI.state.range, UI.state.who = "wealth", "week", "all"
    UI.Refresh()
    fn(w, UI, d, s)
  end, { time = worldTime(function() return w end) })
end

local function shownBars(panel)
  local out = {}
  for _, b in ipairs(panel.bars or {}) do
    if b:IsShown() then out[#out + 1] = b end
  end
  return out
end

test("frame: the Wealth tab draws one bar per point and its sub line", function()
  wealthWorld(function(w, UI, d)
    local f = UI.frame
    eq(UI.frame.tabBar[5]:GetText(), "Wealth")
    eq(f.list.scroll:IsShown(), false)
    local panel = f.panels.wealth
    eq(panel:IsShown(), true)
    local series = w.ns.Wealth.Series(d, { range = "week" })
    truthy(#series.points >= 3, "a few dates of data")
    eq(#shownBars(panel), #series.points)
    eq(f.sub:GetText(), w.ns.Wealth.SubText(series))
  end)
end)

test("frame: hovering a bar shows its date, total, warband and characters", function()
  wealthWorld(function(w, UI, d)
    local said = {}
    _G.GameTooltip = setmetatable({
      SetText = function(_, t) said[#said + 1] = t end,
      AddLine = function(_, t) said[#said + 1] = t end,
    }, { __index = function() return function() end end })
    local series = w.ns.Wealth.Series(d, { range = "week" })
    local bars = shownBars(UI.frame.panels.wealth)
    bars[#bars].scripts.OnEnter(bars[#bars])
    local text = table.concat(said, "\n")
    local p = series.points[#series.points]
    truthy(text:find(p.title, 1, true), text)
    truthy(text:find("Total " .. UI.Coin(p.total), 1, true), text)
    truthy(text:find("Warband bank " .. UI.Coin(p.warband), 1, true), text)
    local rich = {}
    for key, g in pairs(p.byChar) do rich[#rich + 1] = { key:match("^[^-]+"), g } end
    table.sort(rich, function(a, b) return a[2] > b[2] end)
    eq(#rich, 2)
    local at = 0
    for _, c in ipairs(rich) do
      local line = c[1] .. "  " .. UI.Coin(c[2])
      local found = text:find(line, at + 1, true)
      truthy(found and found > at, "line " .. line .. " in order: " .. text)
      at = found
    end
    -- one character: no character lines
    UI.state.who = "me"
    UI.Refresh()
    said = {}
    bars = shownBars(UI.frame.panels.wealth)
    bars[#bars].scripts.OnEnter(bars[#bars])
    truthy(not table.concat(said, "\n"):find("Bob", 1, true), "no character lines")
  end)
end)

-- Every shown bar ends inside the panel: its left edge plus its width.
local function barsInside(panel, bars)
  local width = panel:GetWidth()
  for i, b in ipairs(bars) do
    local right = b.anchor.x + b:GetWidth()
    truthy(b.anchor.x >= 0 and right <= width, "bar " .. i .. " of " .. #bars .. " ends at " .. right .. " in " .. width)
  end
end

local function hourOf(t)
  local x = os.date("*t", t)
  return os.time({ year = x.year, month = x.month, day = x.day, hour = x.hour, min = 0, sec = 0 })
end

test("frame: Session with an alt picked shows that alt's last session only, inside the panel", function()
  wealthWorld(function(w, UI, d, s)
    local b = d.sessions[d.open["Bob-Realm"]]
    truthy(b and b.id ~= s.id and b["end"] == nil, "Bob's last session is still open")
    UI.state.range, UI.state.who = "session", "Bob-Realm"
    UI.Refresh()
    local panel = UI.frame.panels.wealth
    local bars = shownBars(panel)
    eq(#bars, math.floor((hourOf(b.last) - hourOf(b.start)) / 3600) + 1)
    eq(bars[1].point.label, os.date("%H:00", b.start))
    barsInside(panel, bars)
    -- the session running now, ten days on: hundreds of hours, all inside the panel
    UI.state.who = "me"
    w:wait(10 * 86400)
    UI.Refresh()
    bars = shownBars(panel)
    truthy(#bars > 200, "hours of the live session, got " .. #bars)
    barsInside(panel, bars)
  end)
end)

test("frame: a long picked character name keeps the who button at 160 and clear of the range buttons", function()
  wealthWorld(function(w, UI, d)
    local f = UI.frame
    local long = "Abcdefghijkl-Defias Brotherhood"
    UI.state.who = long
    UI.Refresh()
    eq(f.who:GetText(), long)
    eq(f.who:GetWidth(), 160, "the button does not grow to the name")
    local minW = UI.MinWidth(f)
    eq(minW, 520, "English minimum width")
    f:SetSize(minW, 400)
    f.scripts.OnSizeChanged(f, minW, 400)
    local last = f.tabs[#f.tabs]
    local rangesEnd = last.anchor.x + last:GetWidth()
    truthy(minW - 14 - f.who:GetWidth() > rangesEnd, "the button starts at " .. (minW - 14 - 160) .. ", ranges end at " .. rangesEnd)
  end)
end)

test("frame: the high and low labels show whole gold, the low one at its height", function()
  wealthWorld(function(w, UI, d)
    local panel = UI.frame.panels.wealth
    -- this character 5000 today, the warband bank 20000: the highest bar is Bob's gold + 25000
    d.chars["Bob-Realm"] = { lastMoney = 98201530 - 25000 }
    UI.Refresh()
    local series = w.ns.Wealth.Series(d, { range = "week" })
    local bottom, top, low, high = w.ns.Wealth.Scale(series.points)
    eq(high, 98201530)
    eq(panel.high:GetText(), UI.Coin(98200000))
    eq(low, 98196530)
    eq(panel.low:GetText(), UI.Coin(98190000))
    local bar = shownBars(panel)[1]
    eq(panel.low.anchor.y, bar.anchor.y + math.floor((low - bottom) / (top - bottom) * bar:GetHeight()))
    -- a flat range: low is high, and only the high label shows
    panel.low.Show = function(self) self.hidden = false end
    panel.low.Hide = function(self) self.hidden = true end
    UI.state.who = "Bob-Realm"
    UI.Refresh()
    eq(panel.low.hidden, true)
    UI.state.who = "all"
    UI.Refresh()
    eq(panel.low.hidden, false)
  end)
end)

test("frame: before the panel has a size, the bars take the window's", function()
  wealthWorld(function(w, UI)
    local panel = UI.frame.panels.wealth
    panel:SetWidth(0)
    panel:SetHeight(0)
    UI.Refresh()
    local bars = shownBars(panel)
    truthy(#bars >= 3, "a few bars, got " .. #bars)
    for _, b in ipairs(bars) do
      truthy(b:GetWidth() > 1, "bar width " .. b:GetWidth())
      truthy(b:GetHeight() > 1, "bar height " .. b:GetHeight())
    end
    local right = bars[#bars].anchor.x + bars[#bars]:GetWidth()
    truthy(right <= UI.frame:GetWidth() - 24, "inside the window less the panel's insets: " .. right)
  end)
end)

test("frame: Wealth with no gold history says so", function()
  wealthWorld(function(w, UI, d)
    for _, c in pairs(d.chars) do c.lastMoney = nil end
    UI.Refresh()
    local panel = UI.frame.panels.wealth
    eq(panel.empty:GetText(), "No gold history yet.")
    eq(#shownBars(panel), 0)
  end)
end)

test("frame: other tabs bring the list back", function()
  wealthWorld(function(w, UI)
    local f = UI.frame
    f.tabBar[3].scripts.OnClick()
    eq(f.panels.wealth:IsShown(), false)
    eq(f.list.scroll:IsShown(), true)
    eq(UI.state.tab, "log")
    UI.Refresh()
    -- the Log has no entries in this world; a row of text still draws
    truthy(#f.list.rows >= 1 and f.list.rows[1]:IsShown(), "a row draws")
  end)
end)

test("frame: sixty bars fit the smallest window and follow a resize", function()
  local w
  withFrameApi(function()
    w = new_world({ money = 100000 })
    local ns = w.ns
    -- a login a day for 60 days, oldest first; each login closes the session before it
    w:login()
    for _ = 1, 59 do
      local sess = w:session()
      ns.Sessions.Record(w:db(), sess, { { t = sess.start + 60, d = 100, cat = "loot", ch = "coin", o = "mining" } })
      ns.Sessions.Touch(sess, sess.start + 600)
      w:wait(86400)
      w:login()
    end
    local d = w:db()
    eq(d.open[w:key()], w:session().id)
    for id, sess in pairs(d.sessions) do
      truthy(id == w:session().id or sess["end"], "only today's session is open")
    end
    local UI = loadWealth(w)
    UI.Toggle()
    UI.state.tab, UI.state.range = "wealth", "all"
    UI.Refresh()
    local panel = UI.frame.panels.wealth
    panel:SetWidth(496)
    panel.scripts.OnSizeChanged(panel, 496, 270)
    local bars = shownBars(panel)
    local n = #bars
    truthy(n >= 55 and n <= 60, "about sixty bars, got " .. n)
    for _, b in ipairs(bars) do truthy(b:GetWidth() >= 1, "bar width " .. tostring(b:GetWidth())) end
    barsInside(panel, bars)
    local narrow = bars[1]:GetWidth()
    panel:SetWidth(900)
    panel.scripts.OnSizeChanged(panel, 900, 270)
    bars = shownBars(panel)
    eq(#bars, n)
    truthy(bars[1]:GetWidth() > narrow, "wider after the resize")
  end, { time = worldTime(function() return w end) })
end)

-- The Records tab.
local function loadRecords(w)
  local UI = loadWealth(w)
  load_addon(w.ns, "Coffer/Records.lua")
  load_addon(w.ns, "Coffer/RecordsTab.lua")
  return UI
end

-- A world with this character (today's session: 40 minutes, named, one AH sale), Bob (an older
-- one) and Carl, whose faster session folded into daily totals long ago and left a saved best
-- gold per hour. The Records tab is open on All characters, the range on Session.
local function recordsWorld(fn)
  local w
  withFrameApi(function()
    w = new_world({ money = 5000 })
    w:login()
    local UI = loadRecords(w)
    local ns = w.ns
    local d, s = ns.Events.db(), ns.state.session
    ns.Sessions.Record(d, s, { { t = s.start + 60, d = 800, cat = "loot", ch = "coin", o = "mining" } })
    d.chars["Bob-Realm"] = { lastMoney = 3000 }
    local b = ns.Sessions.Begin(d, "Bob-Realm", s.start - 2 * 86400, true)
    ns.Sessions.Record(d, b, { { t = b.start + 60, d = 200, cat = "loot", ch = "coin", o = "mining" } })
    ns.Sessions.Touch(b, b.start + 3600)
    for m = 5, 40, 5 do ns.Sessions.Touch(s, s.start + m * 60, false) end
    s.name = "Silk run"
    ns.Sales.Add(d, s, { { t = s.start + 120, i = 765, n = 10, d = 950 } })
    d.chars["Carl-Realm"] = { lastMoney = 0 }
    local c = ns.Sessions.Begin(d, "Carl-Realm", s.start - 100 * 86400, true)
    ns.Sessions.Record(d, c, { { t = c.start + 60, d = 700, cat = "loot", ch = "coin", o = "mining" } })
    for m = 5, 30, 5 do ns.Sessions.Touch(c, c.start + m * 60, false) end
    ns.Sessions.Begin(d, "Carl-Realm", s.start - 99 * 86400, true)  -- a new login closes the old one
    ns.Sessions.Compact(d, s.start)
    UI.Toggle()
    UI.state.tab, UI.state.range, UI.state.who = "records", "session", "all"
    UI.Refresh()
    fn(w, UI, d, s)
  end, { time = worldTime(function() return w end) })
end

-- The shown line whose text starts with `text` (colour codes aside).
local function recordLine(UI, text)
  for _, r in ipairs(logRows(UI)) do
    local plain = (r.line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if plain:sub(1, #text) == text then return r.line end
  end
end

local function tipText(line)
  local said = {}
  local tooltip = setmetatable({
    SetText = function(_, t) said[#said + 1] = t end,
    AddLine = function(_, t) said[#said + 1] = t end,
  }, { __index = function() return function() end end })
  line.tip(tooltip, line)
  return table.concat(said, "\n")
end

test("frame: the Records tab lists the records and streaks", function()
  recordsWorld(function(w, UI, d)
    eq(UI.frame.tabBar[6]:GetText(), "Records")
    local rows = logRows(UI)
    eq(rows[1].line.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "All time · All characters")
    for _, label in ipairs({ "Records", "Best session", "Best day", "Best week", "Best gold/hour", "Most gold",
                             "Biggest AH sale", "Streaks", "Profitable days", "Profitable weeks" }) do
      truthy(recordLine(UI, label), "a " .. label .. " line")
    end
    local best = w.ns.Records.View(d, {}).day
    eq(recordLine(UI, "Best day").right, UI.Coin(best.earned))
    eq(recordLine(UI, "Profitable days").right:sub(1, 8), "current ")
  end)
end)

test("frame: Best week's dates read as a span, and a translated layout can reorder the day", function()
  recordsWorld(function(w, UI)
    local function plain(line) return (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    truthy(plain(recordLine(UI, "Best week")):find("Nov 14-20", 1, true), plain(recordLine(UI, "Best week")))
    local layout = "%d.-{to}. %b"
    w.ns.Locale.add("%b %d-{to}", layout, layout, layout, layout, layout, layout, layout, layout, layout)
    -- the row label and the month stay English, so the line is found by it and reads as asserted
    for _, key in ipairs({ "Best week", "Nov" }) do
      w.ns.Locale.add(key, key, key, key, key, key, key, key, key, key)
    end
    w.ns.Locale.Use("deDE")
    UI.Refresh()
    local text = plain(recordLine(UI, "Best week"))
    w.ns.Locale.Use("enUS")
    truthy(text:find("14.-20. Nov", 1, true), text)
  end)
end)

test("frame: a translated week span has no leading zeros; English keeps them", function()
  recordsWorld(function(w, UI)
    local function plain(line) return (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    local Records = w.ns.Records
    local view = Records.View
    Records.View = function(...)
      local r = view(...)
      r.week = { first = "20260503", last = "20260509", earned = 1000 }
      return r
    end
    -- the row label stays English, so the line is found by it
    local best = "Best week"
    w.ns.Locale.add(best, best, best, best, best, best, best, best, best, best)
    local seen = {}
    local ok, err = pcall(function()
      for _, code in ipairs({ "deDE", "koKR" }) do
        w.ns.Locale.Use(code)
        UI.Refresh()
        seen[code] = plain(recordLine(UI, best))
      end
    end)
    w.ns.Locale.Use(nil)
    UI.Refresh()
    seen.en = plain(recordLine(UI, best))
    Records.View = view
    if not ok then error(err, 0) end
    truthy(seen.deDE:find("3.-9. Mai", 1, true), seen.deDE)
    truthy(seen.koKR:find("5월 3일-9일", 1, true), seen.koKR)
    truthy(seen.en:find("May 03-09", 1, true), seen.en)
  end)
end)

test("frame: records ignore the range buttons", function()
  recordsWorld(function(w, UI)
    UI.state.range = "session"
    UI.Refresh()
    local first = recordLine(UI, "Best day").right
    UI.state.range = "all"
    UI.Refresh()
    eq(recordLine(UI, "Best day").right, first)
  end)
end)

test("frame: the tabs fit the window at its smallest", function()
  recordsWorld(function(w, UI)
    local f = UI.frame
    local function rightEdge()
      local x = f.tabBar[1].anchor.x
      for i, b in ipairs(f.tabBar) do x = x + b:GetWidth() + (i > 1 and 4 or 0) end
      return x
    end
    f:SetSize(UI.SIZE.minW, 400)
    f.scripts.OnSizeChanged(f, UI.SIZE.minW, 400)
    truthy(rightEdge() <= UI.SIZE.minW - 12, "last tab ends at " .. rightEdge())
    f:SetSize(900, 400)
    f.scripts.OnSizeChanged(f, 900, 400)
    for _, b in ipairs(f.tabBar) do eq(b:GetWidth(), 90) end
  end)
end)

test("frame: clicking the best session opens it, and Back returns to Records", function()
  recordsWorld(function(w, UI, d, s)
    local line = recordLine(UI, "Best session")
    truthy(line.click, "a click on a kept session")
    line.click(line)
    eq(UI.state.sessionID, s.id)
    eq(UI.state.tab, "summary")
    UI.frame.back.scripts.OnClick()
    eq(UI.state.tab, "records")
    eq(UI.state.sessionID, nil)
    UI.state.tab = "history"
    UI.Refresh()
    local row = logRows(UI)[2]
    row.scripts.OnMouseUp(row)
    truthy(UI.state.sessionID, "a session opened from History")
    UI.frame.back.scripts.OnClick()
    eq(UI.state.tab, "history")
    eq(UI.state.sessionID, nil)
  end)
end)

test("frame: clicking the Records tab while a session is open closes the session", function()
  recordsWorld(function(w, UI, d, s)
    UI.OpenSession(s.id, "history")
    eq(UI.state.sessionID, s.id)
    eq(UI.state.tab, "summary")
    UI.frame.tabBar[6].scripts.OnClick()
    eq(UI.state.tab, "records")
    eq(UI.state.sessionID, nil)
    eq(UI.frame.back:IsShown(), false)
    truthy(recordLine(UI, "Best session"), "the records, not the session's cards")
  end)
end)

test("frame: the reset weekday comes from the game's countdown, else the region", function()
  local names = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
  recordsWorld(function(w, UI)
    w.api.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 2 * 86400 end }
    UI.Refresh()
    local want = names[os.date("*t", w.api.time() + 2 * 86400).wday]
    truthy(tipText(recordLine(UI, "Best week")):find("Weeks start on " .. want, 1, true), want)
    w.api.C_DateAndTime = nil
    w.api.GetCurrentRegion = nil
    UI.Refresh()
    want = names[os.date("*t", 1797346800).wday]
    truthy(tipText(recordLine(UI, "Best week")):find("Weeks start on " .. want, 1, true), want)
  end)
end)

local function plainText(line)
  return (line.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function dateText(day)
  return os.date("%b %d", os.time({ year = tonumber(day:sub(1, 4)), month = tonumber(day:sub(5, 6)),
                                    day = tonumber(day:sub(7, 8)), hour = 12 }))
end

test("frame: the records show a session's name, its time and per hour, a saved best and the sale", function()
  recordsWorld(function(w, UI, d, s)
    local R = w.ns.Records.View(d, {})
    local who = s.char:match("^[^-]+")
    local best = recordLine(UI, "Best session")
    eq(best.right, UI.Coin(800))
    eq(plainText(best), "Best session  " .. dateText(R.session.day) .. " · " .. who .. " · \"Silk run\"")
    truthy(best.click, "a kept session opens")
    -- Carl's 30 minutes at 1400 an hour beat this session's 1200; its session is gone, so no click.
    local rate = recordLine(UI, "Best gold/hour")
    eq(rate.right, UI.Coin(1400) .. "/h")
    eq(plainText(rate), "Best gold/hour  " .. dateText(R.rate.day) .. " · 30m · Carl")
    eq(rate.click, nil)
    truthy(tipText(rate):find("Its session is in the daily totals now.", 1, true), tipText(rate))
    truthy(tipText(best):find("Click to open the session.", 1, true), tipText(best))
    local sale = recordLine(UI, "Biggest AH sale")
    eq(sale.right, UI.Coin(950))
    eq(plainText(sale), "Biggest AH sale  " .. (w.ns.UI.ItemText(765)) .. " ×10 · " .. os.date("%b %d", s.start + 120))
    -- An unmatched sale shows the name from its mail; one with neither shows Unknown item.
    w.ns.Sales.Add(d, s, { { t = s.start + 130, n = 3, d = 5000, nm = "Mystery goods" } })
    UI.Refresh()
    truthy(plainText(recordLine(UI, "Biggest AH sale")):find("Mystery goods ×3", 1, true))
    w.ns.Sales.Add(d, s, { { t = s.start + 140, i = 0, n = 1, d = 9000 } })
    UI.Refresh()
    truthy(plainText(recordLine(UI, "Biggest AH sale")):find("Unknown item ×1", 1, true))
    eq(recordLine(UI, "Biggest AH sale").right, UI.Coin(9000))
  end)
end)

test("frame: the most gold tip lists each character and the warband bank, richest first", function()
  recordsWorld(function(w, UI, d, s)
    local ns = w.ns
    local g = ns.Records.View(d, {}).gold
    local head = "Most gold  " .. dateText(g.day) .. "\n" .. dateText(g.day)
    local me = s.char:match("^[^-]+")
    -- No warband reading yet: no bank line.
    local click = "\nClick to open Wealth on All time."
    eq(tipText(recordLine(UI, "Most gold")), head .. "\n" .. me .. "  " .. UI.Coin(5000) .. "\nBob  " .. UI.Coin(3000)
      .. "\nCarl  " .. UI.Coin(0) .. click)
    ns.Wealth.Reading(d, 20000, s.start)
    UI.Refresh()
    eq(tipText(recordLine(UI, "Most gold")), head .. "\n" .. me .. "  " .. UI.Coin(5000) .. "\nBob  " .. UI.Coin(3000)
      .. "\nCarl  " .. UI.Coin(0) .. "\nWarband bank " .. UI.Coin(20000) .. click)
    -- One character picked: its own gold is the total, so no character lines; the bank stays.
    UI.state.who = "me"
    UI.Refresh()
    eq(tipText(recordLine(UI, "Most gold")), head .. "\nWarband bank " .. UI.Coin(20000) .. click)
  end)
end)

local function cardEarned(view)
  local e = 0
  for _, r in ipairs(view.earned) do e = e + r.copper end
  return e
end

test("frame: Records greys the other ranges and its cards show All time; leaving brings the range back", function()
  recordsWorld(function(w, UI, d, s)
    local f = UI.frame
    eq(f.cards.earned.value:GetText(), UI.Coin(cardEarned(w.ns.Query.View(d, { range = "all" }))))
    for _, b in ipairs(f.tabs) do
      eq(b.disabled, b.value ~= "all", b.value)
      truthy(b:IsShown(), "the range buttons stay in place")
    end
    eq(UI.state.range, "session", "the picked range is kept")
    local saved = d.ui.range
    for _, b in ipairs(f.tabs) do if b.value == "all" then b.scripts.OnClick() end end
    eq(UI.state.range, "session", "All time on Records changes nothing")
    eq(d.ui.range, saved)
    f.tabBar[1].scripts.OnClick()
    for _, b in ipairs(f.tabs) do eq(b.disabled, false, b.value) end
    eq(f.cards.earned.value:GetText(), UI.Coin(cardEarned(w.ns.Query.View(d, { range = "session" }))))
  end)
end)

test("frame: Best day and Best week open their dates, on every tab but History and Records", function()
  recordsWorld(function(w, UI, d, s)
    local ns, f = w.ns, UI.frame
    local saved = d.ui.tab
    local day = recordLine(UI, "Best day")
    truthy(day.click, "a click on Best day")
    truthy(tipText(day):find("Click to open that date.", 1, true), tipText(day))
    day.click(day)
    eq(UI.state.tab, "summary")
    eq(UI.state.at.range, "today")
    local v = ns.Query.View(d, { range = "today", now = UI.state.at.now })
    eq(UI.Coin(cardEarned(v)), day.right, "the date's Earned card is the record")
    eq(f.cards.earned.value:GetText(), day.right)
    eq(f.back:IsShown(), true)
    eq(f.who:IsShown(), false)
    for _, b in ipairs(f.tabs) do eq(b:IsShown(), false) end
    f.tabBar[4].scripts.OnClick()
    eq(UI.state.tab, "sales")
    truthy(UI.state.at, "AH Sales keeps the dates")
    eq(d.ui.tab, saved, "a tab picked while dates are open isn't saved")
    f.back.scripts.OnClick()
    eq(UI.state.tab, "records")
    eq(UI.state.at, nil)
    truthy(f.who:IsShown())
    local wk = recordLine(UI, "Best week")
    truthy(wk.click, "a click on Best week")
    wk.click(wk)
    eq(UI.state.at.range, "week")
    local v2 = ns.Query.View(d, { range = "week", now = UI.state.at.now })
    eq(UI.Coin(cardEarned(v2)), wk.right, "the week's Earned card is the record")
    UI.state.tab = "history"
    f.tabBar[2].scripts.OnClick()
    eq(UI.state.at, nil, "History closes the dates")
    -- Forgetting the picked character closes dates opened for it.
    f.tabBar[6].scripts.OnClick()
    local again = recordLine(UI, "Best day")
    again.click(again)
    truthy(UI.state.at)
    UI.state.who = "Gone-Realm"
    UI.ForgetCharacter("Gone-Realm")
    eq(UI.state.who, "me")
    eq(UI.state.at, nil)
  end)
end)

test("frame: Most gold opens Wealth and Biggest AH sale opens AH Sales, on All time, for a look", function()
  recordsWorld(function(w, UI, d, s)
    local f = UI.frame
    local picked, saved = UI.state.range, d.ui.range
    local g = recordLine(UI, "Most gold")
    g.click(g)
    eq(UI.state.tab, "wealth")
    eq(UI.state.at.range, "all")
    eq(UI.state.range, picked, "the picked range stays")
    eq(d.ui.range, saved)
    eq(f.back:IsShown(), true)
    for _, b in ipairs(f.tabs) do eq(b:IsShown(), false) end
    f.back.scripts.OnClick()
    eq(UI.state.tab, "records")
    eq(UI.state.at, nil)
    local sale = recordLine(UI, "Biggest AH sale")
    sale.click(sale)
    eq(UI.state.tab, "sales")
    eq(UI.state.at.range, "all")
    -- Another tab closes the look: Summary shows the picked range, and is saved as the tab.
    f.tabBar[1].scripts.OnClick()
    eq(UI.state.tab, "summary")
    eq(UI.state.at, nil)
    eq(d.ui.tab, "summary")
    eq(f.cards.earned.value:GetText(), UI.Coin(cardEarned(w.ns.Query.View(d, { range = picked }))))
  end)
end)

test("frame: History, the window title and the Log follow the clock chosen in settings", function()
  recordsWorld(function(w, UI, d, s)
    w.ns.clock.twelve = true
    UI.state.tab = "history"
    UI.Refresh()
    local row = logRows(UI)[2]
    truthy(row.line.text:find("^%a+ %d+ %d+:%d%d [AP]M"), row.line.text)
    local title
    UI.frame.SetTitle = function(_, text) title = text end
    row.scripts.OnMouseUp(row)
    truthy(title:find("%d+:%d%d [AP]M"), title)
    UI.frame.tabBar[3].scripts.OnClick()
    local first = logRows(UI)[1].label:GetText()
    truthy(first:find("%d+:%d%d [AP]M"), first)
    w.ns.clock.twelve = false
  end)
end)

test("frame: History lists sessions in columns under a header", function()
  recordsWorld(function(w, UI, d, s)
    UI.state.tab = "history"
    UI.Refresh()
    local rows = logRows(UI)
    eq(rows[1].line.kind, "header")
    eq(rows[1].line.cols, { "Length", "Earned", "Cash net", "Per hour" })
    local q = w.ns.Query.Sessions(d, nil, 20, "session")
    eq(#rows, #q + 1)
    for i, x in ipairs(q) do
      local line = rows[i + 1].line
      eq(line.id, x.id)
      eq(line.cols[1], UI.Duration(x.active))
      eq(line.cols[2], UI.Coin(x.earned))
      eq(line.cols[4], x.perHour and UI.Coin(x.perHour) or "-")
      for c = 1, 4 do eq(rows[i + 1].cols[c].width, rows[1].cols[c].width, "column " .. c .. " lines up") end
    end
    local mine = rows[2].line
    eq(mine.id, s.id)
    truthy(mine.text:find("Silk run", 1, true), "the session's name after its start")
    truthy(mine.cols[3]:find("+", 1, true), "a positive cash net is signed")
    truthy(rows[1].cols[2].width >= #"Earned" * 6, "a column is as wide as its widest text")
    rows[1].scripts.OnMouseUp(rows[1])
    eq(UI.state.sessionID, nil, "the header is no button")
    rows[2].scripts.OnMouseUp(rows[2])
    eq(UI.state.sessionID, s.id)
  end)
end)

test("frame: a record with no data shows a dash", function()
  local w
  withFrameApi(function()
    w = new_world({ money = 5000 })
    w:login()
    local UI = loadRecords(w)
    UI.Toggle()
    UI.state.tab, UI.state.who = "records", "all"
    UI.Refresh()
    for _, label in ipairs({ "Best session", "Best day", "Best gold/hour", "Biggest AH sale" }) do
      eq(recordLine(UI, label).right, "-")
    end
  end, { time = worldTime(function() return w end) })
end)

-- The Board tab.
local function loadBoard(w)
  local UI = loadRecords(w)
  load_addon(w.ns, "Coffer/Farm.lua")
  load_addon(w.ns, "Coffer/Board.lua")
  load_addon(w.ns, "Coffer/BoardTab.lua")
  return UI
end

-- Herb n Silverleaf from a node: the cast, its loot window, the herbs in the bag.
local function herbNode(w, n)
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  w:wait(0.3)
  w.loot = { { id = 765, n = n, guid = "GameObject-0-1-2-3-4-5" } }
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
  w:wait(0.2)
  w:add(765, n)
  w:fire("LOOT_CLOSED")
end

-- `times` nodes of n herbs, 2 minutes apart.
local function herbRun(w, times, n)
  for i = 1, times do
    if i > 1 then w:wait(120) end
    herbNode(w, n)
  end
end

-- A world where this character (Mainy) herbed 18 nodes 2 minutes apart and sold the herbs to a
-- vendor, then Bob (a second world on the same saved data) logged in and herbed opts.bob nodes (3:
-- under 30 minutes) and kept them. The Board tab is open on Herbing; opts.unpicked: on whatever it
-- opens on by itself. opts.empty: nobody farmed. opts.extra: more globals for withFrameApi.
local function boardWorld(fn, opts)
  opts = opts or {}
  local w
  local extra = { time = worldTime(function() return w end) }
  for k, v in pairs(opts.extra or {}) do extra[k] = v end
  withFrameApi(function()
    w = new_world({ money = 5000 })
    w:login()
    if not opts.empty then
      herbRun(w, 18, 3)
      w:fire("MERCHANT_SHOW")
      w:sell(765)
      w:fire("MERCHANT_CLOSED")
      local bob = new_world({ db = w:db(), name = "Bob" })
      bob:login()
      herbRun(bob, opts.bob or 3, 2)
    end
    local UI = loadBoard(w)
    if opts.before then opts.before(w, UI) end  -- before the window is built
    if not opts.unpicked then
      w:db().ui = w:db().ui or {}
      w:db().ui.boardActivity = "herbing"
    end
    UI.Toggle()
    UI.state.tab = "board"
    UI.Refresh()
    fn(w, UI, w:db())
  end, extra)
end

-- The shown line whose text (colour codes aside) holds `text`, and its row.
local function boardLine(UI, text)
  for _, r in ipairs(logRows(UI)) do
    if plainText(r.line):find(text, 1, true) then return r.line, r end
  end
end

local function plainOf(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The words a line shows: colour codes and inline textures (|T...|t) aside.
local function visibleText(line)
  return (plainText(line):gsub("|T.-|t", ""):gsub("%s+$", ""))
end
local ARROW = "|TInterface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up:0|t"

test("frame: the Board tab ranks your characters", function()
  boardWorld(function(w, UI, d)
    local Board = w.ns.Board
    eq(UI.frame.tabBar[7]:GetText(), "Board")
    local rows = logRows(UI)
    eq(#rows, 4, "the picker, Mainy, Bob and the sharing line")
    local picker = rows[1]
    eq(visibleText(picker.line), "Activity: Herbing")
    eq(picker.line.text, "Activity: Herbing " .. ARROW, "a dropdown's down arrow after the activity")
    eq(picker.money:GetText(), "last 30 days")
    local ranked = Board.Rows(Board.Own(d, w.api.time(), w:key()), "herbing")
    local top = ranked[1]
    truthy(top.perHour > 0, "the sale counts")
    local mainy, mainyRow = boardLine(UI, "Mainy")
    truthy(mainy, "a Mainy line")
    eq(plainText(mainy), "1. Mainy  lvl 60  Felwood  (you)")
    local want = UI.Coin(top.perHour) .. "/h"
    eq(mainyRow.money:GetText():sub(1, #want), want)
    eq(mainyRow.money:GetText(), want .. " · " .. UI.Duration(top.sec))
    local tip = tipText(mainy)
    truthy(tip:find("Felwood  " .. UI.Coin(top.perHour) .. "/h  " .. UI.Duration(top.sec), 1, true), tip)
    local bob = boardLine(UI, "Bob")
    truthy(bob, "a Bob line")
    eq(bob.kind, nil, "greyed")
    eq(bob.text, "Bob  Felwood  under 30 min")
    -- Hovering a greyed line lists its zones too, so you can see where the time went.
    local said = {}
    _G.GameTooltip = setmetatable({
      SetText = function(_, t) said[#said + 1] = t end,
      AddLine = function(_, t) said[#said + 1] = t end,
    }, { __index = function() return function() end end })
    local _, bobRow = boardLine(UI, "Bob")
    bobRow.scripts.OnEnter(bobRow)
    local bobTip = table.concat(said, "\n")
    truthy(bobTip:find("Bob  Felwood  under 30 min", 1, true), bobTip)
    truthy(bobTip:find("\nFelwood  ", 1, true), bobTip)
    -- The board ranks all your characters whatever the character picker says.
    UI.state.who = "all"
    UI.Refresh()
    eq(#logRows(UI), 4)
    UI.state.who = "Bob-Realm"
    UI.Refresh()
    eq(plainText(logRows(UI)[2].line), "1. Mainy  lvl 60  Felwood  (you)")
  end)
end)

local function pickAll(UI)
  local row = logRows(UI)[1]
  row.scripts.OnMouseUp(row)
  pickButton(UI, "All farming").scripts.OnClick()
end

test("frame: the activity picker switches the board", function()
  boardWorld(function(w, UI, d)
    local row = logRows(UI)[1]
    row.scripts.OnMouseUp(row)
    truthy(UI.FixMenu:IsShown(), "the picker is open")
    local shown = {}
    for _, b in ipairs(UI.FixMenu.buttons) do
      if b:IsShown() then shown[#shown + 1] = b end
    end
    local names = {}
    for i, b in ipairs(shown) do names[i] = plainOf(b:GetText()) end
    eq(names, { "All farming", "Herbing", "Mining", "Skinning", "Fishing", "Mob drops" })
    for i, b in ipairs(shown) do
      eq(b:GetText():find("|cffffd100", 1, true) ~= nil, i == 2, names[i] .. " marked current")
    end
    pickButton(UI, "Mining").scripts.OnClick()
    eq(d.ui.boardActivity, "mining")
    eq(UI.FixMenu:IsShown(), false)
    local rows = logRows(UI)
    eq(#rows, 3)
    eq(visibleText(rows[1].line), "Activity: Mining")
    eq(rows[2].line.kind, nil)
    eq(rows[2].line.text, "No one on the board for Mining yet.")
    eq(tipText(rows[2].line), "No one on the board for Mining yet.")
    -- Reopened, Mining is the one marked; an unknown saved activity falls back to All farming.
    rows[1].scripts.OnMouseUp(rows[1])
    truthy(pickButton(UI, "Mining"):GetText():find("|cffffd100", 1, true), "Mining marked current")
    UI.FixMenu.catcher.scripts.OnClick()
    d.ui.boardActivity = "questing"
    UI.Refresh()
    eq(visibleText(logRows(UI)[1].line), "Activity: All farming")
    eq(#logRows(UI), 4)
  end)
end)

test("frame: the Board opens on All farming until an activity is picked", function()
  boardWorld(function(_, UI, d)
    eq(d.ui and d.ui.boardActivity, nil)
    eq(visibleText(logRows(UI)[1].line), "Activity: All farming")
    eq(plainText(logRows(UI)[2].line), "1. Mainy  lvl 60  Felwood  (you)")
    local row = logRows(UI)[1]
    row.scripts.OnMouseUp(row)
    pickButton(UI, "Herbing").scripts.OnClick()
    UI.Refresh()
    eq(visibleText(logRows(UI)[1].line), "Activity: Herbing", "the pick is kept")
  end, { unpicked = true })
end)

test("frame: All farming ranks your characters over every farming activity", function()
  boardWorld(function(_, UI, d)
    local day = next(d.farm["Mainy-Realm"])
    d.farm["Mainy-Realm"][day].mob = { [1448] = { 600, 100000 } }
    pickAll(UI)
    eq(d.ui.boardActivity, "all")
    local rows = logRows(UI)
    eq(visibleText(rows[1].line), "Activity: All farming")
    local tip = tipText(rows[1].line)
    truthy(tip:find("counts once", 1, true), tip)
    eq(plainText(rows[2].line), "1. Mainy  lvl 60  Felwood  (you)")
    local herbs = d.farm["Mainy-Realm"][day].herbing[1448]
    local perHour = math.floor((herbs[2] + 100000) * 3600 / (herbs[1] + 600))
    truthy(rows[2].money:GetText():find(UI.Coin(perHour) .. "/h", 1, true), rows[2].money:GetText())
    eq(boardLine(UI, "Other players"), nil, "nobody else to explain")
  end)
end)

test("frame: the Board greys the range buttons", function()
  boardWorld(function(w, UI)
    for _, b in ipairs(UI.frame.tabs) do eq(b.disabled == true, b.value ~= "all", b.value) end
    UI.state.tab = "log"
    UI.Refresh()
    for _, b in ipairs(UI.frame.tabs) do eq(b.disabled, false, b.value) end
  end)
end)

-- Drag the window's corner to `width`: it stops at the narrowest width the window allows (the stub
-- keeps the bounds the code set but doesn't enforce them). Returns the width it stopped at.
local function drag(f, width)
  local bounds = f.calls.SetResizeBounds or f.calls.SetMinResize
  width = math.max(width, bounds and bounds[1] or 0)
  f:SetSize(width, 400)
  f.scripts.OnSizeChanged(f, width, 400)
  return width
end

test("frame: seven plain tabs share the window at its smallest", function()
  boardWorld(function(w, UI)
    local f = UI.frame
    eq(#f.tabBar, 7)
    eq(UI.SIZE.minW, 520)
    eq(f.tabTemplated, false)
    local function rightEdge()
      local x = f.tabBar[1].anchor.x
      for i, b in ipairs(f.tabBar) do x = x + b:GetWidth() + (i > 1 and 4 or 0) end
      return x
    end
    eq(drag(f, 300), UI.SIZE.minW)
    for _, b in ipairs(f.tabBar) do eq(b:GetWidth(), 67) end
    truthy(rightEdge() <= UI.SIZE.minW - 12, "last tab ends at " .. rightEdge())
    drag(f, 900)
    for _, b in ipairs(f.tabBar) do eq(b:GetWidth(), 90) end
  end)
end)

-- The game's two tab templates, modelled here (their behaviour, in this file's own code) and keyed
-- by template name. A label measures tabChar px a character (6, as the stub's font strings do).
--   Mainline (Retail, Forever: PanelTabButtonTemplate): end caps 35 and 37 px, their atlas sizes. A
--     tab is its label + 20 + padding; a maxWidth caps the whole tab, and then no floor applies;
--     otherwise the tab is at least minWidth, else the two end caps. The selected tab's right cap
--     reaches 8 px past its edge. Each show sizes it again from the parent's tabPadding, minTabWidth
--     and maxTabWidth. The tab joins its parent's Tabs list, and PanelTemplates_SetNumTabs anchors
--     tabs 2..n TOPLEFT to the previous tab's TOPRIGHT, 3 px on.
--   Classic (Era, TBC, Mists: CharacterFrameTabButtonTemplate): an end cap of 20 px each side. The
--     label part is the label + padding (24 with none); over a maxWidth it is maxWidth + padding;
--     then it is at least minWidth. The tab is that and both caps, and its art ends at its edge.
--     Each show sizes it with padding 0, a floor of 36 and the parent's maxTabWidth, else 88.
--     PanelTemplates_SetNumTabs only counts the tabs.
local tabChar = 6
local function labelOf(b) return tabChar * #(rawget(b, "text") or "") end

local TAB_MODELS = {
  PanelTabButtonTemplate = {
    caps = { 35, 37 }, overhang = 8, list = true,
    resize = function(tab, padding, absoluteSize, minWidth, maxWidth)
      local sides = tab.Left:GetWidth() + tab.Right:GetWidth()
      local width = labelOf(tab) + 20 + (padding or 0)
      minWidth = minWidth or sides
      if absoluteSize then
        width = math.max(absoluteSize, sides)
      elseif maxWidth and width > maxWidth then
        width = maxWidth
      elseif width < minWidth then
        width = minWidth
      end
      tab:SetWidth(width)
    end,
    -- The stub frame answers an unset field with a function; the game answers nil.
    show = function(m, tab, parent)
      m.resize(tab, rawget(parent, "tabPadding"), nil, rawget(parent, "minTabWidth"), rawget(parent, "maxTabWidth"))
    end,
    natural = function(tab) return math.max(labelOf(tab) + 20, 35 + 37) end,
  },
  CharacterFrameTabButtonTemplate = {
    caps = { 20, 20 }, overhang = 0,
    resize = function(tab, padding, absoluteSize, minWidth, maxWidth)
      local sides = 2 * tab.Left:GetWidth()
      if absoluteSize then return tab:SetWidth(math.max(absoluteSize, sides)) end
      local width = labelOf(tab) + (padding or 24)
      if maxWidth and width > maxWidth then width = maxWidth + (padding or 24) end
      if minWidth and width < minWidth then width = minWidth end
      tab:SetWidth(width + sides)
    end,
    show = function(m, tab, parent) m.resize(tab, 0, nil, 36, rawget(parent, "maxTabWidth") or 88) end,
    natural = function(tab) return math.max(labelOf(tab), 36) + 40 end,
  },
}

-- Tabs the way each template builds them: end caps and a label to measure. The Mainline template
-- names its label Text and adds the tab to its parent's Tabs; both give the label as the button's
-- font string.
local function templatedFrames(gf)
  return function(kind, name, parent, template)
    local b = gf(kind, name, parent, template)
    local m = template and TAB_MODELS[template]
    if m then
      b.model, b.tabParent = m, parent
      b.Left = { GetWidth = function() return m.caps[1] end }
      b.Right = { GetWidth = function() return m.caps[2] end }
      local label = { GetStringWidth = function() return labelOf(b) end, SetWidth = function() end }
      b.GetFontString = function() return label end
      if template == "PanelTabButtonTemplate" then b.Text = label end
      if m.list then
        local tabs = rawget(parent, "Tabs") or {}
        rawset(parent, "Tabs", tabs)
        tabs[#tabs + 1] = b
      end
    end
    return b
  end
end

-- PanelTemplates_SetNumTabs: on Mainline it also anchors tabs 2..n to the one before, 3 px on (its
-- tabs are in the parent's Tabs list); on classic it only counts them.
local function setNumTabs(frame, n)
  frame.numTabs = n
  local tabs = rawget(frame, "Tabs")
  if not tabs then return end
  for i = 2, n do tabs[i]:SetPoint("TOPLEFT", tabs[i - 1], "TOPRIGHT", 3, 0) end
end

local function templatedClient(interface)
  return { extra = {
    GetBuildInfo = function() return "x", "1", "d", interface end,
    PanelTemplates_SetNumTabs = setNumTabs,
    PanelTemplates_TabResize = function(tab, ...) return tab.model.resize(tab, ...) end,
    CreateFrame = templatedFrames(S.GLOBALS.CreateFrame),
  } }
end

-- The anchor that sets a frame's left edge, as the game picks it: the first of TOPLEFT, LEFT and
-- BOTTOMLEFT that is set. Also how many of them are set.
local function leftAnchor(b)
  local first, n = nil, 0
  for _, p in ipairs({ "TOPLEFT", "LEFT", "BOTTOMLEFT" }) do
    if b.points[p] then
      first, n = first or b.points[p], n + 1
    end
  end
  return first, n
end

-- Where the last tab's art ends, from the tabs' anchors: the first tab's inset, then each tab's
-- offset from the previous one's right side and its width, then the art past the last tab.
local function tabEdge(f)
  local x = 0
  for i, b in ipairs(f.tabBar) do
    local a = leftAnchor(b)
    truthy(a, "tab " .. i .. " has a left anchor")
    if i > 1 then truthy(a.relPoint:find("RIGHT$"), "tab " .. i .. " follows the previous tab's right side") end
    x = x + a.x + b:GetWidth()
  end
  return x + f.tabBar[1].model.overhang
end

-- The template sizes every tab again each time the window shows.
local function reopen(f)
  for _, b in ipairs(f.tabBar) do b.model:show(b, f) end
end

-- Each client, its template and the narrowest window the seven tabs need with these models: the
-- first tab's inset 8, the tabs and the gaps between them, 8 for the art past the last tab, a 24
-- margin. Mainline: every label is under its end caps, so 7 tabs of 72, 3 apart: 8 + 522 + 8 + 24.
-- Classic: label parts 42 42 36 48 36 42 36 and 40 of caps each, overlapping 16: 8 + 466 + 8 + 24, under
-- the window's own least width, 520.
local TEMPLATED = {
  { "Retail", 120107, "PanelTabButtonTemplate", 562 }, { "Forever", 16001, "PanelTabButtonTemplate", 562 },
  { "Era", 11509, "CharacterFrameTabButtonTemplate", 520 },
  { "TBC", 20506, "CharacterFrameTabButtonTemplate", 520 },
  { "Mists", 50504, "CharacterFrameTabButtonTemplate", 520 },
}

-- Every tab at its own width (its label whole) and the last one's art inside the window.
local function tabsWhole(f, width, when)
  for i, b in ipairs(f.tabBar) do
    eq(b:GetWidth(), b.model.natural(b), "tab " .. i .. " (" .. tostring(rawget(b, "text")) .. ") " .. when)
  end
  truthy(tabEdge(f) <= width, "the tabs end at " .. tabEdge(f) .. " in a window " .. width .. " wide, " .. when)
  for i, b in ipairs(f.tabBar) do
    eq(select(2, leftAnchor(b)), 1, "one anchor sets the left edge of tab " .. i .. ", " .. when)
  end
end

for _, case in ipairs(TEMPLATED) do
  test("frame: at its narrowest the window holds every tab whole (" .. case[1] .. ")", function()
    boardWorld(function(w, UI)
      local f = UI.frame
      eq(#f.tabBar, 7)
      eq(f.tabTemplated, true)
      eq(f.tabBar[1].model, TAB_MODELS[case[3]], "the " .. case[3])
      local width = drag(f, 300)
      tabsWhole(f, width, "at the narrowest")
      reopen(f)
      tabsWhole(f, width, "after a reopen")
      eq(width, case[4], "the narrowest width")
      eq(drag(f, 300), width, "a second drag stops at the same width")
    end, templatedClient(case[2]))
  end)
end

test("frame: a saved narrower window opens as wide as its tabs need, and a reset keeps that", function()
  local client = templatedClient(16001)
  client.before = function(w) w:db().ui = { w = 530, h = 400 } end
  boardWorld(function(w, UI)
    local f = UI.frame
    eq(f.calls.SetResizeBounds[1], 562)
    eq(f:GetWidth(), 562, "the saved 530 opens at the tabs' width")
    eq(f.cards.earned:GetWidth(), UI.CardWidth(562), "the cards laid out at that width")
    tabsWhole(f, 562, "when opened")
    f:SetSize(900, 400)
    UI.Reset()
    eq(f:GetWidth(), 562, "a reset goes back to the default 560, held at the tabs' width")
  end, client)
end)

test("frame: the tabs are measured again when the window shows", function()
  -- The labels measure nothing when the window is built (their font not drawn yet).
  -- An eighth tab makes them need more than the window's own least width, 520.
  local client = templatedClient(11509)
  client.before = function(w, UI)
    UI.AddTab({ key = "extra", label = "Achievements", lines = function() return {} end })
  end
  tabChar = 0
  local ok, err = pcall(boardWorld, function(w, UI)
    local f = UI.frame
    eq(f.calls.SetResizeBounds[1], 536, "every label part at the 36 floor: 8 + 496 + 8 + 24")
    eq(drag(f, 300), 536)
    tabChar = 6
    f:Hide()
    f:Show()
    eq(f.calls.SetResizeBounds[1], 602, "label parts 42 42 36 48 36 42 36 72: 8 + 562 + 8 + 24")
    eq(f:GetWidth(), 602, "widened to hold them")
    eq(f.cards.earned:GetWidth(), UI.CardWidth(602), "the cards laid out again")
    tabsWhole(f, 602, "after the show")
  end, client)
  tabChar = 6
  if not ok then error(err, 0) end
end)

test("frame: a classic label wider than the template's 88 cap stays whole", function()
  local client = templatedClient(11509)
  client.before = function(w, UI)
    UI.AddTab({ key = "long", label = "Gold earned on every alt", lines = function() return {} end })
  end
  boardWorld(function(w, UI)
    local f = UI.frame
    eq(#f.tabBar, 8)
    local long = f.tabBar[8]
    eq(long.model.natural(long), 144 + 40)
    local width = drag(f, 300)
    tabsWhole(f, width, "at the narrowest")
    reopen(f)
    tabsWhole(f, width, "after a reopen")
  end, client)
end)
test("frame: an alt with no class or level saved", function()
  boardWorld(function(w, UI, d)
    -- Bob herbed 30 minutes and more, so his line is ranked, but he hasn't logged in since this version.
    d.chars["Bob-Realm"].class, d.chars["Bob-Realm"].level = nil, nil
    w.api.RAID_CLASS_COLORS = { DRUID = { r = 1, g = 0.49, b = 0.04, colorStr = "ffff7c0a" } }
    UI.Refresh()
    local mainy = boardLine(UI, "Mainy")
    truthy(mainy.text:find("|cffff7c0aMainy|r", 1, true), mainy.text)
    local bob = boardLine(UI, "Bob")
    truthy(bob, "the Bob line still draws")
    eq(bob.kind, "row")
    eq(bob.text, "2. Bob  Felwood  (you)")
    -- A colour with no colorStr is built from its r, g and b.
    w.api.RAID_CLASS_COLORS = { DRUID = { r = 1, g = 0.49, b = 0.04 } }
    UI.Refresh()
    mainy = boardLine(UI, "Mainy")
    truthy(mainy.text:find("|cffff7d0aMainy|r", 1, true), mainy.text)
    eq(plainText(mainy), "1. Mainy  lvl 60  Felwood  (you)")
  end, { bob = 18 })
end)

test("frame: an empty board says how to get on it", function()
  boardWorld(function(w, UI)
    local rows = logRows(UI)
    eq(#rows, 3)
    eq(visibleText(rows[1].line), "Activity: Herbing")
    eq(rows[2].line.kind, nil)
    eq(rows[2].line.text, "No one on the board yet. Farm herbs, ore, leather, fish or mobs for 30 minutes to get on it.")
    -- The row doesn't wrap and a narrow window cuts it, so the hover shows it whole.
    eq(tipText(rows[2].line), rows[2].line.text)
  end, { empty = true })
end)

test("frame: clicking the Board tab while a session is open closes the session", function()
  boardWorld(function(w, UI)
    UI.OpenSession(w:session().id, "history")
    eq(UI.state.sessionID, w:session().id)
    UI.frame.tabBar[7].scripts.OnClick()
    eq(UI.state.tab, "board")
    eq(UI.state.sessionID, nil)
    eq(UI.frame.back:IsShown(), false)
  end)
end)

test("frame: clicking the Board tab while dates are open closes them", function()
  boardWorld(function(w, UI)
    UI.OpenDates("today", w.api.time(), "Today", "records")
    truthy(UI.state.at, "dates opened")
    UI.frame.tabBar[7].scripts.OnClick()
    eq(UI.state.tab, "board")
    eq(UI.state.at, nil)
    eq(UI.frame.back:IsShown(), false)
  end)
end)

test("frame: a vendor sale's tooltip names the zone its herbs were picked in", function()
  boardWorld(function(w, UI)
    UI.state.tab = "log"
    UI.state.who = "all"
    UI.Refresh()
    local found
    for _, r in ipairs(logRows(UI)) do
      local lines = {}
      local tip = setmetatable({}, { __index = function(_, k)
        return function(_, text) if k == "AddLine" or k == "SetText" then lines[#lines + 1] = text end end
      end })
      if r.line.tip then r.line.tip(tip) end
      local all = table.concat(lines, "\n")
      if all:find("Picked up in", 1, true) then found = all end
    end
    truthy(found, "a sale with a pickup line")
    truthy(found:find(" on Mainy-Realm, in Felwood", 1, true), found)
  end)
end)

-- Other players on the Board tab, and the sharing line at its foot.
local function shareText(UI)
  local rows = logRows(UI)
  return plainText(rows[#rows].line), rows[#rows]
end

-- The shown line whose plain text matches the Lua pattern, and its row.
local function lineLike(UI, pattern)
  for _, r in ipairs(logRows(UI)) do
    if plainText(r.line):find(pattern) then return r.line, r end
  end
end

-- Bob: 18 herb nodes inside Wailing Caverns (instance 43) and an alt (Bobalt) in Felwood, from his own
-- world, as his update reaches Mainy: encoded, decoded and applied, last heard `ago` seconds back.
local function bobArrives(w, ago)
  local bob = new_world({ name = "Bob" })
  bob:login()
  bob.instance = { name = "Wailing Caverns", type = "party", id = 43 }
  herbRun(bob, 18, 3)
  bob.instance = nil
  local d = bob:db()
  local day = bob.ns.DayKey(bob.api.time())
  d.farm["Bobalt-Realm"] = { [day] = { herbing = { [1448] = { 3000, 500 } } } }
  d.chars["Bobalt-Realm"] = { class = "MAGE", level = 40 }
  local now = w.api.time()
  local p = w.ns.Share.Decode(w.ns.Share.Encode(bob.ns.Share.Payload(d, now, bob:key())))
  w.ns.Share.Apply(w:db(), "AbCdEfGh12", "Bob", p, now - (ago or 3 * 86400))
  return now
end

local function plainWorld(fn, opts)
  opts = opts or {}
  opts.empty = true
  opts.before = function(w) if opts.setup then opts.setup(w) end end
  boardWorld(fn, opts)
end

test("frame: other players' lines on the board", function()
  plainWorld(function(w, UI, d)
    eq(d.instances and d.instances[43], nil, "your own save doesn't know the dungeon")
    local bob, bobRow = lineLike(UI, "^%d+%. Bob  ")
    local alt = lineLike(UI, "^%d+%. alt of Bob  ")
    truthy(bob and alt, "both of Bob's lines")
    truthy(plainText(bob):find("  lvl 60  Wailing Caverns  3 days ago", 1, true), plainText(bob))
    truthy(plainText(alt):find("  lvl 40  Felwood  3 days ago", 1, true), plainText(alt))
    eq(bob.kind, "row")
    truthy(bobRow.money:GetText():find("/h", 1, true), "the right side is the rate and the time")
    local tip = tipText(bob)
    truthy(tip:find("Last heard " .. w.ns.Date("%b %d %H:%M", w.api.time() - 3 * 86400), 1, true), tip)
    truthy(tip:find("\nWailing Caverns  ", 1, true), "named from Bob's own names: " .. tip)
  end, { setup = function(w) bobArrives(w) end })
end)

test("frame: All farming says that other players are not in it", function()
  plainWorld(function(_, UI)
    eq(boardLine(UI, "Other players aren't"), nil, "not on a single activity")
    pickAll(UI)
    eq(lineLike(UI, "Bob"), nil)
    truthy(boardLine(UI, "Other players aren't in All farming yet. Pick another activity to see them."), "a line says why")
  end, { setup = function(w) bobArrives(w) end })
end)

test("frame: a player heard today or yesterday says so, and made-up players are marked", function()
  plainWorld(function(w, UI)
    truthy(plainText(lineLike(UI, "^%d+%. Bob  ")):find("Wailing Caverns$"), "heard today: no age")
    w:db().peers.AbCdEfGh12.heard = w.api.time() - 86400
    UI.Refresh()
    truthy(plainText(lineLike(UI, "^%d+%. Bob  ")):find("Wailing Caverns  1 day ago$"), "one day")
    w.ns.Comm.Extra = function()
      local p = w:db().peers.AbCdEfGh12
      return { { id = "Test000001", name = "Zed", heard = w.api.time(), chars = p.chars, names = p.names, mark = "test" } }
    end
    UI.Refresh()
    truthy(lineLike(UI, "^%d+%. Zed  lvl 60  Wailing Caverns  %(test%)$"), "made-up")
  end, { setup = function(w) bobArrives(w, 0) end })
end)

test("frame: right-click Hide hides a player's lines", function()
  plainWorld(function(w, UI, d)
    local _, bobRow = lineLike(UI, "^%d+%. Bob  ")
    truthy(bobRow.line.menu, "a menu on another player's line")
    bobRow.scripts.OnMouseUp(bobRow, "RightButton")
    eq(UI.FixMenu.title.text, "Bob")
    eq(shownButtons(UI), 1)
    -- the alt's line offers the same player
    local _, altRow = lineLike(UI, "^%d+%. alt of Bob  ")
    altRow.scripts.OnMouseUp(altRow, "RightButton")
    eq(UI.FixMenu.title.text, "Bob")
    pickButton(UI, "Hide Bob").scripts.OnClick()
    eq(d.hidden.AbCdEfGh12, "Bob")
    eq(lineLike(UI, "Bob"), nil, "both lines are gone")
    eq(w.ns.Share.HiddenCount(d), 1)
  end, { setup = function(w) bobArrives(w) end })
end)

test("frame: right-clicking your own line opens nothing", function()
  boardWorld(function(w, UI)
    local line, row = boardLine(UI, "Mainy")
    eq(line.menu, nil)
    UI.FixMenu = nil
    row.scripts.OnMouseUp(row, "RightButton")
    eq(UI.FixMenu, nil, "no menu was built")
  end)
end)

test("frame: the sharing line turns sharing on and off", function()
  local hellos
  boardWorld(function(w, UI, d)
    local text, row = shareText(UI)
    eq(text, "Sharing is off: nobody sees your rates. Click to share.")
    eq(tipText(row.line), "Sharing is off: nobody sees your rates. Click to share.\n"
      .. "Coffer sends nothing while sharing is off. Your guild's updates still reach you; your friends' reach you once you share.")
    row.scripts.OnMouseUp(row, "LeftButton")
    eq(d.settings.share, true)
    text, row = shareText(UI)
    eq(text, "Sharing your rates with your guild and friends who use Coffer. Click to stop.")
    eq(hellos, 1, "a hello goes to everyone")
    row.scripts.OnMouseUp(row, "LeftButton")
    eq(d.settings.share, false)
    eq(shareText(UI), "Sharing is off: nobody sees your rates. Click to share.")
  end, { empty = true, before = function(w)
    hellos = 0
    local real = w.ns.Comm.Hello
    w.ns.Comm.Hello = function(...) hellos = hellos + 1; return real(...) end
  end })
end)

test("frame: the sharing line follows the routes that are on", function()
  boardWorld(function(w, UI, d)
    eq(shareText(UI), "Sharing your rates with your guild and friends who use Coffer. Click to stop.")
    d.settings.shareGuild = false
    UI.Refresh()
    eq(shareText(UI), "Sharing your rates with your friends and your Battle.net friends who use Coffer. Click to stop.")
    d.settings.shareGuild, d.settings.shareFriends = true, false
    UI.Refresh()
    eq(shareText(UI), "Sharing your rates with your guildmates and your Battle.net friends who use Coffer. Click to stop.")
    d.settings.shareBnet = false
    UI.Refresh()
    eq(shareText(UI), "Sharing your rates with your guildmates who use Coffer. Click to stop.")
    d.settings.shareGuild = false
    UI.Refresh()
    eq(shareText(UI), "Sharing is on, but no one is ticked in settings, so nothing goes out. Click to stop.")
  end, { empty = true, extra = { IsTrialAccount = function() return false end },
         before = function(w) w:db().settings.share = true end })
end)

test("frame: on a trial account the sharing line says so and a click does nothing", function()
  boardWorld(function(w, UI, d)
    local text, row = shareText(UI)
    eq(text, "Trial and Veteran accounts can't send addon messages, so this account can't share.")
    eq(row.line.click, nil)
    row.scripts.OnMouseUp(row, "LeftButton")
    eq(d.settings.share, nil)
    eq(shareText(UI), "Trial and Veteran accounts can't send addon messages, so this account can't share.")
  end, { empty = true, before = function(w) w.api.IsTrialAccount = function() return true end end })
end)

test("frame: every state of the sharing line has a hover that starts with its full text", function()
  boardWorld(function(w, UI, d)
    local function check()
      local text, row = shareText(UI)
      local tip = tipText(row.line)
      eq(tip:sub(1, #text), text)
    end
    check()
    d.settings.share = true
    UI.Refresh()
    check()
    d.settings.shareGuild = false
    UI.Refresh()
    check()
    d.settings.shareFriends, d.settings.shareBnet = false, false
    UI.Refresh()
    check()
    w.api.IsTrialAccount = function() return true end
    UI.Refresh()
    check()
  end, { empty = true })
end)

test("frame: a right-click on the sharing line changes nothing", function()
  local hellos = 0
  boardWorld(function(w, UI, d)
    local _, row = shareText(UI)
    row.scripts.OnMouseUp(row, "RightButton")
    eq(d.settings.share, nil)
    eq(hellos, 0)
    row.scripts.OnMouseUp(row, "LeftButton")
    eq(d.settings.share, true)
    _, row = shareText(UI)
    row.scripts.OnMouseUp(row, "RightButton")
    eq(d.settings.share, true, "a right-click doesn't turn it off either")
    eq(hellos, 1)
  end, { empty = true, before = function(w)
    local real = w.ns.Comm.Hello
    w.ns.Comm.Hello = function(...) hellos = hellos + 1; return real(...) end
  end })
end)

test("frame: the sharing line is last, after the empty text too", function()
  boardWorld(function(w, UI)
    local rows = logRows(UI)
    eq(#rows, 3)
    truthy(plainText(rows[2].line):find("No one on the board yet", 1, true))
    truthy(plainText(rows[3].line):find("Sharing is off", 1, true))
  end, { empty = true })
end)

test("frame: the board draws a player at the limits the receiver accepts", function()
  local recs, zones = {}, { "0", "77777", "1448" }
  for i = 1, 27 do zones[#zones + 1] = "-" .. i end
  local parts = {}
  for _, z in ipairs(zones) do parts[#parts + 1] = z .. ":3000:100" end
  recs[1] = "NWARRIOR,60/h36000:900," .. table.concat(parts, ",")
  for i = 2, 20 do recs[i] = "A,/h4000:100,-3:4000:100,77777:100:5" end
  recs[21] = "I5=Dead Peak"
  recs[22] = "I6=" .. string.rep("x", 64)
  plainWorld(function(w, UI)
    local d = w:db()
    local peer = d.peers.LimitPeer01
    eq(#peer.chars, 20)
    eq(peer.chars[2].class, nil)
    eq(peer.chars[2].level, nil)
    local rows = 0
    for _, r in ipairs(logRows(UI)) do
      local text = plainText(r.line)
      if text:find("^%d+%. Zed") or text:find("^%d+%. alt of Zed") then
        rows = rows + 1
        local tip = tipText(r.line)
        truthy(tip:find("Last heard", 1, true), tip)
      end
    end
    eq(rows, 20, "every character is drawn")
    local top = lineLike(UI, "^%d+%. Zed  lvl 60")
    local tip = tipText(top)
    truthy(tip:find("\nDead Peak  ", 1, true), "a named dungeon: " .. tip)
    local unknown, zoneLines = 0, 0
    for l in (tip .. "\n"):gmatch("([^\n]*)\n") do
      if l:find("^Unknown zone  ") then unknown = unknown + 1 end
      if l:find("/h  ", 1, true) then zoneLines = zoneLines + 1 end
    end
    eq(zoneLines, 30, tip)
    eq(unknown, 27, "25 unnamed dungeons, zone 0 and a map the game doesn't know")
    truthy(tip:find("\n" .. string.rep("x", 64) .. "  ", 1, true), "the longest name shows whole")
    truthy(tip:find("\nFelwood  ", 1, true), tip)
    truthy(not tip:find("?", 1, true), "no question marks: " .. tip)
  end, { setup = function(w)
    local p = w.ns.Share.Decode(table.concat(recs, ";"))
    truthy(p, "the receiver accepts it")
    w.ns.Share.Apply(w:db(), "LimitPeer01", "Zed", p, w.api.time())
  end })
end)
