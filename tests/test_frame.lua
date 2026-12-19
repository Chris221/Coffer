-- Smoke test for the window: builds the frame against a stub frame API and refreshes every tab,
-- so a nil call or a misspelt field in the frame code fails here instead of in the game.
require("fake_wow")

local made  -- every stub created, to find rows and cards afterwards

local function stub(kind)
  local o = { kind = kind, shown = kind ~= "frame-hidden", scripts = {}, text = nil }
  made[#made + 1] = o
  return setmetatable(o, { __index = function(_, k)
    return function() return nil end  -- any other widget method: a no-op
  end })
end

local function frameStub()
  local f = stub("frame")
  f.shown = false
  f.Show = function(self) self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
  f.Hide = function(self) self.shown = false end
  f.IsShown = function(self) return self.shown end
  f.GetFrameLevel = function() return 1 end
  f.SetScript = function(self, name, fn) self.scripts[name] = fn end
  f.GetScript = function(self, name) return self.scripts[name] end
  f.CreateTexture = function() return stub("texture") end
  f.CreateFontString = function()
    local s = stub("fontstring")
    s.SetText = function(self, t) self.text = t end
    s.GetText = function(self) return self.text end
    return s
  end
  f.SetText = function(self, t) self.text = t end
  f.GetText = function(self) return self.text end
  f.GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end
  f.StartMoving = function() end
  f.Inset = false  -- the template part; absent here
  f.ScrollBar = false
  f.GetHeight = function() return 270 end
  f.GetName = function() return nil end
  return f
end

local saved = {}
local GLOBALS = {
  CreateFrame = function(kind, name)
    local f = frameStub()
    f.CloseButton = frameStub()
    if name then _G[name] = f end
    return f
  end,
  UIParent = {},
  UISpecialFrames = {},
  C_Timer = { After = function(_, fn) fn() end },
  GameTooltip = setmetatable({}, { __index = function() return function() end end }),
}

local function withFrameApi(fn)
  made = {}
  for k, v in pairs(GLOBALS) do saved[k] = _G[k]; _G[k] = v end
  local ok, err = pcall(fn)
  for k in pairs(GLOBALS) do _G[k] = saved[k] end
  _G.CofferFrame, _G.CofferListScroll = nil, nil
  if not ok then error(err, 0) end
end

local function texts()
  local out = {}
  for _, o in ipairs(made) do local t = rawget(o, "text"); if type(t) == "string" then out[#out + 1] = t end end
  return table.concat(out, "\n")
end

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
    f.views[2].scripts.OnClick()
    eq(f.list.rows[1].line.cat, "vendorbuy")
    f.views[3].scripts.OnClick()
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
    for _, o in ipairs(made) do
      if rawget(o, "text") == "Report a problem" and o.scripts.OnClick then link = o end
    end
    truthy(link, "link button")
    link.scripts.OnClick()
    eq(asked, "Coffer")
  end)
end)
