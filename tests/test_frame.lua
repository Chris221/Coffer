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
    UI.state.tab = "spent"
    UI.Refresh()
    truthy(texts():find("Vendor purchases", 1, true), "spent row")
    local spentRow = UI.frame.list.rows[1]
    eq(spentRow.line.hasItems, true)
    spentRow.scripts.OnMouseUp(spentRow)
    local detail = UI.frame.list.rows[2]
    eq(detail.line.kind, "spentitem")
    eq(detail.line.itemID, 159)
    truthy(detail.label:GetText():find("×5", 1, true), "item count on the detail line")
    detail.scripts.OnEnter(detail)
    spentRow.scripts.OnMouseUp(spentRow)
    eq(rawget(UI.frame.list.rows[2], "line"), nil, "collapsed again")
    UI.state.tab = "history"
    UI.Refresh()
    local old = w:session()
    w:wait(60)
    w:login()
    UI.Refresh()
    local f = UI.frame
    local row = f.list.rows[2]
    row.scripts.OnMouseUp(row)
    eq(UI.state.sessionID, old.id)
    eq(UI.state.tab, "earned")
    eq(f.cards.earned.value:GetText(), UI.Coin(65))
    eq(f.who:IsShown(), false)
    f.runName:SetText("  Herb loop  ")
    f.saveName.scripts.OnClick()
    eq(old.name, "Herb loop")
    f.tabBar[2].scripts.OnClick()
    eq(f.list.rows[1].line.cat, "vendorbuy")
    f.back.scripts.OnClick()
    eq(UI.state.tab, "history")
    eq(UI.state.sessionID, nil)
    truthy(f.list.rows[2].line.text:find("Herb loop", 1, true))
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
      eq(#o.f.tabBar, 3)
      eq(o.f.tabBar[2].value, "spent")
      o.f.tabBar[2].scripts.OnClick()
      eq(o.UI.state.tab, "spent")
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
    eq(o.UI.frame.numTabs, 3)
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
    eq(#f.tabBar, 4)
    f.tabBar[4].scripts.OnClick()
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

test("frame: an unknown saved tab opens Earned", function()
  withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    w:db().ui = { tab = "wealth" }
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    w.ns.UI.Toggle()
    eq(w.ns.UI.state.tab, "earned")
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
    eq(lit, { spent = true })
  end)
end)
